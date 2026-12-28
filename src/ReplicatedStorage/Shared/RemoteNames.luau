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
	SyncProgression = "SyncProgression",
	RequestProgressSync = "RequestProgressSync",
	RequestUpgrade = "RequestUpgrade",
	RequestAdoptPet = "RequestAdoptPet",
	RequestEquipPet = "RequestEquipPet",
	RequestUnequipPet = "RequestUnequipPet",
	RequestClaimMission = "RequestClaimMission",
	OpenStationModal = "OpenStationModal",
	RequestLeaderboard = "RequestLeaderboard",
	LeaderboardData = "LeaderboardData",
	RequestStartTrial = "RequestStartTrial",
	TrialState = "TrialState",
}

return table.freeze(RemoteNames)
