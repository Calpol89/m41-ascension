-- Server-authoritative arena contracts. No fitness XP, verified activity, or ranked multiplayer rewards.
create table m41_private.contract_runs (
 id uuid primary key default gen_random_uuid(),
 player_id uuid not null references public.profiles(id) on delete cascade,
 contract_code text not null check(contract_code in ('rift_patrol','iron_trial','veil_hunt')),
 week_start date not null,
 status text not null default 'active' check(status in ('active','won','lost','abandoned','expired')),
 turn integer not null default 0 check(turn between 0 and 40),
 player_stats jsonb not null, enemy_stats jsonb not null,
 p_hp integer not null, p_max integer not null, p_st integer not null default 45,p_ae integer not null default 30,p_form integer not null default 0,
 e_hp integer not null, e_max integer not null,e_st integer not null default 45,e_ae integer not null default 30,
 intent text not null default 'strike', battle_log jsonb not null default '[]'::jsonb,
 reward jsonb, created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create unique index contract_one_active on m41_private.contract_runs(player_id) where status='active';
create index contract_player_week on m41_private.contract_runs(player_id,week_start);
create index contract_player_latest on m41_private.contract_runs(player_id,created_at desc);
alter table m41_private.contract_runs enable row level security;
revoke all on table m41_private.contract_runs from public,anon,authenticated;
create table m41_private.contract_requests (
 player_id uuid not null references public.profiles(id) on delete cascade,
 request_id uuid not null,
 args jsonb not null,
 response jsonb not null,
 created_at timestamptz not null default now(),
 primary key(player_id,request_id)
);
alter table m41_private.contract_requests enable row level security;
revoke all on table m41_private.contract_requests from public,anon,authenticated;

create function m41_private.contract_catalog()
returns jsonb language sql immutable security invoker set search_path='' as $$
select '[
{"code":"rift_patrol","name":"Rift Watcher","title":"Rift patrol","location":"Station Rift","style":"Vanguard","min_level":1,"gold":28,"shards":1,"loot_chance":30,"loot_odds":[["Common",85],["Uncommon",14],["Rare",1]],"description":"A sentinel patrols the first breach."},
{"code":"iron_trial","name":"Ironbound Sentinel","title":"Iron trial","location":"Iron Vault","style":"Warden","min_level":3,"gold":45,"shards":2,"loot_chance":40,"loot_odds":[["Common",25],["Uncommon",50],["Rare",24],["Epic",1]],"description":"Armoured guardian of the foundry."},
{"code":"veil_hunt","name":"Veil Castellan","title":"Veil hunt","location":"Lantern Depths","style":"Mystic","min_level":6,"gold":70,"shards":3,"loot_chance":50,"loot_odds":[["Uncommon",30],["Rare",55],["Epic",15]],"description":"Aether wielder from beyond the district."}
]'::jsonb;
$$;
revoke all on function m41_private.contract_catalog() from public,anon,authenticated;

create function m41_private.contract_player_stats(p_uid uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare v_s public.player_stats%rowtype;v_item record; v_keys text[]:=array['strength','speed','endurance','defence','agility','vitality','focus','aether'];v_values int[]; v_bonus int[];v_i integer;v_main integer;v_result jsonb:='{}'::jsonb;
begin
 select * into v_s from public.player_stats where player_id=p_uid;
 if not found then raise exception 'Fighter unavailable';end if;
 v_values:=array[v_s.strength,v_s.speed,v_s.endurance,v_s.defence,v_s.agility,v_s.vitality,v_s.focus,v_s.aether];
 -- At most one active, level-eligible equipped item per slot. Same bonus order as Forge.
 for v_item in select distinct on(e.equipment_slot) e.*,i.upgrade_level from public.player_inventory i join public.equipment e on e.id=i.equipment_id
 where i.player_id=p_uid and i.is_equipped and e.is_active and e.required_level<=v_s.level
 order by e.equipment_slot,i.upgrade_level desc,i.id
 loop
  v_bonus:=array[v_item.strength_bonus,v_item.speed_bonus,v_item.endurance_bonus,v_item.defence_bonus,v_item.agility_bonus,v_item.vitality_bonus,v_item.focus_bonus,v_item.aether_bonus];v_main:=1;
  for v_i in 2..8 loop if v_bonus[v_i]>v_bonus[v_main] then v_main:=v_i;end if;end loop;
  if v_bonus[v_main]>0 then v_bonus[v_main]:=v_bonus[v_main]+v_item.upgrade_level;end if;
  for v_i in 1..8 loop v_values[v_i]:=v_values[v_i]+greatest(0,v_bonus[v_i]);end loop;
 end loop;
 for v_i in 1..8 loop v_result:=v_result||jsonb_build_object(v_keys[v_i],greatest(1,least(5000,v_values[v_i])));end loop;
 return v_result;
end;$$;
revoke all on function m41_private.contract_player_stats(uuid) from public,anon,authenticated;

create function m41_private.contract_damage(p_move text,p_att jsonb,p_def jsonb,p_guard boolean,p_awaken boolean)
returns integer language plpgsql volatile security invoker set search_path='' as $$
declare v_raw numeric;v_crit numeric;v_dodge numeric;
begin
 v_dodge:=greatest(0.02,least(0.18,0.045+((p_def->>'agility')::int-(p_att->>'speed')::int)*0.003));
 if random()<v_dodge then return 0;end if;
 v_crit:=least(0.28,0.06+(p_att->>'focus')::int*0.003);
 v_raw:=case p_move when 'heavy' then 13+(p_att->>'strength')::int*1.0 when 'bolt' then 10+(p_att->>'aether')::int*0.9 else 8+(p_att->>'strength')::int*0.8 end;
 if random()<v_crit then v_raw:=v_raw*1.5;end if;
 if p_awaken then v_raw:=v_raw*1.25;end if;
 if p_guard then v_raw:=v_raw*0.42;end if;
 return greatest(2,round(v_raw/(1+(p_def->>'defence')::int*0.02))::int);
end;$$;
revoke all on function m41_private.contract_damage(text,jsonb,jsonb,boolean,boolean) from public,anon,authenticated;

create function m41_private.contract_intent(p_code text,p_turn integer,p_st integer,p_ae integer)
returns text language sql immutable security invoker set search_path='' as $$
select case when p_st<5 and p_ae<12 then 'recover'
 when p_turn%5=3 then 'guard'
 when p_code='veil_hunt' and p_ae>=12 and p_turn%3<>1 then 'bolt'
 when p_st>=12 and p_turn%3=1 then 'heavy'
 when p_st>=5 then 'strike'
 when p_ae>=12 then 'bolt' else 'recover' end;
$$;
revoke all on function m41_private.contract_intent(text,integer,integer,integer) from public,anon,authenticated;

create function m41_private.contract_snapshot(p_uid uuid,p_week date)
returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare v_r m41_private.contract_runs%rowtype;v_attempts int;v_wins int;v_total int;v_wallet public.player_wallet%rowtype;v_level int;v_battle jsonb:=null;v_history jsonb;
begin
 select count(*)::int,count(*) filter(where status='won')::int into v_attempts,v_wins from m41_private.contract_runs where player_id=p_uid and week_start=p_week;
 select count(*)::int into v_total from m41_private.contract_runs where player_id=p_uid and status='won';
 select * into v_wallet from public.player_wallet where player_id=p_uid;
 select level into v_level from public.player_stats where player_id=p_uid;
 select * into v_r from m41_private.contract_runs where player_id=p_uid order by (status='active') desc,created_at desc limit 1;
 if found then
  v_battle:=jsonb_build_object('id',v_r.id,'code',v_r.contract_code,'status',v_r.status,'turn',v_r.turn,
   'player',jsonb_build_object('hp',v_r.p_hp,'max',v_r.p_max,'stamina',v_r.p_st,'aether',v_r.p_ae,'form',v_r.p_form),
   'enemy',jsonb_build_object('hp',v_r.e_hp,'max',v_r.e_max,'stamina',v_r.e_st,'aether',v_r.e_ae),
   'intent',v_r.intent,'log',v_r.battle_log,'reward',v_r.reward);
 end if;
 select coalesce(jsonb_agg(x order by x.created_at desc),'[]'::jsonb) into v_history
 from (select contract_code,status,turn,reward,created_at from m41_private.contract_runs where player_id=p_uid and status<>'active' order by created_at desc limit 8) x;
 return jsonb_build_object('week',p_week,'next_reset',(p_week+7)::timestamp at time zone 'UTC','attempts',v_attempts,'wins',v_wins,'attempt_limit',6,'win_limit',3,'total_wins',v_total,'level',v_level,'rank',case when v_total>=150 then 'Ascendant' when v_total>=75 then 'Vanguard' when v_total>=30 then 'Sentinel' when v_total>=10 then 'Runner' else 'Initiate' end,
 'catalog',m41_private.contract_catalog(),'battle',v_battle,'history',v_history,'wallet',jsonb_build_object('gold',v_wallet.gold,'aether_shards',v_wallet.aether_shards));
end;$$;
revoke all on function m41_private.contract_snapshot(uuid,date) from public,anon,authenticated;

create function m41_private.contract_action(p_action text,p_request uuid,p_contract text,p_run uuid,p_move text,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_uid uuid:=auth.uid();v_week date:=date_trunc('week',now() at time zone 'UTC')::date;v_stats public.player_stats%rowtype;v_r m41_private.contract_runs%rowtype;v_prev m41_private.contract_requests%rowtype;
 v_args jsonb;v_catalog jsonb;v_c jsonb;v_p jsonb;v_e jsonb;v_attempts int;v_wins int;v_pmax int;v_emax int;
 v_st_cost int;v_ae_cost int;v_damage int;v_text text;v_gold int;v_shards int;v_roll numeric;v_rarity text;v_loot public.equipment%rowtype;v_loot_id uuid;v_drop jsonb;v_reward jsonb;v_response jsonb;
begin
 if v_uid is null then raise exception 'Sign in required';end if;
 if p_action is null or p_action not in ('status','start','move','abandon') then raise exception 'Invalid contract request';end if;
 -- Serialises both contract and forge transactions for the authenticated account.
 perform 1 from public.player_wallet where player_id=v_uid for update;
 if not found then raise exception 'Wallet unavailable';end if;
 select * into v_stats from public.player_stats where player_id=v_uid;
 if not found then raise exception 'Fighter unavailable';end if;
 update m41_private.contract_runs set status='expired',updated_at=now() where player_id=v_uid and status='active' and week_start<>v_week;
 if p_action='status' then return m41_private.contract_snapshot(v_uid,v_week);end if;
 if p_request is null then raise exception 'Missing request ID';end if;
 v_args:=jsonb_build_object('action',p_action,'contract',p_contract,'run',p_run,'move',p_move,'expected_turn',p_expected_turn);
 select * into v_prev from m41_private.contract_requests where player_id=v_uid and request_id=p_request;
 if found then if v_prev.args<>v_args then raise exception 'Request ID already used';end if;return m41_private.contract_snapshot(v_uid,v_week);end if;
 v_catalog:=m41_private.contract_catalog();
 if p_action='start' then
  if p_contract is null or p_run is not null or p_move is not null or p_expected_turn is not null then raise exception 'Invalid start request';end if;
  select value into v_c from jsonb_array_elements(v_catalog) where value->>'code'=p_contract;
  if v_c is null or v_stats.level<(v_c->>'min_level')::int then raise exception 'Contract locked or unavailable';end if;
  if exists(select 1 from m41_private.contract_runs where player_id=v_uid and status='active') then raise exception 'Finish or withdraw from the current contract first';end if;
  select count(*)::int,count(*) filter(where status='won')::int into v_attempts,v_wins from m41_private.contract_runs where player_id=v_uid and week_start=v_week;
  if v_attempts>=6 or v_wins>=3 then raise exception 'Weekly reward contract allowance exhausted';end if;
  v_p:=m41_private.contract_player_stats(v_uid);
  v_e:=case p_contract when 'rift_patrol' then '{"strength":8,"speed":8,"endurance":9,"defence":8,"agility":8,"vitality":8,"focus":8,"aether":8}'::jsonb
   when 'iron_trial' then '{"strength":14,"speed":10,"endurance":15,"defence":16,"agility":10,"vitality":15,"focus":12,"aether":10}'::jsonb
   else '{"strength":15,"speed":18,"endurance":17,"defence":16,"agility":18,"vitality":19,"focus":20,"aether":23}'::jsonb end;
  v_pmax:=80+2*(v_p->>'vitality')::int;v_emax:=80+2*(v_e->>'vitality')::int;
  insert into m41_private.contract_runs(player_id,contract_code,week_start,player_stats,enemy_stats,p_hp,p_max,e_hp,e_max,battle_log,intent)
   values(v_uid,p_contract,v_week,v_p,v_e,v_pmax,v_pmax,v_emax,v_emax,jsonb_build_array('Contract accepted · '+(v_c->>'name')),m41_private.contract_intent(p_contract,0,45,30));
 else
  if p_run is null or p_contract is not null or p_expected_turn is null then raise exception 'Invalid battle request';end if;
  select * into v_r from m41_private.contract_runs where id=p_run and player_id=v_uid and status='active' and week_start=v_week for update;
  if not found then raise exception 'Active contract unavailable; refresh status';end if;
  if v_r.turn<>p_expected_turn then raise exception 'Battle has advanced; refresh status';end if;
  if p_action='abandon' then
   if p_move is not null then raise exception 'Invalid withdrawal';end if;
   update m41_private.contract_runs set status='abandoned',battle_log=battle_log||jsonb_build_array('Withdrawn · no reward'),updated_at=now() where id=v_r.id;
  else
   if p_move is null or p_move not in ('strike','heavy','bolt','guard','recover','awaken') then raise exception 'Invalid combat action';end if;
   v_st_cost:=case p_move when 'strike' then 5 when 'heavy' then 12 else 0 end;v_ae_cost:=case p_move when 'bolt' then 12 when 'awaken' then 20 else 0 end;
   if v_r.p_st<v_st_cost or v_r.p_ae<v_ae_cost or (p_move='awaken' and v_r.p_form>0) then raise exception 'Not enough energy for this action';end if;
   v_r.turn:=v_r.turn+1;v_r.p_st:=v_r.p_st-v_st_cost;v_r.p_ae:=v_r.p_ae-v_ae_cost;
   v_r.battle_log:=v_r.battle_log||jsonb_build_array('Round '+v_r.turn);
   if p_move='recover' then v_r.p_st:=least(45,v_r.p_st+16);v_r.p_ae:=least(30,v_r.p_ae+9);v_text:='You recover energy.';
   elsif p_move='guard' then v_text:='You brace for the incoming attack.';
   elsif p_move='awaken' then v_r.p_form:=4;v_text:='You awaken for three attack rounds.';
   else v_damage:=m41_private.contract_damage(p_move,v_r.player_stats,v_r.enemy_stats,v_r.intent='guard',v_r.p_form>0);v_r.e_hp:=greatest(0,v_r.e_hp-v_damage);v_text:='You use '+p_move+' · '+v_damage+' damage.';end if;
   v_r.battle_log:=v_r.battle_log||jsonb_build_array(v_text);
   if v_r.e_hp>0 then
    if v_r.intent='recover' then v_r.e_st:=least(45,v_r.e_st+16);v_r.e_ae:=least(30,v_r.e_ae+9);v_text:='Opponent recovers energy.';
    elsif v_r.intent='guard' then v_text:='Opponent guards.';
    else
     v_r.e_st:=greatest(0,v_r.e_st-case v_r.intent when 'strike' then 5 when 'heavy' then 12 else 0 end);
     v_r.e_ae:=greatest(0,v_r.e_ae-case v_r.intent when 'bolt' then 12 else 0 end);
     v_damage:=m41_private.contract_damage(v_r.intent,v_r.enemy_stats,v_r.player_stats,p_move='guard',false);v_r.p_hp:=greatest(0,v_r.p_hp-v_damage);v_text:='Opponent uses '+v_r.intent+' · '+v_damage+' damage.';
    end if;
    v_r.battle_log:=v_r.battle_log||jsonb_build_array(v_text);
   end if;
   v_r.p_st:=least(45,v_r.p_st+case when (v_r.player_stats->>'endurance')::int>=25 then 4 else 3 end);v_r.p_ae:=least(30,v_r.p_ae+2);v_r.p_form:=greatest(0,v_r.p_form-1);
   v_r.e_st:=least(45,v_r.e_st+3);v_r.e_ae:=least(30,v_r.e_ae+2);
   v_r.intent:=m41_private.contract_intent(v_r.contract_code,v_r.turn,v_r.e_st,v_r.e_ae);
   if v_r.e_hp<=0 then
    -- Result, currency and possible loot are committed together, once. No client result field.
    v_r.status:='won';select value into v_c from jsonb_array_elements(v_catalog) where value->>'code'=v_r.contract_code;
    v_gold:=(v_c->>'gold')::int;v_shards:=(v_c->>'shards')::int;v_drop:=null;
    if random()*100<(v_c->>'loot_chance')::int then
     v_roll:=random()*100;
     v_rarity:=case v_r.contract_code
      when 'rift_patrol' then case when v_roll<85 then 'Common' when v_roll<99 then 'Uncommon' else 'Rare' end
      when 'iron_trial' then case when v_roll<25 then 'Common' when v_roll<75 then 'Uncommon' when v_roll<99 then 'Rare' else 'Epic' end
      else case when v_roll<30 then 'Uncommon' when v_roll<85 then 'Rare' else 'Epic' end end;
     select e.* into v_loot from public.equipment e join public.forge_recipes f on f.equipment_id=e.id where e.is_active and f.is_active and e.rarity=v_rarity order by random() limit 1;
     if found then
      insert into public.player_inventory(player_id,equipment_id,acquisition_method) values(v_uid,v_loot.id,'contract loot') returning id into v_loot_id;
      v_drop:=jsonb_build_object('id',v_loot_id,'code',v_loot.item_code,'name',v_loot.item_name,'rarity',v_loot.rarity,'required_level',v_loot.required_level,'appearance_asset',v_loot.appearance_asset);
     end if;
    end if;
    update public.player_wallet set gold=gold+v_gold,aether_shards=aether_shards+v_shards,updated_at=now() where player_id=v_uid;
    v_r.reward:=jsonb_build_object('gold',v_gold,'shards',v_shards,'loot',v_drop);v_r.battle_log:=v_r.battle_log||jsonb_build_array('Victory · verified contract reward.');
   elsif v_r.p_hp<=0 or v_r.turn>=40 then v_r.status:='lost';v_r.battle_log:=v_r.battle_log||jsonb_build_array('Defeat · no permanent power lost.');end if;
   update m41_private.contract_runs set status=v_r.status,turn=v_r.turn,p_hp=v_r.p_hp,p_st=v_r.p_st,p_ae=v_r.p_ae,p_form=v_r.p_form,e_hp=v_r.e_hp,e_st=v_r.e_st,e_ae=v_r.e_ae,intent=v_r.intent,battle_log=v_r.battle_log,reward=v_r.reward,updated_at=now() where id=v_r.id;
  end if;
 end if;
 v_response:=m41_private.contract_snapshot(v_uid,v_week);
 insert into m41_private.contract_requests(player_id,request_id,args,response) values(v_uid,p_request,v_args,jsonb_build_object('accepted',true,'action',p_action));
 return v_response;
end;$$;
revoke all on function m41_private.contract_action(text,uuid,text,uuid,text,integer) from public,anon,authenticated;
grant execute on function m41_private.contract_action(text,uuid,text,uuid,text,integer) to authenticated;
create function public.m41_contract_action(p_action text,p_request uuid default null,p_contract text default null,p_run uuid default null,p_move text default null,p_expected_turn integer default null)
returns jsonb language sql volatile security invoker set search_path='' as $$select m41_private.contract_action(p_action,p_request,p_contract,p_run,p_move,p_expected_turn);$$;
revoke all on function public.m41_contract_action(text,uuid,text,uuid,text,integer) from public,anon,authenticated;
grant execute on function public.m41_contract_action(text,uuid,text,uuid,text,integer) to authenticated;

-- Contract loot is legitimate equipment and can use the existing forge, unlike alpha appearance grants.
create or replace function m41_private.forge_action(p_action text,p_request uuid,p_recipe text,p_item uuid,p_expected_upgrade integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 v_uid uuid:=auth.uid(); v_wallet public.player_wallet%rowtype; v_stats public.player_stats%rowtype;
 v_recipe public.forge_recipes%rowtype; v_e public.equipment%rowtype; v_i public.player_inventory%rowtype;
 v_previous public.forge_ledger%rowtype; v_args jsonb; v_gold bigint:=0; v_shards bigint:=0; v_item_id uuid; v_code text;
 v_before integer; v_after integer; v_tier integer; v_result jsonb;
begin
 if v_uid is null then raise exception 'Sign in required';end if;
 if p_action is null or p_action not in ('starter','craft','upgrade','salvage') or p_request is null then raise exception 'Invalid forge request';end if;
 if (p_action='starter' and (p_recipe is not null or p_item is not null or p_expected_upgrade is not null))
 or (p_action='craft' and (p_recipe is null or p_item is not null or p_expected_upgrade is not null))
 or (p_action='upgrade' and (p_recipe is not null or p_item is null or p_expected_upgrade is null))
 or (p_action='salvage' and (p_recipe is not null or p_item is null or p_expected_upgrade is null)) then raise exception 'Invalid forge arguments';end if;
 select * into v_wallet from public.player_wallet where player_id=v_uid for update;
 if not found then raise exception 'Wallet unavailable';end if;
 select * into v_stats from public.player_stats where player_id=v_uid;
 if not found then raise exception 'Fighter unavailable';end if;
 v_args:=jsonb_build_object('action',p_action,'recipe',p_recipe,'item',p_item,'expected_upgrade',p_expected_upgrade);
 select * into v_previous from public.forge_ledger where player_id=v_uid and request_id=p_request;
 if found then
   if v_previous.request_args<>v_args then raise exception 'Request ID already used';end if;
   return v_previous.receipt;
 end if;
 if p_action='starter' then
   if exists(select 1 from public.forge_ledger where player_id=v_uid and action='starter') then raise exception 'Starter supplies already claimed';end if;
   -- Fixed, one-time game onboarding supplies; never derived from workouts or client results.
   v_gold:=100;v_shards:=6;
 elsif p_action='craft' then
   select * into v_recipe from public.forge_recipes where recipe_code=p_recipe and is_active;
   if not found then raise exception 'Recipe unavailable';end if;
   select * into v_e from public.equipment where id=v_recipe.equipment_id and is_active;
   if not found or v_stats.level<greatest(v_recipe.min_level,v_e.required_level) then raise exception 'Recipe locked by level';end if;
   v_gold:=-v_recipe.gold_cost;v_shards:=-v_recipe.shard_cost;v_code:=v_e.item_code;v_after:=0;
 else
   select * into v_i from public.player_inventory where id=p_item and player_id=v_uid for update;
   if not found then raise exception 'Owned item unavailable';end if;
   select * into v_e from public.equipment where id=v_i.equipment_id and is_active;
   if not found then raise exception 'Equipment unavailable';end if;
   select * into v_recipe from public.forge_recipes where equipment_id=v_e.id and is_active;
   if not found or coalesce(v_i.acquisition_method,'') not in ('forge','contract loot') then raise exception 'Only crafted and contract loot equipment can be changed in the forge';end if;
   if v_i.is_locked then raise exception 'Unlock this equipment first';end if;
   if p_expected_upgrade<>v_i.upgrade_level then raise exception 'Equipment changed; refresh before retrying';end if;
   v_item_id:=v_i.id;v_code:=v_e.item_code;v_before:=v_i.upgrade_level;
   if p_action='upgrade' then
      if not v_e.upgradeable or v_stats.level<v_e.required_level or v_i.upgrade_level>=10 then raise exception 'Upgrade unavailable';end if;
      v_tier:=case v_e.rarity when 'Common' then 1 when 'Uncommon' then 2 when 'Rare' then 3 when 'Epic' then 4 when 'Legendary' then 5 when 'Mythic' then 6 else 7 end;
      v_after:=v_i.upgrade_level+1;
      v_gold:=-(12*v_tier*v_after*v_after);v_shards:=-(v_tier*v_after);
   else
      if v_i.is_equipped or v_i.is_bound or not v_e.tradeable then raise exception 'Unequip and unlock eligible gear before dismantling';end if;
      v_gold:=greatest(1,v_recipe.gold_cost/3);v_shards:=v_recipe.shard_cost/3;v_after:=null;
   end if;
 end if;
 if v_wallet.gold+v_gold<0 or v_wallet.aether_shards+v_shards<0 then raise exception 'Not enough gold or Aether shards';end if;
 if p_action='craft' then
   insert into public.player_inventory(player_id,equipment_id,acquisition_method) values(v_uid,v_e.id,'forge') returning id into v_item_id;
 elsif p_action='upgrade' then
   update public.player_inventory set upgrade_level=v_after where id=v_item_id and player_id=v_uid;
 elsif p_action='salvage' then
   delete from public.player_inventory where id=v_item_id and player_id=v_uid;
 end if;
 update public.player_wallet set gold=gold+v_gold,aether_shards=aether_shards+v_shards,updated_at=now() where player_id=v_uid;
 v_result:=jsonb_build_object('action',p_action,'item_id',v_item_id,'item_code',v_code,'gold_delta',v_gold,'shard_delta',v_shards,'upgrade_level',v_after,'gold',v_wallet.gold+v_gold,'aether_shards',v_wallet.aether_shards+v_shards);
 insert into public.forge_ledger(player_id,request_id,action,request_args,item_id,item_code,gold_delta,shard_delta,upgrade_before,upgrade_after,receipt)
 values(v_uid,p_request,p_action,v_args,v_item_id,v_code,v_gold,v_shards,v_before,v_after,v_result);
 return v_result;
end; $$;

notify pgrst,'reload schema';
