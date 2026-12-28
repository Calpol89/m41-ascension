-- Garmin authorization foundation: no activity ingestion or XP credit in this release.
create table m41_private.garmin_key (
 singleton boolean primary key default true check(singleton),
 key_material text not null
);
insert into m41_private.garmin_key(key_material) values(encode(extensions.gen_random_bytes(32),'hex'));
create table m41_private.garmin_oauth (
 player_id uuid primary key references public.profiles(id) on delete cascade,
 state_hash text not null unique check(state_hash ~ '^[a-f0-9]{64}$'),
 verifier text not null check(length(verifier) between 43 and 128),
 expires_at timestamptz not null,
 claimed boolean not null default false
);
create table m41_private.garmin_connections (
 player_id uuid primary key references public.profiles(id) on delete cascade,
 provider_id text not null unique check(length(provider_id) between 1 and 200),
 permissions text[] not null default '{}',
 access_encrypted bytea not null,
 refresh_encrypted bytea not null,
 access_expires_at timestamptz not null,
 refresh_expires_at timestamptz,
 linked_at timestamptz not null default clock_timestamp(),
 disconnect_pending boolean not null default false,
 revoke_lease uuid,
 lease_expires_at timestamptz
);
alter table m41_private.garmin_key enable row level security;
alter table m41_private.garmin_oauth enable row level security;
alter table m41_private.garmin_connections enable row level security;
revoke all on m41_private.garmin_key,m41_private.garmin_oauth,m41_private.garmin_connections from public,anon,authenticated,service_role;

create function m41_private.garmin_edge(p_action text,p_uid uuid,p_payload jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
 v_s m41_private.garmin_oauth%rowtype;v_c m41_private.garmin_connections%rowtype;
 v_key text;v_hash text:=p_payload->>'state_hash';v_lease uuid;v_perms text[];
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Unauthorized' using errcode='42501';end if;
 if p_action in ('claim','finish','clear') then
  if v_hash is null or v_hash !~ '^[a-f0-9]{64}$' then raise exception 'Invalid state';end if;
  select player_id into p_uid from m41_private.garmin_oauth where state_hash=v_hash;
  if p_uid is null then raise exception 'State unavailable';end if;
 end if;
 if p_uid is null or not exists(select 1 from public.profiles where id=p_uid and onboarding_complete) then raise exception 'Fighter unavailable';end if;
 perform pg_advisory_xact_lock(hashtextextended('m41_garmin:'||p_uid::text,0));
 select * into v_c from m41_private.garmin_connections where player_id=p_uid;
 if p_action='status' then
  return jsonb_build_object('connected',v_c.player_id is not null and not v_c.disconnect_pending,'disconnect_pending',coalesce(v_c.disconnect_pending,false),'permissions',coalesce(v_c.permissions,'{}'::text[]),'linked_at',v_c.linked_at,'authorization_pending',exists(select 1 from m41_private.garmin_oauth where player_id=p_uid and expires_at>clock_timestamp()));
 elsif p_action='start' then
  if v_c.player_id is not null then raise exception 'Disconnect Garmin first';end if;
  if v_hash is null or v_hash !~ '^[a-f0-9]{64}$' or coalesce(p_payload->>'verifier','') !~ '^[A-Za-z0-9._~-]{43,128}$' then raise exception 'Invalid OAuth request';end if;
  delete from m41_private.garmin_oauth where expires_at<clock_timestamp() and player_id=p_uid;
  if exists(select 1 from m41_private.garmin_oauth where player_id=p_uid and claimed) then raise exception 'Authorization processing; try again shortly';end if;
  insert into m41_private.garmin_oauth(player_id,state_hash,verifier,expires_at) values(p_uid,v_hash,p_payload->>'verifier',clock_timestamp()+interval '10 minutes')
  on conflict(player_id) do update set state_hash=excluded.state_hash,verifier=excluded.verifier,expires_at=excluded.expires_at,claimed=false;
  return jsonb_build_object('ok',true);
 elsif p_action='claim' then
  update m41_private.garmin_oauth set claimed=true where player_id=p_uid and state_hash=v_hash and not claimed and expires_at>clock_timestamp() returning * into v_s;
  if not found or v_c.player_id is not null then raise exception 'State unavailable or already used';end if;
  return jsonb_build_object('verifier',v_s.verifier);
 elsif p_action='clear' then
  delete from m41_private.garmin_oauth where player_id=p_uid and state_hash=v_hash;
  return jsonb_build_object('ok',true);
 elsif p_action='finish' then
  select * into v_s from m41_private.garmin_oauth where player_id=p_uid and state_hash=v_hash and claimed and expires_at>clock_timestamp();
  if not found or v_c.player_id is not null then raise exception 'State unavailable';end if;
  if coalesce(length(p_payload->>'provider_id'),0) not between 1 and 200 or coalesce(length(p_payload->>'access'),0) not between 1 and 16000 or coalesce(length(p_payload->>'refresh'),0) not between 1 and 16000 then raise exception 'Invalid token response';end if;
  select array_agg(distinct x) into v_perms from jsonb_array_elements_text(p_payload->'permissions') x where x in ('ACTIVITY_EXPORT','HEALTH_EXPORT');
  if coalesce(cardinality(v_perms),0)=0 then raise exception 'Activity permission not granted';end if;
  select key_material into v_key from m41_private.garmin_key where singleton;
  insert into m41_private.garmin_connections(player_id,provider_id,permissions,access_encrypted,refresh_encrypted,access_expires_at,refresh_expires_at)
  values(p_uid,p_payload->>'provider_id',v_perms,extensions.pgp_sym_encrypt(p_payload->>'access',v_key,'cipher-algo=aes256'),extensions.pgp_sym_encrypt(p_payload->>'refresh',v_key,'cipher-algo=aes256'),(p_payload->>'access_expires_at')::timestamptz,(p_payload->>'refresh_expires_at')::timestamptz);
  delete from m41_private.garmin_oauth where player_id=p_uid and state_hash=v_hash;
  return jsonb_build_object('ok',true);
 elsif p_action='cancel' then
  delete from m41_private.garmin_oauth where player_id=p_uid and not claimed;
  return jsonb_build_object('ok',true);
 elsif p_action='revoke_begin' then
  if v_c.player_id is null then delete from m41_private.garmin_oauth where player_id=p_uid and not claimed;return jsonb_build_object('already_disconnected',true);end if;
  if v_c.lease_expires_at>clock_timestamp() then raise exception 'A disconnect is already in progress';end if;
  v_lease:=gen_random_uuid();
  update m41_private.garmin_connections set disconnect_pending=true,revoke_lease=v_lease,lease_expires_at=clock_timestamp()+interval '2 minutes' where player_id=p_uid;
  select key_material into v_key from m41_private.garmin_key where singleton;
  return jsonb_build_object('lease',v_lease,'access',extensions.pgp_sym_decrypt(v_c.access_encrypted,v_key),'refresh',extensions.pgp_sym_decrypt(v_c.refresh_encrypted,v_key),'access_expires_at',v_c.access_expires_at);
 elsif p_action in ('revoke_rotate','revoke_done','revoke_retry') then
  if v_c.player_id is null or not v_c.disconnect_pending or v_c.revoke_lease is distinct from (p_payload->>'lease')::uuid or v_c.lease_expires_at<=clock_timestamp() then raise exception 'Invalid disconnect lease';end if;
  if p_action='revoke_rotate' then
   if coalesce(length(p_payload->>'access'),0) not between 1 and 16000 or coalesce(length(p_payload->>'refresh'),0) not between 1 and 16000 then raise exception 'Invalid refresh response';end if;
   select key_material into v_key from m41_private.garmin_key where singleton;
   update m41_private.garmin_connections set access_encrypted=extensions.pgp_sym_encrypt(p_payload->>'access',v_key,'cipher-algo=aes256'),refresh_encrypted=extensions.pgp_sym_encrypt(p_payload->>'refresh',v_key,'cipher-algo=aes256'),access_expires_at=(p_payload->>'access_expires_at')::timestamptz,refresh_expires_at=(p_payload->>'refresh_expires_at')::timestamptz where player_id=p_uid;
  elsif p_action='revoke_done' then
   delete from m41_private.garmin_connections where player_id=p_uid;
   delete from m41_private.garmin_oauth where player_id=p_uid;
  else
   update m41_private.garmin_connections set revoke_lease=null,lease_expires_at=null where player_id=p_uid;
  end if;
  return jsonb_build_object('ok',true);
 end if;
 raise exception 'Invalid Garmin server action';
end;$$;
revoke all on function m41_private.garmin_edge(text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function m41_private.garmin_edge(text,uuid,jsonb) to service_role;
grant usage on schema m41_private to service_role;
create function public.m41_garmin_edge(p_action text,p_uid uuid default null,p_payload jsonb default '{}'::jsonb)
returns jsonb language sql volatile security invoker set search_path='' as $$select m41_private.garmin_edge(p_action,p_uid,p_payload)$$;
revoke all on function public.m41_garmin_edge(text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.m41_garmin_edge(text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
