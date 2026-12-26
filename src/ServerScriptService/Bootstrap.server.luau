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
local CurrencyService = require(ServerSystems.CurrencyService)
local PlayerService = require(ServerSystems.PlayerService)
local CheckpointService = require(ServerSystems.CheckpointService)
local ObstacleService = require(ServerSystems.ObstacleService)
local CollectibleService = require(ServerSystems.CollectibleService)
local GuardianService = require(ServerSystems.GuardianService)
local AbilityService = require(ServerSystems.AbilityService)
local PortalService = require(ServerSystems.PortalService)

SecurityService.Init()
CurrencyService.Init(remotes)
PlayerService.Init()
CheckpointService.Init(remotes)
ObstacleService.Init()
CollectibleService.Init(remotes)
GuardianService.Init(remotes)
AbilityService.Init(remotes)
PortalService.Init(remotes)

print("[NeonRelicRun] Server Phase 2 initialized cleanly.")

