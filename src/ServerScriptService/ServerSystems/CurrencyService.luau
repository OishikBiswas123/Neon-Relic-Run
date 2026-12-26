--!strict
-- CurrencyService.luau
-- Server-authoritative XP, Level-up curve, Relic Energy, Star Tokens, and Dimension Fragments.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)

local CurrencyService = {}
local notifyRemote: RemoteEvent? = nil

function CurrencyService.Init(remotes: Folder)
	notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent
end

function CurrencyService.AddCurrency(player: Player, attrName: string, amount: number)
	if not player or not player.Parent or amount <= 0 then
		return
	end
	local current = (player:GetAttribute(attrName) or 0) :: number
	player:SetAttribute(attrName, current + math.floor(amount))
end

function CurrencyService.AddXP(player: Player, amount: number)
	if not player or not player.Parent or amount <= 0 then
		return
	end
	local level = (player:GetAttribute("Level") or 1) :: number
	local xp = (player:GetAttribute("XP") or 0) :: number
	local xpToNext = (player:GetAttribute("XPToNext") or GameConfig.Progression.BaseXPToLevel) :: number

	xp += math.floor(amount)
	local leveledUp = false
	while xp >= xpToNext do
		xp -= xpToNext
		level += 1
		leveledUp = true
		xpToNext = math.floor(GameConfig.Progression.BaseXPToLevel * (GameConfig.Progression.XPGrowthPerLevel ^ (level - 1)))
	end

	player:SetAttribute("Level", level)
	player:SetAttribute("XP", xp)
	player:SetAttribute("XPToNext", xpToNext)

	if leveledUp and notifyRemote then
		notifyRemote:FireClient(player, "LEVEL UP! You reached Explorer Level " .. tostring(level) .. "!", "success")
	end
end

return CurrencyService

