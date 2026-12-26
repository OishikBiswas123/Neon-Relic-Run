--!strict
-- ObstacleService.luau
-- Reusable server-driven obstacle behaviors (DisappearingTile, MovingPlatform, RotatingBeam).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CheckpointService = require(script.Parent.CheckpointService)
local PlayerService = require(script.Parent.PlayerService)

local ObstacleService = {}

local lastKnockByUser: { [number]: number } = {}

function ObstacleService.Init()
	Players.PlayerRemoving:Connect(function(player)
		lastKnockByUser[player.UserId] = nil
	end)

	local dimensions = Workspace:FindFirstChild("Dimensions")
	if not dimensions then
		return
	end

	local disappearing: { BasePart } = {}
	local movers: { { part: BasePart, trim: BasePart?, basePos: Vector3, offset: Vector3, speed: number, phase: number } } = {}
	local beams: { { part: BasePart, center: Vector3, speed: number } } = {}

	for _, dimFolder in ipairs(dimensions:GetChildren()) do
		local obsFolder = dimFolder:FindFirstChild("Obstacles")
		if obsFolder then
			for _, obj in ipairs(obsFolder:GetChildren()) do
				if obj:IsA("BasePart") then
					local kind = obj:GetAttribute("ObstacleType")
					if kind == "DisappearingTile" then
						table.insert(disappearing, obj)
					elseif kind == "MovingPlatform" then
						local trim = obsFolder:FindFirstChild(obj.Name .. "_Trim")
						table.insert(movers, {
							part = obj,
							trim = if trim and trim:IsA("BasePart") then trim else nil,
							basePos = obj:GetAttribute("BasePos") or obj.Position,
							offset = obj:GetAttribute("MoveOffset") or Vector3.new(10, 0, 0),
							speed = obj:GetAttribute("MoveSpeed") or 1,
							phase = obj:GetAttribute("Phase") or 0,
						})
					elseif kind == "RotatingBeam" then
						table.insert(beams, {
							part = obj,
							center = obj:GetAttribute("CenterPos") or obj.Position,
							speed = obj:GetAttribute("RotSpeed") or 1.4,
						})
						obj.Touched:Connect(function(hit)
							local char = hit.Parent
							local player = char and Players:GetPlayerFromCharacter(char)
							if not player then
								return
							end
							local now = os.clock()
							if now - (lastKnockByUser[player.UserId] or 0) < 0.85 then
								return
							end
							lastKnockByUser[player.UserId] = now
							-- Fair knockback to latest checkpoint (preserves all permanent rewards!)
							local pos, look = CheckpointService.GetRespawnPos(player)
							PlayerService.TeleportCharacter(player, pos, look)
						end)
					end
				end
			end
		end
	end

	local t = 0
	RunService.Heartbeat:Connect(function(dt)
		t += dt

		-- Disappearing tiles with clear bright telegraph warning before vanishing
		for _, tile in ipairs(disappearing) do
			local cycle = (tile:GetAttribute("CycleTime") or 4.6) :: number
			local offset = (tile:GetAttribute("PhaseOffset") or 0) :: number
			local active = (tile:GetAttribute("ActiveDuration") or 2.9) :: number
			local warn = (tile:GetAttribute("WarnDuration") or 0.9) :: number
			local phase = (t + offset) % cycle

			if phase < active - warn then
				tile.Transparency = 0.12
				tile.CanCollide = true
			elseif phase < active then
				-- Crisp warning flicker
				local blink = math.sin(t * 28) > 0
				tile.Transparency = blink and 0.02 or 0.52
				tile.CanCollide = true
			else
				tile.Transparency = 0.92
				tile.CanCollide = false
			end
		end

		-- Smooth moving crystal platforms
		for _, m in ipairs(movers) do
			local s = math.sin(t * m.speed + m.phase)
			local pos = m.basePos + m.offset * s
			m.part.Position = pos
			if m.trim then
				m.trim.Position = pos + Vector3.new(0, m.part.Size.Y / 2, 0)
			end
		end

		-- Rotating crystal beams
		for _, b in ipairs(beams) do
			b.part.CFrame = CFrame.new(b.center) * CFrame.Angles(0, t * b.speed, 0)
		end
	end)
end

return ObstacleService

