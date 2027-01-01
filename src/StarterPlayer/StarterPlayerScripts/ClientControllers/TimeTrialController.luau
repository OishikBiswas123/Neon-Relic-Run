--!strict
-- TimeTrialController.luau
-- Client-side time-trial experience for Crystal Kingdom.
-- Handles trial state UI, timer display, checkpoint progress,
-- completion/cancellation feedback, and Records panel integration.
-- All timing and validation remains server-authoritative.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(ReplicatedStorage.Configurations.ThemeConfig)
local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)

local TimeTrialController = {}

local localPlayer = Players.LocalPlayer
local remotesRef: any = nil
local hudRef: any = nil

local requestStartRemote: RemoteEvent? = nil
local trialStateRemote: RemoteEvent? = nil

-- UI elements (created lazily)
local trialHud: Frame? = nil
local trialTimerLabel: TextLabel? = nil
local trialStatusLabel: TextLabel? = nil
local trialTitleLabel: TextLabel? = nil
local trialCloseButton: TextButton? = nil
local trialCheckpointLabels: { TextLabel } = {}
local trialStartButton: TextButton? = nil

local recordsPanel: Frame? = nil
local recordsTitleLabel: TextLabel? = nil
local recordsCloseButton: TextButton? = nil
local recordsPBLabel: TextLabel? = nil
local recordsLastLabel: TextLabel? = nil
local recordsLeaderboardLabel: TextLabel? = nil
local recordsLeaderboardFrame: ScrollingFrame? = nil

local currentState: string = "Idle"
local elapsedStartTime: number? = nil
local lastCheckpointIndex: number = 1
local lastRunMs: number? = nil

-- Panel generation counter to discard stale leaderboard responses
-- when the Records panel is reopened while an earlier request is pending.
local panelGeneration = 0

-- Responsive trial HUD Y position (recomputed on viewport change).
local trialHudY = 140

--[[==========================================================================
	UI helpers
==============================================================================]]

local function makeCorner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
	return c
end

local function makeStroke(parent: Instance, color: Color3, thickness: number?, transparency: number?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0.2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function formatTime(ms: number?): string
	if not ms then
		return "--:--.--"
	end
	local totalSeconds = ms / 1000
	local minutes = math.floor(totalSeconds / 60)
	local seconds = math.floor(totalSeconds % 60)
	local centiseconds = math.floor((ms % 1000) / 10)
	return string.format("%d:%02d.%02d", minutes, seconds, centiseconds)
end

local function createTrialHUD()
	if trialHud then
		return
	end

	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "TimeTrialHUD"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end)
	gui.Parent = playerGui

	-- Trial state HUD (shown during Armed/Running/Completed)
	local hud = Instance.new("Frame")
	hud.Name = "TrialHUD"
	hud.Size = UDim2.new(0, 300, 0, 140)
	hud.Position = UDim2.new(0, 0, 0, trialHudY)
	hud.AnchorPoint = Vector2.new(0, 0)
	hud.BackgroundColor3 = Theme.Colors.Panel
	hud.BackgroundTransparency = Theme.Transparency.PanelGlass
	hud.Visible = false
	hud.ZIndex = 25
	hud.Parent = gui
	makeCorner(hud, Theme.CornerRadius.Medium)
	makeStroke(hud, Theme.Colors.Cyan, 1.5, 0.15)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -20, 0, 24)
	title.Position = UDim2.new(0, 10, 0, 8)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Heading
	title.Text = "TIME TRIAL"
	title.TextColor3 = Theme.Colors.Cyan
	title.TextSize = 14
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = hud
	trialTitleLabel = title

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Size = UDim2.new(1, -20, 0, 20)
	status.Position = UDim2.new(0, 10, 0, 34)
	status.BackgroundTransparency = 1
	status.Font = Theme.Fonts.Body
	status.Text = "IDLE"
	status.TextColor3 = Theme.Colors.MutedText
	status.TextSize = 12
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Parent = hud
	trialStatusLabel = status

	local timer = Instance.new("TextLabel")
	timer.Name = "Timer"
	timer.Size = UDim2.new(1, -20, 0, 32)
	timer.Position = UDim2.new(0, 10, 0, 56)
	timer.BackgroundTransparency = 1
	timer.Font = Theme.Fonts.Heading
	timer.Text = "--:--.--"
	timer.TextColor3 = Theme.Colors.White
	timer.TextSize = 28
	timer.TextXAlignment = Enum.TextXAlignment.Left
	timer.Parent = hud
	trialTimerLabel = timer

	local checkpointLabel = Instance.new("TextLabel")
	checkpointLabel.Name = "Checkpoint"
	checkpointLabel.Size = UDim2.new(1, -20, 0, 20)
	checkpointLabel.Position = UDim2.new(0, 10, 0, 90)
	checkpointLabel.BackgroundTransparency = 1
	checkpointLabel.Font = Theme.Fonts.Body
	checkpointLabel.Text = "Checkpoint: 0/3"
	checkpointLabel.TextColor3 = Theme.Colors.MutedText
	checkpointLabel.TextSize = 11
	checkpointLabel.TextXAlignment = Enum.TextXAlignment.Left
	checkpointLabel.Parent = hud
	trialCheckpointLabels[1] = checkpointLabel

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "Close"
	closeBtn.Size = UDim2.new(0, 36, 0, 36)
	closeBtn.Position = UDim2.new(1, -44, 0, 8)
	closeBtn.BackgroundColor3 = Theme.Colors.SecondaryBackground
	closeBtn.Font = Theme.Fonts.Heading
	closeBtn.Text = "X"
	closeBtn.TextColor3 = Theme.Colors.White
	closeBtn.TextSize = 14
	closeBtn.ZIndex = 26
	closeBtn.Parent = hud
	makeCorner(closeBtn, Theme.CornerRadius.Small)
	makeStroke(closeBtn, Theme.Colors.Pink, 1.2, 0.3)
	closeBtn.Activated:Connect(function()
		hud.Visible = false
	end)
	trialCloseButton = closeBtn

	trialHud = hud
end

local function applyTrialHudCompact(compact: boolean, height: number)
	if not trialHud or not trialTitleLabel or not trialStatusLabel or not trialTimerLabel or not trialCloseButton then
		return
	end
	local title = trialTitleLabel
	local status = trialStatusLabel
	local timer = trialTimerLabel
	local checkpoint = trialCheckpointLabels[1]
	local close = trialCloseButton
	if compact and height < 56 then
		-- Ultra-compact single-band layout for very short landscape screens.
		title.Position = UDim2.new(0, 8, 0, 1)
		title.Size = UDim2.new(0, 100, 0, 11)
		title.TextSize = 9
		status.Position = UDim2.new(0, 8, 0, 12)
		status.Size = UDim2.new(0, 100, 0, 11)
		status.TextSize = 9
		if checkpoint then
			checkpoint.Position = UDim2.new(0, 8, 0, 23)
			checkpoint.Size = UDim2.new(0, 110, 0, 11)
			checkpoint.TextSize = 9
		end
		timer.Position = UDim2.new(0, 110, 0, 3)
		timer.Size = UDim2.new(1, -140, 0, 24)
		timer.TextSize = 15
		timer.TextXAlignment = Enum.TextXAlignment.Right
		close.Position = UDim2.new(1, -22, 0, 2)
		close.Size = UDim2.new(0, 18, 0, 18)
		close.TextSize = 10
	elseif compact then
		title.Position = UDim2.new(0, 12, 0, 6)
		title.Size = UDim2.new(0, 110, 0, 16)
		title.TextSize = 11
		status.Position = UDim2.new(0, 12, 0, 22)
		status.Size = UDim2.new(0, 110, 0, 15)
		status.TextSize = 10
		if checkpoint then
			checkpoint.Position = UDim2.new(0, 12, 0, 40)
			checkpoint.Size = UDim2.new(0, 110, 0, 15)
			checkpoint.TextSize = 10
		end
		timer.Position = UDim2.new(0, 130, 0, 10)
		timer.Size = UDim2.new(1, -168, 0, 42)
		timer.TextSize = 22
		timer.TextXAlignment = Enum.TextXAlignment.Right
		close.Position = UDim2.new(1, -44, 0, 4)
		close.Size = UDim2.new(0, 36, 0, 36)
		close.TextSize = 13
	else
		title.Position = UDim2.new(0, 12, 0, 8)
		title.Size = UDim2.new(1, -64, 0, 24)
		title.TextSize = 14
		status.Position = UDim2.new(0, 12, 0, 34)
		status.Size = UDim2.new(1, -24, 0, 20)
		status.TextSize = 12
		timer.Position = UDim2.new(0, 12, 0, 56)
		timer.Size = UDim2.new(1, -24, 0, 32)
		timer.TextSize = 28
		timer.TextXAlignment = Enum.TextXAlignment.Center
		if checkpoint then
			checkpoint.Position = UDim2.new(0, 12, 0, 90)
			checkpoint.Size = UDim2.new(1, -24, 0, 20)
			checkpoint.TextSize = 11
		end
		close.Position = UDim2.new(1, -48, 0, 8)
		close.Size = UDim2.new(0, 36, 0, 36)
		close.TextSize = 14
	end
end

local function applyTrialHudLayout()
	if not trialHud then
		return
	end
	if hudRef and hudRef.GetOverlayLayout then
		local layout = hudRef.GetOverlayLayout()
		if layout and layout.Trial then
			local r = layout.Trial
			trialHud.AnchorPoint = Vector2.new(0, 0)
			trialHud.Size = UDim2.fromOffset(r.W, r.H)
			trialHud.Position = UDim2.fromOffset(r.X, r.Y)
			applyTrialHudCompact(layout.TrialCompact == true or r.H < 110, r.H)
			return
		end
	end
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local w = math.max(240, vp.X)
	local h = math.max(240, vp.Y)
	local compact = w < 1040
	local top = 0
	if hudRef and hudRef.GetTopStackBottom then
		top = hudRef.GetTopStackBottom()
	end
	local y = if compact then (if top > 0 then top + 12 else math.max(160, math.floor(h * 0.18))) else 184
	trialHud.AnchorPoint = Vector2.new(0, 0)
	trialHud.Size = UDim2.fromOffset(math.min(300, w), 140)
	trialHud.Position = UDim2.fromOffset(math.floor((w - math.min(300, w)) / 2), y)
	applyTrialHudCompact(false, 140)
end

local function showTrialHUD(show: boolean)
	if not trialHud then
		createTrialHUD()
	end
	if trialHud then
		applyTrialHudLayout()
		trialHud.Visible = show
	end
end

local function updateTrialUI(state: string, elapsedMs: number?, nextCP: number)
	currentState = state
	if state == "Running" then
		elapsedStartTime = os.clock() - (elapsedMs or 0) / 1000
	end

	if not trialStatusLabel or not trialTimerLabel then
		return
	end

	local statusText = string.upper(state)
	local statusColor = Theme.Colors.MutedText
	if state == "Armed" then
		statusText = "ARMED"
		statusColor = Theme.Colors.Gold
	elseif state == "Running" then
		statusText = "RUNNING"
		statusColor = Theme.Colors.Green
	elseif state == "Completed" then
		statusText = "COMPLETED"
		statusColor = Theme.Colors.Cyan
	elseif state == "Cancelled" then
		statusText = "CANCELLED"
		statusColor = Theme.Colors.Coral
	end
	trialStatusLabel.Text = statusText
	trialStatusLabel.TextColor3 = statusColor

	if state == "Running" and elapsedMs then
		trialTimerLabel.Text = formatTime(elapsedMs)
		trialTimerLabel.Visible = true
	else
		trialTimerLabel.Text = formatTime(elapsedMs)
		trialTimerLabel.Visible = state == "Completed" or state == "Cancelled"
	end

	local cpText = "Checkpoint: 0/3"
	if nextCP and nextCP > 1 then
		cpText = "Checkpoint: " .. tostring(math.min(nextCP - 1, 3)) .. "/3"
	end
	if state == "Completed" then
		cpText = "Checkpoint: 3/3"
	end
	if trialCheckpointLabels[1] then
		trialCheckpointLabels[1].Text = cpText
	end
end

--[[==========================================================================
	Records panel
==============================================================================]]

local function createRecordsPanel()
	if recordsPanel then
		return
	end

	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "TimeTrialRecords"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end)
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "RecordsPanel"
	panel.Size = UDim2.new(0, 520, 0, 380)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = Theme.Colors.Panel
	panel.BackgroundTransparency = Theme.Transparency.PanelGlass
	panel.Visible = false
	panel.ZIndex = 35
	panel.Parent = gui
	makeCorner(panel, Theme.CornerRadius.Large)
	makeStroke(panel, Theme.Colors.Cyan, 2, 0.15)

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, -80, 0, 36)
	title.Position = UDim2.new(0, 22, 0, 14)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Heading
	title.Text = "CRYSTAL SPEEDRUN RECORDS"
	title.TextColor3 = Theme.Colors.Cyan
	title.TextSize = 18
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.Parent = panel
	recordsTitleLabel = title

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "Close"
	closeBtn.Size = UDim2.new(0, 34, 0, 34)
	closeBtn.Position = UDim2.new(1, -46, 0, 14)
	closeBtn.BackgroundColor3 = Theme.Colors.SecondaryBackground
	closeBtn.Font = Theme.Fonts.Heading
	closeBtn.Text = "X"
	closeBtn.TextColor3 = Theme.Colors.White
	closeBtn.TextSize = 14
	closeBtn.ZIndex = 36
	closeBtn.Parent = panel
	makeCorner(closeBtn, Theme.CornerRadius.Small)
	makeStroke(closeBtn, Theme.Colors.Pink, 1.3, 0.25)
	closeBtn.Activated:Connect(function()
		panel.Visible = false
	end)
	recordsCloseButton = closeBtn

	-- Personal Best
	local pbLabel = Instance.new("TextLabel")
	pbLabel.Name = "PBLabel"
	pbLabel.Size = UDim2.new(1, -44, 0, 40)
	pbLabel.Position = UDim2.new(0, 22, 0, 62)
	pbLabel.BackgroundTransparency = 1
	pbLabel.Font = Theme.Fonts.Heading
	pbLabel.Text = "Personal Best: --:--.--"
	pbLabel.TextColor3 = Theme.Colors.White
	pbLabel.TextSize = 16
	pbLabel.TextXAlignment = Enum.TextXAlignment.Left
	pbLabel.Parent = panel
	recordsPBLabel = pbLabel

	local lastLabel = Instance.new("TextLabel")
	lastLabel.Name = "LastLabel"
	lastLabel.Size = UDim2.new(1, -44, 0, 24)
	lastLabel.Position = UDim2.new(0, 22, 0, 102)
	lastLabel.BackgroundTransparency = 1
	lastLabel.Font = Theme.Fonts.Body
	lastLabel.Text = "Last Run: --"
	lastLabel.TextColor3 = Theme.Colors.MutedText
	lastLabel.TextSize = 12
	lastLabel.TextXAlignment = Enum.TextXAlignment.Left
	lastLabel.Parent = panel
	recordsLastLabel = lastLabel

	-- Leaderboard area
	local lbLabel = Instance.new("TextLabel")
	lbLabel.Name = "LBLabel"
	lbLabel.Size = UDim2.new(1, -44, 0, 24)
	lbLabel.Position = UDim2.new(0, 22, 0, 134)
	lbLabel.BackgroundTransparency = 1
	lbLabel.Font = Theme.Fonts.Heading
	lbLabel.Text = "GLOBAL CRYSTAL SPEEDRUN"
	lbLabel.TextColor3 = Theme.Colors.Cyan
	lbLabel.TextSize = 13
	lbLabel.TextXAlignment = Enum.TextXAlignment.Left
	lbLabel.Parent = panel
	recordsLeaderboardLabel = lbLabel

	local lbFrame = Instance.new("ScrollingFrame")
	lbFrame.Name = "LeaderboardFrame"
	lbFrame.Size = UDim2.new(1, -44, 0, 160)
	lbFrame.Position = UDim2.new(0, 22, 0, 160)
	lbFrame.BackgroundColor3 = Theme.Colors.SecondaryBackground
	lbFrame.BackgroundTransparency = 0.5
	lbFrame.BorderSizePixel = 0
	lbFrame.ScrollBarThickness = 4
	lbFrame.ScrollBarImageColor3 = Theme.Colors.Cyan
	lbFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	lbFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
	lbFrame.ScrollingDirection = Enum.ScrollingDirection.Y
	lbFrame.Parent = panel
	makeCorner(lbFrame, Theme.CornerRadius.Medium)
	recordsLeaderboardFrame = lbFrame

	local lbList = Instance.new("UIListLayout")
	lbList.Padding = UDim.new(0, 4)
	lbList.SortOrder = Enum.SortOrder.LayoutOrder
	lbList.Parent = lbFrame

	recordsPanel = panel
end

-- Fit the records panel inside the shared HUD panel bounds and compact its
-- header rows on short landscape screens. The leaderboard scrolls vertically.
local function applyRecordsPanelLayout()
	if not recordsPanel then
		return
	end
	local bounds = nil
	if hudRef and hudRef.GetHUDLayout then
		local layout = hudRef.GetHUDLayout()
		if layout and layout.Panel then
			bounds = layout.Panel
		end
	end
	local w = 520
	local h = 380
	if bounds then
		w = math.min(520, bounds.W)
		h = math.min(380, bounds.H)
	end
	recordsPanel.Size = UDim2.fromOffset(w, h)
	local compact = h < 350
	local title = recordsTitleLabel
	local close = recordsCloseButton
	local pb = recordsPBLabel
	local last = recordsLastLabel
	local lbLabel = recordsLeaderboardLabel
	if title then
		title.Position = UDim2.fromOffset(if compact then 16 else 22, if compact then 8 else 14)
		title.Size = UDim2.new(1, -(if compact then 64 else 80), 0, if compact then 28 else 36)
		title.TextSize = if compact then 15 else 18
	end
	if close then
		close.Size = UDim2.fromOffset(36, 36)
		close.Position = UDim2.new(1, -(if compact then 44 else 48), 0, if compact then 8 else 14)
	end
	local pbY = if compact then 38 else 62
	local pbH = if compact then 30 else 40
	if pb then
		pb.Position = UDim2.fromOffset(if compact then 16 else 22, pbY)
		pb.Size = UDim2.new(1, -32, 0, pbH)
		pb.TextSize = if compact then 13 else 16
	end
	local lastY = pbY + pbH
	local lastH = if compact then 18 else 22
	if last then
		last.Position = UDim2.fromOffset(if compact then 16 else 22, lastY)
		last.Size = UDim2.new(1, -32, 0, lastH)
		last.TextSize = if compact then 10 else 12
	end
	local lbY = lastY + lastH + 2
	local lbH = if compact then 18 else 22
	if lbLabel then
		lbLabel.Position = UDim2.fromOffset(if compact then 16 else 22, lbY)
		lbLabel.Size = UDim2.new(1, -32, 0, lbH)
		lbLabel.TextSize = if compact then 11 else 13
	end
	if recordsLeaderboardFrame then
		local frameY = lbY + lbH + 2
		local pad = if compact then 10 else 18
		recordsLeaderboardFrame.Position = UDim2.fromOffset(if compact then 16 else 22, frameY)
		recordsLeaderboardFrame.Size = UDim2.new(1, -(if compact then 32 else 44), 1, -(frameY + pad))
	end
end

local function updateRecordsUI(personalBestMs: number?, lastRunMs: number?, entries: any?)
	if not recordsPBLabel or not recordsLastLabel then
		return
	end

	if personalBestMs then
		recordsPBLabel.Text = "Personal Best: " .. formatTime(personalBestMs)
	else
		recordsPBLabel.Text = "Personal Best: --"
	end

	if lastRunMs then
		recordsLastLabel.Text = "Last Run: " .. formatTime(lastRunMs)
	else
		recordsLastLabel.Text = "Last Run: --"
	end

	-- Clear and rebuild leaderboard entries
	if recordsLeaderboardFrame then
		local listLayout = recordsLeaderboardFrame:FindFirstChildOfClass("UIListLayout")
		for _, child in ipairs(recordsLeaderboardFrame:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end

		if entries then
			for i, entry in ipairs(entries) do
				if i > 10 then break end
				local row = Instance.new("TextLabel")
				row.Size = UDim2.new(1, -12, 0, 20)
				row.BackgroundTransparency = 1
				row.Font = Theme.Fonts.Body
				row.TextSize = 12
				row.TextXAlignment = Enum.TextXAlignment.Left
				row.Text = string.format("#%d  %s  %s", i, entry.Name or "Unknown", formatTime(entry.Value))
				row.TextColor3 = entry.IsSelf and Theme.Colors.Cyan or Theme.Colors.White
				row.LayoutOrder = i
				row.Parent = recordsLeaderboardFrame
			end
		end

		if not entries or #entries == 0 then
			local empty = Instance.new("TextLabel")
			empty.Size = UDim2.new(1, -12, 0, 20)
			empty.BackgroundTransparency = 1
			empty.Font = Theme.Fonts.Body
			empty.TextSize = 12
			empty.Text = "No records yet."
			empty.TextColor3 = Theme.Colors.MutedText
			empty.TextXAlignment = Enum.TextXAlignment.Left
			empty.Parent = recordsLeaderboardFrame
		end
	end
end

--[[==========================================================================
	Remote handling
==============================================================================]]

function TimeTrialController.OnTrialState(state: any)
	if not state then
		return
	end

	local trialState = state.State
	local elapsedMs = state.ElapsedMs
	local nextCP = state.NextCheckpointIndex
	lastRunMs = state.LastRunMs

	if trialState == "Armed" or trialState == "Running" or trialState == "Completed" or trialState == "Cancelled" then
		showTrialHUD(true)
	elseif trialState == "Idle" then
		showTrialHUD(false)
	end

	updateTrialUI(trialState, elapsedMs, nextCP)

	if trialState == "Completed" then
		task.delay(1.0, function()
			if currentState == "Completed" then
				TimeTrialController.ShowRecordsPanel(true)
			end
		end)
	elseif trialState == "Cancelled" then
		task.delay(2.0, function()
			if currentState == "Cancelled" then
				showTrialHUD(false)
			end
		end)
	end
end

function TimeTrialController.ShowRecordsPanel(show: boolean)
	if not show then
		if recordsPanel then
			recordsPanel.Visible = false
		end
		return
	end
	if not recordsPanel then
		createRecordsPanel()
	end
	applyRecordsPanelLayout()
	recordsPanel.Visible = true

	-- Bump the generation so any earlier pending request's stale response
	-- cannot overwrite this panel's contents.
	panelGeneration += 1
	local myGeneration = panelGeneration

	-- Show loading state immediately.
	updateRecordsUI(nil, nil, nil)

	-- Fetch leaderboard data via existing remote.
	-- Connect the listener BEFORE sending the request so a fast server
	-- response cannot be missed.
	local requestLeaderboard = remotesRef:FindFirstChild("RequestLeaderboard") :: RemoteEvent?
	local leaderboardData = remotesRef:FindFirstChild("LeaderboardData") :: RemoteEvent?
	if requestLeaderboard and leaderboardData then
		local connection
		connection = leaderboardData.OnClientEvent:Connect(function(payload: any)
			-- Discard stale responses from older panel openings.
			if myGeneration ~= panelGeneration then
				connection:Disconnect()
				return
			end
			if not payload or not payload.Ok then
				updateRecordsUI(nil, nil, {})
				connection:Disconnect()
				return
			end
			local personalBest = nil
			local lastRun = lastRunMs
			-- Read personal best from player attribute
			local pbAttr = localPlayer:GetAttribute("BestCrystalTimeMs")
			if typeof(pbAttr) == "number" and pbAttr > 0 then
				personalBest = pbAttr
			end
			updateRecordsUI(personalBest, lastRun, payload.Entries)
			connection:Disconnect()
		end)

		-- Timeout cleanup
		task.delay(5, function()
			if connection then
				connection:Disconnect()
			end
		end)

		-- Send request only after the listener is connected.
		requestLeaderboard:FireServer("CrystalSpeedrun", "global")
	else
		updateRecordsUI(nil, nil, {})
	end
end

--[[==========================================================================
	Initialization
==============================================================================]]

function TimeTrialController.Init(remotes: any, hudController: any)
	remotesRef = remotes
	hudRef = hudController

	requestStartRemote = remotes:WaitForChild("RequestStartTrial")
	trialStateRemote = remotes:WaitForChild("TrialState")

	-- Start timer update loop for Running state
	task.spawn(function()
		while true do
			task.wait(0.05)
			if currentState == "Running" and elapsedStartTime then
				local elapsedMs = math.floor((os.clock() - elapsedStartTime) * 1000)
				if trialTimerLabel then
					trialTimerLabel.Text = formatTime(elapsedMs)
				end
			end
		end
	end)

	-- Add Records button to HUD side rail via tab callback
	if hudRef and hudRef.BindTabCallback then
		-- Records will be handled via ProgressionUIController tab
	end

	-- Reposition the trial HUD and Records panel whenever HUDController
	-- recomputes the shared layout (viewport, camera, or safe-area changes).
	local function refreshTrialLayout()
		applyTrialHudLayout()
		applyRecordsPanelLayout()
	end
	if hudRef and hudRef.BindLayoutChanged then
		hudRef.BindLayoutChanged(refreshTrialLayout)
	end

	-- Keep a single camera connection as a fallback for environments where the
	-- HUD layout listener is unavailable; never accumulate connections on rebind.
	local cameraConnection: RBXScriptConnection? = nil
	local function bindTrialViewport(cam: Camera)
		if cameraConnection then
			cameraConnection:Disconnect()
			cameraConnection = nil
		end
		if cam then
			cameraConnection = cam:GetPropertyChangedSignal("ViewportSize"):Connect(refreshTrialLayout)
		end
		refreshTrialLayout()
	end
	if workspace.CurrentCamera then
		bindTrialViewport(workspace.CurrentCamera)
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if workspace.CurrentCamera then
			bindTrialViewport(workspace.CurrentCamera)
		end
	end)
	refreshTrialLayout()
end

return TimeTrialController
