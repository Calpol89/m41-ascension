-- Alpha 0.44: private, server-authoritative activity progression. Live ingestion defaults OFF.
create table m41_private.activity_config (
 singleton boolean primary key default true check(singleton),
 ingestion_enabled boolean not null default false
);
insert into m41_private.activity_config default values;
create table m41_private.activity_ledger (
 fingerprint text primary key check(fingerprint ~ '^[0-9a-f]{64}$'),
 player_id uuid not null references public.profiles(id) on delete cascade,
 started_at timestamptz not null,
 duration_seconds integer not null check(duration_seconds between 1 and 86400),
 category text not null check(category in ('gym','run','walk','golf','cycle','swim','other')),
 reward_day date not null,
 reward_week date not null,
 credited_xp integer not null check(credited_xp between 0 and 360),
 outcome text not null check(outcome in ('credited','capped','overlap','short')),
 stat_delta integer[] not null check(cardinality(stat_delta)=8),
 level_points integer not null check(level_points>=0),
 received_at timestamptz not null default clock_timestamp()
);
create index activity_ledger_player_start_idx on m41_private.activity_ledger(player_id,started_at desc);
create index activity_ledger_player_week_idx on m41_private.activity_ledger(player_id,reward_week);
create table m41_private.activity_stat_carry (
 player_id uuid primary key references public.profiles(id) on delete cascade,
 remainder integer[] not null default array[0,0,0,0,0,0,0,0] check(cardinality(remainder)=8)
);
alter table m41_private.activity_config enable row level security;
alter table m41_private.activity_ledger enable row level security;
alter table m41_private.activity_stat_carry enable row level security;
revoke all on m41_private.activity_config,m41_private.activity_ledger,m41_private.activity_stat_carry from public,anon,authenticated,service_role;

-- Adapter must first verify the Garmin sender using its approved delivery method;
-- this RPC is NOT a webhook or exposed to users. No raw provider payload is stored.
create function m41_private.credit_activity(p_provider_id text,p_event_id text,p_started timestamptz,p_duration integer,p_category text)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 v_player uuid; v_connection m41_private.garmin_connections%rowtype; v_st public.player_stats%rowtype;
 v_key text; v_fp text; v_day date; v_week date; v_week_xp integer; v_day_xp integer;
 v_raw integer; v_award integer:=0; v_outcome text; v_weights integer[]; v_remainder integer[];
 v_delta integer[]:=array[0,0,0,0,0,0,0,0]; v_i integer; v_points integer:=0;
 v_total bigint; v_level integer; v_end timestamptz; v_minutes numeric;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Unauthorized' using errcode='42501'; end if;
 if not exists(select 1 from m41_private.activity_config where singleton and ingestion_enabled) then return jsonb_build_object('status','disabled');end if;
 if coalesce(length(p_provider_id),0) not between 1 and 200 or coalesce(length(p_event_id),0) not between 1 and 200
    or p_started is null or not isfinite(p_started) or p_duration is null or p_duration not between 1 and 86400
    or p_category is null or p_category not in ('gym','run','walk','golf','cycle','swim','other') then
    return jsonb_build_object('status','invalid');
 end if;
 v_end:=p_started+make_interval(secs=>p_duration);
 -- Starter is forward-only; reject implausible timestamps and very late deliveries.
 if p_started<clock_timestamp()-interval '14 days' or v_end>clock_timestamp()+interval '5 minutes' then return jsonb_build_object('status','outside_window');end if;
 select player_id into v_player from m41_private.garmin_connections where provider_id=p_provider_id;
 if not found then return jsonb_build_object('status','unlinked');end if;
 -- Same lock as OAuth and disconnect; recheck consent and mapping under lock.
 perform pg_advisory_xact_lock(hashtextextended('m41_garmin:'||v_player::text,0));
 select * into v_connection from m41_private.garmin_connections where player_id=v_player and provider_id=p_provider_id;
 if not found or v_connection.disconnect_pending or not ('ACTIVITY_EXPORT'=any(v_connection.permissions)) then
   return jsonb_build_object('status','not_authorized');
 end if;
 if p_started<v_connection.linked_at then return jsonb_build_object('status','before_link');end if;
 select key_material into v_key from m41_private.garmin_key where singleton;
 v_fp:=encode(extensions.hmac(convert_to(jsonb_build_array(p_provider_id,p_event_id)::text,'UTF8'),convert_to(v_key,'UTF8'),'sha256'),'hex');
 if exists(select 1 from m41_private.activity_ledger where fingerprint=v_fp) then return jsonb_build_object('status','duplicate');end if;
 select * into v_st from public.player_stats where player_id=v_player for update;
 if not found then return jsonb_build_object('status','fighter_missing');end if;
 v_day:=(p_started at time zone 'UTC')::date;
 v_week:=date_trunc('week',p_started at time zone 'UTC')::date;
 v_minutes:=p_duration::numeric/60;
 v_raw:=floor((least(v_minutes,60)+greatest(0,least(v_minutes,180)-60)*0.25)*
   case when p_category in ('walk','other') then 2 else 4 end)::integer;
 select coalesce(sum(credited_xp),0),coalesce(sum(credited_xp) filter(where reward_day=v_day),0)
 into v_week_xp,v_day_xp from m41_private.activity_ledger where player_id=v_player and reward_week=v_week;
 if exists(select 1 from m41_private.activity_ledger l where l.player_id=v_player and l.credited_xp>0
   and l.started_at<v_end and l.started_at+make_interval(secs=>l.duration_seconds)>p_started) then v_outcome:='overlap';
 elsif v_raw=0 then v_outcome:='short';
 else
  v_award:=least(v_raw,greatest(0,360-v_day_xp),greatest(0,1800-v_week_xp));
  v_outcome:=case when v_award=0 then 'capped' else 'credited' end;
 end if;
 if v_award>0 then
  -- Prototype weights, in strength/speed/endurance/defence/agility/vitality/focus/aether order.
  v_weights:=case p_category
   when 'gym' then array[4,0,0,3,0,1,1,0] when 'run' then array[0,4,3,0,1,1,0,0]
   when 'walk' then array[0,0,2,0,0,2,1,0] when 'golf' then array[0,0,1,0,2,1,3,0]
   when 'cycle' then array[0,2,4,0,0,1,0,0] when 'swim' then array[2,1,4,0,0,1,0,0]
   else array[0,0,1,0,0,1,1,0] end;
  insert into m41_private.activity_stat_carry(player_id) values(v_player) on conflict do nothing;
  select remainder into v_remainder from m41_private.activity_stat_carry where player_id=v_player for update;
  for v_i in 1..8 loop
   v_delta[v_i]:=(v_remainder[v_i]+v_weights[v_i]*v_award)/180;
   v_remainder[v_i]:=(v_remainder[v_i]+v_weights[v_i]*v_award)%180;
  end loop;
  update m41_private.activity_stat_carry set remainder=v_remainder where player_id=v_player;
  v_total:=v_st.total_xp+v_award;
  v_level:=greatest(v_st.level,1+floor(sqrt(v_total::numeric/100))::integer);
  v_points:=3*(v_level-v_st.level);
  update public.player_stats set total_xp=v_total,xp=greatest(0,v_total-100::bigint*(v_level-1)*(v_level-1)),level=v_level,
   available_points=available_points+v_points,strength=strength+v_delta[1],speed=speed+v_delta[2],endurance=endurance+v_delta[3],
   defence=defence+v_delta[4],agility=agility+v_delta[5],vitality=vitality+v_delta[6],focus=focus+v_delta[7],aether=aether+v_delta[8],
   updated_at=clock_timestamp() where player_id=v_player;
 end if;
 insert into m41_private.activity_ledger(fingerprint,player_id,started_at,duration_seconds,category,reward_day,reward_week,credited_xp,outcome,stat_delta,level_points)
 values(v_fp,v_player,p_started,p_duration,p_category,v_day,v_week,v_award,v_outcome,v_delta,v_points);
 return jsonb_build_object('status',v_outcome);
end;$$;
revoke all on function m41_private.credit_activity(text,text,timestamptz,integer,text) from public,anon,authenticated,service_role;
grant execute on function m41_private.credit_activity(text,text,timestamptz,integer,text) to service_role;
create function public.m41_credit_verified_activity(p_provider_id text,p_event_id text,p_started timestamptz,p_duration integer,p_category text)
returns jsonb language sql volatile security invoker set search_path='' as $$select m41_private.credit_activity(p_provider_id,p_event_id,p_started,p_duration,p_category)$$;
revoke all on function public.m41_credit_verified_activity(text,text,timestamptz,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.m41_credit_verified_activity(text,text,timestamptz,integer,text) to service_role;

-- Self-only read API, no arbitrary player argument and no provider identifiers.
create function m41_private.activity_summary()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_uid uuid:=auth.uid(); v_day date:=(now() at time zone 'UTC')::date; v_week date:=date_trunc('week',now() at time zone 'UTC')::date;
 v_today integer; v_weekly integer; v_recent jsonb; v_active boolean;
begin
 if v_uid is null or coalesce(auth.jwt()->>'role','')<>'authenticated' then raise exception 'Unauthorized' using errcode='42501';end if;
 select ingestion_enabled into v_active from m41_private.activity_config where singleton;
 select coalesce(sum(credited_xp) filter(where reward_day=v_day),0),coalesce(sum(credited_xp),0)
 into v_today,v_weekly from m41_private.activity_ledger where player_id=v_uid and reward_week=v_week;
 select coalesce(jsonb_agg(jsonb_build_object('category',a.category,'started_at',a.started_at,'duration_seconds',a.duration_seconds,
  'xp',a.credited_xp,'outcome',a.outcome,'stat_delta',a.stat_delta,'level_points',a.level_points) order by a.started_at desc),'[]'::jsonb)
 into v_recent from (select category,started_at,duration_seconds,credited_xp,outcome,stat_delta,level_points from m41_private.activity_ledger
  where player_id=v_uid order by started_at desc limit 20) a;
 return jsonb_build_object('enabled',coalesce(v_active,false),'daily_xp',v_today,'weekly_xp',v_weekly,'daily_cap',360,'weekly_cap',1800,'recent',v_recent);
end;$$;
revoke all on function m41_private.activity_summary() from public,anon,authenticated,service_role;
grant execute on function m41_private.activity_summary() to authenticated;
create function public.m41_activity_summary()
returns jsonb language sql stable security invoker set search_path='' as $$select m41_private.activity_summary()$$;
revoke all on function public.m41_activity_summary() from public,anon,authenticated,service_role;
grant execute on function public.m41_activity_summary() to authenticated;
notify pgrst,'reload schema';