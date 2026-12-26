--!strict
-- MissionService.luau
-- Server-authoritative Daily Missions & automatic permanent Achievements.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MissionsConfig = require(ReplicatedStorage.Configurations.MissionsConfig)
local DataService = require(script.Parent.DataService)
local CurrencyService = require(script.Parent.CurrencyService)
local SecurityService = require(script.Parent.SecurityService)

local MissionService = {}
local notifyRemote: RemoteEvent? = nil

local function getStatValue(d: any, key: string): number
	if key == "PetCount" then
		return #d.Pets
	end
	local v = d[key]
	if typeof(v) == "number" then
		return v
	elseif typeof(v) == "boolean" then
		return v and 1 or 0
	end
	return 0
end

function MissionService.EvaluateAchievements(player: Player)
	local d = DataService.Get(player)
	if not d then
		return
	end
	local unlockedAny = false
	for _, ach in ipairs(MissionsConfig.Achievements) do
		if not d.Achievements[ach.Id] then
			if getStatValue(d, ach.StatKey) >= ach.Goal then
				d.Achievements[ach.Id] = true
				unlockedAny = true
				d.StarTokens += ach.RewardStars
				if notifyRemote then
					notifyRemote:FireClient(player, string.format("ACHIEVEMENT: %s! (+%d Stars)", ach.Title, ach.RewardStars), "success")
				end
			end
		end
	end
	if unlockedAny then
		DataService.SyncClient(player)
	end
end

function MissionService.Init(remotes: Folder)
	notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent
	local claimRemote = remotes:WaitForChild("RequestClaimMission") :: RemoteEvent

	claimRemote.OnServerEvent:Connect(function(player, missionId)
		if not SecurityService.Allow(player, "Mission", 4) or typeof(missionId) ~= "string" then
			return
		end
		local d = DataService.Get(player)
		if not d or d.ClaimedMissions[missionId] then
			return
		end
		local found = nil
		for _, m in ipairs(MissionsConfig.DailyMissions) do
			if m.Id == missionId then
				found = m
				break
			end
		end
		if not found then
			return
		end
		if getStatValue(d, found.StatKey) < found.Goal then
			notifyRemote:FireClient(player, "Mission not complete yet!", "warning")
			return
		end
		d.ClaimedMissions[missionId] = true
		CurrencyService.AddCurrency(player, "StarTokens", found.RewardStars)
		CurrencyService.AddXP(player, found.RewardXP)
		DataService.SyncClient(player)
		notifyRemote:FireClient(player, string.format("Mission Claimed! +%d Stars, +%d XP", found.RewardStars, found.RewardXP), "success")
	end)
end

return MissionService
