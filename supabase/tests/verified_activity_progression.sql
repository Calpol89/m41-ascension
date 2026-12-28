begin;
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); base timestamptz:=(date_trunc('week',now() at time zone 'UTC') at time zone 'UTC')-interval '7 days'+interval '8 hours'; r jsonb; st public.player_stats%rowtype; i integer;
begin
 if has_function_privilege('authenticated','public.m41_credit_verified_activity(text,text,timestamptz,integer,text)','EXECUTE') or has_function_privilege('anon','public.m41_activity_summary()','EXECUTE') or has_table_privilege('authenticated','m41_private.activity_ledger','INSERT') then raise exception 'Unsafe grants';end if;
 insert into auth.users(id,email) values(a,'fixture-'||a||'@example.invalid'),(b,'fixture-'||b||'@example.invalid');
 insert into public.profiles(id,username,onboarding_complete) values(a,'test_'||substr(a::text,1,8),true),(b,'test_'||substr(b::text,1,8),true);
 insert into public.player_stats(player_id) values(a),(b) on conflict do nothing;
 insert into m41_private.garmin_connections(player_id,provider_id,permissions,access_encrypted,refresh_encrypted,access_expires_at,linked_at)
 values(a,'synthetic-'||a,array['ACTIVITY_EXPORT'],decode('01','hex'),decode('01','hex'),now()+interval '1 day',base-interval '1 day');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 r:=public.m41_credit_verified_activity('synthetic-'||a,'gym1',base,2700,'gym');if r->>'status'<>'disabled' then raise exception 'Gate failed';end if;
 update m41_private.activity_config set ingestion_enabled=true where singleton;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'gym1',base,2700,'gym');if r->>'status'<>'credited' then raise exception 'Gym credit %',r;end if;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'gym1',base,2700,'gym');if r->>'status'<>'duplicate' then raise exception 'Replay failed';end if;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'overlap',base+interval '15 minutes',1800,'walk');if r->>'status'<>'overlap' then raise exception 'Overlap failed';end if;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'run1',base+interval '2 hours',3600,'run');if r->>'status'<>'credited' then raise exception 'Run credit failed';end if;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'cap1',base+interval '4 hours',3600,'walk');if r->>'status'<>'capped' then raise exception 'Day cap failed';end if;
 select * into st from public.player_stats where player_id=a;
 if st.total_xp<>360 or st.level<>2 or st.xp<>260 or st.available_points<>3 or st.strength<>14 or st.speed<>14 then raise exception 'Wrong progression';end if;
 for i in 1..4 loop
  r:=public.m41_credit_verified_activity('synthetic-'||a,'gym-'||i,base+make_interval(days=>i),10800,'gym');if r->>'status'<>'credited' then raise exception 'Week activity failed';end if;
 end loop;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'weekcap',base+interval '5 days',3600,'run');if r->>'status'<>'capped' then raise exception 'Week cap failed';end if;
 select * into st from public.player_stats where player_id=a;
 if st.total_xp<>1800 or st.level<>5 or st.available_points<>12 then raise exception 'Wrong week progression';end if;
 r:=public.m41_credit_verified_activity('nonexistent','id',base,3600,'gym');if r->>'status'<>'unlinked' then raise exception 'Unlinked accepted';end if;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'prelink',base-interval '2 days',3600,'gym');if r->>'status' not in ('before_link','outside_window') then raise exception 'Prelink accepted';end if;
 update m41_private.garmin_connections set disconnect_pending=true where player_id=a;
 r:=public.m41_credit_verified_activity('synthetic-'||a,'disconnected',base+interval '6 days',3600,'gym');if r->>'status'<>'not_authorized' then raise exception 'Pending disconnect accepted';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',b)::text,true);
 r:=public.m41_activity_summary();if jsonb_array_length(r->'recent')<>0 then raise exception 'Cross-account leak';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',a)::text,true);
 r:=public.m41_activity_summary();if jsonb_array_length(r->'recent')<>9 then raise exception 'Fixture history failed %',jsonb_array_length(r->'recent');end if;
 begin
 perform public.m41_credit_verified_activity('synthetic-'||a,'forbidden',base,3600,'gym');
 raise exception 'Authenticated award was accepted';
 exception when insufficient_privilege then null;end;
end $$;
rollback;
select 'synthetic progression, cap, replay, overlap, permission and privacy checks passed' as result;