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
        ├── HUDController             # Responsive MainHUD layout owner: computes all HUD/overlay/panel zones from usable viewport, builds profile/nav/currency/ability dock/Boss/Toast, exports GetHUDLayout/GetPanelBounds/BindLayoutChanged, ability slots, cooldowns, transitions, Records button + BindRecordsCallback
        ├── ProgressionUIController   # Upgrades / Pets / Missions / Collection / Worlds modal UI; sizes ProgressionModal/InfoModal from shared panel bounds and subscribes to layout changes
        ├── TimeTrialController       # Client UI: start prompt interaction, timer HUD, checkpoint indicators, finish overlay, Records panel with personal best/last run/global leaderboard; consumes shared overlay/panel bounds and subscribes to layout changes
        ├── WorldVFXController        # Hub Relic Core & portal VFX
        └── CollectibleVFXController  # Per-player collectible hiding & pickup VFX

StarterGui
├── MainHUD                 # Responsive Neon Futuristic HUD (mobile, tablet, desktop)
└── StarfieldOverlay        # 100 screen-space background stars (cloud labels removed in visual overhaul)

Workspace
├── Hub                     # THE NEON SANCTUARY (Central Floating Island)
│   ├── Island              # Main floating deck, architecture, bridges, trims
│   ├── HubExpansion        # Outer deck ring (radius 134), seam/neon rings, railing, collision boundary, lamps
│   ├── RelicCore           # Central animated energy monument
│   ├── FloatingPlatforms   # Orbiting decorative & parkour warm-up platforms
│   ├── Stations            # Upgrade, Pets, Museum, Quests, Leaderboard, Shop, Events
│   └── SanctuarySpawn      # Sanctuary arrival pad (SpawnLocation)
├── SkyDecor                # 240 Neon hero stars (136 below horizon, 104 above)
├── AtmosphereClouds        # 32 particle cloud emitters around the horizon & under the hub (soft puffs)
├── DustMotes               # 10 drifting sparkle emitters around the hub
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
3. **Mobile-First Controls**: Every ability button in `MainHUD` works on touchscreens, tablets, and desktops (keyboard + on-screen button / cross-platform Input Action System). One shared HUD layout engine (`HUDController.computeHUDLayout`) derives every major HUD zone and modal/overlay rect from the actual usable viewport using explicit min/max widths, edge margins, aspect/orientation modes, `UDim2` offsets, anchors, and `UIListLayout`/`UIGridLayout`/constraints — never per-device names/coordinates and never global `UIScale` shrinking — so phone landscape, phone portrait, tablet, and desktop remain readable and tappable.
4. **Reusable World Architecture**: Phase 2 builds **Crystal Kingdom** completely first as the vertical slice. Dimensions 2–6 reuse the same checkpoint, collectible, obstacle, portal, and guardian framework with unique geometry, lighting, audio, and hazards.
5. **No Unverified Assets**: Procedural geometry, Neon materials, beams, highlights, and particles are used for Phase 1 so there are zero broken/unverified asset IDs. Forge 3D/GUI assets can be generated & published via Roblox personal connections once approved.
6. **Zero Pay-to-Win**: Monetization stays strictly cosmetic/convenience and disabled behind configuration flags until explicit testing.

---

## 3. Phase 1 Milestone Scope

- **The Neon Sanctuary** built directly in `Workspace.Hub` with bright cool-blue night lighting (`Brightness=2.2`, `ExposureCompensation=0.25`, `Ambient=(128,143,173)`, `OutdoorAmbient=(184,199,230)`, gentle `Atmosphere`, soft `Bloom` `0.14/16/1.35`), matte blue-slate deck surfaces, muted cyan/violet/pink neon trims, the central animated Relic Core, a 360° starfield with soft particle clouds and dust, expanded outer deck with railing, lamp posts and a collision boundary, floating islands/platforms, and particle ambiance.
- **6 Dimensional Portals** arranged around the Sanctuary:
  - **Crystal Kingdom** — Unlocked, glowing cyan/blue vortex, interactive entry & transition test destination (Sanctuary arrival overlook / Crystal Kingdom Preview Gate until Phase 2 map is built).
  - **Lava Abyss, Skyfall Islands, Cyberpunk City, Shadow Temple, Frozen Galaxy** — Clearly marked locked portals showing their unlock requirement.
- **Sanctuary Station Pads** clearly placed & labeled for future systems: Upgrade Station, Pet Station, Relic Museum, Daily Quest Board, Leaderboard, Shop, Event Area.
- **Responsive Movement**: Double Jump + Dash (with cooldowns, VFX trail/burst, keyboard + mobile button bindings) + Hub fall-safety respawn.
- **Polished `MainHUD`**: Top-left profile/level/XP card with embedded location chip, dedicated top navigation band (Worlds, Upgrades, Missions, Pets, Collection, Records; horizontal row on wide layouts / 3×2 grid on narrow portrait), compact top-right currency cluster (Relic Energy, Star Tokens, Dimension Fragments), reachable bottom ability dock (Double Jump, Dash, Magnet, Glide; bottom-right on mobile/tablet, bottom-center on desktop), and shared-slot toast/boss/trial overlays.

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

### Responsive overlay layout (2026-12-31)
- **Why shared layout:** Guardian arena center `(0, 28, -726)` radius 52 covers the trial finish gate `(0, 28, -700)`, so BossHealthBar, TimeTrialHUD and Notify toasts can all be visible simultaneously. Placing them independently caused collisions on compact/short viewports.
- **Single source of truth:** `HUDController.computeOverlayLayout(w, h)` / exported `GetOverlayLayout()` returns `Toast`, `Boss`, `Trial` rects plus `Compact`, `ShortLandscape`, `TopStackBottom`, `DockTop`, `TrialCompact`. Viewport size prefers `ScreenGui.AbsoluteSize` (>=240) with `Camera.ViewportSize` fallback; layout refreshes on both `Camera.ViewportSize` and `ScreenGui.AbsoluteSize` changes. `TimeTrialController.applyTrialHudLayout()` consumes these rects and applies full/compact/ultra-compact internal label/close-button layouts.
- **Modes:** short landscape (`h < 520`, `w > h`) puts toast top-right under horizontal nav and boss/trial in left/right columns between top stack and ability dock with height-adaptive compact trial HUD; compact portrait/tablet (`w < 1040`) stacks toast → boss → trial below the top stack, using the column right of the 118px vertical side rail when `w < 716`; desktop (`w >= 1040`) uses toast Y=62, boss Y=114 h=62, trial Y=184 h=140. Ability dock geometry is unchanged and remains unobstructed.
- **Verified (unpublished Studio Play, no screenshots):** live simultaneous TrialState/BossState/Notify fired across 11 `StudioDeviceSimulatorService` device/orientation configs (`iphone_7`, `samsung_galaxy_a06`, `iphone_17_pro`, `Test_750x381`, `ipad_9th_generation` portrait/landscape, `average_windows`, `hd_1080`): zero overlay pairwise overlaps, zero overlaps with ProfileCard/Currencies/SideRail/AbilityDock, zero out-of-bounds rects, zero Toast/Boss/Trial child overflows. Trial close click hides HUD; double jump, dash and glide inputs verified live (gamepad ButtonX/ButtonA configured/code-inspected only — no gamepad connected in Studio). Compile 31/31, normalized `src/` ↔ Studio/`Place1.rbxl` parity 31/31; custom simulator device removed and settings restored. Physical safe-area/notch behavior remains untested in Studio.

### Shared responsive HUD layout system (2027-01-01, supersedes the overlay-only layout above)

- **Single layout owner:** `HUDController.computeHUDLayout(w, h)` returns one `HUDLayout` with `Mode`, `Compact`, `ShortLandscape`, `TwoColumn`, `Edge`, `Safe`, `Profile`, `Nav`, `Currency`, `Dock`, `Panel`, `Toast`, `Boss`, `Trial`, `TrialCompact`, `OverlayTop`, `OverlayBottom`, `TopBandBottom`, `TopStackBottom`, `DockTop`. Public API: `GetHUDLayout()`, `GetPanelBounds()`, `BindLayoutChanged(cb)` (returns an unsubscribe), plus `GetOverlayLayout()` retained as a compatibility accessor returning the same full layout. `TimeTrialController`, `ProgressionUIController`, and `ClientBootstrap` consume these exports; no device names or device-specific coordinates exist in layout code.
- **Viewport and reflow:** usable size prefers `ScreenGui.AbsoluteSize` when at least 240×240, falling back to `Camera.ViewportSize` (min 240). `HUDController` relayouts on `ScreenGui.AbsoluteSize` changes and on camera `ViewportSize` changes through one cleanup-safe camera connection, rebinding when `CurrentCamera` changes; it then invokes `layoutListeners`. Consumers subscribe once via `BindLayoutChanged` and keep at most one fallback camera connection; rotation/resize recalculates without duplicate connections.
- **Modes and primitives:** `desktop` (`w >= 960 and h >= 520`), `portraitNarrow` (non-desktop, `h > w`, `w < 560`), otherwise `compactWide`; `short` when `h < 520`. Edge padding is 16 px desktop, 8 px short landscape, 10 px narrow portrait, 12 px other compact; bottom padding 14/8/10 px. Regions are positioned/sized with `UDim2` offsets derived from computed rects, anchors for centering/pinning, strokes/corners, `UIListLayout` for the ability dock, and a single `UIGridLayout` on the nav container that is reconfigured between 6×1 horizontal and 3×2 grid (no `Enabled` property assumption). `TextScaled` + `UITextSizeConstraint` is limited to the profile XP value; explicit `TextSize` values are used elsewhere without global `UIScale` shrinking.
- **Regions:** upper-left profile card (location chip embedded inside the card); dedicated top navigation region with all 6 buttons accessible (`WORLDS`, `UPGRADES`, `MISSIONS`, `PETS`, `COLLECTION`, `RECORDS`); compact currency cluster at top-right (desktop 114 px full-label pills in a row; narrow portrait 3-pill vertical cluster; compactWide row switches to short labels when pill width `< 96`, label share 0.56, text 9–11 px); ability dock bottom-right on compact/mobile/tablet and bottom-center on desktop (4 slots, computed widths via `computeMobileSlots`, 50/56 px height, widths 56–108 px).
- **Overlay band:** between `TopBandBottom` and `DockTop`, desktop stacks Toast → Boss → Trial centered; compact landscape is two-column (left Boss → Toast, right height-adaptive Trial); compact portrait/tablet is a single column (Toast → Boss → Trial). Child layouts (Trial full/compact/ultra-compact, Toast fit, Boss bar/text sizing) adapt to the computed rect.
- **Panels/modals:** `ProgressionModal` and `InfoModal` size from `GetPanelBounds()` (up to 560×410, clamped ≥160, centered); `TimeTrialController.applyRecordsPanelLayout()` fits `RecordsPanel` to the shared panel bounds (up to 520×380), switches header rows to a compact spacing when height `< 350`, and keeps the leaderboard in a responsive `ScrollingFrame`. All modal close/action buttons are at least 36 px; panel typography uses explicit sizes and scroll content is bounded.
- **Safe area:** `MainHUD`, `TimeTrialHUD`, and `TimeTrialRecords` set `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets` inside `pcall`; edge-margin fallback padding remains. `GuiService.GetSafeArea` does not exist in this Studio build; only `GetGuiInset()` was available (reported `(0, 58)` in phone portrait). Physical notch/home-indicator insets remain unverified.
- **Verification summary (local unpublished Studio):** Studio Edit compile 31/31; normalized `src/` ↔ Studio/`Place1.rbxl` parity 31/31; live Play matrix across 12 configurations (`iphone_7`, `iphone_17_pro`, `samsung_galaxy_a16` P/L; `ipad_10th_generation` P/L; `vga`; `average_windows`; `hd_720`; `hd_1080`) with simultaneous Profile, Currencies, Nav, AbilityDock, BossHealthBar, running TrialHUD and Toast: 0 missing regions, 0 pairwise overlaps, 0 out-of-bounds rects, 0 internal overflows, 0 text-fit failures. Progression/Info/Records panel matrices passed on all 12 (inside, centered, 0 overflow, 0 text-fit failures, min button 36 px). Live control checks passed for keyboard movement/double jump/dash, HUD DoubleJump/Dash clicks, locked Glide (`HasGlide=false`), and movement Glide unlocked temporarily; earlier HUD Glide hold verified; gamepad hardware and physical devices remain untested. See `DEVELOPMENT_STATUS.md` for full metrics and limits.

### Hub Visual Overhaul (Phase 4 Stage 2, unpublished)

**Root causes fixed:** dark night `ClockTime=0.35` with low Ambient/OutdoorAmbient and a dark Atmosphere/Fog; dark `MainDeck` and reflective Glass `InnerPlaza`; 16 solid Neon `Cloud_*` block parts and 14 cloud `ImageLabel`s in `StarfieldOverlay` rendering as blue boxes; all existing 3D stars above Y=0 only plus a lower `SkyboxDn` texture hiding the sky below the horizon; overdriven `Bloom` (`0.42/22/0.96`) and core/portal lights; and no rim protection beyond the radius-96 deck.

**Environment (`Lighting`, saved in `Place1.rbxl`):**
- `Brightness=2.2`, `ExposureCompensation=0.25`, `ClockTime=0.35`, `Ambient=(128,143,173)`, `OutdoorAmbient=(184,199,230)`, `ColorShift_Top=(128,153,217)`, `ColorShift_Bottom=(64,77,115)`, `EnvironmentDiffuseScale=1`, `EnvironmentSpecularScale=0.4`.
- `Atmosphere`: `Density=0.05, Offset=0.05, Glare=0, Haze=0, Color=(20,32,70), Decay=(10,16,38)`; `FogColor=(28,42,82)`, `FogStart=700`, `FogEnd=2000`.
- `Bloom`: `Intensity=0.14, Size=16, Threshold=1.35`; `ColorCorrection`: `Brightness=0.05, Contrast=0.04, Saturation=-0.06, TintColor=(255,250,242)`; `SunRays` and `DepthOfField` disabled.
- `Sky`: starry faces `rbxassetid://142770311`–`142770316`, `StarCount=5000`, `SkyboxDn=""`. Below-horizon stars/clouds are world-space objects, not a downward sky texture, so the starfield is 360°.

**World-space visuals (`Workspace`, no scripts added/changed):**
- `SkyDecor`: 240 Neon star parts (136 below Y=0, 104 above).
- `AtmosphereClouds`: 32 invisible particle anchors (24 horizon ring + 8 deep below-island) emitting soft colored smoke puffs (`smoke_main.dds`, `LightEmission=0.28`, `ZOffset=6`); no solid cloud geometry. All 16 `Cloud_*` blocks are gone.
- `DustMotes`: 10 sparkle emitters around the hub (`sparkles_main.dds`, low rate/size). `StarfieldOverlay` keeps 100 screen-space stars with 0 cloud labels.
- `Hub.Island`: `MainDeck` opaque `SmoothPlastic` RGB(62,86,132), `InnerPlaza` opaque `SmoothPlastic` RGB(102,130,182), `Reflectance=0.02`; `EventGlow`, `DeckGlow*` strips and spawn glow/light softened; core `PointLight` `Brightness=1.3, Range=34`. 91 dark structural non-Neon parts repainted to lighter blue-slate palette; portal `PointLight`s `Brightness=1.6, Range=26`.
- `Hub.HubExpansion`: `OuterDeck` radius 134 (was 96; diameter 268, thickness 4, top Y≈-0.03) plus `OuterDeckUnder`, 64 `SeamTrim`, neon rings at r=108 (56 seg)/126 (64 seg), 24 `OuterRadialInlay`, 48 `BoundaryBarrier` (26 high, invisible, `CanCollide=true`, `CanTouch=false`), 48 each of `PerimeterRail`/`PerimeterRailTop`/`PerimeterRailGlow`, 12 `PerimeterPost`/`PerimeterPostCap`, and 12 lamp posts at r=128.5 (`LampOrb` RGB(140,205,255), `PointLight` `Brightness=1.2, Range=28`).
- Stations, portals, spawn pad, Event Arena, parkour pads, remotes, scripts and gameplay values are untouched by the visual overhaul; `StarfieldOverlay` clouds were removed from `StarterGui` only.

**Verification (local unpublished Studio, 2026-12-29):** Studio Edit `loadstring` compile **31/31**; normalized `src/` ↔ Studio/`Place1.rbxl` parity **31/31** (UTF-8, LF, no BOM; no `src/` diffs); Edit screenshots reviewed from spawn, overview, underside, low horizon, rim and railing; Play mode spawned at `(0, 4.3, 42)` with clean console (expected in-memory notices only), 18 enabled prompts (6 portal prompts intact), immediate readable deck/plaza; real keyboard boundary walks at 0°/53°/201° stopped at radial **131.98–131.99**, and double-jump attempts at 0°/53° also ended at radial **131.99** grounded on `SmoothPlastic`. `Place1.rbxl` saved. Private published-place checks (skybox rendering in live client, particle-cloud performance, multi-player view, unscripted traversal) remain pending. Earlier skybox-only notes (60 stars, 16 solid nebula/cloud blocks, 14 overlay clouds) are superseded.
