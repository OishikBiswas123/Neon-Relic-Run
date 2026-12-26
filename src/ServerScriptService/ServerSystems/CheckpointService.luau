--!strict
-- CheckpointService.luau
-- Reusable server-authoritative checkpoint manager across dimensions.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)

local CheckpointService = {}

type CheckpointEntry = { Order: number, SpawnPos: Vector3, DimensionId: string }
local activeCheckpoints: { [number]: CheckpointEntry } = {}
local notifyRemote: RemoteEvent? = nil

function CheckpointService.ResetForDimension(player: Player, dimensionId: string)
	if dimensionId == "CrystalKingdom" then
		activeCheckpoints[player.UserId] = {
			Order = 1,
			SpawnPos = GameConfig.CrystalGateway.ArrivalPosition,
			DimensionId = "CrystalKingdom",
		}
	else
		activeCheckpoints[player.UserId] = nil
	end
end

function CheckpointService.GetRespawnPos(player: Player): (Vector3, Vector3?)
	local dim = player:GetAttribute("CurrentDimension")
	if dim == "CrystalKingdom" then
		local entry = activeCheckpoints[player.UserId]
		if entry then
			return entry.SpawnPos, entry.SpawnPos + Vector3.new(0, 0, -25)
		end
		return GameConfig.CrystalGateway.ArrivalPosition, GameConfig.CrystalGateway.ArrivalLookAt
	end
	return GameConfig.Hub.SpawnPosition, GameConfig.Hub.SpawnLookAt
end

function CheckpointService.Init(remotes: Folder)
	notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent

	Players.PlayerRemoving:Connect(function(player)
		activeCheckpoints[player.UserId] = nil
	end)

	local dimensions = Workspace:FindFirstChild("Dimensions")
	if not dimensions then
		return
	end

	for _, dimFolder in ipairs(dimensions:GetChildren()) do
		local cpFolder = dimFolder:FindFirstChild("Checkpoints")
		if cpFolder then
			for _, cpModel in ipairs(cpFolder:GetChildren()) do
				local pad = cpModel:FindFirstChild("Pad")
				local ring = cpModel:FindFirstChild("Ring")
				local order = (cpModel:GetAttribute("Order") or 1) :: number
				local spawnPos = cpModel:GetAttribute("SpawnPos") :: Vector3?
				local dimId = (cpModel:GetAttribute("DimensionId") or dimFolder.Name) :: string
				if pad and pad:IsA("BasePart") and spawnPos then
					pad.Touched:Connect(function(hit)
						local char = hit.Parent
						local player = char and Players:GetPlayerFromCharacter(char)
						if not player then
							return
						end
						local current = activeCheckpoints[player.UserId]
						if not current or current.DimensionId ~= dimId or order > current.Order then
							activeCheckpoints[player.UserId] = {
								Order = order,
								SpawnPos = spawnPos,
								DimensionId = dimId,
							}
							if ring and ring:IsA("BasePart") then
								ring.Color = Color3.fromHex("#3AF2C6")
								ring.Transparency = 0.08
							end
							if notifyRemote and order > 1 then
								notifyRemote:FireClient(player, "Checkpoint " .. tostring(order) .. " reached! Progress saved.", "success")
							end
						end
					end)
				end
			end
		end
	end
end

return CheckpointService

