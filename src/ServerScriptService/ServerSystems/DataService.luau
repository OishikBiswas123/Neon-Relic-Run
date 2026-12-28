--!strict
-- DataService.luau
-- Server-authoritative progression persistence using UserId-keyed DataStoreService
-- (RTBF-compliant) with retries, validation, serialized saves, session leases,
-- autosave, BindToClose, daily mission rollover tracking, and a safe in-memory
-- fallback for unpublished local Studio places.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local UpgradesConfig = require(ReplicatedStorage.Configurations.UpgradesConfig)
local PetsConfig = require(ReplicatedStorage.Configurations.PetsConfig)
local MissionsConfig = require(ReplicatedStorage.Configurations.MissionsConfig)
local SecurityService = require(script.Parent.SecurityService)

local DataService = {}

local DATA_VERSION = 3
local STORE_NAME = "NeonRelicRun_PlayerData_v1"
local ENVELOPE_FORMAT = "NRR_Envelope_v1"
local LEASE_DURATION_SECONDS = 180
local LEASE_CLAIM_ATTEMPTS = 6
local LEASE_CLAIM_WAIT = 0.6
local FINAL_SAVE_DELAYS = { 0, 1, 3 }
local MAX_SAFE_INT = 1_000_000_000_000
local MAX_CRYSTAL_TIME_MS = 86_400_000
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
	BestCrystalTimeMs: number,
	FoundSecret: number,
	DailyDayKey: string,
	DailyProgress: DailyProgress,
}

type SessionMeta = {
	SessionId: string,
	SaveVersion: number,
	LeaseExpiresAt: number,
	Blocked: boolean,
	Saving: boolean,
	Dirty: boolean,
	Leaving: boolean,
	LastSaveOk: boolean?,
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
local sessionMeta: { [number]: SessionMeta } = {}
local loadingUsers: { [number]: Player } = {}
local removedPlayers: { [number]: Player } = {}
local memoryStore: { [string]: any } = {}
local pendingSaves = 0

local syncRemote: RemoteEvent? = nil
local notifyRemote: RemoteEvent? = nil
local onLoadedCallbacks: { (Player, PlayerData) -> () } = {}
local onFinalizedCallbacks: { (number, string) -> () } = {}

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

local function isValidLeaseExpiry(value: any): boolean
	if typeof(value) ~= "number" then
		return false
	end
	if value ~= value or value <= 0 or value == math.huge or value == -math.huge then
		return false
	end
	return true
end

local function notifyPlayerFinalized(userId: number, status: string)
	for _, cb in ipairs(onFinalizedCallbacks) do
		local ok, err = pcall(cb, userId, status)
		if not ok then
			warn(
				"[DataService] OnPlayerFinalized callback failed for user "
					.. tostring(userId)
					.. ": "
					.. tostring(err)
			)
		end
	end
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
		BestCrystalTimeMs = 0,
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
	-- Personal best is 0 until a valid Crystal Kingdom run is recorded; never
	-- negative and capped at 24 hours (the leaderboard's speedrun ceiling).
	base.BestCrystalTimeMs = sanitizeInt(raw.BestCrystalTimeMs, 0, 0, MAX_CRYSTAL_TIME_MS)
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

local function isEnvelope(raw: any): boolean
	return typeof(raw) == "table" and raw.Format == ENVELOPE_FORMAT and typeof(raw.Data) == "table"
end

local function parseStored(raw: any): (any, string?, number, number)
	if isEnvelope(raw) then
		local owner: string? = nil
		if typeof(raw.LeaseOwner) == "string" and raw.LeaseOwner ~= "" then
			owner = raw.LeaseOwner
		end
		local expiresAt = 0
		if typeof(raw.LeaseExpiresAt) == "number" then
			expiresAt = raw.LeaseExpiresAt
		end
		local saveVersion = 0
		if typeof(raw.SaveVersion) == "number" then
			saveVersion = math.max(0, math.floor(raw.SaveVersion))
		end
		return raw.Data, owner, expiresAt, saveVersion
	end
	return raw, nil, 0, 0
end

local function buildEnvelope(data: any, leaseOwner: string, leaseExpiresAt: number, saveVersion: number): any
	return {
		Format = ENVELOPE_FORMAT,
		Data = deepCopy(data),
		LeaseOwner = leaseOwner,
		LeaseExpiresAt = leaseExpiresAt,
		SaveVersion = saveVersion,
		UpdatedAt = os.time(),
	}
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

local function updateStoredValue(key: string, transform: (any) -> any): (boolean, any, any)
	if useCloudDataStore and dataStore then
		local lastError: any = nil
		for attempt = 1, 3 do
			local ok, result = pcall(function()
				return dataStore:UpdateAsync(key, function(current: any)
					return transform(current)
				end)
			end)
			if ok then
				return true, result, nil
			end
			lastError = result
			if attempt < 3 then
				task.wait(0.6 * attempt)
			end
		end
		warn("[DataService] UpdateAsync failed for " .. key .. ": " .. tostring(lastError))
		return false, nil, lastError
	end
	if not isPublished then
		local current = memoryStore[key]
		if current ~= nil then
			current = deepCopy(current)
		end
		local ok, nextValue = pcall(transform, current)
		if not ok then
			warn("[DataService] In-memory update failed for " .. key .. ": " .. tostring(nextValue))
			return false, nil, nextValue
		end
		if nextValue ~= nil then
			memoryStore[key] = deepCopy(nextValue)
		end
		return true, deepCopy(nextValue), nil
	end
	return false, nil, "DataStore unavailable"
end

local function claimLease(key: string, sessionId: string): (string, any, any)
	local conflict = false
	local ok, result, err = updateStoredValue(key, function(current: any)
		conflict = false
		local data, owner, expiresAt, saveVersion = parseStored(current)
		local now = os.time()
		if
			owner ~= nil
			and owner ~= sessionId
			and isValidLeaseExpiry(expiresAt)
			and expiresAt > now
		then
			conflict = true
			return nil
		end
		if typeof(data) ~= "table" then
			data = defaultData()
		end
		return buildEnvelope(data, sessionId, now + LEASE_DURATION_SECONDS, saveVersion + 1)
	end)
	if not ok then
		return "error", nil, err
	end
	if conflict or result == nil then
		return "conflict", nil, nil
	end
	return "ok", result, nil
end

local function acquireLease(key: string, sessionId: string): (string, any, any)
	local lastStatus = "error"
	local lastError: any = nil
	for attempt = 1, LEASE_CLAIM_ATTEMPTS do
		local status, envelope, err = claimLease(key, sessionId)
		if status ~= "conflict" then
			return status, envelope, err
		end
		lastStatus = status
		lastError = err
		if attempt < LEASE_CLAIM_ATTEMPTS then
			task.wait(LEASE_CLAIM_WAIT)
		end
	end
	return lastStatus, nil, lastError
end

local function persistSnapshot(userId: number, meta: SessionMeta, snapshot: any, releaseLease: boolean): string
	local key = getStoreKey(userId)
	local conflict = false
	local ok, result = updateStoredValue(key, function(current: any)
		conflict = false
		if not isEnvelope(current) then
			conflict = true
			return nil
		end
		local owner = current.LeaseOwner
		local saveVersion = -1
		if typeof(current.SaveVersion) == "number" then
			saveVersion = math.max(0, math.floor(current.SaveVersion))
		end
		local now = os.time()
		local currentExpiry = current.LeaseExpiresAt
		local activeLease = false
		if typeof(currentExpiry) == "number" and isValidLeaseExpiry(currentExpiry) then
			activeLease = currentExpiry > now
		end
		-- Ownership is valid only while the envelope names this session and its
		-- stored deadline is finite and still in the future. Expired sessions
		-- can never save, renew, or release, even if no other server has claimed
		-- the lease yet. This check runs atomically inside UpdateAsync.
		if
			typeof(owner) ~= "string"
			or owner ~= meta.SessionId
			or saveVersion < meta.SaveVersion
			or not activeLease
		then
			conflict = true
			return nil
		end
		local nextOwner = meta.SessionId
		local nextExpiry = now + LEASE_DURATION_SECONDS
		if releaseLease then
			nextOwner = ""
			nextExpiry = 0
		end
		return buildEnvelope(snapshot, nextOwner, nextExpiry, saveVersion + 1)
	end)
	if not ok then
		return "error"
	end
	if conflict or result == nil then
		return "conflict"
	end
	if typeof(result) == "table" and typeof(result.SaveVersion) == "number" then
		meta.SaveVersion = math.max(0, math.floor(result.SaveVersion))
		-- Mirror the exact expiry returned by UpdateAsync rather than adding
		-- network round-trip time to the local lease deadline. A malformed
		-- expiry is never replaced with an artificially extended deadline.
		if releaseLease then
			meta.LeaseExpiresAt = 0
		elseif isValidLeaseExpiry(result.LeaseExpiresAt) then
			meta.LeaseExpiresAt = result.LeaseExpiresAt :: number
		else
			meta.LeaseExpiresAt = 0
		end
		return "ok"
	end
	return "error"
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

-- Notifies listeners after DataService finishes (or abandons) a player's
-- final save, including shutdown saves. Status is "ok", "error", "conflict",
-- "blocked", or "replaced". Listeners must not rely on the Player object.
function DataService.OnPlayerFinalized(cb: (number, string) -> ())
	table.insert(onFinalizedCallbacks, cb)
end

function DataService.Get(player: Player): PlayerData?
	return sessions[player.UserId]
end

-- A session may publish or save new records only while it still owns a live
-- lease and has not been blocked by a save conflict or started leaving.
function DataService.IsWritable(player: Player): boolean
	if not player or not player.Parent then
		return false
	end
	local meta = sessionMeta[player.UserId]
	if not meta or meta.Blocked or meta.Leaving then
		return false
	end
	if not sessions[player.UserId] then
		return false
	end
	return meta.LeaseExpiresAt > os.time()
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
	player:SetAttribute("BestCrystalTimeMs", d.BestCrystalTimeMs)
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
		BestCrystalTimeMs = d.BestCrystalTimeMs,
		FoundSecret = d.FoundSecret,
		DailyDayKey = d.DailyDayKey,
		DailyProgress = d.DailyProgress,
	})
end

local function markSessionBlocked(userId: number, meta: SessionMeta, reason: string)
	if meta.Leaving or sessionMeta[userId] ~= meta then
		return
	end
	meta.Blocked = true
	meta.Dirty = false
	warn("[DataService] " .. reason .. " for user " .. tostring(userId) .. ". Saves are blocked for this session to protect existing data.")
	local player = Players:GetPlayerByUserId(userId)
	if player and notifyRemote then
		notifyRemote:FireClient(player, "Cloud save conflict — progress is not being saved this session to protect your data.", "warning")
	end
end

local function saveFinalSnapshot(userId: number, data: PlayerData, meta: SessionMeta): string
	if meta.Blocked then
		return "blocked"
	end
	local waitStart = os.clock()
	while meta.Saving and os.clock() - waitStart < 20 do
		task.wait(0.05)
	end
	if meta.Saving then
		warn("[DataService] Timed out waiting for in-flight save for user " .. tostring(userId))
		return "error"
	end
	meta.Saving = true
	local snapshot = deepCopy(data)
	local status = persistSnapshot(userId, meta, snapshot, true)
	meta.Saving = false
	if status == "ok" then
		meta.LastSaveOk = true
		meta.Dirty = false
	else
		meta.LastSaveOk = false
		if status == "conflict" then
			meta.Blocked = true
			meta.Dirty = false
			warn("[DataService] Final save lease conflict for user " .. tostring(userId) .. " — another session owns the save lease; aborting to avoid overwriting newer data.")
		end
	end
	return status
end

local function saveUserData(userId: number, data: PlayerData, final: boolean?): boolean
	local meta = sessionMeta[userId]
	if not meta then
		return false
	end
	if meta.Blocked then
		return false
	end
	if final == true then
		local status = saveFinalSnapshot(userId, data, meta)
		return status == "ok"
	end
	if meta.Leaving then
		return false
	end

	meta.Dirty = true
	local waitStart = os.clock()
	while meta.Saving and os.clock() - waitStart < 20 do
		task.wait(0.05)
	end
	if meta.Saving then
		warn("[DataService] Timed out waiting for in-flight save for user " .. tostring(userId))
		return false
	end
	if meta.Blocked then
		return false
	end
	if not meta.Dirty then
		return meta.LastSaveOk == true
	end

	meta.Saving = true
	local allOk = true
	repeat
		meta.Dirty = false
		local snapshot = deepCopy(data)
		local status = persistSnapshot(userId, meta, snapshot, false)
		if status ~= "ok" then
			allOk = false
			if status == "conflict" then
				markSessionBlocked(userId, meta, "Save rejected because the session lost its save lease")
				meta.Dirty = false
			else
				meta.Dirty = true
				warn("[DataService] Save failed for user " .. tostring(userId) .. " — will retry on next save/autosave.")
			end
			break
		end
	until not meta.Dirty
	meta.Saving = false
	meta.LastSaveOk = allOk
	return allOk
end

local function finalizeUserSession(userId: number, data: PlayerData, meta: SessionMeta)
	local finalStatus = "error"
	for _, delay in ipairs(FINAL_SAVE_DELAYS) do
		if delay > 0 then
			task.wait(delay)
		end
		if sessionMeta[userId] ~= meta then
			finalStatus = "replaced"
			break
		end
		finalStatus = saveFinalSnapshot(userId, data, meta)
		if finalStatus == "ok" or finalStatus == "conflict" or finalStatus == "blocked" then
			break
		end
	end
	if finalStatus ~= "ok" and finalStatus ~= "blocked" and finalStatus ~= "replaced" then
		warn("[DataService] Final save did not complete for user " .. tostring(userId) .. " (" .. tostring(finalStatus) .. "). Save lease will expire automatically.")
	end
	if sessionMeta[userId] == meta then
		sessionMeta[userId] = nil
	end
	notifyPlayerFinalized(userId, finalStatus)
end

local function releaseAbandonedLease(userId: number, snapshot: any, sessionId: string, saveVersion: number)
	local tempMeta: SessionMeta = {
		SessionId = sessionId,
		SaveVersion = saveVersion,
		LeaseExpiresAt = os.time() + LEASE_DURATION_SECONDS,
		Blocked = false,
		Saving = false,
		Dirty = false,
		Leaving = true,
		LastSaveOk = nil,
	}
	local status = persistSnapshot(userId, tempMeta, snapshot, true)
	if status ~= "ok" then
		warn("[DataService] Could not release abandoned load lease for user " .. tostring(userId) .. " (" .. tostring(status) .. ").")
	end
end

local function loadPlayer(player: Player)
	local userId = player.UserId
	if sessions[userId] then
		return
	end

	-- Wait for a previous load of this user (old Player object) or a same-server final save.
	local waitStart = os.clock()
	while os.clock() - waitStart < 20 do
		local loadingPlayer = loadingUsers[userId]
		if loadingPlayer == player then
			return
		end
		local meta = sessionMeta[userId]
		local loadingBusy = loadingPlayer ~= nil
		local metaBusy = meta ~= nil and (meta.Saving or meta.Leaving)
		if not loadingBusy and not metaBusy then
			break
		end
		task.wait(0.05)
	end
	if sessions[userId] or loadingUsers[userId] ~= nil then
		return
	end
	loadingUsers[userId] = player

	local key = getStoreKey(userId)
	local sessionId = HttpService:GenerateGUID(false)
	local status, envelope, err = acquireLease(key, sessionId)
	local data: PlayerData
	local saveVersion = 0
	local leaseExpiresAt = 0
	local blockedMessage: string? = nil
	local removed = removedPlayers[userId] == player or not player.Parent

	if status == "ok" and typeof(envelope) == "table" and isValidLeaseExpiry(envelope.LeaseExpiresAt) then
		data = reconcile(envelope.Data)
		if typeof(envelope.SaveVersion) == "number" then
			saveVersion = math.max(0, math.floor(envelope.SaveVersion))
		end
		-- Use the exact deadline computed inside UpdateAsync; adding network
		-- round-trip time here would make the local lease outlive the cloud lease.
		leaseExpiresAt = envelope.LeaseExpiresAt :: number
		if removed then
			releaseAbandonedLease(userId, data, sessionId, saveVersion)
			if loadingUsers[userId] == player then
				loadingUsers[userId] = nil
			end
			if removedPlayers[userId] == player then
				removedPlayers[userId] = nil
			end
			return
		end
	else
		if status == "ok" then
			status = "error"
			err = "acquired lease envelope had an invalid LeaseExpiresAt"
		end
		-- Lease could not be validated: load a read-only snapshot and block saves
		-- so this session can never overwrite another live session or newer data.
		local readOk, loaded = readStoredValue(key)
		local rawData: any = nil
		if readOk then
			rawData = parseStored(loaded)
		end
		data = reconcile(rawData)
		if removed then
			if loadingUsers[userId] == player then
				loadingUsers[userId] = nil
			end
			if removedPlayers[userId] == player then
				removedPlayers[userId] = nil
			end
			return
		end
		if status == "conflict" then
			blockedMessage = "Cloud save is active on another server — progress will NOT be saved this session. Please rejoin later."
		else
			blockedMessage = "Cloud save unavailable — progress will NOT be saved this session. Please rejoin later."
			warn("[DataService] Lease claim failed for " .. player.Name .. " (" .. tostring(userId) .. "): " .. tostring(err))
		end
	end

	local meta: SessionMeta = {
		SessionId = sessionId,
		SaveVersion = saveVersion,
		LeaseExpiresAt = leaseExpiresAt,
		Blocked = blockedMessage ~= nil,
		Saving = false,
		Dirty = false,
		Leaving = false,
		LastSaveOk = nil,
	}
	sessions[userId] = data
	sessionMeta[userId] = meta
	if loadingUsers[userId] == player then
		loadingUsers[userId] = nil
	end
	if removedPlayers[userId] == player then
		removedPlayers[userId] = nil
	end

	if blockedMessage then
		warn("[DataService] " .. blockedMessage .. " (" .. player.Name .. " / " .. tostring(userId) .. ")")
		if notifyRemote then
			notifyRemote:FireClient(player, blockedMessage, "warning")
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
	return saveUserData(player.UserId, d, false)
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
		if loadingUsers[userId] == player then
			removedPlayers[userId] = player
		end
		local data = sessions[userId]
		local meta = sessionMeta[userId]
		sessions[userId] = nil
		if not data or not meta then
			return
		end
		meta.Leaving = true
		if meta.Blocked then
			if sessionMeta[userId] == meta then
				sessionMeta[userId] = nil
			end
			notifyPlayerFinalized(userId, "blocked")
			return
		end
		pendingSaves += 1
		task.spawn(function()
			finalizeUserSession(userId, data, meta)
			pendingSaves -= 1
		end)
	end)

	game:BindToClose(function()
		for _, player in ipairs(Players:GetPlayers()) do
			local userId = player.UserId
			local data = sessions[userId]
			local meta = sessionMeta[userId]
			if data and meta then
				if meta.Blocked then
					notifyPlayerFinalized(userId, "blocked")
				elseif not meta.Leaving then
					pendingSaves += 1
					task.spawn(function()
						local status = saveFinalSnapshot(userId, data, meta)
						if status ~= "ok" and status ~= "blocked" then
							warn("[DataService] Shutdown save did not complete for user " .. tostring(userId) .. " (" .. tostring(status) .. ").")
						end
						notifyPlayerFinalized(userId, status)
						pendingSaves -= 1
					end)
				end
			end
		end
		local start = os.clock()
		while pendingSaves > 0 and os.clock() - start < 25 do
			task.wait(0.1)
		end
		if pendingSaves > 0 then
			warn("[DataService] BindToClose timed out with " .. tostring(pendingSaves) .. " pending save(s).")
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

-- Test-only snapshot of session metadata (leased deadline, lease block state).
function DataService._GetSessionMetaForTests(player: Player): any
	local meta = sessionMeta[player.UserId]
	if not meta then
		return nil
	end
	return {
		SessionId = meta.SessionId,
		SaveVersion = meta.SaveVersion,
		LeaseExpiresAt = meta.LeaseExpiresAt,
		Blocked = meta.Blocked,
		Saving = meta.Saving,
		Dirty = meta.Dirty,
		Leaving = meta.Leaving,
		LastSaveOk = meta.LastSaveOk,
	}
end

return DataService
