# Neon Relic Run: The Lost Dimensions — Development Status

**Last Updated:** 2026-12-26  
**Project Folder:** `C:\Users\msi\Desktop\NeonRelicRun`  
**GitHub Backup:** `https://github.com/OishikBiswas123/Neon-Relic-Run.git`  
**Place File:** `Place1.rbxl` (saved locally; `src/` mirrors all 27 Studio scripts byte-for-byte)  
**Current Phase:** **Phase 3 — Progression & Core Systems (Recovered, Hardened & Pushed on `phase3-recovery`)**  
**Branch State:** `phase3-recovery` pushed to `origin/phase3-recovery`; pull request into `main` open for review (**not merged**); `main` remains at the Phase 2 commit. **No Roblox publish performed.**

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

### Verification Limits / Follow-ups
- **Cloud DataStore persistence** cannot be exercised in this unpublished local place (`GameId == 0`); local playtests use the in-memory envelope/lease fallback. The local fallback save path was exercised directly in Studio (`SavePlayer` true on repeated saves, clean `PlayerRemoving`/`BindToClose` shutdown with no warnings) and the cloud `GetAsync`/`UpdateAsync` wrappers compile cleanly. Publish only with explicit owner approval, then verify `GetAsync`/`UpdateAsync` across rejoin and server restart and test active-session lease conflicts.
- **Physical mid-air Glide flight** could not be automated in Studio command context (VirtualInputManager `SendKeyEvent` requires RobloxScript capability). The client `InputAction` (`Glide`) was verified live with `KeyboardSpace`, `GamepadA`, and `TouchGlideButton` bound to `MainHUD.AbilityDock.GlideSlot`; HUD states and server attribute unlock were verified. Perform a manual Space/Gamepad A/mobile hold-glide flight check in the next live playtest.
- **Real UTC midnight rollover** was not waited out in real time; `EnsureDaily` and the 30s rollover loop were verified by code inspection and compile/runtime startup; a debug-session rollover check was not possible because Studio command-bar `require` creates a fresh module context outside the running server session.

---

## Next Milestone: Phase 4 — Multiplayer & Social
- Server & global `OrderedDataStore` leaderboards
- Time-trial race mode & replayable personal bests
- Group exploration & shared Guardian encounters
- Optional party support

## Phase 3 Handoff State
- `phase3-recovery` is pushed to GitHub (`origin/phase3-recovery`) and a pull request into `main` is open for review; **do not merge without owner approval**.
- `main` still points at the Phase 2 commit; no branches were deleted and no force-push was used.
- Tracked files contain only project docs, `Place1.rbxl`, and the 27 mirrored `src/` Luau files; no credentials, secrets, temporary files, or generated build artifacts are tracked.
- **Not published to Roblox.** Remaining live checks: published-server cloud DataStore save/load and session-lease conflict test, manual keyboard/gamepad/touch mid-air Glide, and real UTC midnight rollover.
