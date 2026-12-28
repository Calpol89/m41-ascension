-- Account-owned preview saves. Never trust these for fitness XP, wallet, gear or competitive rewards.
create table public.player_game_saves (
  player_id uuid not null references public.profiles(id) on delete cascade,
  slot text not null check (slot in ('campaign','world','raids')),
  payload jsonb not null check (
    jsonb_typeof(payload) = 'object'
    and payload ? 'version'
    and payload->>'version' = '1'
    and octet_length(payload::text) <= 262144
  ),
  revision integer not null default 1 check (revision > 0),
  updated_at timestamptz not null default now(),
  primary key (player_id, slot)
);
alter table public.player_game_saves enable row level security;
revoke all on table public.player_game_saves from public, anon, authenticated;
grant select on table public.player_game_saves to authenticated;
grant insert (player_id, slot, payload) on table public.player_game_saves to authenticated;
grant update (payload) on table public.player_game_saves to authenticated;
create policy "Read own game saves" on public.player_game_saves
  for select to authenticated using ((select auth.uid()) = player_id);
create policy "Insert own game saves" on public.player_game_saves
  for insert to authenticated with check ((select auth.uid()) = player_id);
create policy "Update own game saves" on public.player_game_saves
  for update to authenticated using ((select auth.uid()) = player_id)
  with check ((select auth.uid()) = player_id);
create function public.m41_save_revision()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  new.revision := old.revision + 1;
  new.updated_at := clock_timestamp();
  return new;
end;
$$;
revoke all on function public.m41_save_revision() from public, anon, authenticated;
create trigger m41_save_revision_trigger before update on public.player_game_saves
  for each row execute function public.m41_save_revision();
notify pgrst, 'reload schema';
