--!strict
-- ClientBootstrap.client.luau
-- Single client entry point for NEON RELIC RUN: THE LOST DIMENSIONS.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Controllers = script.Parent:WaitForChild("ClientControllers")

local remotes = ReplicatedStorage:WaitForChild("Remotes", 15) :: Folder
if not remotes then
	warn("[NeonRelicRun] Remotes folder not found!")
	return
end

local WorldVFXController = require(Controllers.WorldVFXController)
local CollectibleVFXController = require(Controllers.CollectibleVFXController)
local HUDController = require(Controllers.HUDController)
local ProgressionUIController = require(Controllers.ProgressionUIController)
local MovementController = require(Controllers.MovementController)
local TimeTrialController = require(Controllers.TimeTrialController)

WorldVFXController.Init()
CollectibleVFXController.Init()
HUDController.Init()
local screenGui = HUDController.GetScreenGui()
if screenGui then
	ProgressionUIController.Init(screenGui, remotes, HUDController)
	HUDController.BindTabCallback(function(tabName: string)
		ProgressionUIController.OpenTab(tabName)
	end)
end
MovementController.Init(remotes, HUDController)
TimeTrialController.Init(remotes, HUDController)
HUDController.BindRecordsCallback(function()
	TimeTrialController.ShowRecordsPanel(true)
	end)

local portalTransition = remotes:WaitForChild("PortalTransition") :: RemoteEvent
local notify = remotes:WaitForChild("Notify") :: RemoteEvent
local collectibleClaimed = remotes:WaitForChild("CollectibleClaimed") :: RemoteEvent
local bossState = remotes:WaitForChild("BossState") :: RemoteEvent
local syncProgression = remotes:WaitForChild("SyncProgression") :: RemoteEvent
local requestProgressSync = remotes:WaitForChild("RequestProgressSync") :: RemoteEvent
local openStationModal = remotes:WaitForChild("OpenStationModal") :: RemoteEvent

portalTransition.OnClientEvent:Connect(function(title: string, subtitle: string)
	HUDController.PlayPortalTransition(title, subtitle)
end)

notify.OnClientEvent:Connect(function(message: string, kind: string?)
	HUDController.ShowToast(message, kind)
end)

collectibleClaimed.OnClientEvent:Connect(function(id: string, pos: Vector3, kind: string)
	CollectibleVFXController.OnClaimed(id, pos, kind)
end)

bossState.OnClientEvent:Connect(function(visible: boolean, name: string, hp: number, maxHp: number)
	HUDController.SetBossState(visible, name, hp, maxHp)
end)

syncProgression.OnClientEvent:Connect(function(snapshot: any)
	ProgressionUIController.OnProgressionSynced(snapshot)
end)

-- Fetch the current server snapshot now that our remotes are connected.
requestProgressSync:FireServer()

openStationModal.OnClientEvent:Connect(function(tabName: string)
	ProgressionUIController.OpenTab(tabName)
end)

local trialState = remotes:WaitForChild("TrialState") :: RemoteEvent
trialState.OnClientEvent:Connect(function(state: any)
	TimeTrialController.OnTrialState(state)
end)

task.delay(1.1, function()
	HUDController.ShowToast("Welcome to The Neon Sanctuary! Step into the Crystal Kingdom portal ahead.", "info")
end)

print("[NeonRelicRun] Client Phase 3 initialized cleanly.")
