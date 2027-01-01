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

## Phase 3: Progression & Core Systems (COMPLETE — HARDENED & PUSHED ON `phase3-recovery`)
- [x] `DataService` with `UserId`-keyed `DataStoreService`, `UpdateAsync` envelope writes with per-session leases and save-version checks, retries, deep validation/reconciliation, serialized/coalesced saves, autosave, `BindToClose` pending-save waiting, final leave retries, load-failure save blocking, and local in-memory fallback for unpublished Studio places
- [x] Functional **Upgrade Station** (Speed Surge, Rapid Dash, Sky Leap, Relic Magnet, Energy Glide — config-driven costs/levels, respawn-safe application)
- [x] **Pet & Companion** system (14 unique models, follow behavior, rarity odds, 3 equip slots, duplicate copies as separate companions with owned/equipped counts)
- [x] **Daily Missions** with real UTC-day reset (`DailyProgress` + `DailyDayKey`), once-per-day claims, 30s rollover refresh, plus 6 permanent achievements
- [x] **Relic Collection Museum** panel (lifetime stats, achievements, worlds overview) + live HUD ability slots (Magnet & Glide) and responsive phone/desktop reflow
- [x] Guardian hardening: victory rewards once per player per session, `DailyProgress.Boss`, cleanup on `PlayerRemoving`
- [x] Cross-platform **Energy Glide** action (`KeyboardSpace`, `GamepadA`, HUD `GlideSlot` touch hold) + station prompts set to `"Open"`
- [ ] Published-server DataStore verification (must be done after explicit publish approval; local playtests use memory fallback)
- [ ] Manual mid-air Glide flight check on keyboard/gamepad/touch (InputAction & bindings verified live; physical input path pending manual check)
- [ ] Real-time UTC midnight rollover observation (logic + periodic loop implemented; not waited out in live test)

> `phase3-recovery` is pushed to `origin/phase3-recovery` with Stage 1, Stage 2, Stage 4, and handoff hardening commits. A pull request into `main` is open for review (not merged); `main` remains on Phase 2. No Roblox publish has been performed.

## Phase 4: Multiplayer & Social
### Stage 1: Leaderboard Foundation & Persistence (COMPLETE on `phase4-stage1`; review corrections pushed, awaiting owner approval)
- [x] `LeaderboardConfig` with four approved categories (`CrystalSpeedrun` Lower `BestCrystalTimeMs`; `SentinelVictories`, `LifetimeRelicEnergy`, `LifetimeCrystalFragments` Higher), bounds, store names, and traffic controls
- [x] `DataService` schema v3 with `BestCrystalTimeMs` migration/default/validation/sync/attribute, exact validated `LeaseExpiresAt` from acquired/renewed `UpdateAsync` envelopes (no local lease extension; invalid expiry blocks the session read-only), atomic `UpdateAsync` rejection of expired/invalid/non-owned saves/renewals/releases, claim validation that ignores malformed foreign lease expiry, `OnPlayerFinalized` lifecycle notification, and `IsWritable` guard for read-only/blocked/expired sessions
- [x] `LeaderboardService` with monotonic `UpdateAsync` writes, coalescing/backoff queue, flush spacing, cached top-N global reads, live server rankings, validated/rate-limited read remote, unpublished preview fallback, and safe leave handling (pending values wait for DataService's final save, flush without a `Player` only on success, discard on failure with durable-floor fallback, and shutdown waits for finalization; a write already in flight from a live writable session may complete and its persisted value is recorded in confirmed state to prevent duplicate rejoin backfill)
- [x] Bootstrap load/progression hooks (single subscription, dedup via service); `RemoteNames` leaderboard entries
- [x] Review correction commits on `phase4-stage1`: `cdff109` (15 tests: leave/final-save authorization states, `OnPlayerFinalized` gating, exact lease deadline handling; 68/68) and `3a3913e` (8 tests: atomic expired-lease rejection and cross-server in-flight claim/save races, in-flight leaderboard write boundary + confirmed-cache dedup; 76/76), with docs and `Place1.rbxl` synced
- [x] Architecture/documentation updated: `GAME_ARCHITECTURE.md` (data flow, schema v3 lease protocol, leaderboard consistency boundary, traffic controls), `DEVELOPMENT_STATUS.md` (verification results, limits, handoff), `README.md`, `TODO.md`
- [x] Standalone tests 76/76 (preview 30, cloud 15, spacing 4, remote 8, DataService 19), `luau-compile` 29/29, Studio compile 29/29, `src/` ↔ `Place1.rbxl` parity 29/29, local preview live playtest (Stage 1 review corrections: 23 new tests covering leave/final-save consistency, in-flight write boundary, exact lease deadlines, and atomic expired-lease rejection)
- [ ] Published cloud `DataStore`/`OrderedDataStore` verification (pending explicit publish approval)
### Stage 2: Crystal Kingdom Time Trials (COMPLETE on `phase4-stage2`; local audit fixes + hub visual overhaul + mobile overlay collision fix + shared responsive HUD layout system applied and verified in unpublished Studio Play mode)
- [x] `TimeTrialService` — server-authoritative time-trial system: state machine (Idle→Armed→Running→Completed/Cancelled), start gate with ProximityPrompt arming, server-authoritative timer via `os.clock()`, 3 checkpoints with 3D bounds validation (halfWidth=6, halfHeight=13) and forward-direction crossing check, finish gate requiring all 3 checkpoints completed, personal-best persistence via `DataService.SavePlayer` with safe rollback on failed/uncertain save, leaderboard submission via `LeaderboardService.SyncFromData` only after confirmed save, `IsWritable` guard for read-only/blocked/expired sessions
- [x] `TimeTrialController` — client UI: start prompt interaction, timer HUD, checkpoint indicators, finish overlay, Records panel with personal best/last run/global leaderboard
- [x] `RemoteNames.luau` — added `RequestStartTrial` and `TrialState` remotes
- **`Bootstrap.server.luau`** — initializes `TimeTrialService` after `DataService`/`LeaderboardService`
- **`ClientBootstrap.client.luau`** — requires `TimeTrialController`, connects `TrialState` remote, binds Records callback
- **`HUDController.luau`** — added `RECORDS` button to side rail; `BindRecordsCallback` to open Records panel
- [x] **Local private-publication audit fixes (2026-12-29):** `ClientBootstrap.client.luau` syntax fix + BOM removal; `MovementController.luau` exported `TriggerDoubleJump` HUD callback + live `WalkSpeedStat` → `Humanoid.WalkSpeed` sync; `HUDController.luau` 6-button nav rail sizing; `TimeTrialService.luau` Completed timer frozen to `lastRunMs` + redundant state pushes removed; `TimeTrialController.luau` post-completion Records auto-open routed to full fetching `ShowRecordsPanel` (removed visibility-only shadow); all 31 normalized scripts synced and `Place1.rbxl` saved
- [x] **Executed verification (local unpublished Studio, `GameId == 0`, preview fallback):** Studio Edit `loadstring` compile **31/31**; normalized `src/` ↔ Studio/`Place1.rbxl` parity **31/31** (UTF-8, LF, no BOM); Play-mode startup clean (expected in-memory notices only); double-jump click (`+56` vertical velocity, `AIR USED`, `JumpRingVFX`), dash click (`PlaneVelocity -80`, `DashBurstVFX`, cooldown overlay), `WalkSpeedStat` 22→30→22 propagation to `Humanoid.WalkSpeed`, 6-button side rail no overlap, Glide/Dash InputAction bindings; scripted anchored traversal through start→3 checkpoints→finish recorded PB `6234 ms`, Completed timer `0:06.23`, and auto-opened Records panel showing `Personal Best: 0:06.23`, `Last Run: 0:06.23`, preview row `#1 Oishik_Biswas 0:06.23`; zero runtime errors. (No Luau CLI/standalone 76-test rerun this audit.)
- [ ] Unscripted human parkour completion run and natural start-gate ProximityPrompt interaction on a private published place
- [ ] Live trial cancellation paths (death/respawn, void fall, out-of-order checkpoint, implausible movement) — implemented/audited, not all exercised in this audit
- [x] **Hub visual overhaul (2026-12-29):** brighter cool-blue night lighting (`Brightness 2.2`, `ExposureCompensation 0.25`, lighter Ambient/OutdoorAmbient, gentle Atmosphere, reduced Bloom `0.14/16/1.35`, mild ColorCorrection, SunRays/DOF off); all 16 solid `Cloud_*` parts and 14 overlay cloud labels removed; 360° starfield (`StarCount 5000`, 240 `SkyDecor` stars with 136 below horizon, empty `SkyboxDn`, 100 overlay stars) + 32 soft particle cloud emitters + 10 dust emitters; matte opaque `MainDeck` RGB(62,86,132) and `InnerPlaza` RGB(102,130,182); 91 structural parts repainted lighter, hub neon/event glow/spawn pad/portal lights softened; new `HubExpansion` outer deck (radius 96→134), seam trim/rings/inlays, 48-segment invisible high boundary wall + 48-segment visible railing with 12 posts and 12 lamp posts. Stations, portals, spawn, Event Arena and scripts unchanged.
- [x] **Hub visual overhaul verification (unpublished Studio Edit + Play):** 31/31 compile and 31/31 normalized `src/` ↔ Studio/`Place1.rbxl` parity (no `src/` changes); Edit screenshots reviewed (spawn, overview, underside, horizon, rim, railing); Play mode spawned at `(0, 4.3, 42)` with clean console and 18 enabled prompts (6 portal prompts intact); real keyboard boundary tests at 0°/53°/201° stopped at radial `131.98–131.99` (also with double jumps at 0°/53°); `Place1.rbxl` saved.
- [x] **Mobile UI corrections & overlay collision fix (2026-12-31):** ability dock bottom-right on mobile portrait (right-thumb zone) with touch-target floors (Double Jump/Glide ≥62px, Dash ≥76px, Magnet ≥52px), bottom-center on desktop/tablet. `HUDController` now owns a shared overlay layout (`computeOverlayLayout`/`GetOverlayLayout`) for Toast/BossHealthBar/TrialHUD: short landscape uses toast top-right + boss/trial left/right columns between top stack and dock with height-adaptive compact/ultra-compact trial HUD; compact portrait/tablet stacks below the top UI (right of the vertical side rail on narrow screens); desktop places trial below boss at Y=184; toast animation stays inside its slot and narrow boss/toast text resize. `TimeTrialController` consumes the layout, fixes the old 150px anchor double-shift, applies full/compact/ultra-compact internal layouts and close button geometry. Verified live Play-mode programmatically (no screenshots): simultaneous Trial+Boss+Toast across 11 device/orientation configs (`iphone_7`, `samsung_galaxy_a06`, `iphone_17_pro`, `Test_750x381`, `ipad_9th_generation`, `average_windows`, `hd_1080`) = 0 pairwise/overlay-HUD/dock overlaps, 0 out-of-bounds rects, 0 internal child overflows; trial close click hides HUD; double jump (HUD click/Space, +56 vel, `AIR USED`, ring), dash (HUD click/Q/LeftShift reached server `RequestDash`), glide (HUD hold/Space created `GlideTrail`, HUD `GLIDING`, vel clamped -11, cleaned up on release); gamepad `ButtonX`/`ButtonA` bindings configured/code-inspected only (no gamepad connected in Studio); compile 31/31, normalized `src/` ↔ Studio/`Place1.rbxl` parity 31/31.
- [x] **Shared responsive HUD layout system (2027-01-01):** `HUDController.computeHUDLayout` owns all HUD/overlay/panel zones from usable viewport (`ScreenGui.AbsoluteSize` with `Camera.ViewportSize` fallback), modes `desktop`/`compactWide`/`portraitNarrow` + `short`, no device names or per-device coordinates; exports `GetHUDLayout`, `GetPanelBounds`, `BindLayoutChanged` (with `GetOverlayLayout` compatibility accessor). Profile card upper-left with embedded location chip; dedicated 6-button nav band (horizontal row / 3×2 `UIGridLayout` in narrow portrait); compact top-right currencies (114 px desktop pills, short labels when pill width `< 96`, label share 0.56); 4-slot ability dock bottom-right compact / bottom-center desktop (slot widths 56–108, height 50/56); Toast→Boss→Trial overlay band (desktop stack, compact landscape two columns, compact portrait stack); `ProgressionModal`/`InfoModal` sized from shared panel bounds; `RecordsPanel` fitted to panel bounds with compact header rows and responsive leaderboard `ScrollingFrame`; modal close/action buttons ≥36 px; profile XP uses `TextScaled` + `UITextSizeConstraint` 7–9; nav/grid reflow without `Enabled` assumption; one cleanup-safe camera connection per owner/consumer, no duplicate resize connections; `CoreUISafeInsets` applied via `pcall` with fallback edge padding (`GuiService.GetSafeArea` unavailable). Verified in unpublished Studio Edit + Play across 12 configs (`iphone_7`, `iphone_17_pro`, `samsung_galaxy_a16` P/L; `ipad_10th_generation` P/L; `vga`, `average_windows`, `hd_720`, `hd_1080`) with simultaneous profile/nav/currencies/dock/boss/running trial/toast plus Progression/Info/Records panels: all 12 had 0 missing regions, 0 pairwise overlaps, 0 out-of-bounds rects, 0 internal overflows, 0 text-fit failures; nav all 6 buttons 36 px high at 11 px text; dock all 4 slots; panels inside/centered with ≥36 px buttons. Live interactions: 5 progression tabs + close, records open/close on representative layouts, W/Space/Q movement/double-jump/dash, HUD DoubleJump/Dash clicks, locked Glide state preserved (`HasGlide=false`) and temporary-unlock movement glide test restored; HUD Glide hold verified in earlier live pass (input code unchanged; later injection harness delivered no mouse-button events). Compile 31/31, normalized `src/` ↔ Studio/`Place1.rbxl` parity 31/31 after Studio save. Physical-device safe areas/touch ergonomics, gamepad hardware and cloud checks remain unverified.
- [ ] Physical-device safe-area/notch, real touch ergonomics, and gamepad hardware input checks (simulator/code inspection only)
- [ ] Private published-place visual check (skybox texture rendering in live client, cloud/dust performance, multi-player view) and unscripted human traversal/portal run
- [ ] Published cloud `DataStore`/`OrderedDataStore` verification (pending explicit publish approval)
### Later Stages (not started)
- [ ] Stage 3: Group exploration & shared Guardian encounters
- [ ] Stage 4: Optional party support (`Player.PartyId` / `SocialService`)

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
- [x] Device Simulator tests (phone, tablet, desktop) — 12-config HUD/overlay/panel matrix passed in unpublished Studio; physical-device/gamepad/cloud checks remain pending
- [ ] MicroProfiler & SceneAnalysisService optimization
- [ ] Multiplayer stress test & Network Simulator latency checks
- [ ] DataStore save/load & disconnect edge-case testing
- [ ] Full security audit of all Remotes
- [x] **Hub Visual Overhaul (complete on `phase4-stage2`, unpublished)** — bright cool-blue space lighting and reduced bloom; 360° stars above/at/below horizon; solid cloud boxes and overlay cloud labels removed; soft neon particle clouds + dust; matte readable deck and inner plaza; muted neon accents; expanded outer deck (radius 134) with visible railing, lamp posts and 48-segment collision boundary; floating-island design preserved (no ground added)
