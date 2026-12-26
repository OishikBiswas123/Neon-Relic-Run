# Neon Relic Run: The Lost Dimensions — Roadmap & TODO

## Phase 1: Foundation (COMPLETE)
- [x] Create Desktop project folder (`C:\Users\msi\Desktop\NeonRelicRun`)
- [x] Create `DEVELOPMENT_STATUS.md`, `GAME_ARCHITECTURE.md`, `TODO.md`
- [x] Launch Roblox Studio and inspect blank `Place1` + `get_best_practices`
- [x] Build **The Neon Sanctuary** in `Workspace.Hub` (island, Relic Core, gyro rings, floating platforms, lighting, starfield sky)
- [x] Place 6 Dimension Portals (Crystal Kingdom unlocked + 5 locked with requirement signs)
- [x] Place 6 Sanctuary Station Pads + East-wing Event Arena
- [x] Build **Crystal Kingdom Gateway Outpost** + Return Portal
- [x] Implement `SecurityService`, `PlayerService`, `AbilityService`, `PortalService`, `Bootstrap`
- [x] Implement `WorldVFXController`, `HUDController`, `MovementController`, `ClientBootstrap`
- [x] Playtest in Roblox Studio, fix streaming & UI/visual issues, and re-verify
- [ ] **User action:** Save `Place1` in Roblox Studio (`Ctrl+S` -> `NeonRelicRun.rbxl` or Publish to Roblox)

## Phase 2: First Playable Dimension — Crystal Kingdom (Next)
- [ ] Build Crystal Kingdom floating island biome, crystal bridges, glowing waterfalls, caves & ancient temple
- [ ] Reusable obstacle modules (moving crystal platforms, disappearing bridges, rotating crystal beams, timed jumps)
- [ ] Server-authoritative checkpoint system (preserve permanent rewards on respawn)
- [ ] Collectible **Crystal Fragments** + **Relic Energy** pickups + hidden crystal chambers
- [ ] First Guardian arena & boss fight (**The Crystal Sentinel**) with telegraphs, health bar, attacks & reward sequence
- [ ] Full course completion reward + Return Portal to The Neon Sanctuary
- [ ] End-to-end Playtest of Crystal Kingdom

## Phase 3: Progression & Core Systems
- [ ] `DataService` with `UserId`-keyed `DataStoreService`, retries, validation, autosave
- [ ] Player Levels, XP curve, Relic Energy, Dimension Fragments, Star Tokens
- [ ] Ability upgrades (Double Jump, Dash, Magnetic Collection, Energy Boost, Glide, Time Distortion)
- [ ] Pet & Companion system (unique models, follow behavior, rarity index, equip slots)
- [ ] Daily/Weekly missions & achievements
- [ ] Relic Collection Museum display in Hub

## Phase 4: Multiplayer & Social
- [ ] Server & global `OrderedDataStore` leaderboards
- [ ] Time-trial race mode & replayable personal bests
- [ ] Group exploration & shared Guardian encounters
- [ ] Optional party support (`Player.PartyId` / `SocialService`)

## Phase 5: Expansion Dimensions (Reusable Architecture)
- [ ] Dimension 2: Lava Abyss (Guardian: The Inferno Titan)
- [ ] Dimension 3: Skyfall Islands (Guardian: The Storm Guardian)
- [ ] Dimension 4: Cyberpunk City (Guardian: The Cyber Overlord)
- [ ] Dimension 5: Shadow Temple (Guardian: The Void Keeper)
- [ ] Dimension 6: Frozen Galaxy (Guardian: The Eternal Frost)

## Phase 6: Monetization (Disabled Until Configured & Tested)
- [ ] Configurable Cosmetic Shop (trails, auras, outfits, jump/dash effects, emotes, nameplates)
- [ ] Game Passes & Developer Products config scaffold (no live IDs yet)
- [ ] PolicyService compliance checks for any future paid/randomized systems
- [ ] Seasonal reward track (free + optional cosmetic tier)

## Phase 7: Polish, Optimization & QA
- [ ] Device Simulator tests (phone, tablet, desktop)
- [ ] MicroProfiler & SceneAnalysisService optimization
- [ ] Multiplayer stress test & Network Simulator latency checks
- [ ] DataStore save/load & disconnect edge-case testing
- [ ] Full security audit of all Remotes
