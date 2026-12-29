--!strict
-- TimeTrialService.luau
-- Server-authoritative Crystal Kingdom time-trial system.
-- Owns trial state machine, monotonic timing, checkpoint validation,
-- finish validation, personal-best persistence, and leaderboard integration.
-- All timing and validation is server-authoritative; clients never submit
-- times or scores.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local DataService = require(script.Parent.DataService)
local LeaderboardService = require(script.Parent.LeaderboardService)
local SecurityService = require(script.Parent.SecurityService)

local TimeTrialService = {}

--[[==========================================================================
	Course configuration
==============================================================================]]

local COURSE_ID = "CrystalKingdom"
local COURSE_FORWARD = Vector3.new(0, 0, -1)
local COURSE_RIGHT = Vector3.new(1, 0, 0)

-- Gate configuration
local GATE_WIDTH = 16
local GATE_HEIGHT = 12
local START_GATE_CENTER = Vector3.new(0, 20, -295)
local FINISH_GATE_CENTER = Vector3.new(0, 28, -700)
local START_ARM_RADIUS = 10

-- Checkpoint configuration
-- halfHeight = 13 accommodates BaseJumpHeight (9.5) + HRP offset (2.5) + margin
local CHECKPOINT_HALF_WIDTH = 6
local CHECKPOINT_HALF_HEIGHT = 13
local CHECKPOINT_ENTRY_DEPTH = 2

local CHECKPOINTS = {
	{ Order = 1, Center = Vector3.new(-8, 20, -400) },
	{ Order = 2, Center = Vector3.new(0, 26, -510) },
	{ Order = 3, Center = Vector3.new(0, 28, -625) },
}

-- Movement validation (elapsed-time based, not per-tick fixed distance)
local MAX_SPEED_STUDS_PER_SEC = 120
local REPLICATION_TOLERANCE_STUDS_PER_SEC = 25
local POSITION_CHANGE_THRESHOLD = 0.1
local MAX_ELAPSED_CAP_SECONDS = 0.5

--[[==========================================================================
	Types
==============================================================================]]

type TrialState = "Idle" | "Armed" | "Running" | "Completed" | "Cancelled"

type TrialRun = {
	state: TrialState,
	nextCheckpointIndex: number,
	startTime: number?,
	finishTime: number?,
	lastRunMs: number?,
	lastMeaningfulPos: Vector3?,
	lastMeaningfulTime: number?,
}

type TrialDetector = {
	armed: boolean,
	crossed: boolean,
}

--[[==========================================================================
	Module state
==============================================================================]]

local runs: { [number]: TrialRun } = {}
local detectors: { [number]: TrialDetector } = {}
local pendingPB: { [number]: { value: number, oldPB: number } } = {}

local requestStartRemote: RemoteEvent? = nil
local trialStateRemote: RemoteEvent? = nil
local notifyRemote: RemoteEvent? = nil

--[[==========================================================================
	Helpers
==============================================================================]]

local function signedDistance(point: Vector3, planeCenter: Vector3, planeNormal: Vector3): number
	return (point - planeCenter):Dot(planeNormal)
end

local function getHRP(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp
	end
	return nil
end

local function getRun(player: Player): TrialRun?
	return runs[player.UserId]
end

local function pushTrialState(player: Player)
	if not trialStateRemote then
		return
	end
	local run = getRun(player)
	if not run then
		return
	end
	local elapsedMs: number? = nil
	if run.state == "Running" and run.startTime then
		elapsedMs = math.floor((os.clock() - run.startTime) * 1000)
	elseif run.state == "Completed" then
		elapsedMs = run.lastRunMs
	end
	trialStateRemote:FireClient(player, {
		State = run.state,
		NextCheckpointIndex = run.nextCheckpointIndex,
		StartTime = run.startTime,
		FinishTime = run.finishTime,
		LastRunMs = run.lastRunMs,
		ElapsedMs = elapsedMs,
	})
end

-- Forward declaration: defined later in this file after validateFinishCrossing.
local handlePersonalBest

local function cleanupRun(player: Player)
	runs[player.UserId] = nil
	detectors[player.UserId] = nil
	pendingPB[player.UserId] = nil
end

--[[==========================================================================
	Run lifecycle
==============================================================================]]

local function armTrial(player: Player)
	-- Rate limit applies to both ProximityPrompt and RemoteEvent paths.
	if not SecurityService.Allow(player, "TimeTrialStart", 4) then
		return
	end

	local run = getRun(player)
	if run and run.state == "Running" then
		return -- already running, ignore duplicate start
	end

	-- Validate player is near start gate before arming
	local hrp = getHRP(player)
	if not hrp then
		return
	end
	local distToStart = (hrp.Position - START_GATE_CENTER).Magnitude
	if distToStart > START_ARM_RADIUS then
		return
	end

	-- Initialize or re-arm run
	local now = os.clock()
	if run then
		run.state = "Armed"
		run.nextCheckpointIndex = 1
		run.startTime = nil
		run.finishTime = nil
		-- lastRunMs persists across re-arm; shows the last completed time
		run.lastMeaningfulPos = hrp.Position
		run.lastMeaningfulTime = now
	else
		runs[player.UserId] = {
			state = "Armed",
			nextCheckpointIndex = 1,
			startTime = nil,
			finishTime = nil,
			lastRunMs = nil,
			lastMeaningfulPos = hrp.Position,
			lastMeaningfulTime = now,
		}
	end

	local detector = detectors[player.UserId]
	if not detector then
		detectors[player.UserId] = {
			armed = true,
			crossed = false,
		}
	else
		detector.armed = true
		detector.crossed = false
	end

	pushTrialState(player)
end

local function cancelRun(player: Player, reason: string?)
	local run = getRun(player)
	if not run then
		return
	end
	run.state = "Cancelled"
	run.startTime = nil
	run.finishTime = nil
	run.nextCheckpointIndex = 1
	run.lastMeaningfulPos = nil
	run.lastMeaningfulTime = nil
	pendingPB[player.UserId] = nil

	local detector = detectors[player.UserId]
	if detector then
		detector.armed = false
		detector.crossed = false
	end

	pushTrialState(player)
	if notifyRemote and reason then
		notifyRemote:FireClient(player, reason, "info")
	end
end

--[[==========================================================================
	Gate validation (start plane)
==============================================================================]]

local function validateStartCrossing(player: Player, prevPos: Vector3, currPos: Vector3): boolean
	local run = getRun(player)
	if not run or run.state ~= "Armed" then
		return false
	end

	local prevSD = signedDistance(prevPos, START_GATE_CENTER, COURSE_FORWARD)
	local currSD = signedDistance(currPos, START_GATE_CENTER, COURSE_FORWARD)

	-- Must cross from behind gate to ahead of gate (forward direction)
	if not (prevSD < 0 and currSD >= 0) then
		return false
	end

	-- Interpolate crossing point
	local t = prevSD / (prevSD - currSD)
	local crossingPoint = prevPos + (currPos - prevPos) * t

	-- Validate within gate width and height bounds
	local offsetRight = (crossingPoint - START_GATE_CENTER):Dot(COURSE_RIGHT)
	local offsetUp = crossingPoint.Y - START_GATE_CENTER.Y
	if math.abs(offsetRight) > GATE_WIDTH / 2 then
		return false
	end
	if math.abs(offsetUp) > GATE_HEIGHT / 2 then
		return false
	end

	-- Valid crossing: start the run
	run.state = "Running"
	run.startTime = os.clock()
	run.nextCheckpointIndex = 1

	local detector = detectors[player.UserId]
	if detector then
		detector.crossed = true
	end

	pushTrialState(player)
	return true
end

--[[==========================================================================
	Checkpoint validation (3D passage)
==============================================================================]]

-- Validate a forward plane crossing against a checkpoint's 3D bounds.
-- Returns true if the player crossed the entry plane forward and the
-- interpolated crossing point lies within horizontal and vertical bounds.
local function validateCheckpointPlaneCrossing(prevPos: Vector3, currPos: Vector3, cp: { Order: number, Center: Vector3 }): boolean
	local entryPlanePoint = cp.Center + COURSE_FORWARD * CHECKPOINT_ENTRY_DEPTH
	local prevSD = signedDistance(prevPos, entryPlanePoint, COURSE_FORWARD)
	local currSD = signedDistance(currPos, entryPlanePoint, COURSE_FORWARD)

	-- Must cross entry plane in forward direction
	if not (prevSD < 0 and currSD >= 0) then
		return false
	end

	-- Interpolate crossing point
	local t = prevSD / (prevSD - currSD)
	local crossingPoint = prevPos + (currPos - prevPos) * t

	-- Validate 3D bounds at crossing point (horizontal + vertical)
	local offsetRight = (crossingPoint - cp.Center):Dot(COURSE_RIGHT)
	local offsetUp = crossingPoint.Y - cp.Center.Y
	if math.abs(offsetRight) > CHECKPOINT_HALF_WIDTH then
		return false
	end
	if math.abs(offsetUp) > CHECKPOINT_HALF_HEIGHT then
		return false
	end

	return true
end

local function validateCheckpointCrossing(player: Player, prevPos: Vector3, currPos: Vector3)
	local run = getRun(player)
	if not run or run.state ~= "Running" then
		return
	end

	local cpIndex = run.nextCheckpointIndex
	if cpIndex > #CHECKPOINTS then
		return -- all checkpoints already completed
	end

	local cp = CHECKPOINTS[cpIndex]

	-- Expected checkpoint crossing with full bounds validation
	if validateCheckpointPlaneCrossing(prevPos, currPos, cp) then
		-- Valid checkpoint completion
		run.nextCheckpointIndex = cpIndex + 1

		local detector = detectors[player.UserId]
		if detector then
			detector.crossed = true
		end

		pushTrialState(player)
		return
	end

	-- Check if player skipped a later checkpoint out of order.
	-- Crossing a later checkpoint's plane outside its valid bounds must NOT
	-- trigger a skip cancellation. Crossing inside bounds out of order does.
	for i = cpIndex + 1, #CHECKPOINTS do
		local laterCp = CHECKPOINTS[i]
		if validateCheckpointPlaneCrossing(prevPos, currPos, laterCp) then
			cancelRun(player, "Checkpoint missed — complete checkpoints in order.")
			return
		end
	end
end

--[[==========================================================================
	Finish gate validation
==============================================================================]]

local function validateFinishCrossing(player: Player, prevPos: Vector3, currPos: Vector3)
	local run = getRun(player)
	if not run or run.state ~= "Running" then
		return
	end
	-- Must have completed all checkpoints before finish is valid
	if run.nextCheckpointIndex <= #CHECKPOINTS then
		return
	end

	local prevSD = signedDistance(prevPos, FINISH_GATE_CENTER, COURSE_FORWARD)
	local currSD = signedDistance(currPos, FINISH_GATE_CENTER, COURSE_FORWARD)

	if not (prevSD < 0 and currSD >= 0) then
		return
	end

	-- Interpolate crossing point
	local t = prevSD / (prevSD - currSD)
	local crossingPoint = prevPos + (currPos - prevPos) * t

	-- Validate within gate width and height bounds
	local offsetRight = (crossingPoint - FINISH_GATE_CENTER):Dot(COURSE_RIGHT)
	local offsetUp = crossingPoint.Y - FINISH_GATE_CENTER.Y
	if math.abs(offsetRight) > GATE_WIDTH / 2 then
		return
	end
	if math.abs(offsetUp) > GATE_HEIGHT / 2 then
		return
	end

	-- Valid finish
	local finishTime = os.clock()
	local elapsedMs = math.floor((finishTime - (run.startTime or finishTime)) * 1000)

	-- Clamp to leaderboard bounds (1..86_400_000 ms)
	if elapsedMs < 1 then
		elapsedMs = 1
	end
	if elapsedMs > 86_400_000 then
		elapsedMs = 86_400_000
	end

	run.state = "Completed"
	run.finishTime = finishTime
	run.lastRunMs = elapsedMs

	local detector = detectors[player.UserId]
	if detector then
		detector.crossed = true
	end

	pushTrialState(player)

	-- Personal-best persistence (deferred to avoid blocking Heartbeat)
	task.spawn(function()
		handlePersonalBest(player, elapsedMs)
	end)
end

--[[==========================================================================
	Personal-best persistence
==============================================================================]]

-- Safe PB lifecycle using existing DataService API.
-- SavePlayer(false) may return false for "conflict" (definitely not written)
-- or "error" (outcome uncertain — autosave may retry dirty in-memory data).
-- On any non-ok result, we rollback the in-memory PB so autosave cannot
-- persist an unverified candidate. Leaderboard submission happens only after
-- a confirmed successful save.
handlePersonalBest = function(player: Player, elapsedMs: number)
	local d = DataService.Get(player)
	if not d then
		return
	end

	local oldPB = d.BestCrystalTimeMs or 0
	if oldPB ~= 0 and elapsedMs >= oldPB then
		-- Not better than existing personal best
		pendingPB[player.UserId] = nil
		if notifyRemote then
			notifyRemote:FireClient(player, "Time not better than personal best.", "info")
		end
		return
	end

	-- Enter Pending: mutate live data for save attempt
	d.BestCrystalTimeMs = elapsedMs
	pendingPB[player.UserId] = { value = elapsedMs, oldPB = oldPB }

	local ok = DataService.SavePlayer(player)

	if ok then
		-- Confirmed: PB persisted to cloud
		pendingPB[player.UserId] = nil
		DataService.SyncClient(player)
		LeaderboardService.SyncFromData(player)
		if notifyRemote then
			notifyRemote:FireClient(player, "New personal best!", "success")
		end
	else
		-- Failed or uncertain: rollback so autosave won't persist a bad value
		d.BestCrystalTimeMs = oldPB
		pendingPB[player.UserId] = nil
		if notifyRemote then
			notifyRemote:FireClient(player, "Save outcome uncertain — time not recorded.", "warning")
		end
	end
end

--[[==========================================================================
	Movement validation (elapsed-time based)
==============================================================================]]

local function validateMovement(player: Player, currPos: Vector3, now: number): boolean
	local run = getRun(player)
	if not run or (run.state ~= "Armed" and run.state ~= "Running") then
		return true -- not in a trial, no movement check needed
	end

	local lastPos = run.lastMeaningfulPos
	local lastTime = run.lastMeaningfulTime

	if not lastPos or not lastTime then
		return true -- baseline will be set in Heartbeat loop
	end

	local delta = currPos - lastPos
	if delta.Magnitude <= POSITION_CHANGE_THRESHOLD then
		return true -- no meaningful movement
	end

	local elapsed = now - lastTime
	local boundedElapsed = math.min(elapsed, MAX_ELAPSED_CAP_SECONDS)
	local maxDelta = (MAX_SPEED_STUDS_PER_SEC + REPLICATION_TOLERANCE_STUDS_PER_SEC) * boundedElapsed

	if delta.Magnitude > maxDelta then
		cancelRun(player, "Invalid movement detected — trial cancelled.")
		return false
	end

	return true
end

--[[==========================================================================
	Heartbeat loop (server-authoritative sampling)
==============================================================================]]

local function startHeartbeatLoop()
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		for _, player in ipairs(Players:GetPlayers()) do
			local run = getRun(player)
			if not run then
				continue
			end
			if run.state ~= "Armed" and run.state ~= "Running" then
				continue
			end

			local hrp = getHRP(player)
			if not hrp then
				continue
			end

			local currPos = hrp.Position

			-- Void fall: cancel trial if player falls below void boundary
			if currPos.Y < GameConfig.Movement.VoidRespawnY then
				cancelRun(player, "Trial cancelled — void fall.")
				continue
			end

			-- Save the genuine previous position before any baseline updates.
			-- validateMovement no longer mutates the baseline, so prevPos is
			-- the position from the previous meaningful sample.
			local prevPos = run.lastMeaningfulPos

			-- Movement validation (does NOT update baseline).
			-- Cancels the trial on implausible movement without corrupting
			-- the crossing detector's previous position.
			if not validateMovement(player, currPos, now) then
				continue
			end

			local detector = detectors[player.UserId]
			if not detector then
				continue
			end

			-- Run crossing detectors with the genuine previous position.
			-- prevPos may be nil on the first sample; detectors handle nil.
			if run.state == "Armed" then
				if prevPos then
					validateStartCrossing(player, prevPos, currPos)
				end
			elseif run.state == "Running" then
				if prevPos then
					validateCheckpointCrossing(player, prevPos, currPos)
				end

				-- Check finish (only after all checkpoints completed)
				if run.nextCheckpointIndex > #CHECKPOINTS and prevPos then
					validateFinishCrossing(player, prevPos, currPos)
				end
			end

			-- Update the movement baseline only after all detection is done,
			-- and only when meaningful movement occurred. Repeated stationary
			-- samples preserve the previous timestamp so elapsed time
			-- accumulates correctly across replication stalls.
			if prevPos then
				local delta = currPos - prevPos
				if delta.Magnitude > POSITION_CHANGE_THRESHOLD then
					run.lastMeaningfulPos = currPos
					run.lastMeaningfulTime = now
				end
			else
				run.lastMeaningfulPos = currPos
				run.lastMeaningfulTime = now
			end
		end
	end)
end

--[[==========================================================================
	Geometry (runtime-created trigger parts, no map redesign)
==============================================================================]]

local function createGateVisual(center: Vector3, name: string, color: Color3)
	local gateFolder = Workspace:FindFirstChild("TimeTrialGates")
	if not gateFolder then
		gateFolder = Instance.new("Folder")
		gateFolder.Name = "TimeTrialGates"
		gateFolder.Parent = Workspace
	end

	local leftPost = Instance.new("Part")
	leftPost.Name = name .. "_LeftPost"
	leftPost.Anchored = true
	leftPost.CanCollide = false
	leftPost.Transparency = 0.3
	leftPost.Material = Enum.Material.Neon
	leftPost.Color = color
	leftPost.Size = Vector3.new(1, GATE_HEIGHT, 1)
	leftPost.CFrame = CFrame.new(
		center + COURSE_RIGHT * (-GATE_WIDTH / 2 + 0.5),
		center
	)
	leftPost.Parent = gateFolder

	local rightPost = Instance.new("Part")
	rightPost.Name = name .. "_RightPost"
	rightPost.Anchored = true
	rightPost.CanCollide = false
	rightPost.Transparency = 0.3
	rightPost.Material = Enum.Material.Neon
	rightPost.Color = color
	rightPost.Size = Vector3.new(1, GATE_HEIGHT, 1)
	rightPost.CFrame = CFrame.new(
		center + COURSE_RIGHT * (GATE_WIDTH / 2 - 0.5),
		center
	)
	rightPost.Parent = gateFolder

	local crossbeam = Instance.new("Part")
	crossbeam.Name = name .. "_Crossbeam"
	crossbeam.Anchored = true
	crossbeam.CanCollide = false
	crossbeam.Transparency = 0.3
	crossbeam.Material = Enum.Material.Neon
	crossbeam.Color = color
	crossbeam.Size = Vector3.new(GATE_WIDTH - 2, 1, 1)
	crossbeam.CFrame = CFrame.new(
		center + Vector3.new(0, GATE_HEIGHT / 2 - 0.5, 0),
		center + Vector3.new(0, GATE_HEIGHT / 2 - 0.5, 0) + COURSE_FORWARD
	)
	crossbeam.Parent = gateFolder

	-- Proximity prompt on left post for arming the trial
	-- Proximity prompt on left post for arming the trial (start gate only)
	if name == "StartGate" then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "StartTrialPrompt"
		prompt.ActionText = "Start Time Trial"
		prompt.ObjectText = name
		prompt.HoldDuration = 0.5
		prompt.MaxActivationDistance = START_ARM_RADIUS
		prompt.RequiresLineOfSight = false
		prompt.Triggered:Connect(function(triggeringPlayer: Player)
			armTrial(triggeringPlayer)
		end)
		prompt.Parent = leftPost
	end
end

local function createCheckpoint(center: Vector3, order: number)
	local cpFolder = Workspace:FindFirstChild("TimeTrialCheckpoints")
	if not cpFolder then
		cpFolder = Instance.new("Folder")
		cpFolder.Name = "TimeTrialCheckpoints"
		cpFolder.Parent = Workspace
	end

	local cpPart = Instance.new("Part")
	cpPart.Name = "TimeTrialCheckpoint_" .. order
	cpPart.Anchored = true
	cpPart.CanCollide = false
	cpPart.Transparency = 0.5
	cpPart.Material = Enum.Material.Neon
	cpPart.Color = Color3.fromHex("#45E4FF")
	cpPart.Size = Vector3.new(CHECKPOINT_HALF_WIDTH * 2, CHECKPOINT_HALF_HEIGHT * 2, CHECKPOINT_HALF_WIDTH * 2)
	cpPart.Position = center
	cpPart:SetAttribute("TrialType", "Checkpoint")
	cpPart:SetAttribute("Order", order)
	cpPart:SetAttribute("CourseId", COURSE_ID)
	cpPart.Parent = cpFolder

	-- Entry indicator (shows which face to approach)
	local entryPoint = center + COURSE_FORWARD * CHECKPOINT_ENTRY_DEPTH
	local entryIndicator = Instance.new("Part")
	entryIndicator.Name = "EntryIndicator_" .. order
	entryIndicator.Anchored = true
	entryIndicator.CanCollide = false
	entryIndicator.Transparency = 0.7
	entryIndicator.Material = Enum.Material.Neon
	entryIndicator.Color = Color3.fromHex("#3AF2C6")
	entryIndicator.Size = Vector3.new(4, 4, 0.2)
	entryIndicator.CFrame = CFrame.new(entryPoint, entryPoint + COURSE_FORWARD)
	entryIndicator.Parent = cpFolder
end

--[[==========================================================================
	Public API
==============================================================================]]

function TimeTrialService.Init(remotes)
	requestStartRemote = remotes:WaitForChild("RequestStartTrial")
	trialStateRemote = remotes:WaitForChild("TrialState")
	notifyRemote = remotes:FindFirstChild("Notify")

	-- Create runtime geometry (anchored, non-colliding, transparent)
	createGateVisual(START_GATE_CENTER, "StartGate", Color3.fromHex("#3AF2C6"))
	createGateVisual(FINISH_GATE_CENTER, "FinishGate", Color3.fromHex("#FF4FA3"))
	for _, cp in ipairs(CHECKPOINTS) do
		createCheckpoint(cp.Center, cp.Order)
	end

	-- Remote: client requests to arm/start a trial
	requestStartRemote.OnServerEvent:Connect(function(player)
		armTrial(player)
	end)

	-- Player leaving: clean up run state
	Players.PlayerRemoving:Connect(function(player)
		cleanupRun(player)
	end)

	-- Character death/respawn: cancel active trial (but not initial spawn)
	local hasHadCharacter: { [number]: boolean } = {}
	Players.PlayerAdded:Connect(function(player)
		hasHadCharacter[player.UserId] = false
	end)
	Players.PlayerRemoving:Connect(function(player)
		hasHadCharacter[player.UserId] = nil
	end)
	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function(character)
			if not hasHadCharacter[player.UserId] then
				-- Initial character creation: do not cancel (no active trial yet)
				hasHadCharacter[player.UserId] = true
				return
			end
			-- Respawn after death: cancel any active trial
			local run = getRun(player)
			if run and (run.state == "Armed" or run.state == "Running") then
				cancelRun(player, "Trial cancelled — character respawned.")
			end
			-- Reset movement baseline for new character
			run = getRun(player)
			if run then
				local hrp = character:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") then
					run.lastMeaningfulPos = hrp.Position
					run.lastMeaningfulTime = os.clock()
				end
			end
		end)
	end)

	-- Dimension change: cancel trial if player leaves Crystal Kingdom
	Players.PlayerAdded:Connect(function(player)
		player:GetAttributeChangedSignal("CurrentDimension"):Connect(function()
			local dim = player:GetAttribute("CurrentDimension")
			if dim ~= "CrystalKingdom" then
				local run = getRun(player)
				if run and (run.state == "Running" or run.state == "Armed") then
					cancelRun(player, "Trial cancelled — left Crystal Kingdom.")
				end
			end
		end)
	end)

	-- Start the authoritative Heartbeat sampling loop
	startHeartbeatLoop()

	print("[NeonRelicRun] Time Trial Service initialized.")
end

return TimeTrialService
