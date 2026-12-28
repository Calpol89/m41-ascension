-- Alpha 0.45: server-owned, reversible allocation of verified level-up points.
-- This does not create XP or permit manual fitness logging.
create table m41_private.player_allocations (
 player_id uuid primary key references public.profiles(id) on delete cascade,
 distribution integer[] not null default array[0,0,0,0,0,0,0,0],
 revision bigint not null default 0 check(revision>=0),
 updated_at timestamptz not null default clock_timestamp(),
 check(array_ndims(distribution)=1 and array_lower(distribution,1)=1 and cardinality(distribution)=8
   and array_position(distribution,null) is null and 0<=all(distribution))
);
alter table m41_private.player_allocations enable row level security;
revoke all on m41_private.player_allocations from public,anon,authenticated,service_role;

-- Distribution is an absolute desired vector, not an additive increment.
-- Lock stats first, as verified activity credit does, to serialize awarded/spent points.
create function m41_private.progression_allocation(p_distribution integer[],p_revision bigint)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 v_uid uuid:=auth.uid(); v_st public.player_stats%rowtype;
 v_current m41_private.player_allocations%rowtype;
 v_before integer[]:=array[0,0,0,0,0,0,0,0]; v_rev bigint:=0;
 v_budget bigint; v_used bigint; v_new_total bigint; v_status text:='ready';
 v_delta integer[];
begin
 if v_uid is null or coalesce(auth.jwt()->>'role','')<>'authenticated' then
  raise exception 'Unauthorized' using errcode='42501';end if;
 select * into v_st from public.player_stats where player_id=v_uid for update;
 if not found then raise exception 'Fighter unavailable';end if;
 select * into v_current from m41_private.player_allocations where player_id=v_uid for update;
 if found then v_before:=v_current.distribution;v_rev:=v_current.revision;end if;
 select coalesce(sum(x),0) into v_used from unnest(v_before) x;
 v_budget:=v_st.available_points::bigint+v_used;
 if p_distribution is not null then
  if array_ndims(p_distribution) is distinct from 1 or array_lower(p_distribution,1) is distinct from 1
   or cardinality(p_distribution)<>8 or array_position(p_distribution,null) is not null
   or not (0<=all(p_distribution)) then raise exception 'Invalid attributes';end if;
  select sum(x) into v_new_total from unnest(p_distribution) x;
  if p_distribution=v_before then v_status:='unchanged';
  elsif p_revision is distinct from v_rev then v_status:='conflict';
  elsif v_new_total>v_budget or v_new_total>2147483647 then v_status:='insufficient_points';
  else
   v_delta:=array(select p_distribution[i]-v_before[i] from generate_series(1,8) i);
   -- Reallocation only changes points previously spent here. Activity gains stay intact.
   update public.player_stats set
    strength=strength+v_delta[1],speed=speed+v_delta[2],endurance=endurance+v_delta[3],defence=defence+v_delta[4],
    agility=agility+v_delta[5],vitality=vitality+v_delta[6],focus=focus+v_delta[7],aether=aether+v_delta[8],
    available_points=(v_budget-v_new_total)::integer,updated_at=clock_timestamp()
    where player_id=v_uid returning * into v_st;
   v_rev:=v_rev+1;
   insert into m41_private.player_allocations(player_id,distribution,revision) values(v_uid,p_distribution,v_rev)
    on conflict(player_id) do update set distribution=excluded.distribution,revision=excluded.revision,updated_at=clock_timestamp();
   v_before:=p_distribution;v_status:='saved';
  end if;
 end if;
 return jsonb_build_object('status',v_status,'distribution',v_before,'revision',v_rev,'budget',v_budget,'stats',to_jsonb(v_st));
end;$$;
revoke all on function m41_private.progression_allocation(integer[],bigint) from public,anon,authenticated,service_role;
grant execute on function m41_private.progression_allocation(integer[],bigint) to authenticated;
create function public.m41_progression_allocation(p_distribution integer[] default null,p_revision bigint default null)
returns jsonb language sql volatile security invoker set search_path='' as $$select m41_private.progression_allocation(p_distribution,p_revision)$$;
revoke all on function public.m41_progression_allocation(integer[],bigint) from public,anon,authenticated,service_role;
grant execute on function public.m41_progression_allocation(integer[],bigint) to authenticated;

-- Self-service export of all retained normalized fitness progression records, not raw Garmin data.
-- No client-supplied player identifier, tokens, provider IDs, or fingerprints are returned.
create function m41_private.export_progression(p_offset integer,p_snapshot timestamptz)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_snapshot timestamptz; v_rows jsonb; v_count integer; v_profile jsonb; v_stats jsonb; v_alloc jsonb;
begin
 if v_uid is null or coalesce(auth.jwt()->>'role','')<>'authenticated' then raise exception 'Unauthorized' using errcode='42501';end if;
 if p_offset is null or p_offset<0 or p_offset>1000000 or (p_offset>0 and p_snapshot is null)
    or (p_snapshot is not null and (not isfinite(p_snapshot) or p_snapshot>statement_timestamp())) then
  raise exception 'Invalid export cursor';end if;
 v_snapshot:=coalesce(p_snapshot,statement_timestamp());
 if not exists(select 1 from public.profiles where id=v_uid) then raise exception 'Account unavailable';end if;
 select coalesce(jsonb_agg(jsonb_build_object(
 'started_at',a.started_at,'duration_seconds',a.duration_seconds,'category',a.category,
 'reward_day_utc',a.reward_day,'reward_week_utc',a.reward_week,'credited_xp',a.credited_xp,
 'outcome',a.outcome,'stat_delta',a.stat_delta,'level_points',a.level_points,'received_at',a.received_at)
 order by a.received_at,a.fingerprint),'[]'::jsonb),count(*)
 into v_rows,v_count from (
 select started_at,duration_seconds,category,reward_day,reward_week,credited_xp,outcome,stat_delta,level_points,received_at,fingerprint
 from m41_private.activity_ledger where player_id=v_uid and received_at<=v_snapshot
 order by received_at,fingerprint offset p_offset limit 251) a;
 if p_offset=0 then
  select jsonb_build_object('username',username,'created_at',created_at) into v_profile from public.profiles where id=v_uid;
  select to_jsonb(s)-'player_id' into v_stats from public.player_stats s where player_id=v_uid;
  select to_jsonb(a)-'player_id' into v_alloc from m41_private.player_allocations a where player_id=v_uid;
 end if;
 return jsonb_build_object('snapshot',v_snapshot,'profile',v_profile,'fighter_stats',v_stats,
 'allocated_points',coalesce(v_alloc,jsonb_build_object('distribution',array[0,0,0,0,0,0,0,0],'revision',0)),
 'activities',case when v_count=251 then v_rows-250 else v_rows end,
 'next_offset',case when v_count=251 then p_offset+250 else null end);
end;$$;
revoke all on function m41_private.export_progression(integer,timestamptz) from public,anon,authenticated,service_role;
grant execute on function m41_private.export_progression(integer,timestamptz) to authenticated;
create function public.m41_export_progression(p_offset integer default 0,p_snapshot timestamptz default null)
returns jsonb language sql stable security invoker set search_path='' as $$select m41_private.export_progression(p_offset,p_snapshot)$$;
revoke all on function public.m41_export_progression(integer,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.m41_export_progression(integer,timestamptz) to authenticated;
create index activity_ledger_export_idx on m41_private.activity_ledger(player_id,received_at,fingerprint);
notify pgrst,'reload schema';