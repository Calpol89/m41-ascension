# Garmin integration — release requirement

M41 must import real activities automatically; the public Training screen does not offer manual entry. Synthetic activities remain development-only and never award online progression.

## Official provider
Garmin Connect Developer Program — Business Starter, Activity API (OAuth 2.0, push delivery). Personal API access is not a substitute for multiple players.
- https://developer.garmin.com/gc-developer-program/
- https://developer.garmin.com/gc-developer-program/enterprise/activity-api/
- https://developer.garmin.com/gc-developer-program/enterprise/program-faq/

## Integration gate
Confirm approval and access to the Garmin Developer Portal. Register the application, follow the portal's current OAuth and push-delivery documentation, and configure the approved redirect and event endpoint. No client secret, access token, webhook credential or real activity data belongs in this public repository.

## Implementation order
1. Add a server-side authorization callback on Supabase Edge Functions. Verify the initiating signed-in M41 user, expiring state and any required PKCE; keep tokens and identifiers server-side. Present clear consent and account unlinking.
2. Implement the authenticated provider event receiver using Garmin's documented verification method; reject forged or replayed submissions, map only linked Garmin accounts, and accept only eligible recorded activities. No browser-supplied XP.
3. Store minimal normalized activity IDs, types, durations and timestamps per player, with unique provider activity identifiers, access restricted to the owner and server-only writes. Do not request GPS routes, health metrics, or FIT files unless an approved gameplay requirement needs them.
4. Award XP in one atomic server-side transaction using the existing activity mapping, weekly cap and progression model. A repeated delivery must not grant XP again. Account progression and item rewards are authoritative in Supabase.
5. Populate the Training dashboard with connection status, last received activity and credited XP. Retain the development lab as a separate sandbox.
6. Verify consent, unlinking, duplicate deliveries, supported activity types and a real synced workout in Garmin's authorized test environment. Update privacy disclosures before enabling live sync.

## Status
Application submitted by the project owner; awaiting Garmin approval and access to the application-specific integration instructions. No Garmin service or webhook is deployed yet.
