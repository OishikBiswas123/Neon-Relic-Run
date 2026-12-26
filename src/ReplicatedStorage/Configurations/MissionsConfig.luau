--!strict
-- MissionsConfig.luau
-- Daily Missions (progress resets each UTC day) & permanent Exploration Achievements.

local MissionsConfig = {
	DailyMissions = {
		{
			Id = "Daily_Energy50",
			Title = "Gather 50 Relic Energy today",
			Track = "Energy",
			Goal = 50,
			RewardStars = 10,
			RewardXP = 60,
		},
		{
			Id = "Daily_Fragments2",
			Title = "Collect 2 Crystal Fragments today",
			Track = "Fragments",
			Goal = 2,
			RewardStars = 15,
			RewardXP = 80,
		},
		{
			Id = "Daily_Secret1",
			Title = "Discover a Hidden Chamber today",
			Track = "Secret",
			Goal = 1,
			RewardStars = 20,
			RewardXP = 100,
		},
		{
			Id = "Daily_Boss1",
			Title = "Defeat The Crystal Sentinel today",
			Track = "Boss",
			Goal = 1,
			RewardStars = 30,
			RewardXP = 150,
		},
	},

	Achievements = {
		{ Id = "Ach_Level2", Title = "Rising Explorer", Desc = "Reach Explorer Level 2", StatKey = "Level", Goal = 2, RewardStars = 10 },
		{ Id = "Ach_Energy250", Title = "Relic Collector", Desc = "Earn 250 total Relic Energy", StatKey = "LifetimeEnergy", Goal = 250, RewardStars = 15 },
		{ Id = "Ach_Frags5", Title = "Shard Hunter", Desc = "Collect 5 Dimension Fragments", StatKey = "LifetimeFragments", Goal = 5, RewardStars = 20 },
		{ Id = "Ach_Secret", Title = "Secret Seeker", Desc = "Find a Hidden Crystal Chamber", StatKey = "FoundSecret", Goal = 1, RewardStars = 25 },
		{ Id = "Ach_Sentinel", Title = "Sentinel Slayer", Desc = "Defeat The Crystal Sentinel", StatKey = "TotalDefeats", Goal = 1, RewardStars = 35 },
		{ Id = "Ach_FirstPet", Title = "First Companion", Desc = "Adopt your first Pet", StatKey = "PetCount", Goal = 1, RewardStars = 15 },
	},
}

return table.freeze(MissionsConfig)
