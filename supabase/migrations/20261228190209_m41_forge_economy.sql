-- M41 forge economy. No fitness XP, trusted activity or competitive prizes are granted.
create schema m41_private;
revoke all on schema m41_private from public, anon, authenticated;
grant usage on schema m41_private to authenticated;

create table public.forge_recipes (
  recipe_code text primary key,
  equipment_id uuid not null unique references public.equipment(id),
  gold_cost integer not null check(gold_cost>0),
  shard_cost integer not null check(shard_cost>=0),
  min_level integer not null check(min_level>=1),
  is_active boolean not null default true
);
alter table public.forge_recipes enable row level security;
revoke all on table public.forge_recipes from public,anon,authenticated;
grant select on table public.forge_recipes to authenticated;
create policy "Read active forge recipes" on public.forge_recipes for select to authenticated using(is_active);

create table public.forge_ledger(
  player_id uuid not null references public.profiles(id) on delete cascade,
  request_id uuid not null,
  action text not null check(action in ('starter','craft','upgrade','salvage')),
  request_args jsonb not null,
  item_id uuid,
  item_code text,
  gold_delta bigint not null,
  shard_delta bigint not null,
  upgrade_before integer,
  upgrade_after integer,
  receipt jsonb not null,
  created_at timestamptz not null default now(),
  primary key(player_id,request_id)
);
create unique index forge_starter_once on public.forge_ledger(player_id) where action='starter';
alter table public.forge_ledger enable row level security;
revoke all on table public.forge_ledger from public,anon,authenticated;
grant select on table public.forge_ledger to authenticated;
create policy "Read own forge receipts" on public.forge_ledger for select to authenticated using((select auth.uid())=player_id);

-- Original gameplay variants reuse the existing appearance assets. Alpha grants remain untouched.
with seed(code,source_code,label,rarity,level,gold,shards,str,spd,endu,def,agi,vit,focus,aether,set_code) as (
values
('FOUNDRY_BLADE','ALPHA_BLADE','Foundry Streetblade','Common',1,30,2,3,0,0,0,1,0,0,0,'M41_FOUNDRY'),
('FOUNDRY_CAGOUL','ALPHA_OLIVE','Foundry Cagoule','Common',1,30,2,0,0,1,3,0,1,0,0,'M41_FOUNDRY'),
('FOUNDRY_TRAINERS','ALPHA_GOLD_SHOES','Foundry Runners','Common',1,30,2,0,3,1,0,1,0,0,0,'M41_FOUNDRY'),
('FOUNDRY_SIGIL','ALPHA_PENDANT','Awakened Sigil','Common',1,30,2,0,0,0,0,0,0,1,3,'M41_FOUNDRY'),
('MEADOWS_CARGO','ALPHA_SAND','Meadows Trail Cargos','Uncommon',3,65,4,0,0,3,1,2,1,0,0,'MEADOWS'),
('PHANTOM_WRAPS','ALPHA_WRAP','Phantom Weave Wraps','Uncommon',3,65,4,3,0,0,0,2,0,2,0,'PHANTOM'),
('SILVER_SENTINEL','ALPHA_SILVER','Silver Sentinel Hat','Uncommon',3,65,4,0,0,0,2,0,1,4,0,'GOLDEN_ORDER'),
('AETHER_CHANNELER','ALPHA_STAFF','Aether Channeler','Rare',6,140,8,0,0,0,0,0,0,3,7,'FORGOTTEN'),
('RAIN_CITY_GUARD','ALPHA_RED','Rain City Guardian Jacket','Rare',6,140,8,0,0,2,6,0,3,0,0,'GOLDEN_ORDER'),
('RIFT_BRACER','ALPHA_BRACER','Riftbound Bracer','Rare',6,140,8,1,0,0,0,1,0,3,5,'FORGOTTEN'),
('PHANTOM_CRESCENT','ALPHA_CRESCENT','Phantom Eclipse Blade','Epic',12,320,18,7,2,0,0,5,0,0,2,'PHANTOM'),
('TITAN_GREAVES','ALPHA_GREAVES','Titan Forged Greaves','Epic',12,320,18,0,0,3,8,0,5,0,0,'IRON_COLLECTIVE')
), inserted as (
 insert into public.equipment(item_code,item_name,description,category,equipment_slot,rarity,required_level,strength_bonus,speed_bonus,endurance_bonus,defence_bonus,agility_bonus,vitality_bonus,focus_bonus,aether_bonus,set_code,appearance_asset,base_value,tradeable,upgradeable,m41_exclusive,is_active)
 select s.code,s.label,'Forged gameplay equipment.' ,e.category,e.equipment_slot,s.rarity,s.level,s.str,s.spd,s.endu,s.def,s.agi,s.vit,s.focus,s.aether,s.set_code,e.appearance_asset,s.gold,true,true,false,true
 from seed s join public.equipment e on e.item_code=s.source_code
 returning id,item_code
)
insert into public.forge_recipes(recipe_code,equipment_id,gold_cost,shard_cost,min_level)
select s.code,i.id,s.gold,s.shards,s.level from seed s join inserted i on i.item_code=s.code;

create function m41_private.forge_action(p_action text,p_request uuid,p_recipe text,p_item uuid,p_expected_upgrade integer)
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
   if not found or v_i.acquisition_method is distinct from 'forge' then raise exception 'Cosmetic and non-forged items cannot be changed in the forge';end if;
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
revoke all on function m41_private.forge_action(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function m41_private.forge_action(text,uuid,text,uuid,integer) to authenticated;
create function public.m41_forge_action(p_action text,p_request uuid,p_recipe text default null,p_item uuid default null,p_expected_upgrade integer default null)
returns jsonb language sql security invoker set search_path='' as $$select m41_private.forge_action(p_action,p_request,p_recipe,p_item,p_expected_upgrade);$$;
revoke all on function public.m41_forge_action(text,uuid,text,uuid,integer) from public,anon,authenticated;
grant execute on function public.m41_forge_action(text,uuid,text,uuid,integer) to authenticated;

-- Single equipped item per slot, checked on the server. Current loadouts are not modified.
create function m41_private.equip_owned(p_item uuid,p_equip boolean)
returns void language plpgsql security definer set search_path='' as $$
declare v_uid uuid:=auth.uid();v_slot text;
begin
 if v_uid is null or p_item is null or p_equip is null then raise exception 'Sign in and select equipment';end if;
 perform 1 from public.player_wallet where player_id=v_uid for update;
 if not found then raise exception 'Wallet unavailable';end if;
 select e.equipment_slot into v_slot from public.player_inventory i join public.equipment e on e.id=i.equipment_id join public.player_stats s on s.player_id=i.player_id
 where i.id=p_item and i.player_id=v_uid and (not p_equip or (e.is_active and s.level>=e.required_level)) for update of i;
 if not found then raise exception 'Item unavailable';end if;
 if p_equip then update public.player_inventory i set is_equipped=false from public.equipment e where i.equipment_id=e.id and i.player_id=v_uid and e.equipment_slot=v_slot and i.is_equipped;end if;
 update public.player_inventory set is_equipped=p_equip where id=p_item and player_id=v_uid;
end; $$;
revoke all on function m41_private.equip_owned(uuid,boolean) from public,anon,authenticated;
grant execute on function m41_private.equip_owned(uuid,boolean) to authenticated;
create or replace function public.m41_equip_owned(p_item uuid,p_equip boolean) returns void language sql security invoker set search_path='' as $$select m41_private.equip_owned(p_item,p_equip);$$;
revoke all on function public.m41_equip_owned(uuid,boolean) from public,anon,authenticated;
grant execute on function public.m41_equip_owned(uuid,boolean) to authenticated;
revoke update(is_equipped) on public.player_inventory from authenticated,anon,public;
notify pgrst,'reload schema';
