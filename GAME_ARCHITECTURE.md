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
│   └── GameConfig          # Movement, ability curves, currencies, rarities
├── Modules                 # Reusable gameplay modules (shared by server & client)
├── Remotes                 # Created/validated by server bootstrap on startup
└── Assets                  # Prefabs, VFX templates, pet/crystal models (Phase 2+)

ServerScriptService
├── Bootstrap               # Single entry point that initializes services in dependency order
└── ServerSystems
    ├── SecurityService     # Rate limiting, sanity checks, server-authoritative validation
    ├── DataService         # DataStoreService (UserId-keyed), retries, session locking (Phase 3)
    ├── PlayerService       # Player loading, spawn/respawn, checkpoint & void safety
    ├── CurrencyService     # Relic Energy, Dimension Fragments, Star Tokens (Phase 3)
    ├── PortalService       # Server-validated dimension portal entry & return
    ├── AbilityService      # Server validation/cooldown tracking for Dash & future abilities
    ├── PetService          # Pet inventory, equip slots, following rigs (Phase 3)
    ├── MissionService      # Daily/weekly missions & achievements (Phase 3)
    ├── GuardianService     # Boss encounters & attack patterns (Phase 2)
    └── MonetizationService # Configurable GamePasses / DevProducts (Phase 6, disabled by default)

StarterPlayer
└── StarterPlayerScripts
    ├── ClientBootstrap     # Single client entry point
    └── ClientControllers
        ├── MovementController  # Double jump, dash, slide, air control, mobile support
        ├── HUDController       # Binds MainHUD to server state & ability cooldowns
        ├── PortalController    # Client-side portal VFX, labels, transition fade
        └── AudioController     # Dimension music & SFX (built on Audio API after Studio check)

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
3. **Mobile-First Controls**: Every ability button in `MainHUD` works on touchscreens, tablets, and desktops (keyboard + on-screen button). UI adapts using `PreferredInput` / `UIScale` / relative `Scale` sizing.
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
- DataStore keys (Phase 3) will use `UserId`-based keys for automated RTBF compliance, retry with exponential backoff, and session-consistency guards.
