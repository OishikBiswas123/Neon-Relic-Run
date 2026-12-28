# Neon Relic Run: The Lost Dimensions — Development Status

**Last Updated:** 2026-12-27  
**Project Folder:** `C:\Users\msi\Desktop\NeonRelicRun`  
**GitHub Backup:** `https://github.com/OishikBiswas123/Neon-Relic-Run.git`  
**Place File:** `Place1.rbxl` (saved locally; `src/` mirrors all 29 Studio scripts byte-for-byte)  
**Current Phase:** **Phase 4 — Stage 1: Leaderboard Foundation & Persistence (Complete on `phase4-stage1`; awaiting owner review)**  
**Branch State:** `phase4-stage1` was created from `phase3-recovery`; PR #1 and `phase3-recovery` are unchanged and unmerged; `main` remains at the Phase 2 commit. **No Roblox publish performed. Stages 2–4 not started.**

---

## Completed & Verified Features

### Phase 1: Foundation (The Neon Sanctuary)
- Floating Neon Sanctuary Hub, animated central Relic Core with 3 gyroscope rings & orbiting shards, 6 Dimension Portals (world-stud labels), 6 Station Pads, Event Arena terrace, and 7 floating warm-up parkour platforms.
- Responsive `MovementController` (`Double Jump` + `Neon Dash` via modern `InputActionSystem`, trail/ring VFX, FOV kick, multiplayer `DashVFX` broadcast).
- Polished Neon Futuristic `MainHUD` (Level/XP, `ENERGY / STARS / SHARDS`, side nav rail, ordered ability dock, toast banners, portal fade overlay).
- Void-fall recovery & server-authoritative `PortalService` + `SecurityService`.

### Phase 2: Full Playable Crystal Kingdom (`Workspace.Dimensions.CrystalKingdom`)
- **5 Distinct Zones:**
  1. **Zone 1 — Crystal Arrival Plaza**: Sapphire island, glowing crystal clusters & trees, luminous crystal waterfall, side Return Portal, Checkpoint 1.
  2. **Zone 2 — Disappearing Crystal Bridge**: Dual-lane shimmering crystal tiles with telegraph flicker warnings + Crystal Fragment #1 + Relic Energy orbs + Checkpoint 2.
  3. **Zone 3 — Moving Crystal Platforms & Hidden Crystal Chamber**: 3 oscillating crystal platforms + secret east cliffside stepping-stone path leading to a **Hidden Treasure Chest** (`+3 Shards`, `+100 Energy`, `+15 Stars`, `+65 XP`) + Ancient Temple Plaza & Checkpoint 3.
  4. **Zone 4 — Rotating Crystal Beam Gauntlet**: 2 rotating coral laser sweepers with fair checkpoint knockback, Crystal Fragments #2 & #3, Checkpoint 4 before the boss bridge.
  5. **Zone 5 — The Crystal Sentinel Arena**: Circular crystal colosseum with 8 monoliths, **The Crystal Sentinel** floating colossus (`300 HP`), **3 Resonance Energy Pylons** (Prompt + touch trigger for mobile), **Boss Health Bar** on HUD, **Shockwave Ring** & **Shard Rain** telegraphed attacks, mercy invulnerability, victory rewards (`+250 Energy`, `+25 Stars`, `+5 Shards`, `+180 XP`), `CompletedCrystalKingdom = true`, `UnlockedLavaAbyss = true`, and opening **Victory Return Portal** (plus replay reset after 14s).

### Phase 3: Progression & Core Systems (Recovered & Hardened)
- **DataService hardening (`DataService.luau`):**
  - `UserId`-keyed keys (`NRR_Player_<UserId>`) for RTBF-friendly persistence; `DataVersion = 2`.
  - Load retries (4x), write retries (3x), full schema validation/reconciliation against configs, XP curve recomputation, clamped values, invalid pet/upgrade/mission IDs stripped.
  - Duplicate owned pets preserved; equipped list validated against owned copy counts and slot cap.
  - `UpdateAsync` envelope writes with a per-session lease, lease expiry, and `SaveVersion` checks. Concurrent cross-server sessions cannot silently overwrite each other: a conflicting session is loaded read-only with saves blocked and a warning to the player, and a stale lease holder gets its writes rejected. Legacy raw saves migrate into the envelope on first claim.
  - Serialized same-server saves with dirty coalescing (waiting save requests do not trigger redundant duplicate writes), 120 s autosave loop, final leave save with bounded retries that releases the lease on success, and `BindToClose` waiting for all pending saves (including post-removal final saves).
  - Deep-copied snapshots sent to clients; new `RequestProgressSync` remote guarantees the client receives an initial snapshot after connecting handlers.
  - Unpublished local place uses in-memory session storage (`memoryStore`) with the same envelope/lease flow as a safe fallback and prints a clear notice.
  - Real UTC daily rollover via `DailyDayKey` + `EnsureDaily`, resetting `DailyProgress` (`Energy`, `Fragments`, `Secret`, `Boss`) and `ClaimedMissions` on day change.
- **Upgrades (`UpgradeService.luau`):** All 5 config upgrades functional (Speed Surge, Rapid Dash, Sky Leap, Relic Magnet, Energy Glide); config-driven costs/caps/values; attributes applied on load and respawn; removed the old `task.wait(0.1)` respawn race by waiting for the new `Humanoid`.
- **Pets (`PetService.luau` + `ProgressionUIController.luau`):** 14 companions across 6 rarities with in-game Relic Energy adoption (transparent odds), 3 equip slots, floating 3D follow models, multiplicative Energy bonus. Duplicate pets are separate companions: auto-equip while slots are free, equip allowed only up to owned count, per-ID equip/unequip UI with owned/equipped counts, sorted in config order.
- **Missions & Achievements (`MissionService.luau`, `MissionsConfig.luau`):** Daily missions now track real daily progress (`Track = Energy/Fragments/Secret/Boss`) instead of lifetime stats; claim validates completion and once-per-day; 30s rollover loop refreshes online players. Six permanent achievements award Stars once and sync live.
- **Guardian hardening (`GuardianService.luau`):** Rewards granted once per player per server session (`rewardedUsers`), `PlayerRemoving` cleans engaged/rewarded/invulnerability tables, and victory increments `DailyProgress.Boss` for each rewarded player.
- **Client UI & Controls:**
  - `HUDController`: removed global `UIScale` shrinking; real responsive reflow for desktop, phone landscape, and phone portrait (profile, location pill, compact currency pills with short labels, vertical side rail vs horizontal top-right landscape rail, dock slot sizing, toast/info modal widths).
  - Live ability dock: `MagnetSlot` (`AUTO R<radius>`) and `GlideSlot` (`LOCKED` / `HOLD JUMP` / `HOLD A` / `HOLD HERE` / `GLIDING`) replace the old placeholder slots; values react to attributes.
  - `MovementController`: cross-platform Glide via `InputAction` (`KeyboardSpace`, `GamepadA`, `TouchGlideButton` bound to HUD `GlideSlot`) plus HUD hold / `IsKeyDown` fallback and Energy Glide follow VFX.
  - `ProgressionUIController`: responsive `ProgressionModal` (`min(560, w-24)` x `min(410, h-80)`), dynamic action button/label widths, Track-based daily missions, duplicate-pet equip/unequip rows, achievement/collection rows, worlds overview.
  - `ClientBootstrap`: fires `RequestProgressSync` after connecting remote handlers.
  - Station prompts now use `ActionText = "Open"` (runtime via `PortalService` and live Studio prompts).
  - `PlayerService`: seeds fallback attributes only when absent, always sets `CurrentDimension`/`UnlockedCrystalKingdom`, and applies persisted `WalkSpeedStat` on spawn/respawn.

---

## Phase 3 Live Verification Results (Local Unpublished Studio Playtest)

- **Compile check:** all 27 script sources loaded via `loadstring` in Studio Edit mode — **0 errors**.
- **Source parity:** all 27 scripts re-extracted from saved `Place1.rbxl` match `src/` **27/27 exact bytes**.
- **Startup logs:** `[NeonRelicRun] Server Phase 3 initialized cleanly.` + `[NeonRelicRun] Client Phase 3 initialized cleanly.`; zero runtime errors in final playtest.
- **Collectibles + achievements:** teleported through all 14 Crystal Kingdom collectibles → `RelicEnergy = 296`, `DimensionFragments = 6`, Level 2, `StarTokens = 85` (Secret Chest `+15` + achievements Rising Explorer `+10`, Relic Collector `+15`, Shard Hunter `+20`, Secret Seeker `+25`).
- **Daily missions:** Energy/Fragments/Secret missions displayed today values clamped to goals and claimed via UI/remotes for exact `+10/+15/+20 Stars` and `+60/+80/+100 XP`; duplicate claims ignored; incomplete `Daily_Boss1` claim rejected; final Level 4 XP 40 after claims.
- **Upgrades:** purchased Energy Glide, Rapid Dash, Relic Magnet (cost `90 + 50 + 60 = 200` from 296 → `96`); attributes updated `HasGlide=true`, `DashCooldown=1.75`, `MagnetRadius=9`; HUD updated to `MAGNET • AUTO R9.0` and `GLIDE • HOLD JUMP`.
- **Respawn:** killed character; respawned with `WalkSpeed=22`, `UseJumpPower=false`, `JumpHeight=9.5`, all progression attributes preserved; pet follow model stayed active.
- **Boss victory + replay:** 6 Resonance Pylon strikes defeated The Crystal Sentinel → `RelicEnergy=546 (+250)`, `StarTokens` +25 & Sentinel Slayer +35, `DimensionFragments=11 (+5)`, `CompletedCrystalKingdom=true`, `UnlockedLavaAbyss=true`, XP +180; `Daily_Boss1` claimed for +30 Stars/+150 XP. Second boss defeat after replay awarded **no** duplicate currency/achievements and Collection UI showed `Sentinel Defeats: 1`.
- **Pets + duplicates:** adopted 5 pets (rate limiter correctly dropped 2 excess requests); UI showed `Tiny Spark (x1)`, `Neon Cat (x2)`, `Cloud Cub (x1)`, `Frost Owl (x1)` with `Equipped 2/2` for Neon Cat. Spent 3/3 slots; over-slot equip rejected. Unequip/equip sequence confirmed two separate `Neon Cat` copies can fill two slots, a third equip copy was rejected (owned count 2), duplicate `Pet_NeonCat` models appeared, and final equipped set after swapping was `Pet_CloudCub, Pet_NeonCat, Pet_NeonCat`. First Companion achievement awarded `+15 Stars` (total `190`).
- **Collection UI:** showed `Lifetime Energy: 546 • Fragments: 11 • Sentinel Defeats: 1` and all 6 achievements `[UNLOCKED]` with correct star values.
- **Station prompts:** runtime check showed all 6 station prompts (`Upgrades`, `Pets`, `Museum`, `Quests`, `Leaderboard`, `Shop`) set to `ActionText = "Open"`.
- **Responsive UI (Studio Device Simulator — iPhone 17 Pro):**
  - Landscape viewport `750x381`: profile `250x74`, compact currencies row `496x32`, horizontal top-right nav rail `430x34`, dock slots `99/135/99/119x54` fully visible; modal fit within viewport.
  - Portrait viewport `401x778`: profile `290x82`, compact currency pills 3×`121x30` at y=136, vertical left nav rail `118x198`, dock slots `78/107/78/96x54` all within `377x70` dock; `ProgressionModal` `377x410` with mission rows fitting and no overflow.
- **Desktop viewport `1452x850/810`:** full-size profile `290x82`, currency pills `496x36`, left rail `134x226`, dock `470x70`; modal `560x410`.
- **DataService fallback save path:** in a local Studio server context, loaded the in-memory envelope session, called `SavePlayer` twice after changing data (both returned `true`), then stopped Play with clean `PlayerRemoving`/`BindToClose` handling and no warnings.

### Phase 4 Stage 1: Leaderboard Foundation & Persistence
- **Scope:** Stage 1 only (config, persistence/migration, progression hooks, validated read remote, local preview fallback, tests, Studio parity, docs). Stages 2–4 were not started.
- **`LeaderboardConfig.luau` (new):** single source of truth for the four approved categories and exact stat sources/directions:
  - `CrystalSpeedrun` — `BestCrystalTimeMs`, `Lower`, valid `1..86_400_000` ms, store `NRR_LB_CrystalSpeedrun_v1`
  - `SentinelVictories` — `TotalDefeats`, `Higher`, valid `1..1_000_000_000_000`, store `NRR_LB_SentinelVictories_v1`
  - `LifetimeRelicEnergy` — `LifetimeEnergy`, `Higher`, same bounds, store `NRR_LB_LifetimeRelicEnergy_v1`
  - `LifetimeCrystalFragments` — `LifetimeFragments`, `Higher`, same bounds, store `NRR_LB_LifetimeCrystalFragments_v1`
  - Traffic controls: top 25 reads, 60 s global cache/failure backoff, 0.75 s per-player request cooldown with 2/s `SecurityService` limit, 20 s periodic flush, 1 s deferred flush, 10 s minimum flush spacing, 4 writes max per flush, 512-entry pending queue cap, 5–120 s retry backoff, 8 s shutdown flush timeout. Automated ordered writes are capped at 24/min (vs. the 30 + 5 × players budget) and worst-case list reads at 4/min (vs. 5 + 2 × players).
- **`DataService.luau` (schema v3):** added `BestCrystalTimeMs` default `0`, sanitized to whole milliseconds in `0..86_400_000` (24 h), reconciled into old saves (legacy saves migrate with PB `0`), synced in `SyncProgression`, and mirrored to the `BestCrystalTimeMs` player attribute.
- **Lease/writability hardening in `DataService.luau`:** reads and validates the exact `LeaseExpiresAt` returned in the acquired `UpdateAsync` envelope (finite, positive number) and in each renewal response; session metadata stores that exact deadline rather than adding `os.time() + LEASE_DURATION_SECONDS` after the round trip, so local writability never outlives the cloud lease. A malformed/non-finite acquired expiry leaves the session read-only/blocked (error status), and an invalid renewal expiry never extends the local lease. `DataService.IsWritable(player)` requires a live player, an unblocked/non-leaving session, and `LeaseExpiresAt > os.time()`. Ranked submissions and live server rankings never trust read-only, blocked, leaving, or expired sessions. `DataService.OnPlayerFinalized(userId, status)` notifies listeners (`ok`, `error`, `conflict`, `blocked`, `replaced`) after each leave or shutdown final save, without requiring the `Player` object.
- **`LeaderboardService.luau` (new):** mirrors server-authoritative `DataService` stats into per-category `OrderedDataStore`s; clients never submit stats.
  - Monotonic `UpdateAsync` transform keeps the maximum for higher-is-better boards and minimum for the speedrun board, so stale, duplicate, delayed, or concurrent cross-server updates cannot regress a record.
  - Coalescing pending queue (strictly better values only), exponential backoff on failed writes, batched flushes with `MinFlushSpacingSeconds`, deferred retry scheduling, bounded shutdown flush in `BindToClose` (bypasses spacing within its timeout), queue-full protection, and flush-time `DataService.IsWritable` checks that still discard queued entries from sessions that become read-only/blocked/expired. Already-authorized values are **not** dropped on `PlayerRemoving`: they enter `AwaitingFinalSave`, and `DataService.OnPlayerFinalized` either marks them `Finalized` on `"ok"` (allowing flush without a `Player` object) or discards them on `"error"`/`"conflict"`/`"blocked"`/`"replaced"` (a later live session coalescing over an earlier finalized value falls back to that durable floor if its own final save fails). `BindToClose` marks all live entries `AwaitingFinalSave` and waits for DataService's shutdown final-save outcomes before draining; `PlayerRemoving` still clears request cooldown state.
  - Global reads use one `GetSortedAsync` page (top 25), single-flight concurrent reads, 60 s cache, failure backoff, stale-cache fallback, malformed-row filtering, and bounded worker name resolution with cache/fallback (`Explorer #<last4>`). Public entries redact `UserId`; personal summary only reports global rank when checked against the fetched top-N (`GlobalChecked`), never a false rank beyond top-N or in server scope.
  - Validated `RequestLeaderboard` remote (`categoryId`, `scope = "global" | "server"`), per-player cooldown + `SecurityService` rate limit, per-player cleanup on `PlayerRemoving`, and `LeaderboardData` response. Server scope computes live rankings from writable sessions only and returns no global claim.
  - Unpublished local places (`GameId == 0`) use an in-memory preview store with the same validation/ordering, bypassing production write spacing; preview reads drain queued local updates immediately.
- **`RemoteNames.luau`:** registered `RequestLeaderboard` and `LeaderboardData`.
- **`Bootstrap.server.luau`:** initializes `LeaderboardService` after `DataService`; single `DataService.OnPlayerLoaded` backfill hook and single `CurrencyService.OnProgress` hook (achievements + leaderboard sync) avoid duplicate subscriptions. Multiple progress events from one action (e.g., Guardian victory rewards) are deduplicated/coalesced by the service.

---

### Phase 4 Stage 1 Verification Results (Local Unpublished Studio)
- **Standalone Luau CLI tests (68/68 passed):**
  - Preview mode: **30/30** — config/category sources, monotonic higher/lower transforms, backfill/dedup, coalescing, stale/duplicate rejection, invalidation, invalid values, batching, preview full-queue drain on read, sorting/ties/top-N, no false global rank, name sanitization/fallback/cache, cache reuse, server scope writable-only, read-only rejection, queued entry discard when session loses writability before flush, queue bound, deferred flush, invalid category/scope errors, plus leave/final-save cases: leave before first flush retained then flushed after `"ok"`, failed final save discards and never publishes, leave during deferred flush, finalization before `PlayerRemoving`, rejoin/backfill without duplicate queue after flushed pending submission, rejoin after failed final save backfills only saved data, leaving session cannot queue newer value, and failed later session falls back to earlier durable finalized value.
  - Cloud/fake-DataStore mode: **14/14** — published store open failure, monotonic max/min against stale store values, duplicate event dedup, failed write backoff/retry, coalescing during an in-flight write, sorted/filtered/tie top-N, offline name fallback caching, single-flight concurrent reads, stale-cache fallback, error + failure backoff, unavailable store pending writes, leave while a flush is pending (in-flight write completes, remaining entries wait for final save then flush without a `Player`), and post-leave finalized retry with backoff and queue cleanup.
  - Write spacing/shutdown: **4/4** — max writes per flush, 10 s spacing with deferred reschedule, paced batch drain, shutdown waits for final-save outcomes then bypasses spacing and drains finalized writes, and shutdown discards pending entries whose final save fails.
  - Remote handler: **8/8** — valid request delivery, malformed input rejection before rate limiting, per-player cooldown, independent players, cooldown expiry + SecurityService denial without consuming cooldown, server scope, cooldown cleanup on `PlayerRemoving`, and `PlayerRemoving` retains the queued update until final save succeeds, then flushes without a `Player`.
  - `DataService`: **12/12** — legacy v2 save migration to v3 with PB `0` + attributes/sync, fractional/negative PB reconciliation, PB persistence through coalesced save path, foreign active lease read-only block, expired lease claim + PB save, lease loss while online blocks saves/writability, leaving releases lease/blocks writability/flushes final PB, unknown player never writable, delayed DataStore acquisition keeps exact envelope expiry in metadata (no local extension), normal save renews lease with exact `UpdateAsync` expiry, acquisition resolving after actual expiry is not writable, and invalid acquired `LeaseExpiresAt` blocks session read-only without a local lease.
- **Compile check:** all **29/29** `src/**/*.luau` files compile with `luau-compile`; all **29/29** Studio script sources load via `loadstring` in Studio Edit mode — **0 errors**.
- **Source parity:** saved `Place1.rbxl` (29 scripts) matches `src/` **29/29 exact bytes** (re-verified in Studio Edit mode after stopping Playtest).
- **Live local Studio Playtest (unpublished `GameId == 0`, preview mode):**
  - Startup logs: `[DataService] Local unpublished Studio place — using in-memory session storage...`, `[LeaderboardService] Local unpublished Studio place — leaderboard writes use in-memory preview data.`, `[NeonRelicRun] Server Phase 4 Stage 1 initialized cleanly.`, `[NeonRelicRun] Client Phase 3 initialized cleanly.` — zero runtime errors/warnings.
  - `RequestProgressSync` / `SyncProgression` returned `DataVersion = 3`, `BestCrystalTimeMs = 0`, `LifetimeEnergy = 0`; PB attribute present.
  - `RequestLeaderboard("LifetimeRelicEnergy", "global")` returned `Ok = true`, `Source = "preview"`, `Writable = true`, `GlobalChecked = true`, `InGlobalTop = false`, empty entries; malformed category request was ignored with no response.
  - Collected two Relic Energy orbs through normal `CollectibleService` proximity (not direct currency calls): `RelicEnergy = 20`, `XP = 16`; global board showed self `Value = 20`, `Rank = 1`; after cooldown wait, server board showed `Source = "server"`, self `Rank = 1`; snapshot showed `LifetimeEnergy = 20`.
  - Collected a Crystal Fragment: `DimensionFragments = 1`, `RelicEnergy = 45`; global boards returned self `LifetimeRelicEnergy = 45` rank 1 and `LifetimeCrystalFragments = 1` rank 1, confirming multi-category progression sync, preview write/read, and remote responses. An immediate follow-up request within 0.75 s was dropped by the cooldown as designed.

### Verification Limits / Follow-ups
- **Cloud DataStore persistence** cannot be exercised in this unpublished local place (`GameId == 0`); local playtests use the in-memory envelope/lease fallback. The local fallback save path was exercised directly in Studio (`SavePlayer` true on repeated saves, clean `PlayerRemoving`/`BindToClose` shutdown with no warnings) and the cloud `GetAsync`/`UpdateAsync` wrappers compile cleanly. Publish only with explicit owner approval, then verify `GetAsync`/`UpdateAsync` across rejoin and server restart and test active-session lease conflicts.
- **Physical mid-air Glide flight** could not be automated in Studio command context (VirtualInputManager `SendKeyEvent` requires RobloxScript capability). The client `InputAction` (`Glide`) was verified live with `KeyboardSpace`, `GamepadA`, and `TouchGlideButton` bound to `MainHUD.AbilityDock.GlideSlot`; HUD states and server attribute unlock were verified. Perform a manual Space/Gamepad A/mobile hold-glide flight check in the next live playtest.
- **Real UTC midnight rollover** was not waited out in real time; `EnsureDaily` and the 30s rollover loop were verified by code inspection and compile/runtime startup; a debug-session rollover check was not possible because Studio command-bar `require` creates a fresh module context outside the running server session.
- **Phase 4 Stage 1 cloud OrderedDataStore verification is pending explicit publish approval.** The local unpublished place uses the preview memory store, so real cross-server `UpdateAsync` races, production OrderedDataStore tie ordering/quotas, and `GetSortedAsync` behavior against live Roblox cloud data were not exercised. Standalone cloud-mode tests cover the wrapper logic with fake stores only.
- **BestCrystalTimeMs has no gameplay writer yet:** Stage 1 only adds the persisted/synced/validated field and leaderboard category. The timed Crystal Kingdom run course, prompt-arms-start timing, invalid-run rules, and PB recording belong to Stage 2 and were not started.
- **Preview leaderboard data is in-memory only:** unpublished Studio preview values reset when the server session/playtest ends.

---

## Next Milestone: Phase 4 — Multiplayer & Social (Stages 2–4 Not Started)
- Stage 1 (complete on `phase4-stage1`, awaiting review): leaderboard config/persistence foundation, scope-aware reads, preview fallback, tests/docs.
- Stage 2 (not started): Crystal Kingdom time-trial run course/scope, prompt-arms-start timing, invalid-run handling, PB recording, and `RECORDS` UI/nav (separate approval before starting).
- Later stages (not started): group exploration & shared Guardian encounters, optional party support (`Player.PartyId` / `SocialService`).
- Cloud publish + live `OrderedDataStore` verification (requires separate explicit publish approval).

## Phase 4 Stage 1 Handoff State
- `phase4-stage1` was created from `phase3-recovery`; `phase3-recovery` and PR #1 are unchanged, unmerged, and untouched. `main` remains at the Phase 2 commit.
- Review corrections on `phase4-stage1`: pending leaderboard submissions now survive `PlayerRemoving` until DataService's final save outcome and flush without a `Player` only on success; `DataService` uses the validated exact `LeaseExpiresAt` from the acquired/renewed envelope instead of extending the lease locally. Standalone tests now **68/68**; Studio compile **29/29**; `src/` ↔ `Place1.rbxl` parity **29/29**.
- No publish, merge, branch deletion, or force-push was performed. No map/Workspace geometry was edited; `Place1.rbxl` changes are script sync only.
- `src/` contains 29 mirrored Luau files matching `Place1.rbxl` 29/29 byte-for-byte; no credentials, temp tests, or generated artifacts are tracked in the repo.
- **Not published to Roblox.** Remaining live checks: published-server cloud DataStore save/load and session-lease conflict test, live cloud OrderedDataStore behavior, manual keyboard/gamepad/touch mid-air Glide, real UTC midnight rollover, and Stage 2+ work.
