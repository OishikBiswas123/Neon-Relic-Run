--!strict
-- DataService.luau
-- Server-authoritative progression persistence using UserId-keyed DataStoreService
-- (RTBF-compliant) with retry, validation, serialized saves, autosave, BindToClose,
-- daily mission rollover tracking, and a safe in-memory fallback for unpublished
-- local Studio places.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local UpgradesConfig = require(ReplicatedStorage.Configurations.UpgradesConfig)
local PetsConfig = require(ReplicatedStorage.Configurations.PetsConfig)
local MissionsConfig = require(ReplicatedStorage.Configurations.MissionsConfig)
local SecurityService = require(script.Parent.SecurityService)

local DataService = {}

local DATA_VERSION = 2
local STORE_NAME = "NeonRelicRun_PlayerData_v1"
local MAX_SAFE_INT = 1_000_000_000_000
local MAX_LEVEL = 1000
local MAX_OWNED_PETS = 1000
local MAX_EQUIPPED_SLOTS = PetsConfig.MaxEquippedSlots or 3

export type DailyProgress = {
	Energy: number,
	Fragments: number,
	Secret: number,
	Boss: number,
}

export type PlayerData = {
	DataVersion: number,
	Level: number,
	XP: number,
	XPToNext: number,
	RelicEnergy: number,
	StarTokens: number,
	DimensionFragments: number,
	CompletedCrystalKingdom: boolean,
	UnlockedLavaAbyss: boolean,
	Upgrades: { [string]: number },
	Pets: { string },
	EquippedPets: { string },
	ClaimedMissions: { [string]: boolean },
	Achievements: { [string]: boolean },
	LifetimeEnergy: number,
	LifetimeFragments: number,
	TotalDefeats: number,
	FoundSecret: number,
	DailyDayKey: string,
	DailyProgress: DailyProgress,
}

local upgradeMaxLevel: { [string]: number } = {}
for _, cfg in ipairs(UpgradesConfig) do
	upgradeMaxLevel[cfg.Id] = cfg.MaxLevel
end

local knownPetIds: { [string]: boolean } = {}
for _, pet in ipairs(PetsConfig.Pets) do
	knownPetIds[pet.Id] = true
end

local knownMissionIds: { [string]: boolean } = {}
for _, mission in ipairs(MissionsConfig.DailyMissions) do
	knownMissionIds[mission.Id] = true
end

local knownAchievementIds: { [string]: boolean } = {}
for _, achievement in ipairs(MissionsConfig.Achievements) do
	knownAchievementIds[achievement.Id] = true
end

local isPublished = game.GameId ~= 0
local useCloudDataStore = false
local dataStore: GlobalDataStore? = nil
if isPublished then
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		dataStore = ds
		useCloudDataStore = true
	else
		warn("[DataService] Published place but DataStore access failed: " .. tostring(ds))
	end
end

local sessions: { [number]: PlayerData } = {}
local loadingUsers: { [number]: boolean } = {}
local saveBlocked: { [number]: boolean } = {}
local saveBusy: { [number]: boolean } = {}
local saveDirty: { [number]: boolean } = {}
local memoryStore: { [string]: any } = {}

local syncRemote: RemoteEvent? = nil
local notifyRemote: RemoteEvent? = nil
local onLoadedCallbacks: { (Player, PlayerData) -> () } = {}

local function getStoreKey(userId: number): string
	return "NRR_Player_" .. tostring(userId)
end

local function getUtcDayKey(): string
	-- Unix time is UTC; floor by day gives a stable daily rollover key.
	return tostring(math.floor(os.time() / 86400))
end

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[deepCopy(k)] = deepCopy(v)
	end
	return copy
end

local function sanitizeInt(value: any, default: number, min: number, max: number): number
	if typeof(value) ~= "number" then
		return default
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return default
	end
	return math.clamp(math.floor(value), min, max)
end

local function defaultData(): PlayerData
	local upgrades: { [string]: number } = {}
	for _, cfg in ipairs(UpgradesConfig) do
		upgrades[cfg.Id] = 1
	end
	return {
		DataVersion = DATA_VERSION,
		Level = 1,
		XP = 0,
		XPToNext = GameConfig.Progression.BaseXPToLevel,
		RelicEnergy = 0,
		StarTokens = 0,
		DimensionFragments = 0,
		CompletedCrystalKingdom = false,
		UnlockedLavaAbyss = false,
		Upgrades = upgrades,
		Pets = {},
		EquippedPets = {},
		ClaimedMissions = {},
		Achievements = {},
		LifetimeEnergy = 0,
		LifetimeFragments = 0,
		TotalDefeats = 0,
		FoundSecret = 0,
		DailyDayKey = "",
		DailyProgress = {
			Energy = 0,
			Fragments = 0,
			Secret = 0,
			Boss = 0,
		},
	}
end

local function reconcile(raw: any): PlayerData
	local base = defaultData()
	if typeof(raw) ~= "table" then
		return base
	end

	base.DataVersion = DATA_VERSION
	base.Level = sanitizeInt(raw.Level, 1, 1, MAX_LEVEL)
	base.XP = sanitizeInt(raw.XP, 0, 0, MAX_SAFE_INT)
	base.XPToNext = math.max(1, math.floor(GameConfig.Progression.BaseXPToLevel * (GameConfig.Progression.XPGrowthPerLevel ^ (base.Level - 1))))
	base.RelicEnergy = sanitizeInt(raw.RelicEnergy, 0, 0, MAX_SAFE_INT)
	base.StarTokens = sanitizeInt(raw.StarTokens, 0, 0, MAX_SAFE_INT)
	base.DimensionFragments = sanitizeInt(raw.DimensionFragments, 0, 0, MAX_SAFE_INT)
	base.CompletedCrystalKingdom = raw.CompletedCrystalKingdom == true
	base.UnlockedLavaAbyss = raw.UnlockedLavaAbyss == true or base.CompletedCrystalKingdom
	base.LifetimeEnergy = math.max(sanitizeInt(raw.LifetimeEnergy, 0, 0, MAX_SAFE_INT), base.RelicEnergy)
	base.LifetimeFragments = math.max(sanitizeInt(raw.LifetimeFragments, 0, 0, MAX_SAFE_INT), base.DimensionFragments)
	base.TotalDefeats = sanitizeInt(raw.TotalDefeats, 0, 0, MAX_SAFE_INT)
	base.FoundSecret = math.clamp(sanitizeInt(raw.FoundSecret, 0, 0, 1), 0, 1)

	-- Upgrades: clamp known upgrade levels to config bounds.
	if typeof(raw.Upgrades) == "table" then
		for upgradeId, maxLevel in pairs(upgradeMaxLevel) do
			base.Upgrades[upgradeId] = sanitizeInt(raw.Upgrades[upgradeId], 1, 1, maxLevel)
		end
	end

	-- Owned pets: keep only valid IDs (duplicates are intentional separate companions).
	if typeof(raw.Pets) == "table" then
		for _, petId in ipairs(raw.Pets) do
			if #base.Pets >= MAX_OWNED_PETS then
				break
			end
			if typeof(petId) == "string" and knownPetIds[petId] then
				table.insert(base.Pets, petId)
			end
		end
	end

	-- Equipped pets: validate IDs, slot limit, and that each equipped copy is owned.
	if typeof(raw.EquippedPets) == "table" then
		local ownedCounts: { [string]: number } = {}
		for _, petId in ipairs(base.Pets) do
			ownedCounts[petId] = (ownedCounts[petId] or 0) + 1
		end
		local equippedCounts: { [string]: number } = {}
		for _, petId in ipairs(raw.EquippedPets) do
			if #base.EquippedPets >= MAX_EQUIPPED_SLOTS then
				break
			end
			if typeof(petId) == "string" and knownPetIds[petId] then
				local owned = ownedCounts[petId] or 0
				local equipped = equippedCounts[petId] or 0
				if equipped < owned then
					table.insert(base.EquippedPets, petId)
					equippedCounts[petId] = equipped + 1
				end
			end
		end
	end

	if typeof(raw.ClaimedMissions) == "table" then
		for missionId, claimed in pairs(raw.ClaimedMissions) do
			if typeof(missionId) == "string" and knownMissionIds[missionId] and claimed == true then
				base.ClaimedMissions[missionId] = true
			end
		end
	end

	if typeof(raw.Achievements) == "table" then
		for achievementId, unlocked in pairs(raw.Achievements) do
			if typeof(achievementId) == "string" and knownAchievementIds[achievementId] and unlocked == true then
				base.Achievements[achievementId] = true
			end
		end
	end

	if typeof(raw.DailyDayKey) == "string" then
		base.DailyDayKey = raw.DailyDayKey
	end

	if typeof(raw.DailyProgress) == "table" then
		base.DailyProgress.Energy = sanitizeInt(raw.DailyProgress.Energy, 0, 0, MAX_SAFE_INT)
		base.DailyProgress.Fragments = sanitizeInt(raw.DailyProgress.Fragments, 0, 0, MAX_SAFE_INT)
		base.DailyProgress.Secret = sanitizeInt(raw.DailyProgress.Secret, 0, 0, MAX_SAFE_INT)
		base.DailyProgress.Boss = sanitizeInt(raw.DailyProgress.Boss, 0, 0, MAX_SAFE_INT)
	end

	return base
end

function DataService.GetDayKey(): string
	return getUtcDayKey()
end

function DataService.EnsureDaily(player: Player): boolean
	local d = sessions[player.UserId]
	if not d then
		return false
	end
	local today = getUtcDayKey()
	if d.DailyDayKey ~= today then
		d.DailyDayKey = today
		d.DailyProgress = {
			Energy = 0,
			Fragments = 0,
			Secret = 0,
			Boss = 0,
		}
		d.ClaimedMissions = {}
		return true
	end
	return false
end

function DataService.OnPlayerLoaded(cb: (Player, PlayerData) -> ())
	table.insert(onLoadedCallbacks, cb)
	for _, player in ipairs(Players:GetPlayers()) do
		local d = sessions[player.UserId]
		if d then
			task.spawn(cb, player, d)
		end
	end
end

function DataService.Get(player: Player): PlayerData?
	return sessions[player.UserId]
end

function DataService.PushAttributes(player: Player)
	local d = sessions[player.UserId]
	if not d then
		return
	end
	player:SetAttribute("Level", d.Level)
	player:SetAttribute("XP", d.XP)
	player:SetAttribute("XPToNext", d.XPToNext)
	player:SetAttribute("RelicEnergy", d.RelicEnergy)
	player:SetAttribute("StarTokens", d.StarTokens)
	player:SetAttribute("DimensionFragments", d.DimensionFragments)
	player:SetAttribute("CompletedCrystalKingdom", d.CompletedCrystalKingdom)
	player:SetAttribute("UnlockedLavaAbyss", d.UnlockedLavaAbyss)
end

function DataService.SyncClient(player: Player)
	local d = sessions[player.UserId]
	if not d or not syncRemote then
		return
	end
	DataService.PushAttributes(player)
	syncRemote:FireClient(player, {
		DataVersion = d.DataVersion,
		Level = d.Level,
		XP = d.XP,
		XPToNext = d.XPToNext,
		RelicEnergy = d.RelicEnergy,
		StarTokens = d.StarTokens,
		DimensionFragments = d.DimensionFragments,
		CompletedCrystalKingdom = d.CompletedCrystalKingdom,
		UnlockedLavaAbyss = d.UnlockedLavaAbyss,
		Upgrades = d.Upgrades,
		Pets = d.Pets,
		EquippedPets = d.EquippedPets,
		ClaimedMissions = d.ClaimedMissions,
		Achievements = d.Achievements,
		LifetimeEnergy = d.LifetimeEnergy,
		LifetimeFragments = d.LifetimeFragments,
		TotalDefeats = d.TotalDefeats,
		FoundSecret = d.FoundSecret,
		DailyDayKey = d.DailyDayKey,
		DailyProgress = d.DailyProgress,
	})
end

local function readStoredValue(key: string): (boolean, any)
	if useCloudDataStore and dataStore then
		local lastError: any = nil
		for attempt = 1, 4 do
			local ok, result = pcall(function()
				return dataStore:GetAsync(key)
			end)
			if ok then
				return true, result
			end
			lastError = result
			if attempt < 4 then
				task.wait(0.5 * attempt)
			end
		end
		warn("[DataService] GetAsync failed for " .. key .. ": " .. tostring(lastError))
		return false, lastError
	end
	if not isPublished then
		local stored = memoryStore[key]
		if stored ~= nil then
			return true, deepCopy(stored)
		end
		return true, nil
	end
	return false, "DataStore unavailable"
end

local function writeStoredValue(key: string, snapshot: any): boolean
	if useCloudDataStore and dataStore then
		local lastError: any = nil
		for attempt = 1, 3 do
			local ok, err = pcall(function()
				dataStore:SetAsync(key, snapshot)
			end)
			if ok then
				return true
			end
			lastError = err
			if attempt < 3 then
				task.wait(0.6 * attempt)
			end
		end
		warn("[DataService] SetAsync failed for " .. key .. ": " .. tostring(lastError))
		return false
	end
	if not isPublished then
		memoryStore[key] = snapshot
		return true
	end
	return false
end

local function saveUserData(userId: number, data: PlayerData): boolean
	if saveBlocked[userId] then
		return false
	end
	if isPublished and not (useCloudDataStore and dataStore) then
		return false
	end

	if saveBusy[userId] then
		saveDirty[userId] = true
		local waitStart = os.clock()
		while saveBusy[userId] and os.clock() - waitStart < 20 do
			task.wait(0.05)
		end
		if saveBusy[userId] then
			warn("[DataService] Timed out waiting for in-flight save for user " .. tostring(userId))
			return false
		end
	end

	saveBusy[userId] = true
	local key = getStoreKey(userId)
	local ok, result = pcall(function()
		local allOk = true
		repeat
			saveDirty[userId] = false
			local snapshot = deepCopy(data)
			if not writeStoredValue(key, snapshot) then
				allOk = false
				break
			end
		until not saveDirty[userId]
		return allOk
	end)
	saveBusy[userId] = false
	saveDirty[userId] = nil
	if not ok then
		warn("[DataService] Save failed for user " .. tostring(userId) .. ": " .. tostring(result))
		return false
	end
	return result == true
end

local function loadPlayer(player: Player)
	local userId = player.UserId
	if sessions[userId] or loadingUsers[userId] then
		return
	end
	loadingUsers[userId] = true

	-- Wait for any previous save of this user (quick rejoin in the same server).
	local waitStart = os.clock()
	while saveBusy[userId] and os.clock() - waitStart < 20 do
		task.wait(0.05)
	end

	local key = getStoreKey(userId)
	local ok, loaded = readStoredValue(key)
	if not player.Parent then
		loadingUsers[userId] = nil
		return
	end

	local data = reconcile(loaded)
	sessions[userId] = data
	loadingUsers[userId] = nil

	if not ok then
		-- Do not overwrite an existing cloud save with defaults.
		saveBlocked[userId] = true
		warn("[DataService] Load failed for " .. player.Name .. " (" .. tostring(userId) .. "). Saves are blocked for this session to protect existing data.")
		if notifyRemote then
			notifyRemote:FireClient(player, "Cloud save unavailable — progress will NOT be saved this session. Please rejoin later.", "warning")
		end
	end

	DataService.EnsureDaily(player)
	DataService.SyncClient(player)

	for _, cb in ipairs(onLoadedCallbacks) do
		task.spawn(cb, player, data)
	end
end

function DataService.SavePlayer(player: Player): boolean
	local d = sessions[player.UserId]
	if not d then
		return false
	end
	return saveUserData(player.UserId, d)
end

function DataService.Init(remotes: Folder)
	syncRemote = remotes:WaitForChild("SyncProgression") :: RemoteEvent
	notifyRemote = remotes:FindFirstChild("Notify") :: RemoteEvent?
	local requestSyncRemote = remotes:FindFirstChild("RequestProgressSync") :: RemoteEvent?

	-- Clients request a snapshot once their remotes are connected so early
	-- load-time syncs can never be lost. Rate-limited per player.
	if requestSyncRemote then
		requestSyncRemote.OnServerEvent:Connect(function(player)
			if not SecurityService.Allow(player, "RequestSync", 4) then
				return
			end
			if not DataService.Get(player) then
				return
			end
			DataService.EnsureDaily(player)
			DataService.SyncClient(player)
		end)
	end

	if not isPublished then
		print("[DataService] Local unpublished Studio place — using in-memory session storage (cloud DataStores activate once published).")
	elseif not useCloudDataStore then
		warn("[DataService] Published place but cloud DataStore is unavailable — progress cannot be saved this session.")
	end

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(loadPlayer, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		local userId = player.UserId
		local data = sessions[userId]
		sessions[userId] = nil
		if data then
			saveUserData(userId, data)
		end
		loadingUsers[userId] = nil
		saveBlocked[userId] = nil
	end)

	game:BindToClose(function()
		local remaining = #Players:GetPlayers()
		if remaining == 0 then
			return
		end
		for _, player in ipairs(Players:GetPlayers()) do
			task.spawn(function()
				DataService.SavePlayer(player)
				remaining -= 1
			end)
		end
		local start = os.clock()
		while remaining > 0 and os.clock() - start < 25 do
			task.wait(0.1)
		end
	end)

	-- Autosave loop every 120s (fire-and-forget so the loop never stalls).
	task.spawn(function()
		while true do
			task.wait(120)
			for _, player in ipairs(Players:GetPlayers()) do
				task.spawn(function()
					DataService.SavePlayer(player)
				end)
			end
		end
	end)
end

return DataService
