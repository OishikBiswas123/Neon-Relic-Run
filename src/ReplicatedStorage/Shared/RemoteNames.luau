--!strict
-- RemoteNames.luau
-- Single registry of RemoteEvent names created by Server Bootstrap.

local RemoteNames = {
	RequestDash = "RequestDash",
	DashVFX = "DashVFX",
	RequestPortalEnter = "RequestPortalEnter",
	PortalTransition = "PortalTransition",
	Notify = "Notify",
	CollectibleClaimed = "CollectibleClaimed",
	BossState = "BossState",
}

return table.freeze(RemoteNames)

