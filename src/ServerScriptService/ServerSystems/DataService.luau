--!strict
-- DataService.luau
-- Server-authoritative progression persistence using UserId-keyed DataStoreService
-- (RTBF-compliant) with exponential retry, autosave, BindToClose, and graceful
-- in-memory fallback when running an unpublished local .rbxl in Studio.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)

local DataService = {}

export type PlayerData = {
	Level: number,
	XP: number,
	XPToNext: number,
	RelicEnergy: number,
	StarTokens: number,
	DimensionFragments: number,
	CompletedCrystalKingdom: boolean,
	UnlockedLavaAbyss: boolean,
	Upgrades: { [string]: number },
	Pets: { string }, -- Owned pet IDs (supports duplicates? keep unique collection + counts or array)
	EquippedPets: { string },
	ClaimedMissions: { [string]: boolean },
	Achievements: { [string]: boolean },
	LifetimeEnergy: number,
	LifetimeFragments: number,
	TotalDefeats: number,
	FoundSecret: number,
}

local STORE_NAME = "NeonRelicRun_PlayerData_v1"
local useCloudDataStore = (game.GameId ~= 0)
local dataStore: GlobalDataStore? = nil
if useCloudDataStore then
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		dataStore = ds
	else
		useCloudDataStore = false
	end
end

local sessions: { [number]: PlayerData } = {}
local syncRemote: RemoteEvent? = nil
local onLoadedCallbacks: { (Player, PlayerData) -> () } = {}

local function defaultData(): PlayerData
	return {
		Level = 1,
		XP = 0,
		XPToNext = GameConfig.Progression.BaseXPToLevel,
		RelicEnergy = 0,
		StarTokens = 0,
		DimensionFragments = 0,
		CompletedCrystalKingdom = false,
		UnlockedLavaAbyss = false,
		Upgrades = {
			SpeedSurge = 1,
			RapidDash = 1,
			SkyLeap = 1,
			RelicMagnet = 1,
			EnergyGlide = 1,
		},
		Pets = {},
		EquippedPets = {},
		ClaimedMissions = {},
		Achievements = {},
		LifetimeEnergy = 0,
		LifetimeFragments = 0,
		TotalDefeats = 0,
		FoundSecret = 0,
	}
end

local function reconcile(raw: any): PlayerData
	local base = defaultData()
	if typeof(raw) ~= "table" then
		return base
	end
	for k, v in pairs(base) do
		if typeof(raw[k]) == typeof(v) then
			if k == "Upgrades" and typeof(raw[k]) == "table" then
				for uk, uv in pairs(base.Upgrades) do
					if typeof(raw.Upgrades[uk]) == "number" then
						base.Upgrades[uk] = math.max(1, math.floor(raw.Upgrades[uk]))
					else
						base.Upgrades[uk] = uv
					end
				end
			else
				(base :: any)[k] = raw[k]
			end
		end
	end
	return base
end

function DataService.OnPlayerLoaded(cb: (Player, PlayerData) -> ())
	table.insert(onLoadedCallbacks, cb)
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
	})
end

local function loadPlayer(player: Player)
	local key = "NRR_Player_" .. tostring(player.UserId)
	local loaded: any = nil

	if useCloudDataStore and dataStore then
		for attempt = 1, 3 do
			local ok, res = pcall(function()
				return dataStore:GetAsync(key)
			end)
			if ok then
				loaded = res
				break
			end
			task.wait(0.6 * attempt)
		end
	end

	local data = reconcile(loaded)
	sessions[player.UserId] = data
	DataService.SyncClient(player)

	for _, cb in ipairs(onLoadedCallbacks) do
		task.spawn(cb, player, data)
	end
end

function DataService.SavePlayer(player: Player)
	local d = sessions[player.UserId]
	if not d or not useCloudDataStore or not dataStore then
		return
	end
	local key = "NRR_Player_" .. tostring(player.UserId)
	for attempt = 1, 3 do
		local ok = pcall(function()
			dataStore:SetAsync(key, d)
		end)
		if ok then
			break
		end
		task.wait(0.6 * attempt)
	end
end

function DataService.Init(remotes: Folder)
	syncRemote = remotes:WaitForChild("SyncProgression") :: RemoteEvent

	if not useCloudDataStore then
		print("[DataService] Local unpublished Studio place detected — using safe in-memory session storage (cloud DataStores activate automatically once published).")
	end

	Players.PlayerAdded:Connect(function(player)
		loadPlayer(player)
	end)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(loadPlayer, p)
	end

	Players.PlayerRemoving:Connect(function(player)
		DataService.SavePlayer(player)
		sessions[player.UserId] = nil
	end)

	game:BindToClose(function()
		for _, p in ipairs(Players:GetPlayers()) do
			DataService.SavePlayer(p)
		end
	end)

	-- Autosave loop every 120s
	task.spawn(function()
		while true do
			task.wait(120)
			for _, p in ipairs(Players:GetPlayers()) do
				DataService.SavePlayer(p)
			end
		end
	end)
end

return DataService
