# M41: Ascension — Alpha 0.41: Reward contracts

## Player experience
- Open Arena → Reward contracts, or follow the materials link in The Forge.
- Three original CPU guardians: Rift Watcher (level 1), Ironbound Sentinel (level 3), Veil Castellan (level 6).
- Six attempts and three reward-bearing victories per account per UTC week; unlimited separate practice.
- Accept a contract, respond to the telegraphed enemy intention, and choose Strike, Heavy strike, Aether bolt, Guard, Recover or Awaken. Save and resume across sessions.
- No permanent power loss on defeat or withdrawal. A run expires when its weekly window ends.
- A verified victory credits gold and Aether shards and may award an existing stat-bearing equipment item. Contract equipment can be equipped, upgraded or salvaged subject to the normal Forge restrictions.
- Contract mastery is separate from fitness progression: Initiate, Runner (10 wins), Sentinel (30), Vanguard (75), Ascendant (150).

## Initial reward tuning
| Contract | Required level | Gold | Shards | Equipment chance | Conditional rarity distribution |
|---|---:|---:|---:|---:|---|
| Rift patrol | 1 | 28 | 1 | 30% | Common 85%, Uncommon 14%, Rare 1% |
| Iron trial | 3 | 45 | 2 | 40% | Common 25%, Uncommon 50%, Rare 24%, Epic 1% |
| Veil hunt | 6 | 70 | 3 | 50% | Uncommon 30%, Rare 55%, Epic 15% |

A drop may be higher level than the player. No purchases, real-money rewards, manual workout entry, fitness XP or live shared rankings. These reward values and difficulty are initial alpha settings.

## Authority and persistence
- `m41_contract_action` accepts actions, unique request IDs, run IDs and expected turn numbers. The browser does not provide damage, rewards or the result.
- Private RLS-enabled tables with no direct authenticated/anonymous grants store the authoritative encounters and idempotency receipts; privileged logic checks authenticated account identity, level and equipped eligible gear. Wallet row lock serializes account reward actions. Rewards and the terminal result are committed atomically. Combat uses initial equipment and base-stat snapshots.
- The client preserves an unconfirmed request locally for safe retries. No client-controlled local progress is credited as a reward.
- Migrations in `supabase/migrations` match the deployed migration history, including the log concatenation and creation-clock fixes.
- Existing personal cloud preview saves remain client-controlled and do not authorize ranked or rewarded multiplayer.

## Verification and remaining work
Database transaction fixtures covered legal turns, wins, replayed requests, stale turns, invalid moves, gated levels, reward balances, weekly cap and ownership restrictions; rare loot and Forge salvage were exercised with a controlled test fixture. All fixtures were rolled back; no test reward rows remain. JavaScript syntax and mocked rendering checks covered Arena, contract lobby, battle, victory and Forge. Live signed-in visual/mobile playtesting and broader balance tuning remain pending. Garmin access approval, automatic activity imports, verified fitness progression and shared server-authoritative tournaments/raids remain future work. Supabase's pre-existing leaked-password protection warning remains; the two private RLS tables intentionally have no permissive policies.
