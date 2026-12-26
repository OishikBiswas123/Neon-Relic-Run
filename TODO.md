# Neon Relic Run: The Lost Dimensions — Roadmap & TODO

## Phase 1: Foundation (COMPLETE & BACKED UP)
- [x] Desktop project folder + GitHub repo (`https://github.com/OishikBiswas123/Neon-Relic-Run.git`)
- [x] **The Neon Sanctuary** Hub, Relic Core, 6 Portals, 6 Station Pads, Event Arena
- [x] Double Jump & Neon Dash (`InputActionSystem`), `MainHUD`, void recovery
- [x] Playtest & polish complete, saved to `Place1.rbxl`, pushed to GitHub

## Phase 2: First Playable Dimension — Crystal Kingdom (COMPLETE & BACKED UP)
- [x] 5-zone **Crystal Kingdom** world (waterfall, trees, crystal bridges, ancient temple)
- [x] Reusable `ObstacleService` (disappearing tiles, moving platforms, rotating beams)
- [x] Reusable `CheckpointService` (4 checkpoints, void-safe reward preservation)
- [x] Reusable `CollectibleService` + `CollectibleVFXController` (per-player pickups, anti-duplicate, Secret Chest)
- [x] `CurrencyService` (server XP, auto Level-Up, currencies)
- [x] **The Crystal Sentinel** guardian boss battle (`GuardianService`, Boss Health Bar, telegraphed attacks, Energy Pylons, Victory Rewards, Lava Abyss unlock, Victory Return Portal, replay cycle)
- [x] End-to-end live Playtest verification (zero errors)
- [x] Saved to `Place1.rbxl` & pushed to GitHub

## Phase 3: Progression & Core Systems (Next)
- [ ] `DataService` with `UserId`-keyed `DataStoreService`, retries, validation, autosave
- [ ] Functional **Upgrade Station** (Double Jump, Dash, Magnetic Collection, Energy Boost, Glide, Time Distortion)
- [ ] **Pet & Companion** system (unique models, follow behavior, rarity index, equip slots)
- [ ] **Daily/Weekly Missions** & achievements
- [ ] **Relic Collection Museum** display in Hub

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
- [ ] PolicyService compliance checks
- [ ] Seasonal reward track

## Phase 7: Polish, Optimization & QA
- [ ] Device Simulator tests (phone, tablet, desktop)
- [ ] MicroProfiler & SceneAnalysisService optimization
- [ ] Multiplayer stress test & Network Simulator latency checks
- [ ] DataStore save/load & disconnect edge-case testing
- [ ] Full security audit of all Remotes
