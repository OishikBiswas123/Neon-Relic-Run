--!strict
-- AbilityService.luau
-- Server-authoritative cooldown check for Dash + multiplayer VFX broadcast.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local SecurityService = require(script.Parent.SecurityService)

local AbilityService = {}

local lastDashByUser: { [number]: number } = {}

function AbilityService.Init(remotes: Folder)
	local requestDash = remotes:WaitForChild("RequestDash") :: RemoteEvent
	local dashVFX = remotes:WaitForChild("DashVFX") :: RemoteEvent

	Players.PlayerRemoving:Connect(function(player)
		lastDashByUser[player.UserId] = nil
	end)

	requestDash.OnServerEvent:Connect(function(player, direction)
		if not SecurityService.Allow(player, "Dash", 4) then
			return
		end
		if typeof(direction) ~= "Vector3" then
			return
		end
		local now = os.clock()
		local last = lastDashByUser[player.UserId] or 0
		-- DashCooldown is set by UpgradeService (RapidDash); fall back to base config.
		local rawCooldown = player:GetAttribute("DashCooldown")
		local dashCooldown = if typeof(rawCooldown) == "number" then rawCooldown else GameConfig.Movement.DashCooldown
		dashCooldown = math.max(0.1, dashCooldown)
		-- Allow small network jitter tolerance (0.15s) while enforcing cooldown
		if now - last < (dashCooldown - 0.15) then
			return
		end
		lastDashByUser[player.UserId] = now

		local flatDir = Vector3.new(direction.X, 0, direction.Z)
		if flatDir.Magnitude < 0.01 then
			return
		end
		dashVFX:FireAllClients(player.UserId, flatDir.Unit)
	end)
end

return AbilityService
