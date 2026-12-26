--!strict
-- PlayerService.luau
-- Manages initial replicated player stats, safe spawning, and void-fall recovery.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)

local PlayerService = {}

local function initAttributes(player: Player)
	-- DataService owns persisted progression attributes and syncs them on load.
	-- Only seed fallback defaults when a player joins before data has loaded so
	-- we never overwrite already-loaded or later-synced values.
	if player:GetAttribute("Level") == nil then
		player:SetAttribute("Level", 1)
		player:SetAttribute("XP", 0)
		player:SetAttribute("XPToNext", GameConfig.Progression.BaseXPToLevel)
		player:SetAttribute("RelicEnergy", 0)
		player:SetAttribute("StarTokens", 0)
		player:SetAttribute("DimensionFragments", 0)
		player:SetAttribute("CompletedCrystalKingdom", false)
		player:SetAttribute("UnlockedLavaAbyss", false)
	end
	player:SetAttribute("CurrentDimension", "NeonSanctuary")
	player:SetAttribute("UnlockedCrystalKingdom", true)
end

function PlayerService.TeleportCharacter(player: Player, targetPos: Vector3, lookAtPos: Vector3?)
	local character = player.Character
	if not character then
		return
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	local cf = if lookAtPos then CFrame.lookAt(targetPos, Vector3.new(lookAtPos.X, targetPos.Y, lookAtPos.Z)) else CFrame.new(targetPos)
	character:PivotTo(cf)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local hrp = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not hrp then
		return
	end

	local speedAttr = player:GetAttribute("WalkSpeedStat")
	humanoid.WalkSpeed = if typeof(speedAttr) == "number" then speedAttr else GameConfig.Movement.BaseWalkSpeed
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = GameConfig.Movement.BaseJumpHeight

	-- Orient spawned player along the heroic Relic Core -> Crystal Kingdom sightline
	task.defer(function()
		if player:GetAttribute("CurrentDimension") == "CrystalKingdom" then
			PlayerService.TeleportCharacter(player, GameConfig.CrystalGateway.ArrivalPosition, GameConfig.CrystalGateway.ArrivalLookAt)
		else
			PlayerService.TeleportCharacter(player, GameConfig.Hub.SpawnPosition, GameConfig.Hub.SpawnLookAt)
		end
	end)
end

function PlayerService.Init()
	local function setupPlayer(player: Player)
		initAttributes(player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
	end

	Players.PlayerAdded:Connect(setupPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(setupPlayer, player)
	end

	-- Server-side void-fall recovery loop (safe, lightweight check every 0.25s)
	local accum = 0
	RunService.Heartbeat:Connect(function(dt)
		accum += dt
		if accum < 0.25 then
			return
		end
		accum = 0
		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") and hrp.Position.Y < GameConfig.Movement.VoidRespawnY then
				local CheckpointService = require(script.Parent.CheckpointService)
				local pos, look = CheckpointService.GetRespawnPos(player)
				PlayerService.TeleportCharacter(player, pos, look)
			end
		end
	end)
end

return PlayerService
