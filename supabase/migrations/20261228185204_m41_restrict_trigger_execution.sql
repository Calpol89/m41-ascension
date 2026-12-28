-- These are trigger/event-trigger functions only, not client RPC endpoints.
revoke execute on function public.initialise_player_progress() from public, anon, authenticated;
revoke execute on function public.initialise_player_stats() from public, anon, authenticated;
revoke execute on function public.initialise_player_wallet() from public, anon, authenticated;
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
