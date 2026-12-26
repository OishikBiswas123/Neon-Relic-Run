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
local HUDController = require(Controllers.HUDController)
local MovementController = require(Controllers.MovementController)

WorldVFXController.Init()
HUDController.Init()
MovementController.Init(remotes, HUDController)

local portalTransition = remotes:WaitForChild("PortalTransition") :: RemoteEvent
local notify = remotes:WaitForChild("Notify") :: RemoteEvent

portalTransition.OnClientEvent:Connect(function(title: string, subtitle: string)
	HUDController.PlayPortalTransition(title, subtitle)
end)

notify.OnClientEvent:Connect(function(message: string, kind: string?)
	HUDController.ShowToast(message, kind)
end)

task.delay(1.1, function()
	HUDController.ShowToast("Welcome to The Neon Sanctuary! Step into the Crystal Kingdom portal ahead.", "info")
end)

print("[NeonRelicRun] Client Phase 1 initialized cleanly.")

