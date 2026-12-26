--!strict
-- UpgradesConfig.luau
-- Progressive movement & utility ability upgrades (earned strictly with Relic Energy).

local UpgradesConfig = {
	{
		Id = "SpeedSurge",
		Name = "Speed Surge",
		Description = "Increases running speed across every dimension.",
		MaxLevel = 5,
		BaseCost = 40,
		CostStep = 45,
		Values = { 22, 24, 26, 28, 31 }, -- WalkSpeed
		Unit = "SPD",
		AccentColor = Color3.fromHex("#45E4FF"),
	},
	{
		Id = "RapidDash",
		Name = "Rapid Dash",
		Description = "Reduces Neon Dash cooldown for faster parkour flow.",
		MaxLevel = 5,
		BaseCost = 50,
		CostStep = 55,
		Values = { 2.0, 1.75, 1.5, 1.25, 1.0 }, -- Cooldown seconds
		Unit = "s CD",
		AccentColor = Color3.fromHex("#FF4FA3"),
	},
	{
		Id = "SkyLeap",
		Name = "Sky Leap",
		Description = "Boosts Double Jump height for reaching high secrets.",
		MaxLevel = 5,
		BaseCost = 55,
		CostStep = 60,
		Values = { 56, 60, 64, 69, 74 }, -- DoubleJumpVelocity
		Unit = "PWR",
		AccentColor = Color3.fromHex("#3D7BFF"),
	},
	{
		Id = "RelicMagnet",
		Name = "Relic Magnet",
		Description = "Expands collectible pickup radius automatically.",
		MaxLevel = 5,
		BaseCost = 60,
		CostStep = 65,
		Values = { 6.2, 9.0, 12.0, 15.5, 19.0 }, -- Pickup studs
		Unit = "STUD",
		AccentColor = Color3.fromHex("#3AF2C6"),
	},
	{
		Id = "EnergyGlide",
		Name = "Energy Glide",
		Description = "Unlock controlled gliding by holding Jump mid-air.",
		MaxLevel = 2,
		BaseCost = 90,
		CostStep = 110,
		Values = { 0, 1 }, -- 0 = locked, 1 = unlocked
		Unit = "UNLOCK",
		AccentColor = Color3.fromHex("#8A5CFF"),
	},
}

return table.freeze(UpgradesConfig)
