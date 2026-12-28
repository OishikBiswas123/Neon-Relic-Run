# Neon Relic Run: The Lost Dimensions

A Roblox multiplayer adventure, obby, collection, and guardian battle game built with Roblox Studio and Luau.

## Structure
- `Place1.rbxl` — Main Roblox Studio place file
- `src/` — Mirrored Luau source code for clean version history and diffs
- `DEVELOPMENT_STATUS.md` — Completed features, bugs fixed, and live test results
- `GAME_ARCHITECTURE.md` — Modular system hierarchy and security design
- `TODO.md` — Phased roadmap

## Current Milestone
- **Phase 1 (Complete):** The Neon Sanctuary Hub, 6 Dimension Portals, Double Jump & Neon Dash (`InputActionSystem`), responsive `MainHUD`, and void-fall recovery.
- **Phase 2 (Complete):** Full playable **Crystal Kingdom** dimension (5 zones, crystal waterfall, disappearing bridges, moving platforms, hidden crystal chamber chest, rotating beam gauntlet, 4 checkpoints, collectibles, **The Crystal Sentinel** guardian boss battle with HUD health bar & Lava Abyss unlock).
- **Phase 3 (Complete — recovered, hardened & pushed on `phase3-recovery`):** Server-authoritative DataStore persistence using `UpdateAsync` with per-session leases, save-version checks, validation, retries, serialized/coalesced saves, autosave, and shutdown waiting; functional **Upgrade Station** (all 5 upgrades), **Pet Sanctuary** (14 companions, follow models, duplicate copies in separate equip slots, rarity odds), real **Daily Missions** with UTC-day rollover plus 6 permanent achievements, Relic Museum collection panel, responsive phone/tablet/desktop HUD without UIScale shrinking, live Magnet & cross-platform Energy Glide ability slots, and `"Open"` station prompts.
  - Verified in local Studio with 27/27 scripts matching `src/` byte-for-byte; branch `phase3-recovery` (including `Place1.rbxl`) is pushed to GitHub and a pull request into `main` is open for review (not merged).
  - **Not published to Roblox.** Cloud DataStore persistence and physical-glide input still require a follow-up live test on a published place, and that publish requires explicit owner approval.
- **Phase 4 Stage 1 (Complete on `phase4-stage1`, awaiting review):** Leaderboard foundation and persistence — config-driven four categories (`CrystalSpeedrun`, `SentinelVictories`, `LifetimeRelicEnergy`, `LifetimeCrystalFragments`), schema v3 `BestCrystalTimeMs` migration/sync/attribute with `DataService.IsWritable` lease guard using the validated exact envelope `LeaseExpiresAt` (no local lease extension; malformed expiry blocks the session read-only), server-authoritative `LeaderboardService` with monotonic `OrderedDataStore` writes, coalesced/spaced retry queue, cached top-N global reads, live server rankings, validated/rate-limited `RequestLeaderboard` read remote, and in-memory preview fallback for unpublished Studio places. Pending submissions are retained across `PlayerRemoving` and flushed without a `Player` only after `DataService.OnPlayerFinalized` confirms the final save succeeded (discarded on failure/conflict/block; shutdown waits for finalization); a monotonic write already in flight from a live writable session may still complete and its persisted value is recorded to prevent duplicate rejoin backfill. Save/release transforms atomically reject expired leases inside `UpdateAsync`, so stale sessions cannot save, renew, or reclaim a lease after expiry even before another server claims it. Verified with 76/76 standalone Luau tests, 29/29 script parity between `src/` and `Place1.rbxl`, and a local Studio preview playtest; published cloud OrderedDataStore verification and Stages 2–4 remain pending.
  - Branch `phase4-stage1` was created from `phase3-recovery`; PR #1 and `phase3-recovery` remain untouched/unmerged. **Not published to Roblox.**
- **Phase 4 (Remaining — not started):** Multiplayer & Social — Stage 2 time-trial race mode and `RECORDS` UI, group exploration/shared Guardian encounters, optional party support, plus published cloud leaderboard verification.
