--!strict
-- GameConfig.luau
-- Core gameplay tuning constants for NEON RELIC RUN: THE LOST DIMENSIONS.

local GameConfig = {
	GameTitle = "NEON RELIC RUN",
	GameSubtitle = "THE LOST DIMENSIONS",
	HubName = "THE NEON SANCTUARY",

	Movement = {
		BaseWalkSpeed = 22,
		BaseJumpHeight = 9.5,
		DoubleJumpVelocity = 56,
		DashSpeed = 80,
		DashDuration = 0.22,
		DashCooldown = 2.0,
		CoyoteTime = 0.14,
		VoidRespawnY = -45,
	},

	Hub = {
		SpawnPosition = Vector3.new(0, 4.5, 42),
		SpawnLookAt = Vector3.new(0, 6, -64),
	},

	CrystalGateway = {
		ArrivalPosition = Vector3.new(0, 22.5, -280),
		ArrivalLookAt = Vector3.new(0, 22.5, -340),
	},

	Abilities = {
		{ Id = "DoubleJump", Name = "DOUBLE JUMP", UnlockedByDefault = true, Cooldown = 0 },
		{ Id = "Dash", Name = "NEON DASH", UnlockedByDefault = true, Cooldown = 2.0 },
		{ Id = "Magnet", Name = "MAGNET", UnlockedByDefault = false, Cooldown = 8.0 },
		{ Id = "Glide", Name = "GLIDE", UnlockedByDefault = false, Cooldown = 0 },
		{ Id = "TimeDistort", Name = "TIME WARP", UnlockedByDefault = false, Cooldown = 14.0 },
	},

	Progression = {
		BaseXPToLevel = 100,
		XPGrowthPerLevel = 1.35,
	},

	Security = {
		PortalMaxDistance = 26,
		PortalCooldown = 1.6,
		RemoteRateLimitPerSec = 10,
	},

	Monetization = {
		LivePurchasesEnabled = false,
	},
}

return table.freeze(GameConfig)

