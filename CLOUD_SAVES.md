# Alpha 0.39 — personal account cloud saves

Applied Supabase migrations (on existing M41 project):
- 20261228184813_m41_account_preview_saves: account-owned player_game_saves table with campaign, world and raids slots, JSON object size/version checks, server-generated revision and timestamp, owner-only row-level security and explicit least-privilege grants.
- 20261228185204_m41_restrict_trigger_execution: removes unnecessary REST execution privileges on three profile provisioning trigger functions and the RLS event-trigger function. Existing trigger attachments preserved.

The migration SQL snapshots in supabase/migrations are copies of already applied and verified remote migrations. They depend on the existing profiles/auth schema and are not a standalone fresh-database bootstrap.

The game preserves the prior account-specific localStorage keys. On sign-in it reads the user's cloud rows. Existing local saves are uploaded when no cloud row exists. Clean or empty caches restore from the cloud. Changes are cached first, then uploaded using conditional revision updates. Writes are serialised by save slot, with delayed batching, a bounded request timeout, and retry on reconnect, returning to the tab, manual Sync now or every 30 seconds while visible if offline sync is pending. No service key is exposed. Cloud save status is visible in Home and Settings.

Conflicting revisions are never blindly overwritten. Both formats are retained; the player explicitly chooses the cloud or current device version. Before resolution the losing copy is backed up in this browser and may be downloaded. Reopening the game restores the chosen state. This is a personal account save system, not concurrent live multiplayer, and does not automatically merge divergent stories. Browser storage may be lost on clearing site data, so unsynced changes and backups should not be treated as durable.

All payloads are client-controlled preview data. The save table is NOT an authority for Garmin XP, player stats, wallets, owned equipment or competitive prizes. No Garmin data is collected yet. Shared rival simulations, territory rankings, online tournaments and multiplayer raids remain separate future server-authoritative work.

Verification:
- Real Supabase transaction under simulated authenticated role: own insert and read, update increments revision, stale revision matches zero rows, different account cannot read/update. Rolled back all test rows. Confirmed RLS on, signed-out SELECT denied, authenticated cannot modify revision.
- Checked existing inventory/stat/wallet grants; no changes to rewards or existing inventory.
- Confirmed trigger functions are no longer client-executable; trigger attachments unchanged. Security adviser now has only the pre-existing leaked-password-protection warning. Review this Auth setting and privacy contact before public launch.
- Internal fake-API sync and conflict tests: initial upload, cross-device pull, dirty offline cache, stale conditional write, both conflict-resolution paths and backups.
- DOM-stub/game integration: 13 routes, initial cloud saves, story action, scout, mid-raid round, restore on an empty second-browser cache. Fixture wallet/XP unchanged. No full signed-in/browser visual test performed.

Privacy page updated for current alpha account/game save storage. Dedicated privacy contact and retention review remain pre-public-launch tasks.
