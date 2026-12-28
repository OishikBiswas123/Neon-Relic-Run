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
    ├── DataService         # UserId-keyed DataStore persistence: UpdateAsync envelopes, session leases/version checks, retries, validation, coalesced saves, autosave, UTC daily reset, IsWritable lease guard, memory fallback
    ├── LeaderboardService  # Server-authoritative OrderedDataStore projections: monotonic writes, coalesced bounded queue/backoff, cached top-N global reads, live server rankings, validated read remote, preview fallback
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

## 4. Security Model

- All RemoteEvents are created by `ServerScriptService/Bootstrap` inside `ReplicatedStorage/Remotes`.
- Every server handler validates:
  - Argument types & bounds
  - Per-player rate limit (`SecurityService`)
  - Proximity to interactive objects (portals, stations)
  - Unlock eligibility from server-owned player state
- DataStore keys use `NRR_Player_<UserId>` for automated RTBF compliance. Each record is stored in an `NRR_Envelope_v1` wrapper with a per-session lease and save version; writes use `UpdateAsync` and are rejected if the lease owner/version no longer matches, preventing cross-server concurrent sessions from overwriting newer progress. The wrapper also provides retry loops, value validation/reconciliation against `ReplicatedStorage.Configurations`, serialized/coalesced same-server saves, load-failure save blocking, autosave, bounded final-save retries, and `BindToClose` waiting for pending saves. Legacy raw saves are migrated on first claim. Unpublished local Studio places use an explicit in-memory fallback because cloud DataStores require a published place.
- Clients only receive deep-copied progression snapshots; all currency, XP, upgrades, pet adoption/equip, missions, and boss rewards are server-authoritative and synchronized after mutation.
- Leaderboards mirror server-owned `DataService` stats only; clients never submit scores. `LeaderboardService` reads values through `DataService.IsWritable` (live unblocked session with an unexpired lease), validates category/scope and rate-limits `RequestLeaderboard`, writes with monotonic `OrderedDataStore:UpdateAsync` transforms that prevent regression (higher-is-better maximum / speedrun minimum), coalesces and spaces writes within Roblox server budgets, caches one-page global reads with failure backoff, redacts public `UserId`s, and never claims a global rank outside the fetched top-N. Unpublished places use an in-memory preview store instead of cloud OrderedDataStores. Pending values are retained across `PlayerRemoving` as awaiting final-save outcomes: `DataService.OnPlayerFinalized` releases them for Player-less flushing only when the departing session's final save succeeds, discards them on failure/conflict/block, and shutdown holds live entries until final-save outcomes arrive before draining within its timeout. Authorization to start a write is checked immediately before that write: a live writable session may start a monotonic projection write, while entries awaiting finalization never write on failure. An `OrderedDataStore:UpdateAsync` already in flight cannot be cancelled, so it may still commit if the player leaves and the final save later fails; the persisted value is recorded in the confirmed cache to prevent duplicate rejoin backfill. The global board is therefore a monotonic projection of authorized session progress, not a strict durable-only mirror.
- `DataService` lease deadlines come from the validated `LeaseExpiresAt` inside the `UpdateAsync` acquisition/renewal envelope (finite positive number), never from `os.time()` plus the lease duration after the network round trip; malformed acquired expiry blocks the session read-only, and `IsWritable` compares against the exact stored deadline. Save and release transforms atomically verify inside `UpdateAsync` that the cloud envelope still names this session, its `SaveVersion` is not behind local state, and its stored `LeaseExpiresAt` is valid and still in the future. An expired session can never save, renew, or release even if no new owner has claimed the lease; a new session claiming after expiry wins, and a save committed before expiry retains its exact renewed deadline even if the response arrives after the old deadline.
- `DataService` schema v3 persists `BestCrystalTimeMs` (personal best, 0 until a valid run, capped at 24 h) and migrates legacy saves with default `0`; the field is synced to clients and mirrored as a player attribute for future HUD/timer use.
