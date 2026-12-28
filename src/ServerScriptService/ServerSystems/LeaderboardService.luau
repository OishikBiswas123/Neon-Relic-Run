--!strict
-- LeaderboardService.luau
-- Server-authoritative leaderboard projections for Phase 4.
--
-- DataService remains the sole owner of player progression. This service only
-- mirrors monotonic stat values into per-category OrderedDataStores, keeps a
-- bounded retry queue, caches one-page global reads, computes live server
-- rankings, and answers validated read requests. Clients never submit scores.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Configurations.LeaderboardConfig)
local DataService = require(script.Parent.DataService)
local SecurityService = require(script.Parent.SecurityService)

type Category = {
	Id: string,
	DisplayName: string,
	SourceField: string,
	Direction: string,
	StoreName: string,
	MinValue: number,
	MaxValue: number,
	Format: string,
}

type BaseEntry = {
	Rank: number,
	UserId: number,
	Name: string,
	Value: number,
}

type PublicEntry = {
	Rank: number,
	Name: string,
	Value: number,
	IsSelf: boolean,
}

type GlobalCache = {
	Entries: { BaseEntry },
	UpdatedAt: number,
	ExpiresAt: number,
}

type GlobalFetchResult = {
	Ok: boolean,
	Entries: { BaseEntry },
	Stale: boolean,
	Source: string,
	UpdatedAt: number,
	Error: string?,
	Warning: string?,
}

type PendingAuthorization = "Live" | "AwaitingFinalSave" | "Finalized"

type PendingEntry = {
	Value: number,
	UpdatedAt: number,
	Attempts: number,
	NextAttemptAt: number,
	Authorization: PendingAuthorization,
	-- Best value from an earlier successful DataService final save, if a newer
	-- live value coalesced into this slot during a later session.
	DurableValue: number?,
}

type NameCacheEntry = {
	Name: string,
	ExpiresAt: number,
}

type Settings = {
	TopN: number,
	ServerTopN: number,
	MaxDisplayNameLength: number,
	GlobalCacheTtlSeconds: number,
	GlobalFailureBackoffSeconds: number,
	RequestCooldownSeconds: number,
	RequestRateLimitPerSecond: number,
	NameCacheTtlSeconds: number,
	NameFailureCacheSeconds: number,
	FlushIntervalSeconds: number,
	DeferredFlushDelaySeconds: number,
	MinFlushSpacingSeconds: number,
	MaxWritesPerFlush: number,
	MaxPendingEntries: number,
	BackoffBaseSeconds: number,
	BackoffMaxSeconds: number,
	ShutdownFlushTimeoutSeconds: number,
}

local LeaderboardService = {}

local settings: Settings = {
	TopN = Config.TopN,
	ServerTopN = Config.ServerTopN,
	MaxDisplayNameLength = Config.MaxDisplayNameLength,
	GlobalCacheTtlSeconds = Config.GlobalCacheTtlSeconds,
	GlobalFailureBackoffSeconds = Config.GlobalFailureBackoffSeconds,
	RequestCooldownSeconds = Config.RequestCooldownSeconds,
	RequestRateLimitPerSecond = Config.RequestRateLimitPerSecond,
	NameCacheTtlSeconds = Config.NameCacheTtlSeconds,
	NameFailureCacheSeconds = Config.NameFailureCacheSeconds,
	FlushIntervalSeconds = Config.FlushIntervalSeconds,
	DeferredFlushDelaySeconds = Config.DeferredFlushDelaySeconds,
	MinFlushSpacingSeconds = Config.MinFlushSpacingSeconds,
	MaxWritesPerFlush = Config.MaxWritesPerFlush,
	MaxPendingEntries = Config.MaxPendingEntries,
	BackoffBaseSeconds = Config.BackoffBaseSeconds,
	BackoffMaxSeconds = Config.BackoffMaxSeconds,
	ShutdownFlushTimeoutSeconds = Config.ShutdownFlushTimeoutSeconds,
}

local isPublished = game.GameId ~= 0
local previewMode = not isPublished
local cloudStores: { [string]: OrderedDataStore } = {}
local cloudStoreFailures: { [string]: boolean } = {}

if isPublished then
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local ok, store = pcall(function()
			return DataStoreService:GetOrderedDataStore(category.StoreName)
		end)
		if ok and store then
			cloudStores[category.Id] = store
		else
			cloudStoreFailures[category.Id] = true
			warn("[LeaderboardService] Could not open ordered store " .. category.StoreName .. ": " .. tostring(store))
		end
	end
end

local previewValues: { [string]: { [number]: number } } = {}
for _, rawCategory in ipairs(Config.Categories) do
	local category: Category = rawCategory
	previewValues[category.Id] = {}
end

local pending: { [string]: { [number]: PendingEntry } } = {}
local confirmed: { [string]: { [number]: number } } = {}
for _, rawCategory in ipairs(Config.Categories) do
	local category: Category = rawCategory
	pending[category.Id] = {}
	confirmed[category.Id] = {}
end

local pendingCount = 0
local flushRunning = false
local deferredFlushScheduled = false
local initialized = false
local lastQueueFullWarnAt = -math.huge
local lastFlushAttemptAt = -math.huge

local globalCache: { [string]: GlobalCache } = {}
local globalFailureAt: { [string]: number } = {}
local inFlightReads: { [string]: boolean } = {}
local nameCache: { [number]: NameCacheEntry } = {}
local nameCacheCount = 0
local lastRequestAt: { [number]: number } = {}

local function isFiniteInteger(value: any): boolean
	if typeof(value) ~= "number" then
		return false
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return false
	end
	return value == math.floor(value)
end

local function normalizeValue(category: Category, rawValue: any): number?
	if not isFiniteInteger(rawValue) then
		return nil
	end
	local value = rawValue :: number
	if value < category.MinValue or value > category.MaxValue then
		return nil
	end
	return value
end

local function isBetter(category: Category, candidate: number, reference: number): boolean
	if category.Direction == "Lower" then
		return candidate < reference
	end
	return candidate > reference
end

local function recordConfirmed(category: Category, userId: number, value: number)
	local previous = confirmed[category.Id][userId]
	if previous == nil or isBetter(category, value, previous) then
		confirmed[category.Id][userId] = value
	end
end

-- Pure monotonic transform used inside OrderedDataStore UpdateAsync and the
-- local preview store. Stale/duplicate/out-of-order updates can never regress
-- an existing record.
local function applyMonotonicValue(
	current: any,
	candidate: number,
	direction: string,
	minValue: number,
	maxValue: number
): number
	local hasValidCurrent = false
	local currentValue = 0
	if isFiniteInteger(current) then
		local numberValue = current :: number
		if numberValue >= minValue and numberValue <= maxValue then
			hasValidCurrent = true
			currentValue = numberValue
		end
	end
	if hasValidCurrent then
		if direction == "Lower" then
			if currentValue <= candidate then
				return currentValue
			end
		elseif currentValue >= candidate then
			return currentValue
		end
	end
	return candidate
end

local function computeBackoffSeconds(attempts: number): number
	local exponent = math.max(0, attempts - 1)
	local delay = math.min(settings.BackoffMaxSeconds, settings.BackoffBaseSeconds * (2 ^ exponent))
	return delay + math.random() * 0.5
end

local function sortRawPreviewEntries(category: Category, a: any, b: any): boolean
	if a.value ~= b.value then
		if category.Direction == "Lower" then
			return a.value < b.value
		end
		return a.value > b.value
	end
	return (tonumber(a.key) or 0) < (tonumber(b.key) or 0)
end

local function previewUpdate(category: Category, userId: number, candidate: number): (boolean, number?, string?)
	local values = previewValues[category.Id]
	local finalValue = applyMonotonicValue(
		values[userId],
		candidate,
		category.Direction,
		category.MinValue,
		category.MaxValue
	)
	values[userId] = finalValue
	globalCache[category.Id] = nil
	return true, finalValue, nil
end

local function backingUpdate(category: Category, userId: number, candidate: number): (boolean, number?, string?)
	if previewMode then
		return previewUpdate(category, userId, candidate)
	end
	local store = cloudStores[category.Id]
	if not store then
		return false, nil, "STORE_UNAVAILABLE"
	end
	local key = tostring(userId)
	local ok, result = pcall(function()
		return store:UpdateAsync(key, function(current: any)
			return applyMonotonicValue(
				current,
				candidate,
				category.Direction,
				category.MinValue,
				category.MaxValue
			)
		end)
	end)
	if not ok then
		return false, nil, tostring(result)
	end
	local normalized = normalizeValue(category, result)
	if not normalized then
		return false, nil, "INVALID_STORE_RESPONSE"
	end
	return true, normalized, nil
end

local function previewList(category: Category): { any }
	local rawEntries: { any } = {}
	for userId, value in pairs(previewValues[category.Id]) do
		if normalizeValue(category, value) ~= nil then
			table.insert(rawEntries, { key = tostring(userId), value = value })
		end
	end
	table.sort(rawEntries, function(a, b)
		return sortRawPreviewEntries(category, a, b)
	end)
	return rawEntries
end

local function backingList(category: Category): (boolean, { any }?, string?)
	if previewMode then
		return true, previewList(category), nil
	end
	local store = cloudStores[category.Id]
	if not store then
		return false, nil, "STORE_UNAVAILABLE"
	end
	local ascending = category.Direction == "Lower"
	local ok, pages = pcall(function()
		return store:GetSortedAsync(ascending, settings.TopN, category.MinValue, category.MaxValue)
	end)
	if not ok then
		return false, nil, tostring(pages)
	end
	local pageOk, items = pcall(function()
		return pages:GetCurrentPage()
	end)
	if not pageOk then
		return false, nil, tostring(items)
	end
	if typeof(items) ~= "table" then
		return false, nil, "INVALID_PAGE_RESPONSE"
	end
	return true, items, nil
end

local function sanitizeName(rawName: string): string
	local cleaned = string.gsub(rawName, "[%c]", " ")
	cleaned = string.match(cleaned, "^%s*(.-)%s*$") or cleaned
	if #cleaned > settings.MaxDisplayNameLength then
		cleaned = string.sub(cleaned, 1, settings.MaxDisplayNameLength)
	end
	return cleaned
end

local function fallbackName(userId: number): string
	local digits = tostring(userId)
	return "Explorer #" .. string.sub(digits, math.max(1, #digits - 3))
end

local NAME_CACHE_CAP = 512

local function setNameCache(userId: number, name: string, ttlSeconds: number)
	if nameCache[userId] == nil then
		nameCacheCount += 1
	end
	nameCache[userId] = { Name = name, ExpiresAt = os.clock() + ttlSeconds }
end

local function pruneNameCacheIfNeeded(now: number)
	if nameCacheCount < NAME_CACHE_CAP then
		return
	end
	for userId, entry in pairs(nameCache) do
		if entry.ExpiresAt <= now then
			nameCache[userId] = nil
			nameCacheCount -= 1
		end
	end
	-- If every entry is still fresh, evict arbitrary entries so offline
	-- top-list name lookups can never grow memory without bound.
	if nameCacheCount >= NAME_CACHE_CAP then
		for userId in pairs(nameCache) do
			if nameCacheCount < NAME_CACHE_CAP then
				break
			end
			nameCache[userId] = nil
			nameCacheCount -= 1
		end
	end
end

local function resolveName(userId: number): string
	local now = os.clock()
	local cached = nameCache[userId]
	if cached and cached.ExpiresAt > now then
		return cached.Name
	end

	pruneNameCacheIfNeeded(now)

	local onlinePlayer = Players:GetPlayerByUserId(userId)
	if onlinePlayer then
		local preferred = onlinePlayer.DisplayName
		if preferred == "" then
			preferred = onlinePlayer.Name
		end
		local safeName = sanitizeName(preferred)
		if safeName == "" then
			safeName = fallbackName(userId)
		end
		setNameCache(userId, safeName, settings.NameCacheTtlSeconds)
		return safeName
	end

	local ok, result = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and typeof(result) == "string" and result ~= "" then
		local safeName = sanitizeName(result)
		if safeName ~= "" then
			setNameCache(userId, safeName, settings.NameCacheTtlSeconds)
			return safeName
		end
	end

	local fallback = fallbackName(userId)
	setNameCache(userId, fallback, settings.NameFailureCacheSeconds)
	return fallback
end

local function resolveNames(userIds: { number }): { [number]: string }
	local resolved: { [number]: string } = {}
	local queue: { number } = {}
	local seen: { [number]: boolean } = {}
	for _, userId in ipairs(userIds) do
		if not seen[userId] then
			seen[userId] = true
			table.insert(queue, userId)
		end
	end
	if #queue == 0 then
		return resolved
	end

	local nextIndex = 1
	local activeWorkers = math.min(4, #queue)
	local workersRemaining = activeWorkers
	for _ = 1, activeWorkers do
		task.spawn(function()
			local workerOk, workerErr = pcall(function()
				while true do
					local index = nextIndex
					nextIndex += 1
					if index > #queue then
						break
					end
					local userId = queue[index]
					local nameOk, name = pcall(resolveName, userId)
					if nameOk then
						resolved[userId] = name
					else
						resolved[userId] = fallbackName(userId)
						warn(
							"[LeaderboardService] Name lookup failed for "
								.. tostring(userId)
								.. ": "
								.. tostring(name)
						)
					end
				end
			end)
			if not workerOk then
				warn("[LeaderboardService] Name worker failed: " .. tostring(workerErr))
			end
			workersRemaining -= 1
		end)
	end
	-- Never let a stalled name lookup hold a board read indefinitely; any
	-- unresolved users fall back to their anonymous explorer tag.
	local waitStart = os.clock()
	while workersRemaining > 0 and os.clock() - waitStart < 10 do
		task.wait(0.02)
	end
	return resolved
end

local function parseGlobalItems(category: Category, items: { any }): { BaseEntry }
	local userIds: { number } = {}
	local provisional: { { Rank: number, UserId: number, Value: number } } = {}
	local limit = math.min(#items, settings.TopN)
	for index = 1, limit do
		local item = items[index]
		if typeof(item) == "table" then
			local rawKey = item.key
			local userId = if typeof(rawKey) == "string" or typeof(rawKey) == "number" then tonumber(rawKey) else nil
			local value = normalizeValue(category, item.value)
			if userId and isFiniteInteger(userId) and userId > 0 and value ~= nil then
				local rank = #provisional + 1
				table.insert(provisional, { Rank = rank, UserId = userId, Value = value })
				table.insert(userIds, userId)
			end
		end
	end

	local names = resolveNames(userIds)
	local entries: { BaseEntry } = {}
	for _, item in ipairs(provisional) do
		table.insert(entries, {
			Rank = item.Rank,
			UserId = item.UserId,
			Name = names[item.UserId] or fallbackName(item.UserId),
			Value = item.Value,
		})
	end
	return entries
end

local function getGlobal(category: Category): GlobalFetchResult
	local now = os.clock()
	local cached = globalCache[category.Id]
	if cached and cached.ExpiresAt > now then
		return {
			Ok = true,
			Entries = cached.Entries,
			Stale = false,
			Source = "cache",
			UpdatedAt = cached.UpdatedAt,
			Error = nil,
			Warning = nil,
		}
	end

	local lastFailure = globalFailureAt[category.Id]
	if lastFailure and now - lastFailure < settings.GlobalFailureBackoffSeconds then
		if cached then
			return {
				Ok = true,
				Entries = cached.Entries,
				Stale = true,
				Source = "cache",
				UpdatedAt = cached.UpdatedAt,
				Error = nil,
				Warning = "REFRESH_BACKOFF",
			}
		end
		return {
			Ok = false,
			Entries = {},
			Stale = false,
			Source = "none",
			UpdatedAt = 0,
			Error = "GLOBAL_UNAVAILABLE",
			Warning = nil,
		}
	end

	if inFlightReads[category.Id] then
		local waitStart = os.clock()
		while inFlightReads[category.Id] and os.clock() - waitStart < 15 do
			task.wait(0.05)
		end
		cached = globalCache[category.Id]
		if cached then
			local stale = os.clock() >= cached.ExpiresAt
			return {
				Ok = true,
				Entries = cached.Entries,
				Stale = stale,
				Source = "cache",
				UpdatedAt = cached.UpdatedAt,
				Error = nil,
				Warning = if stale then "REFRESH_FAILED" else nil,
			}
		end
		return {
			Ok = false,
			Entries = {},
			Stale = false,
			Source = "none",
			UpdatedAt = 0,
			Error = "GLOBAL_UNAVAILABLE",
			Warning = nil,
		}
	end

	inFlightReads[category.Id] = true
	local listOk, items, listErr = backingList(category)
	local entries: { BaseEntry }? = nil
	if listOk and items then
		local parseOk, parsed = pcall(parseGlobalItems, category, items)
		if parseOk then
			entries = parsed
		else
			listOk = false
			listErr = parsed
		end
	end
	if listOk and entries then
		local updatedAt = os.time()
		globalCache[category.Id] = {
			Entries = entries,
			UpdatedAt = updatedAt,
			ExpiresAt = os.clock() + settings.GlobalCacheTtlSeconds,
		}
		globalFailureAt[category.Id] = nil
		inFlightReads[category.Id] = nil
		return {
			Ok = true,
			Entries = entries,
			Stale = false,
			Source = if previewMode then "preview" else "cloud",
			UpdatedAt = updatedAt,
			Error = nil,
			Warning = nil,
		}
	end

	inFlightReads[category.Id] = nil
	globalFailureAt[category.Id] = os.clock()
	warn("[LeaderboardService] Global read failed for " .. category.Id .. ": " .. tostring(listErr))
	cached = globalCache[category.Id]
	if cached then
		return {
			Ok = true,
			Entries = cached.Entries,
			Stale = true,
			Source = "cache",
			UpdatedAt = cached.UpdatedAt,
			Error = nil,
			Warning = "REFRESH_FAILED",
		}
	end
	return {
		Ok = false,
		Entries = {},
		Stale = false,
		Source = "none",
		UpdatedAt = 0,
		Error = "GLOBAL_UNAVAILABLE",
		Warning = nil,
	}
end

local function compareServerEntries(category: Category, a: BaseEntry, b: BaseEntry): boolean
	if a.Value ~= b.Value then
		if category.Direction == "Lower" then
			return a.Value < b.Value
		end
		return a.Value > b.Value
	end
	return a.UserId < b.UserId
end

local function getServerEntries(category: Category): { BaseEntry }
	local entries: { BaseEntry } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		-- Only writable sessions can contribute a live ranked value. A blocked
		-- or expired session may contain unsaved in-memory mutations.
		if DataService.IsWritable(player) then
			local data = DataService.Get(player)
			if data then
				local value = normalizeValue(category, (data :: any)[category.SourceField])
				if value ~= nil then
					local preferred = player.DisplayName
					if preferred == "" then
						preferred = player.Name
					end
					local safeName = sanitizeName(preferred)
					if safeName == "" then
						safeName = fallbackName(player.UserId)
					end
					table.insert(entries, {
						Rank = 0,
						UserId = player.UserId,
						Name = safeName,
						Value = value,
					})
				end
			end
		end
	end
	table.sort(entries, function(a, b)
		return compareServerEntries(category, a, b)
	end)
	for index, entry in ipairs(entries) do
		entry.Rank = index
	end
	return entries
end

local function toPublicEntries(entries: { BaseEntry }, limit: number, requesterUserId: number): { PublicEntry }
	local result: { PublicEntry } = {}
	local count = math.min(#entries, limit)
	for index = 1, count do
		local entry = entries[index]
		table.insert(result, {
			Rank = entry.Rank,
			Name = entry.Name,
			Value = entry.Value,
			IsSelf = entry.UserId == requesterUserId,
		})
	end
	return result
end

local function buildPersonal(
	player: Player,
	category: Category,
	serverEntries: { BaseEntry },
	globalEntries: { BaseEntry }?,
	globalChecked: boolean
): any
	local data = DataService.Get(player)
	local value = 0
	if data then
		value = normalizeValue(category, (data :: any)[category.SourceField]) or 0
	end

	local serverRank: number? = nil
	for _, entry in ipairs(serverEntries) do
		if entry.UserId == player.UserId then
			serverRank = entry.Rank
			break
		end
	end

	local personal: any = {
		Value = value,
		ServerRank = serverRank,
		Writable = DataService.IsWritable(player),
	}

	if globalChecked then
		local globalTopRank: number? = nil
		if globalEntries then
			for _, entry in ipairs(globalEntries) do
				if entry.UserId == player.UserId then
					globalTopRank = entry.Rank
					break
				end
			end
		end
		personal.GlobalChecked = true
		personal.InGlobalTop = globalTopRank ~= nil
		personal.GlobalTopRank = globalTopRank
	end

	return personal
end

-- Forward declarations for queue scheduling.
local flushPending: (ignoreSpacing: boolean?) -> number
local ensureDeferredFlush: () -> ()

local function removePendingEntry(categoryId: string, userId: number, entry: PendingEntry)
	local pendingForCategory = pending[categoryId]
	if pendingForCategory[userId] == entry then
		pendingForCategory[userId] = nil
		pendingCount -= 1
	end
end

local function markPendingAwaitingFinalSave(userId: number)
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local entry = pending[category.Id][userId]
		if entry and entry.Authorization == "Live" then
			entry.Authorization = "AwaitingFinalSave"
		end
	end
end

local function markAllLivePendingAwaitingFinalSave()
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		for _, entry in pairs(pending[category.Id]) do
			if entry.Authorization == "Live" then
				entry.Authorization = "AwaitingFinalSave"
			end
		end
	end
end

local function handlePlayerFinalized(userId: number, status: string)
	local hasFlushablePending = false
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local entry = pending[category.Id][userId]
		if entry then
			if status == "ok" then
				-- DataService confirmed this session's progression is durable.
				-- The queued value may now be flushed without a Player object.
				entry.Authorization = "Finalized"
				entry.DurableValue = entry.Value
				hasFlushablePending = true
			elseif entry.Authorization == "Finalized" then
				-- An earlier final save already made this pending value durable;
				-- do not let a later blocked/failed session discard it.
				hasFlushablePending = true
			else
				-- The final save did not complete, so this value must not be
				-- published as permanently saved leaderboard progress. If a
				-- prior finalized value was coalesced into this slot, fall back
				-- to that durable floor instead.
				local durable = entry.DurableValue
				local confirmedValue = confirmed[category.Id][userId]
				if
					durable ~= nil
					and normalizeValue(category, durable) ~= nil
					and (confirmedValue == nil or isBetter(category, durable, confirmedValue))
				then
					entry.Value = durable
					entry.Authorization = "Finalized"
					hasFlushablePending = true
				else
					removePendingEntry(category.Id, userId, entry)
				end
			end
		end
	end
	if hasFlushablePending then
		ensureDeferredFlush()
	end
end

local function submitValue(categoryId: string, userId: number, rawValue: any): boolean
	local rawCategory = Config.ById[categoryId]
	if not rawCategory then
		return false
	end
	local category: Category = rawCategory
	if not isFiniteInteger(userId) or userId <= 0 then
		return false
	end
	local value = normalizeValue(category, rawValue)
	if value == nil then
		return false
	end

	local confirmedForCategory = confirmed[categoryId]
	local confirmedValue = confirmedForCategory[userId]
	if confirmedValue ~= nil and not isBetter(category, value, confirmedValue) then
		return false
	end

	local pendingForCategory = pending[categoryId]
	local existing = pendingForCategory[userId]
	if existing then
		if isBetter(category, value, existing.Value) then
			if existing.Authorization == "Finalized" then
				existing.DurableValue = existing.Value
			end
			-- This newer value belongs to the currently writable session. It
			-- must either flush while that session is live or pass its final
			-- save before it can be flushed after the player leaves.
			existing.Authorization = "Live"
			existing.Value = value
			existing.UpdatedAt = os.clock()
			existing.Attempts = 0
			existing.NextAttemptAt = 0
			return true
		end
		return false
	end

	if pendingCount >= settings.MaxPendingEntries then
		local now = os.clock()
		if now - lastQueueFullWarnAt >= 10 then
			lastQueueFullWarnAt = now
			warn("[LeaderboardService] Pending write queue is full; dropping new update for " .. categoryId .. ".")
		end
		return false
	end

	pendingForCategory[userId] = {
		Value = value,
		UpdatedAt = os.clock(),
		Attempts = 0,
		NextAttemptAt = 0,
		Authorization = "Live",
		DurableValue = nil,
	}
	pendingCount += 1
	ensureDeferredFlush()
	return true
end

flushPending = function(ignoreSpacing: boolean?): number
	if flushRunning then
		return pendingCount
	end
	if pendingCount <= 0 then
		return 0
	end

	local now = os.clock()
	-- Ordered writes are server-budgeted, so automated flush attempts always
	-- obey MinFlushSpacingSeconds (preview writes are free). Shutdown may
	-- bypass spacing to drain within BindToClose's bounded timeout.
	if not ignoreSpacing and not previewMode and now - lastFlushAttemptAt < settings.MinFlushSpacingSeconds then
		ensureDeferredFlush()
		return pendingCount
	end

	type DueItem = {
		Category: Category,
		UserId: number,
		Entry: PendingEntry,
	}
	local due: { DueItem } = {}
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local pendingForCategory = pending[category.Id]
		for userId, entry in pairs(pendingForCategory) do
			if entry.NextAttemptAt <= now then
				table.insert(due, {
					Category = category,
					UserId = userId,
					Entry = entry,
				})
			end
		end
	end

	table.sort(due, function(a, b)
		if a.Entry.UpdatedAt ~= b.Entry.UpdatedAt then
			return a.Entry.UpdatedAt < b.Entry.UpdatedAt
		end
		if a.Category.Id ~= b.Category.Id then
			return a.Category.Id < b.Category.Id
		end
		return a.UserId < b.UserId
	end)

	if #due == 0 then
		ensureDeferredFlush()
		return pendingCount
	end

	flushRunning = true
	local attemptedWrite = false
	local limit = math.min(#due, settings.MaxWritesPerFlush)
	for index = 1, limit do
		local item = due[index]
		local category = item.Category
		local userId = item.UserId
		local entry = item.Entry
		local pendingForCategory = pending[category.Id]

		if pendingForCategory[userId] ~= entry then
			-- Entry was already dropped or finalized by a lifecycle event.
		elseif entry.Authorization == "AwaitingFinalSave" then
			-- Keep the already-authorized value queued, but do not write it
			-- until DataService reports whether this session's final save
			-- succeeded.
		else
			local canWrite = entry.Authorization == "Finalized"
			local discard = false
			if not canWrite then
				-- "Live": a currently writable DataService session is sufficient
				-- authorization to start this monotonic projection write. Once
				-- started, an in-flight write cannot be cancelled and may still
				-- commit even if the player leaves and the final save later
				-- fails; AwaitingFinalSave gates only writes that have not started.
				local player = Players:GetPlayerByUserId(userId) :: Player?
				if player and DataService.IsWritable(player) then
					canWrite = true
				elseif player then
					-- Session became read-only/blocked/expired before the flush;
					-- never publish its unsaved mutations.
					discard = true
				else
					-- Player object is gone but finalization hasn't been observed
					-- yet. Hold the entry; DataService.OnPlayerFinalized resolves it.
					entry.Authorization = "AwaitingFinalSave"
				end
			end

			if discard then
				removePendingEntry(category.Id, userId, entry)
			elseif canWrite then
				if not attemptedWrite then
					lastFlushAttemptAt = now
					attemptedWrite = true
				end
				local attemptedValue = entry.Value
				-- May yield. A newer value can be coalesced into this entry while
				-- the write is in flight, so re-check it afterwards.
				local ok, persistedValue, err = backingUpdate(category, userId, attemptedValue)
				if ok and persistedValue ~= nil then
					-- Record what the store now holds even if a final-save outcome
					-- removed this entry while the write was in flight, so a later
					-- rejoin does not submit a redundant duplicate write.
					recordConfirmed(category, userId, normalizeValue(category, persistedValue) or attemptedValue)
				end
				if pendingForCategory[userId] == entry then
					if ok and persistedValue ~= nil then
						local finalValue = normalizeValue(category, persistedValue) or attemptedValue
						if entry.Value == attemptedValue then
							pendingForCategory[userId] = nil
							pendingCount -= 1
						elseif not isBetter(category, entry.Value, finalValue) then
							-- The store already holds a value at least as good as the
							-- newer coalesced entry (for example from another server).
							pendingForCategory[userId] = nil
							pendingCount -= 1
						else
							entry.Attempts = 0
							entry.NextAttemptAt = 0
						end
					else
						entry.Attempts += 1
						entry.NextAttemptAt = os.clock() + computeBackoffSeconds(entry.Attempts)
						warn(
							"[LeaderboardService] Queued write failed for "
								.. category.Id
								.. "/"
								.. tostring(userId)
								.. " (attempt "
								.. tostring(entry.Attempts)
								.. "): "
								.. tostring(err)
						)
					end
				end
			end
		end
	end

	flushRunning = false
	if pendingCount > 0 then
		ensureDeferredFlush()
	end
	return pendingCount
end

local function nextPendingAttemptAt(): number
	local earliest = math.huge
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local pendingForCategory = pending[category.Id]
		for _, entry in pairs(pendingForCategory) do
			if entry.NextAttemptAt < earliest then
				earliest = entry.NextAttemptAt
			end
		end
	end
	return earliest
end

ensureDeferredFlush = function()
	if deferredFlushScheduled or pendingCount <= 0 then
		return
	end
	local now = os.clock()
	local delay = settings.DeferredFlushDelaySeconds
	local earliest = nextPendingAttemptAt()
	if earliest > now + delay then
		delay = earliest - now
	end
	if not previewMode then
		local spacingDelay = lastFlushAttemptAt + settings.MinFlushSpacingSeconds - now
		if spacingDelay > delay then
			delay = spacingDelay
		end
	end
	delay = math.max(0.01, delay)
	deferredFlushScheduled = true
	task.delay(delay, function()
		deferredFlushScheduled = false
		if flushRunning then
			-- The active flush reschedules remaining/coalesced work when done.
			return
		end
		flushPending(false)
		if pendingCount > 0 then
			ensureDeferredFlush()
		end
	end)
end

function LeaderboardService.SyncFromData(player: Player): number
	if not DataService.IsWritable(player) then
		return 0
	end
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	local queued = 0
	for _, rawCategory in ipairs(Config.Categories) do
		local category: Category = rawCategory
		local rawValue = (data :: any)[category.SourceField]
		if submitValue(category.Id, player.UserId, rawValue) then
			queued += 1
		end
	end
	return queued
end

function LeaderboardService.GetPayload(player: Player, categoryId: string, scope: string): any
	local rawCategory = Config.ById[categoryId]
	if not rawCategory then
		return {
			Ok = false,
			CategoryId = categoryId,
			Scope = scope,
			Error = "INVALID_CATEGORY",
			Entries = {},
		}
	end
	if scope ~= "global" and scope ~= "server" then
		return {
			Ok = false,
			CategoryId = categoryId,
			Scope = scope,
			Error = "INVALID_SCOPE",
			Entries = {},
		}
	end
	local category: Category = rawCategory

	if previewMode and pendingCount > 0 then
		-- Preview writes are synchronous and free, so drain the whole local
		-- queue rather than only one production-sized batch.
		local guard = 0
		while pendingCount > 0 and guard <= settings.MaxPendingEntries do
			local before = pendingCount
			flushPending()
			if pendingCount >= before then
				break
			end
			guard += 1
		end
	end

	local serverEntries = getServerEntries(category)
	if scope == "server" then
		local topEntries = toPublicEntries(serverEntries, settings.ServerTopN, player.UserId)
		return {
			Ok = true,
			CategoryId = category.Id,
			Scope = scope,
			Source = "server",
			Stale = false,
			UpdatedAt = os.time(),
			ServerTime = os.time(),
			Entries = topEntries,
			Personal = buildPersonal(player, category, serverEntries, nil, false),
		}
	end

	local globalResult = getGlobal(category)
	local publicEntries = toPublicEntries(globalResult.Entries, settings.TopN, player.UserId)
	return {
		Ok = globalResult.Ok,
		CategoryId = category.Id,
		Scope = scope,
		Source = globalResult.Source,
		Stale = globalResult.Stale,
		UpdatedAt = globalResult.UpdatedAt,
		ServerTime = os.time(),
		Error = globalResult.Error,
		Warning = globalResult.Warning,
		Entries = publicEntries,
		Personal = buildPersonal(player, category, serverEntries, globalResult.Entries, true),
	}
end

function LeaderboardService.FlushPending(): number
	return flushPending(false)
end

function LeaderboardService.Init(remotes: Folder?, options: { [string]: any }?)
	if options then
		if typeof(options.TopN) == "number" then
			settings.TopN = math.clamp(math.floor(options.TopN), 1, 100)
		end
		if typeof(options.ServerTopN) == "number" then
			settings.ServerTopN = math.clamp(math.floor(options.ServerTopN), 1, 200)
		end
		if typeof(options.GlobalCacheTtlSeconds) == "number" then
			settings.GlobalCacheTtlSeconds = math.max(0, options.GlobalCacheTtlSeconds)
		end
		if typeof(options.GlobalFailureBackoffSeconds) == "number" then
			settings.GlobalFailureBackoffSeconds = math.max(0, options.GlobalFailureBackoffSeconds)
		end
		if typeof(options.RequestCooldownSeconds) == "number" then
			settings.RequestCooldownSeconds = math.max(0, options.RequestCooldownSeconds)
		end
		if typeof(options.FlushIntervalSeconds) == "number" then
			settings.FlushIntervalSeconds = math.max(0.01, options.FlushIntervalSeconds)
		end
		if typeof(options.DeferredFlushDelaySeconds) == "number" then
			settings.DeferredFlushDelaySeconds = math.max(0.01, options.DeferredFlushDelaySeconds)
		end
		if typeof(options.MinFlushSpacingSeconds) == "number" then
			settings.MinFlushSpacingSeconds = math.max(0, options.MinFlushSpacingSeconds)
		end
		if typeof(options.MaxWritesPerFlush) == "number" then
			settings.MaxWritesPerFlush = math.max(1, math.floor(options.MaxWritesPerFlush))
		end
		if typeof(options.MaxPendingEntries) == "number" then
			settings.MaxPendingEntries = math.max(1, math.floor(options.MaxPendingEntries))
		end
		if typeof(options.BackoffBaseSeconds) == "number" then
			settings.BackoffBaseSeconds = math.max(0.01, options.BackoffBaseSeconds)
		end
		if typeof(options.BackoffMaxSeconds) == "number" then
			settings.BackoffMaxSeconds = math.max(settings.BackoffBaseSeconds, options.BackoffMaxSeconds)
		end
		if typeof(options.ShutdownFlushTimeoutSeconds) == "number" then
			settings.ShutdownFlushTimeoutSeconds = math.max(0, options.ShutdownFlushTimeoutSeconds)
		end
	end

	if initialized then
		return
	end
	initialized = true

	-- DataService remains the sole player-data authority: already-validated
	-- pending submissions are released for post-removal flushing only when the
	-- departing session's final save succeeds, and are discarded on failure.
	DataService.OnPlayerFinalized(function(userId: number, status: string)
		handlePlayerFinalized(userId, status)
	end)

	if remotes then
		local requestRemote = remotes:WaitForChild("RequestLeaderboard") :: RemoteEvent
		local dataRemote = remotes:WaitForChild("LeaderboardData") :: RemoteEvent

		requestRemote.OnServerEvent:Connect(function(player: Player, categoryId: any, scope: any)
			if typeof(categoryId) ~= "string" or (scope ~= "global" and scope ~= "server") then
				return
			end
			if not Config.ById[categoryId] then
				return
			end
			local now = os.clock()
			local previous = lastRequestAt[player.UserId]
			if previous and now - previous < settings.RequestCooldownSeconds then
				return
			end
			if not SecurityService.Allow(player, "LeaderboardRequest", settings.RequestRateLimitPerSecond) then
				return
			end
			lastRequestAt[player.UserId] = now
			task.spawn(function()
				local ok, payload = pcall(LeaderboardService.GetPayload, player, categoryId, scope)
				if not ok then
					warn("[LeaderboardService] Failed to build leaderboard payload: " .. tostring(payload))
					return
				end
				if player.Parent and dataRemote.Parent then
					dataRemote:FireClient(player, payload)
				end
			end)
		end)

	end

	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequestAt[player.UserId] = nil
		-- Retain already-validated pending values for this session. They wait
		-- for DataService's final save outcome before flushing without a Player.
		markPendingAwaitingFinalSave(player.UserId)
	end)

	task.spawn(function()
		while true do
			task.wait(settings.FlushIntervalSeconds)
			if pendingCount > 0 then
				flushPending(false)
			end
		end
	end)

	game:BindToClose(function()
		-- Active sessions' pending values must pass DataService's shutdown final
		-- save before being flushed. DataService.OnPlayerFinalized marks them
		-- Finalized on success or drops them on failure; already-finalized
		-- entries from earlier final saves remain eligible.
		markAllLivePendingAwaitingFinalSave()
		local deadline = os.clock() + settings.ShutdownFlushTimeoutSeconds
		while pendingCount > 0 and os.clock() < deadline do
			if flushRunning then
				task.wait(0.05)
			else
				local earliest = nextPendingAttemptAt()
				if earliest > deadline then
					break
				end
				if earliest > os.clock() then
					task.wait(math.min(0.25, earliest - os.clock()))
				else
					local before = pendingCount
					flushPending(true)
					if pendingCount == before then
						task.wait(0.25)
					end
				end
			end
		end
		if pendingCount > 0 then
			warn(
				"[LeaderboardService] Shutdown flush left "
					.. tostring(pendingCount)
					.. " pending leaderboard update(s)."
			)
		end
	end)

	if previewMode then
		print("[LeaderboardService] Local unpublished Studio place — leaderboard writes use in-memory preview data.")
	elseif next(cloudStoreFailures) ~= nil then
		warn("[LeaderboardService] One or more cloud OrderedDataStores are unavailable; affected boards will report errors/retry.")
	end
end

-- Pure helper exposed for deterministic automated tests.
function LeaderboardService._ApplyMonotonicForTests(
	current: any,
	candidate: number,
	direction: string,
	minValue: number,
	maxValue: number
): number
	return applyMonotonicValue(current, candidate, direction, minValue, maxValue)
end

return LeaderboardService
