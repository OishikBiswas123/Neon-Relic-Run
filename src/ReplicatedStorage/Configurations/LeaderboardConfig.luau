--!strict
-- LeaderboardConfig.luau
-- Single source of truth for Phase 4 leaderboard categories, stat sources,
-- ordering rules, bounds, and DataStore traffic controls.

export type LeaderboardCategory = {
	Id: string,
	DisplayName: string,
	SourceField: string,
	Direction: string, -- "Higher" keeps the maximum; "Lower" keeps the minimum.
	StoreName: string,
	MinValue: number,
	MaxValue: number,
	Format: string, -- "Time" or "Integer"
}

local MAX_STAT_VALUE = 1_000_000_000_000

local function makeCategory(
	id: string,
	displayName: string,
	sourceField: string,
	direction: string,
	storeName: string,
	minValue: number,
	maxValue: number,
	format: string
): LeaderboardCategory
	return table.freeze({
		Id = id,
		DisplayName = displayName,
		SourceField = sourceField,
		Direction = direction,
		StoreName = storeName,
		MinValue = minValue,
		MaxValue = maxValue,
		Format = format,
	})
end

local categories: { LeaderboardCategory } = table.freeze({
	makeCategory(
		"CrystalSpeedrun",
		"Crystal Speedrun",
		"BestCrystalTimeMs",
		"Lower",
		"NRR_LB_CrystalSpeedrun_v1",
		1,
		86_400_000,
		"Time"
	),
	makeCategory(
		"SentinelVictories",
		"Sentinel Victories",
		"TotalDefeats",
		"Higher",
		"NRR_LB_SentinelVictories_v1",
		1,
		MAX_STAT_VALUE,
		"Integer"
	),
	makeCategory(
		"LifetimeRelicEnergy",
		"Lifetime Relic Energy",
		"LifetimeEnergy",
		"Higher",
		"NRR_LB_LifetimeRelicEnergy_v1",
		1,
		MAX_STAT_VALUE,
		"Integer"
	),
	makeCategory(
		"LifetimeCrystalFragments",
		"Lifetime Crystal Fragments",
		"LifetimeFragments",
		"Higher",
		"NRR_LB_LifetimeCrystalFragments_v1",
		1,
		MAX_STAT_VALUE,
		"Integer"
	),
})

local byId: { [string]: LeaderboardCategory } = {}
for _, category in ipairs(categories) do
	byId[category.Id] = category
end

return table.freeze({
	Categories = categories,
	ById = table.freeze(byId),

	-- Read/presentation limits.
	TopN = 25,
	ServerTopN = 25,
	MaxDisplayNameLength = 32,

	-- OrderedDataStore read cache and request limits. List reads are limited to
	-- 5 + 2 * players per minute; a 60s cache/backoff across four categories
	-- keeps worst-case reads at 4 per minute even with one player.
	GlobalCacheTtlSeconds = 60,
	GlobalFailureBackoffSeconds = 60,
	RequestCooldownSeconds = 0.75,
	RequestRateLimitPerSecond = 2,
	NameCacheTtlSeconds = 21600,
	NameFailureCacheSeconds = 60,

	-- Coalesced write queue. Ordered writes are limited to 30 + 5 * players
	-- per minute. At most 4 writes per flush and flushes spaced at least 10s
	-- apart cap automated traffic at 24 writes per minute, below the
	-- one-player budget of 30 (and the control limit of 35).
	FlushIntervalSeconds = 20,
	DeferredFlushDelaySeconds = 1,
	MinFlushSpacingSeconds = 10,
	MaxWritesPerFlush = 4,
	MaxPendingEntries = 512,
	BackoffBaseSeconds = 5,
	BackoffMaxSeconds = 120,
	ShutdownFlushTimeoutSeconds = 8,
})
