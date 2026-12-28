# M41 Garmin integration — Alpha 0.45

## Current status
Garmin Connect Developer Program and the M41 Ascension Starter app were approved by the provider (as confirmed by the owner). Automatic sync remains **disabled**. The OAuth account-linking foundation and callback are deployed; no real Garmin user, activity, token or data has been imported. The owner has confirmed the two correctly named Supabase secrets are present (values not inspected). The owner controls all credentials in their own Supabase dashboard, not in GitHub, ChatGPT or any development tool.

## Owner configuration
1. In Garmin Developer Portal, open the M41 Ascension app's approved credentials and confirm the registered redirect URL is exactly:
   `https://xfxupkycnaozdmgcatta.supabase.co/functions/v1/garmin-oauth-callback`
2. In Supabase project Edge Functions → Secrets, enter the actual Garmin credential values directly:
   - `GARMIN_CLIENT_ID` (Garmin consumer key/client ID)
   - `GARMIN_CLIENT_SECRET` (Garmin consumer secret/client secret)
   - Do **not** set `GARMIN_CONNECT_ENABLED=true` until the provider notification authentication/registration, privacy contact, consent and deletion requirements are implemented and verified. No credential values are needed in the public code or in development assistance.
3. Review current app-specific documentation for Activity and Health push notifications, user permission change, deregistration, and provider endpoint verification. Starter access is push-only. No manual entry or historical backfill is assumed.

## Implemented
- Edge Function at registered callback, built using Garmin's latest published OAuth 2.0 PKCE specification: https://developerportal.garmin.com/sites/default/files/OAuth2PKCE_1.pdf
- The Training screen starts OAuth only when enabled and after a clear opt-in, refreshes connection status, shows only authorised Activity/Health export permissions and offers disconnect/retry. Home reflects the approved app.
- Authenticated POST operations validate the Supabase user token against Supabase Auth. Browser CORS is limited to the M41 GitHub Pages origin; the unauthenticated GET callback is necessary for OAuth and uses a one-time, 10-minute hashed state and a server-held random verifier. No user-supplied callback destination or credential.
- Token exchange and Garmin identity/permission lookup occur on the server and are not logged; the browser receives only the authorization URL and redacted status. App registration is bound uniquely to one M41 profile. Tokens are encrypted via AES-256 OpenPGP using a database-generated key in a separate private table. The key and encrypted data both reside in the hosted database; this does not protect against a fully privileged database owner or snapshot compromise.
- Service-role-only RPC and private RLS-enabled tables with no client read/write access. The disconnect action pauses imports, attempts Garmin's documented registration deletion, refreshes expired access tokens if needed, and retains pending status for retry until confirmed. Automatic provider-side deregistration and permission changes still need confirmed notification integration.
- The OAuth callback function requires `verify_jwt=false` because Garmin's redirect has no Supabase JWT; the function explicitly authenticates POST operations and validates OAuth state for callbacks. It rejects unexpected origin and never returns token values.

## Alpha 0.44: verified progression and history
- A service-role-only RPC accepts normalized activities from a future authenticated Garmin adapter. A separate private database gate defaults off, and OAuth remains disabled. No client can grant XP, pass a player ID, or insert an activity. No webhook has been registered or deployed.
- Resolves the linked Garmin account under the existing consent/disconnection lock; checks ACTIVITY_EXPORT, forward-only timestamps, a 14-day late-delivery window, and HMAC-deduplicated provider event IDs. First credited activities take precedence when sessions overlap; duplicate or overlapping records cannot award double XP. No provider event IDs, GPS, heart rate, or raw payload are returned to the client.
- Preserves the prototype activity weights and level curve: 2 XP/min walking/other, 4 XP/min for gym, running, cycling, swimming and golf; full rate up to 60 minutes, quarter rate thereafter up to 180 minutes. 360 XP per UTC day and 1,800 per UTC Monday-start week. Limits are ceilings, not targets. Unknown recorded activity maps to 'other' only after the provider adapter verifies it. Caps and overlaps intentionally use first accepted delivery order; pending correction support is required before production.
- Updates total XP, in-level XP, level, three unspent points per level, and category-specific integer stats with fractional carry in one transaction. XP and point balances are server-owned; point allocation and rank evolution are not implemented here. No automatic stamina/health/weight incentives, currency or loot from workouts yet.
- Self-only history RPC returns up to 20 minimal game records plus today's and this week's XP. Training refresh shows verified history and refreshes online fighter stats; no manual logging. Account export/deletion and activity correction are not yet implemented; do not activate ingestion until these and the privacy contact are ready.
- Synthetic transactional tests assert disabled state, credit/replay/overlap, daily and weekly caps, level/stats/points, linked account, consent/disconnect and cross-account isolation. All test data rolled back; live ledger empty, gate disabled.

## Alpha 0.45: hybrid builds and personal progression export
- Self-only authenticated allocation RPC manages an absolute eight-attribute distribution with optimistic revision checking and a locked server-owned point budget. A resend of the same desired distribution is harmless; stale revisions cannot overwrite other devices' changes. Training gains and gear are separate; removing allocated points preserves earned activity stats. No level, XP or free points can be awarded by the browser. Players may redistribute points freely; ongoing fights preserve their original snapshots.
- Fighter → Manage attributes shows the budget, natural stats, gear, allocated points and a draft preview; save applies the validated distribution online. No fake training events or manual logging. Rank evolution is unchanged.
- Settings → Data & privacy prepares a locally downloaded JSON export of profile username/creation date, current fighter stats, point distribution, and all retained normalized activity records in pages of 250. It uses an export cutoff timestamp and returns only the signed-in account; it excludes HMAC fingerprints, provider IDs, credentials and raw health payloads. The export is a progression archive, not a full account archive. Concurrent late inserts/deletions can affect offset paging, so review the snapshot strategy once corrections and retention are implemented.
- Synthetic rollback tests validated allocation, respec, new rewards, replay, over-budget and negative requests, stale revision, two-page export and cross-account isolation. No real Garmin records used.
- Current signed-in Garmin connection still disabled. Full deletion, correction and a working privacy contact remain required; no claim of complete data-rights compliance.

## Remaining, before activation
- Publish a working privacy contact and implement access/correction/export/deletion/withdrawal process. Review Garmin requirements, provider settings, data minimization, retention and international transfer safeguards. No real Garmin-derived values or credentials should be given to AI tools.
- Implement provider-authenticated push delivery and permission/deregistration handling, based on the actual app-specific documentation. Do not assume an unsigned JSON push is trusted.
- Implement daily step handling without double credit for steps/workouts. No raw health or route payloads unless specifically required and authorised. Design for provider corrections/deletions; duplicates currently keep the first accepted version.
- Implement verified account data deletion with Garmin disconnection, and test the live connection using the owner's authorised Garmin test environment without exposing raw data to development tools.
- Enable the feature only after these requirements are satisfied. Never display fabricated activity.

## Verification
Rolled-back synthetic database fixtures checked one-time state claim, replay rejection, encrypted token round-trip, filtered permissions, redacted status and disconnect lifecycle, and direct client permissions. No test users or links remain. The deployed callback returned HTTP 200. JavaScript syntax and mocked Training UI checked. No real Garmin authorization or activity import has been tested. Existing leaked-password protection advisory remains on the Supabase project.
