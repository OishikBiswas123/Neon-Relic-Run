--!strict
-- SecurityService.luau
-- Server-authoritative rate limiting, proximity checks, and validation helpers.

local Players = game:GetService("Players")

local SecurityService = {}

local buckets: { [number]: { [string]: { count: number, resetAt: number } } } = {}

function SecurityService.Init()
	Players.PlayerRemoving:Connect(function(player)
		buckets[player.UserId] = nil
	end)
end

function SecurityService.Allow(player: Player, action: string, maxPerSecond: number): boolean
	if not player or not player.Parent then
		return false
	end
	local now = os.clock()
	local userBuckets = buckets[player.UserId]
	if not userBuckets then
		userBuckets = {}
		buckets[player.UserId] = userBuckets
	end
	local entry = userBuckets[action]
	if not entry or now >= entry.resetAt then
		userBuckets[action] = { count = 1, resetAt = now + 1.0 }
		return true
	end
	if entry.count >= maxPerSecond then
		return false
	end
	entry.count += 1
	return true
end

function SecurityService.IsNearPosition(player: Player, targetPos: Vector3, maxDistance: number): boolean
	local character = player.Character
	if not character then
		return false
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return false
	end
	return (hrp.Position - targetPos).Magnitude <= maxDistance
end

return SecurityService

