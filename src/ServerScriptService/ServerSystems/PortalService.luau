--!strict
-- PortalService.luau
-- Server-authoritative dimension portal entry, return portal, and Hub station previews.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DimensionsConfig = require(ReplicatedStorage.Configurations.DimensionsConfig)
local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local CheckpointService = require(script.Parent.CheckpointService)
local PlayerService = require(script.Parent.PlayerService)
local SecurityService = require(script.Parent.SecurityService)

local PortalService = {}

local lastPortalUse: { [number]: number } = {}
local dimById: { [string]: any } = {}
for _, d in ipairs(DimensionsConfig) do
	dimById[d.Id] = d
end

function PortalService.Init(remotes: Folder)
	local portalTransition = remotes:WaitForChild("PortalTransition") :: RemoteEvent
	local notify = remotes:WaitForChild("Notify") :: RemoteEvent

	Players.PlayerRemoving:Connect(function(player)
		lastPortalUse[player.UserId] = nil
	end)

	local function canUsePortal(player: Player): boolean
		local now = os.clock()
		local last = lastPortalUse[player.UserId] or 0
		if now - last < GameConfig.Security.PortalCooldown then
			return false
		end
		lastPortalUse[player.UserId] = now
		return true
	end

	local function enterDimension(player: Player, dimId: string, gatePart: BasePart?)
		if not SecurityService.Allow(player, "Portal", 4) then
			return
		end
		if not canUsePortal(player) then
			return
		end
		local dim = dimById[dimId]
		if not dim then
			return
		end
		if gatePart and not SecurityService.IsNearPosition(player, gatePart.Position, GameConfig.Security.PortalMaxDistance) then
			return
		end

		local unlocked = dim.UnlockedByDefault == true
			or (dimId == "LavaAbyss" and player:GetAttribute("UnlockedLavaAbyss") == true)
		if not unlocked then
			notify:FireClient(player, dim.Name .. " is locked — " .. dim.UnlockRequirementText, "warning")
			return
		end

		if dimId == "CrystalKingdom" then
			portalTransition:FireClient(player, "Crystal Kingdom", "Entering The Lost Crystal Dimension...")
			task.delay(0.45, function()
				if player.Parent then
					player:SetAttribute("CurrentDimension", "CrystalKingdom")
					CheckpointService.ResetForDimension(player, "CrystalKingdom")
					PlayerService.TeleportCharacter(player, GameConfig.CrystalGateway.ArrivalPosition, GameConfig.CrystalGateway.ArrivalLookAt)
				end
			end)
			task.delay(1.0, function()
				if player.Parent then
					notify:FireClient(player, "Welcome to Crystal Kingdom! Cross the bridge, find the secret chamber & defeat The Crystal Sentinel!", "success")
				end
			end)
		elseif dimId == "LavaAbyss" then
			notify:FireClient(player, "Lava Abyss is UNLOCKED! Its full volcanic world arrives in Phase 5.", "success")
		end
	end

	local function returnToHub(player: Player, gatePart: BasePart?)
		if not SecurityService.Allow(player, "Portal", 4) then
			return
		end
		if not canUsePortal(player) then
			return
		end
		if gatePart and not SecurityService.IsNearPosition(player, gatePart.Position, GameConfig.Security.PortalMaxDistance) then
			return
		end
		portalTransition:FireClient(player, "The Neon Sanctuary", "Returning to Hub...")
		task.delay(0.45, function()
			if player.Parent then
				player:SetAttribute("CurrentDimension", "NeonSanctuary")
				CheckpointService.ResetForDimension(player, "NeonSanctuary")
				PlayerService.TeleportCharacter(player, GameConfig.Hub.SpawnPosition, GameConfig.Hub.SpawnLookAt)
			end
		end)
		task.delay(1.0, function()
			if player.Parent then
				notify:FireClient(player, "Returned to The Neon Sanctuary.", "info")
			end
		end)
	end

	-- Connect Hub Dimension Portals
	local portalsFolder = Workspace:FindFirstChild("Portals")
	if portalsFolder then
		for _, portalModel in ipairs(portalsFolder:GetChildren()) do
			local dimId = portalModel:GetAttribute("DimensionId")
			local gate = portalModel:FindFirstChild("Gate")
			if typeof(dimId) == "string" and gate and gate:IsA("BasePart") then
				local prompt = gate:FindFirstChildOfClass("ProximityPrompt")
				if prompt then
					prompt.Triggered:Connect(function(player)
						enterDimension(player, dimId, gate)
					end)
				end
				-- Touch trigger for unlocked Crystal Kingdom portal for seamless obby feel
				if dimId == "CrystalKingdom" then
					gate.Touched:Connect(function(hit)
						local char = hit.Parent
						local player = char and Players:GetPlayerFromCharacter(char)
						if player then
							enterDimension(player, dimId, gate)
						end
					end)
				end
			end
		end
	end

	-- Connect ALL Return Portals inside Crystal Kingdom (Start & Victory!)
	local ckFolder = Workspace:FindFirstChild("Dimensions") and Workspace.Dimensions:FindFirstChild("CrystalKingdom")
	local ckPortals = ckFolder and ckFolder:FindFirstChild("Portals")
	if ckPortals then
		for _, retModel in ipairs(ckPortals:GetChildren()) do
			local retGate = retModel:FindFirstChild("ReturnGate")
			if retGate and retGate:IsA("BasePart") then
				local prompt = retGate:FindFirstChildOfClass("ProximityPrompt")
				if prompt then
					prompt.Triggered:Connect(function(player)
						returnToHub(player, retGate)
					end)
				end
				retGate.Touched:Connect(function(hit)
					if retGate.Transparency > 0.6 then
						return -- Ignore closed Victory Portal before boss defeat
					end
					local char = hit.Parent
					local player = char and Players:GetPlayerFromCharacter(char)
					if player then
						returnToHub(player, retGate)
					end
				end)
			end
		end
	end

	-- Connect Hub Station Prompts -> open real Phase 3 live modals!
	local openModalRemote = remotes:WaitForChild("OpenStationModal") :: RemoteEvent
	local hub = Workspace:FindFirstChild("Hub")
	local stationsFolder = hub and hub:FindFirstChild("Stations")
	if stationsFolder then
		local modalMap = {
			Upgrades = "UPGRADES",
			Pets = "PETS",
			Museum = "COLLECTION",
			Quests = "MISSIONS",
		}
		local stationMessages = {
			Leaderboard = "Hall of Records arrives in Phase 4 (Global & server leaderboards).",
			Shop = "Cosmetic Shop arrives in Phase 6 (Optional trails, auras & outfits).",
		}
		for _, station in ipairs(stationsFolder:GetChildren()) do
			local base = station:FindFirstChild("Base")
			local prompt = base and base:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt.ActionText = "Open"
				local targetModal = modalMap[station.Name]
				local msg = stationMessages[station.Name]
				prompt.Triggered:Connect(function(player)
					if not SecurityService.Allow(player, "Station", 4) then
						return
					end
					if targetModal then
						openModalRemote:FireClient(player, targetModal)
					elseif msg then
						notify:FireClient(player, msg, "info")
					end
				end)
			end
		end
	end
end

return PortalService
