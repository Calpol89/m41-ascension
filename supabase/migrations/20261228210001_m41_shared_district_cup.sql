-- Monthly opt-in asynchronous PvP. No fitness XP, wallet awards, or public power stats.
create table m41_private.cup_seasons (
 season date primary key check(extract(day from season)=1),
 completed_at timestamptz,
 field_size int not null default 0 check(field_size between 0 and 16)
);
create table m41_private.cup_entries (
 id uuid primary key default gen_random_uuid(),
 season date not null references m41_private.cup_seasons(season) on delete cascade,
 player_id uuid not null references public.profiles(id) on delete cascade,
 alias text not null check(char_length(alias) between 3 and 24),
 stance text not null check(stance in ('assault','balanced','counter')),
 loadout jsonb not null,
 joined_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 seed int check(seed>0),
 points int check(points>=0),
 wins int check(wins>=0),
 unique(season,player_id)
);
create index cup_entries_player on m41_private.cup_entries(player_id);
create table m41_private.cup_matches (
 season date not null references m41_private.cup_seasons(season) on delete cascade,
 stage int not null check(stage between 1 and 4),
 slot int not null check(slot between 1 and 8),
 a uuid references m41_private.cup_entries(id) on delete set null,
 b uuid references m41_private.cup_entries(id) on delete set null,
 winner uuid references m41_private.cup_entries(id) on delete set null,
 rounds int not null check(rounds between 0 and 24),
 a_end int not null check(a_end between 0 and 100),
 b_end int not null check(b_end between 0 and 100),
 primary key(season,stage,slot)
);
create index cup_matches_a on m41_private.cup_matches(a);
create index cup_matches_b on m41_private.cup_matches(b);
create index cup_matches_winner on m41_private.cup_matches(winner);
create index cup_contract_results on m41_private.contract_runs(player_id,updated_at) where status='won';
alter table m41_private.cup_seasons enable row level security;
alter table m41_private.cup_entries enable row level security;
alter table m41_private.cup_matches enable row level security;
revoke all on m41_private.cup_seasons,m41_private.cup_entries,m41_private.cup_matches from public,anon,authenticated;

-- Seeding uses only recorded wins in the season, regardless of signup day.
create function m41_private.cup_scores(p_season date)
returns table(entry_id uuid,points int,wins int,seed int)
language sql stable security invoker set search_path='' as $$
 with scored as (
 select e.id,e.joined_at,coalesce(sum(case r.contract_code when 'rift_patrol' then 10 when 'iron_trial' then 20 when 'veil_hunt' then 30 else 0 end),0)::int as pts,count(r.id)::int as won
 from m41_private.cup_entries e left join m41_private.contract_runs r
 on r.player_id=e.player_id and r.status='won' and r.updated_at>=p_season::timestamp at time zone 'UTC'
 and r.updated_at<(p_season+interval '1 month')::timestamp at time zone 'UTC'
 where e.season=p_season group by e.id,e.joined_at
 ) select id,pts,won,row_number() over(order by pts desc,won desc,joined_at,id)::int from scored
$$;
revoke all on function m41_private.cup_scores(date) from public,anon,authenticated;

-- Tactics are chosen before the season locks. Use existing server damage rules.
create function m41_private.cup_tactic(p_stance text,p_round int)
returns text language sql immutable security invoker set search_path='' as $$
select case p_stance
 when 'assault' then (array['heavy','strike','bolt','recover','heavy','strike'])[1+((p_round-1)%6)]
 when 'counter' then (array['guard','bolt','strike','guard','heavy','recover'])[1+((p_round-1)%6)]
 else (array['strike','heavy','guard','bolt','strike','recover'])[1+((p_round-1)%6)] end
$$;
revoke all on function m41_private.cup_tactic(text,int) from public,anon,authenticated;

create function m41_private.cup_duel(p_a uuid,p_b uuid)
returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare
 v_a m41_private.cup_entries%rowtype;v_b m41_private.cup_entries%rowtype;
 v_amax int;v_bmax int;v_ahp int;v_bhp int;v_ad int;v_bd int;v_at text;v_bt text;
 v_r int:=0;v_aw int;v_bw int;v_w uuid;
begin
 select * into v_a from m41_private.cup_entries where id=p_a;
 select * into v_b from m41_private.cup_entries where id=p_b;
 if v_a.id is null or v_b.id is null or p_a=p_b or v_a.season<>v_b.season then raise exception 'Invalid cup pairing';end if;
 v_amax:=80+2*(v_a.loadout->>'vitality')::int;v_bmax:=80+2*(v_b.loadout->>'vitality')::int;v_ahp:=v_amax;v_bhp:=v_bmax;
 for i in 1..24 loop
  v_r:=i;v_at:=m41_private.cup_tactic(v_a.stance,i);v_bt:=m41_private.cup_tactic(v_b.stance,i);
  v_ad:=case when v_at in ('guard','recover') then 0 else m41_private.contract_damage(v_at,v_a.loadout,v_b.loadout,v_bt='guard',false) end;
  v_bd:=case when v_bt in ('guard','recover') then 0 else m41_private.contract_damage(v_bt,v_b.loadout,v_a.loadout,v_at='guard',false) end;
  v_ahp:=greatest(0,least(v_amax,v_ahp-v_bd+case when v_at='recover' then greatest(1,v_amax/18) else 0 end));
  v_bhp:=greatest(0,least(v_bmax,v_bhp-v_ad+case when v_bt='recover' then greatest(1,v_bmax/18) else 0 end));
  exit when v_ahp=0 or v_bhp=0;
 end loop;
 v_aw:=round(100.0*v_ahp/v_amax)::int;v_bw:=round(100.0*v_bhp/v_bmax)::int;
 -- Compare exact remaining health ratio; resolve a simultaneous knockout or exact draw on a server coin flip.
 v_w:=case when v_ahp::bigint*v_bmax>v_bhp::bigint*v_amax then p_a when v_ahp::bigint*v_bmax<v_bhp::bigint*v_amax then p_b when random()<0.5 then p_a else p_b end;
 return jsonb_build_object('winner',v_w,'rounds',v_r,'a_end',v_aw,'b_end',v_bw);
end;$$;
revoke all on function m41_private.cup_duel(uuid,uuid) from public,anon,authenticated;

-- Caller holds a season-row lock. Close once, persist each knockout match atomically.
create function m41_private.cup_finalize(p_season date)
returns void language plpgsql volatile security invoker set search_path='' as $$
declare
 v_season m41_private.cup_seasons%rowtype;v_n int;v_size int;v_seeds uuid[];v_order int[];v_field uuid[];v_next uuid[];v_a uuid;v_b uuid;v_w uuid;v_duel jsonb;v_stage int:=0;v_j int;v_pairs int;
begin
 select * into v_season from m41_private.cup_seasons where season=p_season for update;
 if not found or v_season.completed_at is not null then return;end if;
 if clock_timestamp()<(p_season+interval '1 month 1 minute')::timestamp at time zone 'UTC' then return;end if;
 update m41_private.cup_entries e set points=s.points,wins=s.wins,seed=s.seed from m41_private.cup_scores(p_season) s where e.id=s.entry_id;
 select array_agg(id order by seed) into v_seeds from m41_private.cup_entries where season=p_season and seed<=16;
 v_n:=coalesce(cardinality(v_seeds),0);
 update m41_private.cup_seasons set field_size=v_n where season=p_season;
 if v_n>=2 then
  v_size:=case when v_n<=2 then 2 when v_n<=4 then 4 when v_n<=8 then 8 else 16 end;
  v_order:=case v_size when 2 then array[1,2] when 4 then array[1,4,2,3] when 8 then array[1,8,4,5,2,7,3,6] else array[1,16,8,9,4,13,5,12,2,15,7,10,3,14,6,11] end;
  v_field:=array[]::uuid[];
  foreach v_j in array v_order loop v_field:=array_append(v_field,v_seeds[v_j]);end loop;
  while cardinality(v_field)>1 loop
   v_stage:=v_stage+1;v_pairs:=cardinality(v_field)/2;v_next:=array[]::uuid[];
   for j in 1..v_pairs loop
    v_a:=v_field[2*j-1];v_b:=v_field[2*j];
    if v_a is null or v_b is null then
     v_w:=coalesce(v_a,v_b);v_duel:=jsonb_build_object('rounds',0,'a_end',case when v_a is null then 0 else 100 end,'b_end',case when v_b is null then 0 else 100 end);
    else v_duel:=m41_private.cup_duel(v_a,v_b);v_w:=(v_duel->>'winner')::uuid;
    end if;
    insert into m41_private.cup_matches(season,stage,slot,a,b,winner,rounds,a_end,b_end)
    values(p_season,v_stage,j,v_a,v_b,v_w,(v_duel->>'rounds')::int,(v_duel->>'a_end')::int,(v_duel->>'b_end')::int);
    v_next:=array_append(v_next,v_w);
   end loop;
   v_field:=v_next;
  end loop;
 end if;
 update m41_private.cup_seasons set completed_at=clock_timestamp() where season=p_season;
end;$$;
revoke all on function m41_private.cup_finalize(date) from public,anon,authenticated;

create function m41_private.cup_action(p_action text,p_season date,p_stance text)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 v_uid uuid:=auth.uid();v_current date:=date_trunc('month',clock_timestamp() at time zone 'UTC')::date;v_season date:=coalesce(p_season,v_current);
 v_info m41_private.cup_seasons%rowtype;v_entry m41_private.cup_entries%rowtype;v_alias text;v_status text;
 v_rows jsonb;v_matches jsonb;v_history jsonb;v_mine jsonb;v_champion jsonb;v_total int;v_end timestamptz;
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid) then raise exception 'Sign in with a fighter account' using errcode='42501';end if;
 if p_action is null or p_action not in ('status','join','update','withdraw') then raise exception 'Invalid cup action';end if;
 if v_season<>date_trunc('month',v_season::timestamp)::date or v_season>v_current or v_season<'2026-12-01'::date then raise exception 'Invalid cup season';end if;
 if p_action='status' and p_stance is not null then raise exception 'Invalid status request';end if;
 if p_action='withdraw' and p_stance is not null then raise exception 'Invalid withdrawal';end if;
 if p_action in ('join','update') and (p_stance is null or p_stance not in ('assault','balanced','counter')) then raise exception 'Choose a valid fighting style';end if;
 v_end:=(v_season+interval '1 month')::timestamp at time zone 'UTC';
 if v_season=v_current then insert into m41_private.cup_seasons(season) values(v_season) on conflict do nothing;end if;
 select * into v_info from m41_private.cup_seasons where season=v_season for update;
 if p_action<>'status' then
  if v_season<>v_current or clock_timestamp()>=v_end then raise exception 'This season has closed';end if;
  if p_action='withdraw' then delete from m41_private.cup_entries where season=v_season and player_id=v_uid;
  else
   select username into v_alias from public.profiles where id=v_uid and onboarding_complete;
   if v_alias is null then raise exception 'Complete fighter setup first';end if;
   if p_action='join' then
    insert into m41_private.cup_entries(season,player_id,alias,stance,loadout)
    values(v_season,v_uid,v_alias,p_stance,m41_private.contract_player_stats(v_uid))
    on conflict(season,player_id) do nothing;
   else
    update m41_private.cup_entries set alias=v_alias,stance=p_stance,loadout=m41_private.contract_player_stats(v_uid),updated_at=clock_timestamp()
    where season=v_season and player_id=v_uid;
    if not found then raise exception 'Enter the Cup first';end if;
   end if;
  end if;
 end if;
 if v_info.season is not null and clock_timestamp()>=v_end+interval '1 minute' and v_info.completed_at is null then
  perform m41_private.cup_finalize(v_season);
  select * into v_info from m41_private.cup_seasons where season=v_season;
 end if;
 v_status:=case when clock_timestamp()<v_end then 'open' when v_info.completed_at is not null then 'complete' when clock_timestamp()<v_end+interval '1 minute' then 'settling' else 'no_season' end;
 select count(*)::int into v_total from m41_private.cup_entries where season=v_season;
 select * into v_entry from m41_private.cup_entries where season=v_season and player_id=v_uid;
 -- Output only opt-in aliases and scores, season-scoped IDs, and outcomes. Never output player IDs, loadout, activity, or stats.
 if v_status='complete' then
  select coalesce(jsonb_agg(to_jsonb(x) order by x.seed),'[]'::jsonb) into v_rows from (
  select e.id,e.alias,e.seed,e.points,e.wins,e.id=v_entry.id as is_you from m41_private.cup_entries e where e.season=v_season order by e.seed limit 50) x;
  if v_entry.id is not null then v_mine:=jsonb_build_object('id',v_entry.id,'alias',v_entry.alias,'stance',v_entry.stance,'seed',v_entry.seed,'points',v_entry.points,'wins',v_entry.wins,'updated_at',v_entry.updated_at);end if;
 else
  with s as (select * from m41_private.cup_scores(v_season))
  select coalesce(jsonb_agg(to_jsonb(x) order by x.seed),'[]'::jsonb) into v_rows from (
  select e.id,e.alias,s.seed,s.points,s.wins,e.id=v_entry.id as is_you from s join m41_private.cup_entries e on e.id=s.entry_id order by s.seed limit 50) x;
  if v_entry.id is not null then
   select jsonb_build_object('id',v_entry.id,'alias',v_entry.alias,'stance',v_entry.stance,'seed',s.seed,'points',s.points,'wins',s.wins,'updated_at',v_entry.updated_at) into v_mine from m41_private.cup_scores(v_season) s where s.entry_id=v_entry.id;
  end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('stage',m.stage,'slot',m.slot,'a',ea.alias,'b',eb.alias,'winner',ew.alias,'a_id',m.a,'b_id',m.b,'winner_id',m.winner,'rounds',m.rounds,'a_end',m.a_end,'b_end',m.b_end) order by m.stage,m.slot),'[]'::jsonb)
 into v_matches from m41_private.cup_matches m left join m41_private.cup_entries ea on ea.id=m.a left join m41_private.cup_entries eb on eb.id=m.b left join m41_private.cup_entries ew on ew.id=m.winner where m.season=v_season;
 select jsonb_build_object('alias',coalesce(e.alias,'Retired fighter'),'is_you',e.id=v_entry.id) into v_champion from m41_private.cup_matches m left join m41_private.cup_entries e on e.id=m.winner where m.season=v_season order by m.stage desc,m.slot limit 1;
 select coalesce(jsonb_agg(to_jsonb(h) order by h.season desc),'[]'::jsonb) into v_history from (
 select s.season,s.completed_at from m41_private.cup_seasons s where s.season<v_current and s.season>=(v_current-interval '24 months')::date order by s.season desc limit 24) h;
 return jsonb_build_object('season',v_season,'current',v_current,'closes_at',v_end,'state',v_status,'entrants',v_total,'field_size',case when v_status='complete' then v_info.field_size else least(v_total,16) end,'qualification_limit',16,'standings',v_rows,'mine',v_mine,'matches',v_matches,'champion',v_champion,'history',v_history);
end;$$;
revoke all on function m41_private.cup_action(text,date,text) from public,anon,authenticated;
grant execute on function m41_private.cup_action(text,date,text) to authenticated;
create function public.m41_cup_action(p_action text,p_season date default null,p_stance text default null)
returns jsonb language sql volatile security invoker set search_path='' as $$select m41_private.cup_action(p_action,p_season,p_stance);$$;
revoke all on function public.m41_cup_action(text,date,text) from public,anon,authenticated;
grant execute on function public.m41_cup_action(text,date,text) to authenticated;
notify pgrst,'reload schema';
