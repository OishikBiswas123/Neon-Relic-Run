--!strict
-- UpgradeService.luau
-- Server-authoritative ability upgrade purchases (strictly Relic Energy).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UpgradesConfig = require(ReplicatedStorage.Configurations.UpgradesConfig)
local DataService = require(script.Parent.DataService)
local SecurityService = require(script.Parent.SecurityService)

local UpgradeService = {}

local cfgById: { [string]: any } = {}
for _, u in ipairs(UpgradesConfig) do
	cfgById[u.Id] = u
end

function UpgradeService.ApplyToPlayer(player: Player)
	local d = DataService.Get(player)
	if not d then
		return
	end
	local spdLv = math.clamp(d.Upgrades.SpeedSurge or 1, 1, cfgById.SpeedSurge.MaxLevel)
	local dashLv = math.clamp(d.Upgrades.RapidDash or 1, 1, cfgById.RapidDash.MaxLevel)
	local jumpLv = math.clamp(d.Upgrades.SkyLeap or 1, 1, cfgById.SkyLeap.MaxLevel)
	local magLv = math.clamp(d.Upgrades.RelicMagnet or 1, 1, cfgById.RelicMagnet.MaxLevel)
	local glideLv = math.clamp(d.Upgrades.EnergyGlide or 1, 1, cfgById.EnergyGlide.MaxLevel)

	local walkSpeed = cfgById.SpeedSurge.Values[spdLv]
	local dashCd = cfgById.RapidDash.Values[dashLv]
	local jumpVel = cfgById.SkyLeap.Values[jumpLv]
	local magRad = cfgById.RelicMagnet.Values[magLv]
	local hasGlide = cfgById.EnergyGlide.Values[glideLv] >= 1

	player:SetAttribute("WalkSpeedStat", walkSpeed)
	player:SetAttribute("DashCooldown", dashCd)
	player:SetAttribute("DoubleJumpVelocity", jumpVel)
	player:SetAttribute("MagnetRadius", magRad)
	player:SetAttribute("HasGlide", hasGlide)

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = walkSpeed
	end
end

function UpgradeService.Init(remotes: Folder)
	local reqUpgrade = remotes:WaitForChild("RequestUpgrade") :: RemoteEvent
	local notify = remotes:WaitForChild("Notify") :: RemoteEvent

	DataService.OnPlayerLoaded(function(player)
		UpgradeService.ApplyToPlayer(player)
		player.CharacterAdded:Connect(function(character)
			-- Apply attributes immediately, then re-apply once the Humanoid exists.
			UpgradeService.ApplyToPlayer(player)
			local hum = character:WaitForChild("Humanoid", 10)
			if hum and hum:IsA("Humanoid") and player.Parent then
				UpgradeService.ApplyToPlayer(player)
			end
		end)
	end)

	reqUpgrade.OnServerEvent:Connect(function(player, upgradeId)
		if not SecurityService.Allow(player, "Upgrade", 4) then
			return
		end
		if typeof(upgradeId) ~= "string" then
			return
		end
		local cfg = cfgById[upgradeId]
		local d = DataService.Get(player)
		if not cfg or not d then
			return
		end
		local curLv = d.Upgrades[upgradeId] or 1
		if curLv >= cfg.MaxLevel then
			notify:FireClient(player, cfg.Name .. " is already MAX level!", "info")
			return
		end
		local cost = cfg.BaseCost + (curLv - 1) * cfg.CostStep
		if d.RelicEnergy < cost then
			notify:FireClient(player, string.format("Need %d Relic Energy for %s Lv.%d.", cost, cfg.Name, curLv + 1), "warning")
			return
		end
		d.RelicEnergy -= cost
		d.Upgrades[upgradeId] = curLv + 1
		UpgradeService.ApplyToPlayer(player)
		DataService.SyncClient(player)
		notify:FireClient(player, string.format("Upgraded %s to Lv.%d!", cfg.Name, curLv + 1), "success")
	end)
end

return UpgradeService
