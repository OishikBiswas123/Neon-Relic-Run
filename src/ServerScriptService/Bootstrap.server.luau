--!strict
-- Bootstrap.server.luau
-- Single server entry point for NEON RELIC RUN: THE LOST DIMENSIONS.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerSystems = script.Parent:WaitForChild("ServerSystems")

local Names = require(ReplicatedStorage.Shared.RemoteNames)

-- Ensure Remotes folder and all declared RemoteEvents exist
local remotes = ReplicatedStorage:FindFirstChild("Remotes")
if not remotes then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end

for _, remoteName in pairs(Names) do
	if not remotes:FindFirstChild(remoteName) then
		local re = Instance.new("RemoteEvent")
		re.Name = remoteName
		re.Parent = remotes
	end
end

local SecurityService = require(ServerSystems.SecurityService)
local DataService = require(ServerSystems.DataService)
local LeaderboardService = require(ServerSystems.LeaderboardService)
local TimeTrialService = require(ServerSystems.TimeTrialService)
local PetService = require(ServerSystems.PetService)
local CurrencyService = require(ServerSystems.CurrencyService)
local MissionService = require(ServerSystems.MissionService)
local UpgradeService = require(ServerSystems.UpgradeService)
local PlayerService = require(ServerSystems.PlayerService)
local CheckpointService = require(ServerSystems.CheckpointService)
local ObstacleService = require(ServerSystems.ObstacleService)
local CollectibleService = require(ServerSystems.CollectibleService)
local GuardianService = require(ServerSystems.GuardianService)
local AbilityService = require(ServerSystems.AbilityService)
local PortalService = require(ServerSystems.PortalService)

SecurityService.Init()
DataService.Init(remotes)
LeaderboardService.Init(remotes)
TimeTrialService.Init(remotes)
CurrencyService.Init(remotes)
MissionService.Init(remotes)
PetService.Init(remotes)
UpgradeService.Init(remotes)
PlayerService.Init()
CheckpointService.Init(remotes)
ObstacleService.Init()
CollectibleService.Init(remotes)
GuardianService.Init(remotes)
AbilityService.Init(remotes)
PortalService.Init(remotes)

-- Hook progression events once: achievements, then leaderboard projection sync.
DataService.OnPlayerLoaded(function(player, _data)
	LeaderboardService.SyncFromData(player)
end)
CurrencyService.OnProgress(function(player)
	MissionService.EvaluateAchievements(player)
	LeaderboardService.SyncFromData(player)
end)
PetService.OnPetAdopted(function(player)
	MissionService.EvaluateAchievements(player)
end)

print("[NeonRelicRun] Server Phase 4 Stage 1 initialized cleanly.")

