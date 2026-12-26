--!strict
-- RemoteNames.luau
-- Single registry of RemoteEvent names created by Server Bootstrap.

local RemoteNames = {
	RequestDash = "RequestDash",
	DashVFX = "DashVFX",
	RequestPortalEnter = "RequestPortalEnter",
	PortalTransition = "PortalTransition",
	Notify = "Notify",
}

return table.freeze(RemoteNames)

