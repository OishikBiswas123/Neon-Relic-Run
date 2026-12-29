# Neon Relic Run: The Lost Dimensions — Game Architecture

This document defines the modular architecture for **Neon Relic Run: The Lost Dimensions**. All gameplay-critical state (currencies, unlocks, progression, portal transitions, collectibles, pets, purchases) is **server-authoritative**.

---

## 1. DataModel Hierarchy

```text
ReplicatedStorage
├── Shared                  # Shared types, utility helpers, math/easing, remote name registry
├── Configurations          # Static data modules (single source of truth)
│   ├── ThemeConfig         # Neon Futuristic UI & lighting palette
│   ├── DimensionsConfig    # 6 dimensions, unlock requirements, portal placement, colors
│   ├── GameConfig          # Movement, ability curves, currencies, rarities
│   ├── PetsConfig          # 14 companions, rarities, adoption cost, 3 equip slots
│   ├── UpgradesConfig      # 5 ability upgrades, costs, per-level values
│   ├── MissionsConfig      # Daily mission tracks/goals + permanent achievements
│   └── LeaderboardConfig   # 4 leaderboard categories, stat sources/directions, bounds, store names, traffic caps
├── Remotes                 # Created/validated by server bootstrap on startup
└── Assets                  # Prefabs, VFX templates, pet/crystal models (Phase 2+)

ServerScriptService
├── Bootstrap               # Single entry point that initializes services in dependency order
└── ServerSystems
    ├── SecurityService     # Rate limiting, sanity checks, server-authoritative validation
    ├── DataService         # UserId-keyed DataStore persistence (schema v3): UpdateAsync envelopes, 180 s session leases/version checks, exact validated expiry, atomic ownership/expiry rejection, retries, validation, coalesced saves, autosave, UTC daily reset, IsWritable guard, OnPlayerFinalized lifecycle, memory fallback
    ├── LeaderboardService  # Server-authoritative OrderedDataStore projections: monotonic writes, Live/AwaitingFinalSave/Finalized queue authorization, confirmed cache, bounded queue/backoff, cached top-N global reads, live server rankings, validated read remote, preview fallback
    ├── TimeTrialService    # Server-authoritative time-trial system: state machine (Idle→Armed→Running→Completed/Cancelled), start gate with ProximityPrompt arming, server-authoritative timer via os.clock(), 3 checkpoints with 3D bounds validation (halfWidth=6, halfHeight=13) and forward-direction crossing check, finish gate requiring all 3 checkpoints completed, personal-best persistence via DataService.SavePlayer with safe rollback on failed/uncertain save, leaderboard submission via LeaderboardService.SyncFromData only after confirmed save, IsWritable guard for read-only/blocked/expired sessions
    ├── PlayerService       # Player loading, spawn/respawn, attribute seeding, checkpoint & void safety
    ├── CurrencyService     # Relic Energy, Star Tokens, Dimension Fragments, XP/Level-Up, daily progress tracking
    ├── PortalService       # Server-validated dimension portal entry/return + "Open" station prompts
    ├── AbilityService      # Server validation/cooldown tracking for Dash
    ├── UpgradeService      # Server-authoritative ability upgrade purchases & attribute application
    ├── PetService          # Adoption, inventory, duplicate-aware equip slots, following 3D models
    ├── MissionService      # UTC daily missions, claims, 30s rollover loop, achievements
    ├── CheckpointService   # Checkpoint saving & respawn positions
    ├── ObstacleService     # Disappearing tiles, moving platforms, rotating beams
    ├── CollectibleService  # Per-player collectibles, anti-duplicate claiming, daily progress increments
    └── GuardianService     # Boss encounters, telegraphed attacks, once-per-session victory rewards

StarterPlayer
└── StarterPlayerScripts
    ├── ClientBootstrap     # Single client entry point; connects remotes & requests initial snapshot
    └── ClientControllers
        ├── MovementController        # Double jump, dash, cross-platform Energy Glide, VFX
        ├── HUDController             # Responsive MainHUD, ability slots, cooldowns, toasts, transitions, Records button + BindRecordsCallback
        ├── ProgressionUIController   # Upgrades / Pets / Missions / Collection / Worlds modal UI
        ├── TimeTrialController       # Client UI: start prompt interaction, timer HUD, checkpoint indicators, finish overlay, Records panel with personal best/last run/global leaderboard
        ├── WorldVFXController        # Hub Relic Core & portal VFX
        └── CollectibleVFXController  # Per-player collectible hiding & pickup VFX

StarterGui
└── MainHUD                 # Responsive Neon Futuristic HUD (mobile, tablet, desktop)

Workspace
├── Hub                     # THE NEON SANCTUARY (Central Floating Island)
│   ├── Island              # Main floating deck, architecture, bridges, trims
│   ├── RelicCore           # Central animated energy monument
│   ├── FloatingPlatforms   # Orbiting decorative & parkour warm-up platforms
│   ├── Stations            # Upgrade, Pets, Museum, Quests, Leaderboard, Shop, Events
│   └── SpawnLocation       # Sanctuary arrival pad
├── Portals                 # 6 Dimension Portals (1 unlocked: Crystal Kingdom; 5 locked)
├── Dimensions              # Phase 2+ playable world folders (Crystal Kingdom first)
├── Collectibles            # Server-spawned Relic Fragments & Dimension Shards (Phase 2+)
├── Obstacles               # Reusable obstacle course modules (Phase 2+)
└── Guardians               # Dimension boss arenas & models (Phase 2+)
```

---

## 2. Design Principles

1. **Single Source of Truth**: Colors, ability stats, unlock thresholds, and dimension metadata live exclusively in `ReplicatedStorage/Configurations`.
2. **Server Authority**: Clients request actions (e.g., `RequestDash`, `RequestPortalEnter`). Server validates cooldowns, unlock state, distance from portal, and rate limits. Clients never award currency, XP, pets, or unlocks.
3. **Mobile-First Controls**: Every ability button in `MainHUD` works on touchscreens, tablets, and desktops (keyboard + on-screen button / cross-platform Input Action System). UI uses responsive reflow with relative Scale/Offset sizing instead of global `UIScale` shrinking, so phone landscape, phone portrait, tablet, and desktop remain readable and tappable.
4. **Reusable World Architecture**: Phase 2 builds **Crystal Kingdom** completely first as the vertical slice. Dimensions 2–6 reuse the same checkpoint, collectible, obstacle, portal, and guardian framework with unique geometry, lighting, audio, and hazards.
5. **No Unverified Assets**: Procedural geometry, Neon materials, beams, highlights, and particles are used for Phase 1 so there are zero broken/unverified asset IDs. Forge 3D/GUI assets can be generated & published via Roblox personal connections once approved.
6. **Zero Pay-to-Win**: Monetization stays strictly cosmetic/convenience and disabled behind configuration flags until explicit testing.

---

## 3. Phase 1 Milestone Scope

- **The Neon Sanctuary** built directly in `Workspace.Hub` with atmospheric dark lighting (`#05060B`–`#0B0E18`), glowing cyan/blue/purple/pink trims, central animated Relic Core, floating islands/platforms, and particle ambiance.
- **6 Dimensional Portals** arranged around the Sanctuary:
  - **Crystal Kingdom** — Unlocked, glowing cyan/blue vortex, interactive entry & transition test destination (Sanctuary arrival overlook / Crystal Kingdom Preview Gate until Phase 2 map is built).
  - **Lava Abyss, Skyfall Islands, Cyberpunk City, Shadow Temple, Frozen Galaxy** — Clearly marked locked portals showing their unlock requirement.
- **Sanctuary Station Pads** clearly placed & labeled for future systems: Upgrade Station, Pet Station, Relic Museum, Daily Quest Board, Leaderboard, Shop, Event Area.
- **Responsive Movement**: Double Jump + Dash (with cooldowns, VFX trail/burst, keyboard + mobile button bindings) + Hub fall-safety respawn.
- **Polished `MainHUD`**: Top-left level/XP bar, top-right currencies (Relic Energy, Star Tokens, Dimension Fragments), bottom ability bar (Double Jump, Dash, plus locked future ability slots), side menu icon rail (Missions, Map, Pets, Collection), clean toast notification system.

---

## 4. Phase 4 Stage 1 — Leaderboard & Persistence Architecture

### Authority and data flow
- `DataService` remains the sole authority for player progression and the only writer of `NRR_Player_<UserId>` records.
- `LeaderboardService` is a one-way, monotonic projection of server-owned `DataService` stats into per-category `OrderedDataStore`s. Clients never submit scores; `RequestLeaderboard(categoryId, scope)` only reads.
- `Bootstrap` creates/validates all remotes, initializes `DataService` before `LeaderboardService`, and installs one `DataService.OnPlayerLoaded` backfill hook plus one `CurrencyService.OnProgress` hook (achievements + leaderboard sync). Duplicate/multi-event progress bursts are deduplicated and coalesced by `LeaderboardService`.
- Unpublished local Studio places (`GameId == 0`) use in-memory fallback stores for both player data and leaderboards, preserving the same envelope/validation/monotonic logic.

### `DataService` schema v3 and lease protocol
- Store: `NeonRelicRun_PlayerData_v1`, key `NRR_Player_<UserId>` (RTBF-friendly). Envelope format `NRR_Envelope_v1` contains `Format`, `Data`, `LeaseOwner`, `LeaseExpiresAt`, `SaveVersion`, and `UpdatedAt`.
- Schema v3 adds `BestCrystalTimeMs` (whole milliseconds, `0..86_400_000`, default `0`). Legacy v2 saves are reconciled and migrated on load with PB `0`; the field is included in `SyncProgression` and mirrored as the `BestCrystalTimeMs` player attribute.
- **Lease acquisition:** `claimLease` runs inside `UpdateAsync`. A foreign lease is treated as an active conflict only when its `LeaseExpiresAt` is a valid finite positive timestamp still in the future; expired or malformed foreign leases are claimable. A conflicting candidate retries 6 times at 0.6 s intervals, then loads a read-only snapshot with saves blocked.
- **Lease duration:** 180 s. Acquisition and renewal take `LeaseExpiresAt` from the envelope actually returned by `UpdateAsync`; local metadata never adds round-trip time after the fact. A malformed acquired expiry blocks the session read-only, and an invalid renewal expiry never extends local writability.
- **Atomic save/release rules:** `persistSnapshot` (normal save, final save, lease release) re-validates inside `UpdateAsync`: the envelope is present, `LeaseOwner == SessionId`, cloud `SaveVersion >= local SaveVersion`, and cloud `LeaseExpiresAt` is a valid finite timestamp with `LeaseExpiresAt > os.time()`. An expired session can never save, renew, or release a lease, even if no new owner has claimed it. A save committed before expiry remains a valid renewal with its exact returned deadline even if the response reaches the server after the old deadline.
- **Writability guard:** `DataService.IsWritable(player)` requires a live `Player.Parent`, an existing unblocked/non-leaving session, and `LeaseExpiresAt > os.time()`. Leaderboard backfill, flush authorization, and live server rankings all consult it.
- **Finalization:** normal leave final saves retry at 0/1/3 s (bounded); conflicts block the session; `DataService.OnPlayerFinalized(userId, status)` reports `ok`, `error`, `conflict`, `blocked`, or `replaced` after each leave/shutdown finalization without requiring the `Player` object. `BindToClose` waits for pending final saves.

### Leaderboard categories and consistency boundary
- Categories are defined once in `LeaderboardConfig.luau`:

| Category | DataService source | Direction | OrderedDataStore |
| --- | --- | --- | --- |
| `CrystalSpeedrun` | `BestCrystalTimeMs` (`1..86_400_000` ms) | Lower (minimum) | `NRR_LB_CrystalSpeedrun_v1` |
| `SentinelVictories` | `TotalDefeats` | Higher (maximum) | `NRR_LB_SentinelVictories_v1` |
| `LifetimeRelicEnergy` | `LifetimeEnergy` | Higher (maximum) | `NRR_LB_LifetimeRelicEnergy_v1` |
| `LifetimeCrystalFragments` | `LifetimeFragments` | Higher (maximum) | `NRR_LB_LifetimeCrystalFragments_v1` |

- Ordered writes use an `UpdateAsync` transform that keeps the existing valid record when it is already better (higher-is-better maximum / speedrun minimum), so stale, duplicate, delayed, or concurrent cross-server updates never regress a record.
- **Pending authorization states:** `Live` (flushes only while `DataService.IsWritable` is true at the moment the write is about to start), `AwaitingFinalSave` (set on `PlayerRemoving` for not-yet-started writes and all live entries on `BindToClose`; never written), and `Finalized` (set by `OnPlayerFinalized("ok")`; may flush without a `Player`). On `error`/`conflict`/`blocked`/`replaced`, entries are discarded, except a prior `DurableValue` from an earlier successful final save is restored when better than the confirmed cache.
- **Consistency boundary:** a live, writable session is sufficient authorization to start one monotonic projection write. Once `OrderedDataStore:UpdateAsync` is in flight it cannot be cancelled, so it may still commit after a leave and a failed final save; the returned persisted value is recorded in the confirmed cache so a later rejoin/backfill does not enqueue a duplicate write. Entries not yet started never write on failure. The global board is therefore a monotonic projection of authorized session progress, not a strict durable-only mirror.
- **Traffic controls:** top-25 reads, 60 s global cache and failure backoff, 0.75 s per-player request cooldown plus 2/s `SecurityService` limit, 20 s periodic flush, 1 s deferred flush, 10 s minimum flush spacing, 4 writes per flush, 512-entry pending queue cap, 5–120 s exponential retry backoff, 8 s shutdown flush timeout. Automated traffic stays below Roblox server budgets (24 ordered writes/min and 4 list reads/min worst case).
- **Reads:** one `GetSortedAsync` page (top 25), single-flight concurrent reads, 60 s cache, stale-cache fallback and failure backoff, malformed-row filtering, bounded worker name lookup with cache/fallback (`Explorer #<last4>`), and public `UserId` redaction. Personal global rank is reported only when the user was found in the fetched top-N (`GlobalChecked`); server scope ranks live writable sessions only and never claims a global rank.

---

## 5. Security Model

- All RemoteEvents are created by `ServerScriptService/Bootstrap` inside `ReplicatedStorage/Remotes`.
- Every server handler validates:
  - Argument types & bounds
  - Per-player rate limit (`SecurityService`)
  - Proximity to interactive objects (portals, stations)
  - Unlock eligibility from server-owned player state
- DataStore keys use `NRR_Player_<UserId>` for automated RTBF compliance. Each record is stored in an `NRR_Envelope_v1` wrapper with a per-session lease, expiry, and save version; writes use `UpdateAsync` and are rejected atomically if the lease owner/version no longer matches or the stored lease is invalid or expired, preventing cross-server concurrent sessions or stale expired sessions from overwriting newer progress. Lease claims treat a foreign lease as active only when its expiry is valid and still in the future. The wrapper also provides retry loops, value validation/reconciliation against `ReplicatedStorage.Configurations`, serialized/coalesced same-server saves, load-failure save blocking, autosave, bounded final-save retries, and `BindToClose` waiting for pending saves. Legacy raw saves are migrated on first claim. Unpublished local Studio places use an explicit in-memory fallback because cloud DataStores require a published place.
- Clients only receive deep-copied progression snapshots; all currency, XP, upgrades, pet adoption/equip, missions, and boss rewards are server-authoritative and synchronized after mutation.
- Leaderboards mirror server-owned `DataService` stats only; clients never submit scores. `LeaderboardService` reads values through `DataService.IsWritable` (live unblocked session with an unexpired lease), validates category/scope and rate-limits `RequestLeaderboard`, writes with monotonic `OrderedDataStore:UpdateAsync` transforms that prevent regression (higher-is-better maximum / speedrun minimum), coalesces and spaces writes within Roblox server budgets, caches one-page global reads with failure backoff, redacts public `UserId`s, and never claims a global rank outside the fetched top-N. Unpublished places use an in-memory preview store instead of cloud OrderedDataStores. Pending values are retained across `PlayerRemoving` as awaiting final-save outcomes: `DataService.OnPlayerFinalized` releases them for Player-less flushing only when the departing session's final save succeeds, discards them on failure/conflict/block, and shutdown holds live entries until final-save outcomes arrive before draining within its timeout. Authorization to start a write is checked immediately before that write: a live writable session may start a monotonic projection write, while entries awaiting finalization never write on failure. An `OrderedDataStore:UpdateAsync` already in flight cannot be cancelled, so it may still commit if the player leaves and the final save later fails; the persisted value is recorded in the confirmed cache to prevent duplicate rejoin backfill. The global board is therefore a monotonic projection of authorized session progress, not a strict durable-only mirror.
- `DataService` lease deadlines come from the validated `LeaseExpiresAt` inside the `UpdateAsync` acquisition/renewal envelope (finite positive number), never from `os.time()` plus the lease duration after the network round trip; malformed acquired expiry blocks the session read-only, and `IsWritable` compares against the exact stored deadline. Save and release transforms atomically verify inside `UpdateAsync` that the cloud envelope still names this session, its `SaveVersion` is not behind local state, and its stored `LeaseExpiresAt` is valid and still in the future. An expired session can never save, renew, or release even if no new owner has claimed the lease; a new session claiming after expiry wins, an active renewed lease blocks competing claims, and a save committed before expiry retains its exact renewed deadline even if the response arrives after the old deadline.
- `DataService` schema v3 persists `BestCrystalTimeMs` (personal best, 0 until a valid run, capped at 24 h) and migrates legacy saves with default `0`; the field is synced to clients and mirrored as a player attribute for future HUD/timer use.

---

## 6. Phase 4 Stage 2 — Crystal Kingdom Time Trials

### Authority and data flow
- `DataService` remains the sole authority for player progression and `BestCrystalTimeMs`.
- `TimeTrialService` is server-authoritative for all timing and validation; clients never submit times, scores, or checkpoint progress.
- `LeaderboardService` projects `BestCrystalTimeMs` into the `CrystalSpeedrun` `OrderedDataStore` (`NRR_LB_CrystalSpeedrun_v1`, Lower/better).
- `Bootstrap` initializes `TimeTrialService` after `DataService` and `LeaderboardService`; `ClientBootstrap` initializes `TimeTrialController`.

### Time-trial state machine
- States: `Idle → Armed → Running → Completed / Cancelled`
- Players approach the start gate and interact with the ProximityPrompt to arm a run (`Armed` state).
- The timer starts only on a valid forward crossing of the start gate plane.
- Players must pass all 3 checkpoints in order via forward plane-crossing validation.
- The finish gate accepts only valid runs (all 3 checkpoints completed + valid forward crossing).
- Personal-best is updated only when a faster valid run is achieved; never overwritten with a slower time.

### Checkpoint validation
- Each checkpoint is a server-authoritative 3D trigger volume with `halfWidth = 6`, `halfHeight = 13`.
- A valid entry crosses the entry plane (2 studs forward of checkpoint center) in the forward direction.
- The interpolated crossing point must satisfy both horizontal (`|offsetRight| ≤ 6`) and vertical (`|offsetUp| ≤ 13`) bounds.
- Skipping a checkpoint (entering a later one out of order) cancels the run.
- Entering an already-completed checkpoint is ignored.

### Finish validation
- Requires state `Running` and all 3 checkpoints completed.
- Requires valid forward plane crossing within gate width/height bounds.
- Final time computed as `os.clock() - startTime`, clamped to `1..86_400_000` ms.

### Personal-best persistence
- `BestCrystalTimeMs` (schema v3 field, default 0, capped at 86,400,000 ms / 24 h).
- Server mutates `BestCrystalTimeMs`, calls `DataService.SavePlayer`; on success calls `DataService.SyncClient` + `LeaderboardService.SyncFromData`; on failure rolls back in-memory value.
- Leaderboard submission only occurs after a confirmed successful save (`IsWritable` check).
- Read-only/blocked/expired-lease sessions cannot submit ranked results.

### Timing
- Server-authoritative using `os.clock()` (monotonic).
- Movement validation uses time-aware threshold: `maxDelta = (120 + 25) * min(elapsedSinceLastSample, 0.5)` studs.
- Implausible movement cancels the trial without resetting the baseline.

### Remotes
- `RequestStartTrial` (C→S): client requests to arm a trial; server validates proximity, rate limit, session state.
- `TrialState` (S→C): server pushes run state, elapsed time, checkpoint progress, final result.

### Remotes (`RemoteNames.luau`)
- `RequestStartTrial` — client requests to arm a time-trial run
- `TrialState` — server pushes trial state, elapsed time, checkpoint progress, final result

### Client Records panel
- `TimeTrialController.OnTrialState` auto-opens the Records panel 1 s after `Completed` via `TimeTrialController.ShowRecordsPanel(true)`.
- `ShowRecordsPanel(true)` renders a loading state, connects `LeaderboardData` before firing `RequestLeaderboard("CrystalSpeedrun", "global")`, bumps a generation counter so stale responses are discarded, reads personal best from the `BestCrystalTimeMs` attribute, and displays last run plus up to 10 global entries.
- `TimeTrialService.pushTrialState` sends `ElapsedMs` only while `Running` (live elapsed) and on `Completed` (`lastRunMs`), keeping the Completed timer frozen.

### Local verification (2026-12-29)
- Studio Edit `loadstring` compile **31/31**; normalized `src/` ↔ Studio/`Place1.rbxl` parity **31/31** (UTF-8, LF line endings, BOM stripped).
- Unpublished Play-mode audit (`GameId == 0`, in-memory preview fallback) verified clean startup, double-jump/dash HUD clicks, 6-button side rail layout, `WalkSpeedStat` live sync, and a scripted anchored start→checkpoints→finish trial run with PB `6234 ms`, frozen `0:06.23` Completed timer, and auto-opened Records panel populated from the preview leaderboard.
- Cloud `DataStore`/`OrderedDataStore` persistence, cross-server behavior, and an unscripted human parkour run remain private published-place checks. Details and remaining notes are in `DEVELOPMENT_STATUS.md`.

### Skybox & Horizon (Visual Polish)
- **Root cause of flat-blue void below horizon:** All 6 `Sky` skybox faces used invalid asset IDs (`rbxassetid://156455871-156455876`) that did not render, plus `SkyboxDn` had no stars.
- **Fix:** All 6 skybox faces replaced with valid Roblox starry textures (`rbxassetid://142770311` Bk, `142770312` Dn, `142770313` Ft, `142770314` Lf, `142770315` Rt, `142770316` Up). `SkyboxDn` renders stars below the horizon — no more dark void.
- **Atmosphere/Fog brightened:** Density 0.08→0.15, Haze 0.5→0.8, FogColor RGB(5,5,15)→RGB(20,25,45), FogEnd 900→1000, Brightness 3.0→3.5, Ambient RGB(30,40,80)→RGB(40,50,90), OutdoorAmbient RGB(40,55,100)→RGB(50,65,120).
- **Visible stars:** 60 Neon star parts above horizon, 8 blue nebula clouds above (Y=50-200), 8 blue nebula clouds below horizon (Y=-150 to -30) — blue/cyan clouds in both up and down directions.
- **StarfieldOverlay in StarterGui:** 100 stars + 14 clouds (guaranteed visible in Play mode).
- Floating-island design fully preserved — **no ground, floor, or surface added underneath the island.**
- Verified in Studio Edit mode; source-to-Place1.rbxl parity maintained; no gameplay/layout changes.
