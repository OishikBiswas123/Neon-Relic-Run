--!strict
-- CurrencyService.luau
-- Server-authoritative XP, Level-up curve, Relic Energy, Star Tokens, and Dimension Fragments.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local DataService = require(script.Parent.DataService)
local PetService = require(script.Parent.PetService)

local CurrencyService = {}
local notifyRemote: RemoteEvent? = nil
local onProgressCallbacks: { (Player) -> () } = {}

function CurrencyService.OnProgress(cb: (Player) -> ())
	table.insert(onProgressCallbacks, cb)
end

local function emitProgress(player: Player)
	for _, cb in ipairs(onProgressCallbacks) do
		task.spawn(cb, player)
	end
end

function CurrencyService.Init(remotes: Folder)
	notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent
end

function CurrencyService.AddCurrency(player: Player, attrName: string, amount: number)
	if not player or not player.Parent or amount <= 0 then
		return
	end
	local finalAmount = math.floor(amount)
	if attrName == "RelicEnergy" then
		finalAmount = math.max(1, math.floor(amount * PetService.GetEnergyMultiplier(player) + 0.5))
	end

	local d = DataService.Get(player)
	if d then
		if attrName == "RelicEnergy" then
			DataService.EnsureDaily(player)
			d.RelicEnergy += finalAmount
			d.LifetimeEnergy += finalAmount
			d.DailyProgress.Energy += finalAmount
		elseif attrName == "StarTokens" then
			d.StarTokens += finalAmount
		elseif attrName == "DimensionFragments" then
			DataService.EnsureDaily(player)
			d.DimensionFragments += finalAmount
			d.LifetimeFragments += finalAmount
			d.DailyProgress.Fragments += finalAmount
		end
		DataService.SyncClient(player)
		emitProgress(player)
	else
		local current = (player:GetAttribute(attrName) or 0) :: number
		player:SetAttribute(attrName, current + finalAmount)
	end
end

function CurrencyService.AddXP(player: Player, amount: number)
	if not player or not player.Parent or amount <= 0 then
		return
	end
	local d = DataService.Get(player)
	if not d then
		return
	end
	DataService.EnsureDaily(player)
	d.XP += math.floor(amount)
	local leveledUp = false
	while d.XP >= d.XPToNext do
		d.XP -= d.XPToNext
		d.Level += 1
		leveledUp = true
		d.XPToNext = math.floor(GameConfig.Progression.BaseXPToLevel * (GameConfig.Progression.XPGrowthPerLevel ^ (d.Level - 1)))
	end
	DataService.SyncClient(player)
	if leveledUp then
		if notifyRemote then
			notifyRemote:FireClient(player, "LEVEL UP! You reached Explorer Level " .. tostring(d.Level) .. "!", "success")
		end
		emitProgress(player)
	end
end

return CurrencyService
