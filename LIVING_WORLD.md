# Living World — Alpha 0.37

The browser-local simulation is independent of verified Garmin activity progression and online player wallets.

- 20 named CPU rivals, six combat paths, five factions, different training preferences, starting power, ambition and aggression.
- UTC day ticks, deterministic per-account random seed, daily training/rest, competing rivals, nine virtual strongholds, rotating territory challenges and monthly balanced 16-CPU Cup.
- Account-scoped localStorage save `m41-living-v1:<account ID>`. Begins with 13 days of simulated history. On return, it replays elapsed days (bounded to 3,660 days per invocation for performance). Does not run a server process while the browser is closed.
- Balanced tactical practice uses equal total attribute points with distinct builds, while open practice uses the user's saved online base stats and the rival's simulated power. Equipment bonuses are not included yet. Practice results, virtual territory claims, and the separate eight-fighter personal practice knockout are local records only.
- Three scouts per UTC world day; old estimates become stale. One successful territory claim per day; NPCs cannot reclaim a player-held location before seven days. All locations are fictional/virtual and require no travel, GPS, or exercise.
- Monthly CPU Cup and personal practice knockout are distinct; local knockout entries refresh each calendar month.
- Real-time CPU multiplayer/shared territory and server-validated tournament rewards require backend integration. Client simulation and device clock cannot be a trusted source for online rewards. Do not use these local results to grant online XP, items, or currencies.

## Quick development validation

Syntax checked both scripts. Compared one-shot and daily 400-day CPU replays, including monthly Cups, checked scout limits, rendered the key routes in a headless DOM stub, completed a territory battle and three-round practice knockout with fixture opponents, checked account-local save/reload, and verified the online fixture XP and wallet were unchanged. This is not a signed-in live or visual-device test. Garmin approval remains pending.
