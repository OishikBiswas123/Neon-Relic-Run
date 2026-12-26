--!strict
-- CollectibleService.luau
-- Server-authoritative per-player collectibles with anti-duplicate protection.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CurrencyService = require(script.Parent.CurrencyService)
local DataService = require(script.Parent.DataService)

local CollectibleService = {}

local collectedByUser: { [number]: { [string]: boolean } } = {}

function CollectibleService.Init(remotes: Folder)
	local claimedRemote = remotes:WaitForChild("CollectibleClaimed") :: RemoteEvent
	local notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent

	Players.PlayerRemoving:Connect(function(player)
		collectedByUser[player.UserId] = nil
	end)

	local pickups: { { part: BasePart, id: string, kind: string, value: number } } = {}
	local dimensions = Workspace:FindFirstChild("Dimensions")
	if dimensions then
		for _, dimFolder in ipairs(dimensions:GetChildren()) do
			local colFolder = dimFolder:FindFirstChild("Collectibles")
			if colFolder then
				for _, obj in ipairs(colFolder:GetChildren()) do
					if obj:IsA("BasePart") then
						local id = obj:GetAttribute("CollectibleId")
						local kind = obj:GetAttribute("Kind")
						local value = obj:GetAttribute("Value")
						if typeof(id) == "string" and typeof(kind) == "string" then
							table.insert(pickups, {
								part = obj,
								id = id,
								kind = kind,
								value = typeof(value) == "number" and value or 1,
							})
						end
					end
				end
			end
		end
	end

	-- Server proximity loop so pickups feel generous & work smoothly even while dashing
	local accum = 0
	RunService.Heartbeat:Connect(function(dt)
		accum += dt
		if accum < 0.1 then
			return
		end
		accum = 0

		for _, player in ipairs(Players:GetPlayers()) do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local seen = collectedByUser[player.UserId]
				if not seen then
					seen = {}
					collectedByUser[player.UserId] = seen
				end
				local pPos = hrp.Position
				for _, item in ipairs(pickups) do
					if not seen[item.id] then
						local magRadius = (player:GetAttribute("MagnetRadius") or 6.2) :: number
						local radius = (item.kind == "SecretChest") and math.max(8.5, magRadius * 0.75) or magRadius
						if (pPos - item.part.Position).Magnitude <= radius then
							seen[item.id] = true
							claimedRemote:FireClient(player, item.id, item.part.Position, item.kind)

							if item.kind == "RelicEnergy" then
								CurrencyService.AddCurrency(player, "RelicEnergy", item.value)
								CurrencyService.AddXP(player, 8)
							elseif item.kind == "CrystalFragment" then
								CurrencyService.AddCurrency(player, "DimensionFragments", item.value)
								CurrencyService.AddCurrency(player, "RelicEnergy", 25)
								CurrencyService.AddXP(player, 24)
								notifyRemote:FireClient(player, "Crystal Fragment collected! (+1 Shard, +25 Energy)", "success")
							elseif item.kind == "SecretChest" then
								local d = DataService.Get(player)
								if d then
									DataService.EnsureDaily(player)
									d.FoundSecret = math.max(d.FoundSecret, 1)
									d.DailyProgress.Secret += 1
								end
								CurrencyService.AddCurrency(player, "DimensionFragments", 3)
								CurrencyService.AddCurrency(player, "RelicEnergy", 100)
								CurrencyService.AddCurrency(player, "StarTokens", 15)
								CurrencyService.AddXP(player, 65)
								notifyRemote:FireClient(player, "HIDDEN CHAMBER FOUND! +3 Shards, +100 Energy, +15 Stars!", "success")
							end
						end
					end
				end
			end
		end
	end)
end

return CollectibleService
