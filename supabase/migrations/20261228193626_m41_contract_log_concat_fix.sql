create or replace function m41_private.contract_action(p_action text,p_request uuid,p_contract text,p_run uuid,p_move text,p_expected_turn integer)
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
   values(v_uid,p_contract,v_week,v_p,v_e,v_pmax,v_pmax,v_emax,v_emax,jsonb_build_array('Contract accepted · '||(v_c->>'name')),m41_private.contract_intent(p_contract,0,45,30));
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
   v_r.battle_log:=v_r.battle_log||jsonb_build_array('Round '||v_r.turn);
   if p_move='recover' then v_r.p_st:=least(45,v_r.p_st+16);v_r.p_ae:=least(30,v_r.p_ae+9);v_text:='You recover energy.';
   elsif p_move='guard' then v_text:='You brace for the incoming attack.';
   elsif p_move='awaken' then v_r.p_form:=4;v_text:='You awaken for three attack rounds.';
   else v_damage:=m41_private.contract_damage(p_move,v_r.player_stats,v_r.enemy_stats,v_r.intent='guard',v_r.p_form>0);v_r.e_hp:=greatest(0,v_r.e_hp-v_damage);v_text:='You use '||p_move||' · '||v_damage||' damage.';end if;
   v_r.battle_log:=v_r.battle_log||jsonb_build_array(v_text);
   if v_r.e_hp>0 then
    if v_r.intent='recover' then v_r.e_st:=least(45,v_r.e_st+16);v_r.e_ae:=least(30,v_r.e_ae+9);v_text:='Opponent recovers energy.';
    elsif v_r.intent='guard' then v_text:='Opponent guards.';
    else
     v_r.e_st:=greatest(0,v_r.e_st-case v_r.intent when 'strike' then 5 when 'heavy' then 12 else 0 end);
     v_r.e_ae:=greatest(0,v_r.e_ae-case v_r.intent when 'bolt' then 12 else 0 end);
     v_damage:=m41_private.contract_damage(v_r.intent,v_r.enemy_stats,v_r.player_stats,p_move='guard',false);v_r.p_hp:=greatest(0,v_r.p_hp-v_damage);v_text:='Opponent uses '||v_r.intent||' · '||v_damage||' damage.';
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
