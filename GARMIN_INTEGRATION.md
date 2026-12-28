# M41 Garmin integration — Alpha 0.43

## Current status
Garmin Connect Developer Program and the M41 Ascension Starter app were approved by the provider (as confirmed by the owner). Automatic sync remains **disabled**. The OAuth account-linking foundation and callback are deployed; no real Garmin user, activity, token or data has been imported. The owner controls all credentials in their own Supabase dashboard, not in GitHub, ChatGPT or any development tool.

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

## Remaining, before activation
- Publish a working privacy contact and implement access/correction/export/deletion/withdrawal process. Review Garmin requirements, provider settings, data minimization, retention and international transfer safeguards. No real Garmin-derived values or credentials should be given to AI tools.
- Implement provider-authenticated push delivery and permission/deregistration handling, based on the actual app-specific documentation. Do not assume an unsigned JSON push is trusted.
- Add minimal deduplicated normalized activity records, a deterministic server-side XP ledger, daily step handling without double credit for steps/workouts, and rate/weekly caps consistent with the approved game design. No raw health or route payloads unless specifically required and authorised.
- Implement verified account data deletion with Garmin disconnection, and test the live connection using the owner's authorised Garmin test environment without exposing raw data to development tools.
- Enable the feature only after these requirements are satisfied. Never display fabricated activity.

## Verification
Rolled-back synthetic database fixtures checked one-time state claim, replay rejection, encrypted token round-trip, filtered permissions, redacted status and disconnect lifecycle, and direct client permissions. No test users or links remain. The deployed callback returned HTTP 200. JavaScript syntax and mocked Training UI checked. No real Garmin authorization or activity import has been tested. Existing leaked-password protection advisory remains on the Supabase project.
