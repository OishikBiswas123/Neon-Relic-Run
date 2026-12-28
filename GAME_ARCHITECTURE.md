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
        ├── HUDController             # Responsive MainHUD, ability slots, cooldowns, toasts, transitions
        ├── ProgressionUIController   # Upgrades / Pets / Missions / Collection / Worlds modal UI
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
