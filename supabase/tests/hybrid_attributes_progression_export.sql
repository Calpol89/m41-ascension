begin;
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); r jsonb; snap timestamptz; fake timestamptz:=now()-interval '1 day';
begin
 if has_function_privilege('anon','public.m41_progression_allocation(integer[],bigint)','EXECUTE')
  or has_function_privilege('anon','public.m41_export_progression(integer,timestamptz)','EXECUTE')
  or has_table_privilege('authenticated','m41_private.player_allocations','UPDATE')
  or has_table_privilege('authenticated','public.player_stats','UPDATE') then raise exception 'Unsafe privileges';end if;
 insert into auth.users(id,email) values(a,'fixture-'||a||'@example.invalid'),(b,'fixture-'||b||'@example.invalid');
 insert into public.profiles(id,username,onboarding_complete) values(a,'fixture_'||substr(a::text,1,8),true),(b,'fixture_'||substr(b::text,1,8),true);
 insert into public.player_stats(player_id) values(a),(b) on conflict do nothing;
 update public.player_stats set level=3,total_xp=400,xp=0,available_points=6,strength=14,defence=12 where player_id=a;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',a)::text,true);
 r:=public.m41_progression_allocation();
 if (r->>'budget')::integer<>6 or (r->>'revision')::integer<>0 then raise exception 'Initial budget';end if;
 r:=public.m41_progression_allocation(array[3,0,0,2,0,0,0,0],0);
 if r->>'status'<>'saved' or (r->'stats'->>'strength')::int<>17 or (r->'stats'->>'available_points')::int<>1 then raise exception 'Allocation failed';end if;
 r:=public.m41_progression_allocation(array[3,0,0,2,0,0,0,0],0);
 if r->>'status'<>'unchanged' or (r->'stats'->>'strength')::int<>17 then raise exception 'Replay altered stats';end if;
 r:=public.m41_progression_allocation(array[0,0,0,0,0,0,0,0],0);
 if r->>'status'<>'conflict' then raise exception 'Stale update accepted';end if;
 r:=public.m41_progression_allocation(array[7,0,0,0,0,0,0,0],1);
 if r->>'status'<>'insufficient_points' then raise exception 'Overspend accepted';end if;
 begin perform public.m41_progression_allocation(array[-1,0,0,0,0,0,0,0],1);raise exception 'Unexpected success';exception when others then if sqlerrm<>'Invalid attributes' then raise;end if;end;
 r:=public.m41_progression_allocation(array[0,4,0,0,0,0,0,0],1);
 if r->>'status'<>'saved' or (r->'stats'->>'strength')::int<>14 or (r->'stats'->>'defence')::int<>12 or (r->'stats'->>'speed')::int<>14 or (r->'stats'->>'available_points')::int<>2 then raise exception 'Reallocation altered fitness gains';end if;
 -- Simulate the next server-earned reward (never use real data).
 update public.player_stats set strength=strength+1,available_points=available_points+3 where player_id=a;
 r:=public.m41_progression_allocation(array[0,0,0,0,0,0,0,0],2);
 if r->>'status'<>'saved' or (r->'stats'->>'strength')::int<>15 or (r->'stats'->>'speed')::int<>10 or (r->'stats'->>'available_points')::int<>9 then raise exception 'Reset or new rewards failed';end if;
 insert into m41_private.activity_ledger(fingerprint,player_id,started_at,duration_seconds,category,reward_day,reward_week,credited_xp,outcome,stat_delta,level_points,received_at)
 select md5(a::text||g)||md5('export'||g||a::text),a,fake,60,'walk',fake::date,date_trunc('week',fake)::date,2,'credited',array[0,0,0,0,0,0,0,0],0,fake+make_interval(secs=>g)
 from generate_series(1,251) g;
 r:=public.m41_export_progression();snap:=(r->>'snapshot')::timestamptz;
 if jsonb_array_length(r->'activities')<>250 or (r->>'next_offset')::int<>250 or (r->'activities'->0)?'fingerprint' then raise exception 'Export first page';end if;
 r:=public.m41_export_progression(250,snap);
 if jsonb_array_length(r->'activities')<>1 or r->>'next_offset' is not null then raise exception 'Export final page';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',b)::text,true);
 r:=public.m41_progression_allocation();if (r->>'budget')::int<>0 then raise exception 'Other account points leaked';end if;
 r:=public.m41_export_progression();if jsonb_array_length(r->'activities')<>0 then raise exception 'Other account activities leaked';end if;
end $$;
rollback;
select 'allocation, replay, overspend, respec, export paging and isolation passed' as result;