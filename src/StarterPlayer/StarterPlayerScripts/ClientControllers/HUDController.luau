--!strict
-- HUDController.luau
-- Builds and drives the responsive Neon Futuristic MainHUD.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(ReplicatedStorage.Configurations.ThemeConfig)
local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local DimensionsConfig = require(ReplicatedStorage.Configurations.DimensionsConfig)

local HUDController = {}

local localPlayer = Players.LocalPlayer
local screenGui: ScreenGui? = nil
local dashCooldownOverlay: Frame? = nil
local dashKeyLabel: TextLabel? = nil
local doubleJumpIndicator: Frame? = nil
local doubleJumpStatusText: TextLabel? = nil
local toastFrame: Frame? = nil
local toastLabel: TextLabel? = nil
local toastStroke: UIStroke? = nil
local transitionFrame: Frame? = nil
local transitionTitle: TextLabel? = nil
local transitionSub: TextLabel? = nil
local infoModal: Frame? = nil
local infoModalTitle: TextLabel? = nil
local infoModalBody: TextLabel? = nil
local bossFrame: Frame? = nil
local bossNameLabel: TextLabel? = nil
local bossHPFill: Frame? = nil
local bossHPText: TextLabel? = nil

local onDashRequested: (() -> ())? = nil
local onDoubleJumpRequested: (() -> ())? = nil
local onOpenTab: ((string) -> ())? = nil
local onOpenRecords: (() -> ())? = nil
local toastToken = 0

local magnetSlot: Frame? = nil
local magnetStatusLabel: TextLabel? = nil
local magnetStroke: UIStroke? = nil
local glideSlot: TextButton? = nil
local glideTitleLabel: TextLabel? = nil
local glideStatusLabel: TextLabel? = nil
local glideStroke: UIStroke? = nil
local glideActive = false
local glideHoldActive = false
local onGlideHoldChanged: ((boolean) -> ())? = nil
local isShortViewport = false
local sideRailRef: Frame? = nil
local bossFrameRef: Frame? = nil
local topStackBottom = 0   -- Bottom Y of the top HUD band (profile + navigation + currencies)
local toastVisibleY = 62   -- Visible Y position of the toast banner, set by applyResponsiveLayout
local refreshResponsiveLayout: (() -> ())? = nil

type HUDZone = { X: number, Y: number, W: number, H: number }
type NavLayout = {
	X: number, Y: number, W: number, H: number,
	Grid: boolean, Columns: number, Rows: number,
	ButtonW: number, ButtonH: number, Gap: number, FontSize: number,
}
type CurrencyLayout = {
	X: number, Y: number, W: number, H: number,
	Vertical: boolean, PillW: number, PillH: number, Gap: number, ShortLabel: boolean,
}
type DockLayout = {
	X: number, Y: number, W: number, H: number,
	Compact: boolean, SlotH: number, Gap: number,
	SlotW: { number },
}
type HUDLayout = {
	Mode: string,
	Compact: boolean,
	ShortLandscape: boolean,
	TwoColumn: boolean,
	Edge: number,
	Safe: HUDZone,
	Profile: HUDZone,
	Nav: NavLayout,
	Currency: CurrencyLayout,
	Dock: DockLayout,
	Panel: HUDZone,
	OverlayTop: number,
	OverlayBottom: number,
	TopBandBottom: number,
	TopStackBottom: number,
	DockTop: number,
	Toast: HUDZone,
	Boss: HUDZone,
	Trial: HUDZone,
	TrialCompact: boolean,
}

local layoutListeners: { () -> () } = {}

local function centerX(containerWidth: number, itemWidth: number): number
	return math.floor((containerWidth - itemWidth) / 2)
end

-- Mobile ability dock slots shrink proportionally only when the screen is too
-- narrow for the normal touch-friendly floors. Real phone widths keep the
-- 62 / 78 / 54 / 64 px minimums.
local function computeMobileSlots(usableSlot: number): { number }
	local floors = { 62, 78, 54, 64 }
	local floorSum = 258
	local scaled = { floors[1], floors[2], floors[3], floors[4] }
	if usableSlot < floorSum then
		local s = usableSlot / floorSum
		scaled[1] = math.max(20, math.floor(floors[1] * s))
		scaled[2] = math.max(20, math.floor(floors[2] * s))
		scaled[3] = math.max(20, math.floor(floors[3] * s))
		scaled[4] = math.max(20, usableSlot - scaled[1] - scaled[2] - scaled[3])
		local over = scaled[1] + scaled[2] + scaled[3] + scaled[4] - usableSlot
		while over > 0 do
			if scaled[1] > 20 then scaled[1] -= 1; over -= 1
			elseif scaled[2] > 20 then scaled[2] -= 1; over -= 1
			elseif scaled[3] > 20 then scaled[3] -= 1; over -= 1
			else break end
		end
	end
	local widths = {
		math.max(scaled[1], math.floor(usableSlot * 0.24)),
		math.max(scaled[2], math.floor(usableSlot * 0.33)),
		math.max(scaled[3], math.floor(usableSlot * 0.19)),
	}
	widths[4] = usableSlot - widths[1] - widths[2] - widths[3]
	if widths[4] < scaled[4] then
		widths[4] = scaled[4]
		local over = widths[1] + widths[2] + widths[3] + widths[4] - usableSlot
		while over > 0 do
			local reduced = false
			for _, i in ipairs({ 2, 1, 3 }) do
				if over > 0 and widths[i] > scaled[i] then
					widths[i] -= 1
					over -= 1
					reduced = true
				end
			end
			if not reduced then
				break
			end
		end
	end
	return widths
end

-- Resolution-independent HUD layout. Every major HUD zone and every overlay
-- rect is derived from the actual usable viewport (w, h). Layout modes are
-- selected by size / aspect / orientation, never by device name.
local function computeHUDLayout(w: number, h: number): HUDLayout
	w = math.max(240, w)
	h = math.max(240, h)

	local desktop = w >= 960 and h >= 520
	local narrowPortrait = (not desktop) and h > w and w < 560
	local mode = if desktop then "desktop" elseif narrowPortrait then "portraitNarrow" else "compactWide"
	local compact = not desktop
	local short = h < 520
	local edge = if desktop then 16 elseif short then 8 elseif narrowPortrait then 10 else 12
	local bottomEdge = if desktop then 14 elseif short then 8 else 10

	-- === BOTTOM: ability dock zone ===
	local dockCompact = not desktop
	local dockW: number
	local dockH: number
	local dockGap: number
	local dockX: number
	local dockY: number
	local slotW: { number }
	if desktop then
		dockH = 70
		dockW = math.min(470, w - edge * 2)
		dockGap = 10
		dockX = centerX(w, dockW)
		dockY = h - bottomEdge - dockH
		slotW = { 86, 108, 78, 88 }
	else
		dockH = if short then 58 else 60
		dockW = math.min(324, w - edge * 2)
		dockGap = 4
		dockX = w - edge - dockW
		dockY = h - bottomEdge - dockH
		local slotAvail = math.max(120, dockW - 16 - dockGap * 3)
		slotW = computeMobileSlots(slotAvail)
	end
	local dock: DockLayout = {
		X = dockX, Y = dockY, W = dockW, H = dockH,
		Compact = dockCompact, SlotH = if dockCompact then 50 else 56,
		Gap = dockGap, SlotW = slotW,
	}

	-- === TOP BAND: profile, navigation, currencies ===
	local profile: HUDZone
	local nav: NavLayout
	local currency: CurrencyLayout
	local topBandBottom: number

	if desktop then
		local headerH = 64
		local profileW = math.clamp(math.floor(w * 0.22), 240, 300)
		profile = { X = edge, Y = edge, W = profileW, H = headerH }
		local pillW = 114
		local pillH = 32
		local pillGap = 6
		local clusterW = pillW * 3 + pillGap * 2
		currency = {
			X = w - edge - clusterW, Y = edge + math.floor((headerH - pillH) / 2),
			W = clusterW, H = pillH, Vertical = false,
			PillW = pillW, PillH = pillH, Gap = pillGap, ShortLabel = false,
		}
		local navGap = 4
		local navH = 36
		local navAvail = (w - edge - clusterW - 12) - (edge + profileW + 12)
		local btnW = math.clamp(math.floor((navAvail - navGap * 5) / 6), 40, 74)
		local navW = btnW * 6 + navGap * 5
		nav = {
			X = edge + profileW + 12 + math.floor((navAvail - navW) / 2),
			Y = edge + math.floor((headerH - navH) / 2),
			W = navW, H = navH, Grid = false, Columns = 6, Rows = 1,
			ButtonW = btnW, ButtonH = navH, Gap = navGap, FontSize = 11,
		}
		topBandBottom = edge + headerH
	elseif narrowPortrait then
		local headerH = 64
		local headerGap = 8
		local clusterW = math.clamp(math.floor(w * 0.32), 96, 126)
		local profileW = w - edge * 2 - headerGap - clusterW
		profile = { X = edge, Y = edge, W = profileW, H = headerH }
		local pillGap = 2
		local pillH = math.floor((headerH - pillGap * 2) / 3)
		local clusterH = pillH * 3 + pillGap * 2
		currency = {
			X = w - edge - clusterW, Y = edge, W = clusterW, H = clusterH,
			Vertical = true, PillW = clusterW, PillH = pillH, Gap = pillGap, ShortLabel = false,
		}
		local navGap = 4
		local btnH = 36
		local cols = 3
		local rows = 2
		local navAreaW = w - edge * 2
		local btnW = math.floor((navAreaW - navGap * (cols - 1)) / cols)
		local gridW = btnW * cols + navGap * (cols - 1)
		local gridH = btnH * rows + navGap * (rows - 1)
		local navX = edge + math.floor((navAreaW - gridW) / 2)
		local navY = edge + headerH + 5
		nav = {
			X = navX, Y = navY, W = gridW, H = gridH,
			Grid = true, Columns = cols, Rows = rows,
			ButtonW = btnW, ButtonH = btnH, Gap = navGap, FontSize = 11,
		}
		topBandBottom = navY + gridH
	else
		local headerH = if short then 44 else 50
		local profileW = math.clamp(math.floor(w * 0.34), 180, 240)
		profile = { X = edge, Y = edge, W = profileW, H = headerH }
		local pillH = if short then 26 else 28
		local pillGap = 4
		local clusterW = math.min(270, math.max(198, math.floor(w * 0.36)))
		local pillW = math.floor((clusterW - pillGap * 2) / 3)
		local clusterWExact = pillW * 3 + pillGap * 2
		currency = {
			X = w - edge - clusterWExact, Y = edge + math.floor((headerH - pillH) / 2),
			W = clusterWExact, H = pillH, Vertical = false,
			PillW = pillW, PillH = pillH, Gap = pillGap, ShortLabel = pillW < 96,
		}
		local navGap = if short then 4 else 5
		local navH = 36
		local navW = math.min(w - edge * 2, 720)
		local btnW = math.floor((navW - navGap * 5) / 6)
		local totalW = btnW * 6 + navGap * 5
		local navX = edge + math.floor((w - edge * 2 - totalW) / 2)
		local navY = edge + headerH + (if short then 4 else 6)
		nav = {
			X = navX, Y = navY, W = totalW, H = navH,
			Grid = false, Columns = 6, Rows = 1,
			ButtonW = btnW, ButtonH = navH, Gap = navGap, FontSize = 11,
		}
		topBandBottom = navY + navH
	end

	-- === MIDDLE: gameplay overlay band between the top band and the dock ===
	local overlayGap = if short then 6 else 8
	local overlayTop = topBandBottom + overlayGap
	local dockTop = dockY
	local overlayBottom = math.max(overlayTop + 32, dockTop - overlayGap)
	local avail = math.max(32, overlayBottom - overlayTop)
	local twoColumn = false
	local toast: HUDZone
	local boss: HUDZone
	local trial: HUDZone
	local trialCompact = false

	if desktop then
		local toastW = math.min(420, w - edge * 2)
		local bossW = math.min(440, w - edge * 2)
		local trialW = math.min(300, w - edge * 2)
		local toastH = 42
		local bossH = 56
		toast = { X = centerX(w, toastW), Y = overlayTop, W = toastW, H = toastH }
		boss = { X = centerX(w, bossW), Y = overlayTop + toastH + 6, W = bossW, H = bossH }
		trial = { X = centerX(w, trialW), Y = overlayTop + toastH + 6 + bossH + 6, W = trialW, H = 140 }
	elseif w > h then
		-- Compact landscape: boss (with toast tucked underneath when visible)
		-- in a left column, trial HUD in the right column. Gameplay stays clear
		-- in the middle and the dock remains bottom-right.
		twoColumn = true
		local colGap = 8
		local trialW = math.min(300, w - edge * 2)
		local trialX = w - edge - trialW
		local leftX = edge
		local leftW = math.max(120, trialX - colGap - edge)
		local bossW = math.min(440, leftW)
		local toastW = math.min(420, leftW)
		local trialH = 140
		if avail < 140 then
			trialCompact = true
			if avail >= 72 then
				trialH = 72
			elseif avail >= 56 then
				trialH = math.floor(avail)
			else
				trialH = math.max(32, math.floor(avail))
			end
		end
		local stackedGap = if avail >= 120 then 6 else 4
		local baseBoss = math.clamp(math.floor(avail * 0.42), 32, 54)
		local toastH = math.clamp(avail - baseBoss - stackedGap, 30, 42)
		local bossH = math.clamp(avail - toastH - stackedGap, 32, 54)
		while bossH + toastH + stackedGap > avail and toastH > 26 do
			toastH -= 1
		end
		boss = { X = leftX, Y = overlayTop, W = bossW, H = bossH }
		toast = { X = leftX, Y = overlayTop + bossH + stackedGap, W = toastW, H = toastH }
		trial = { X = trialX, Y = overlayTop, W = trialW, H = trialH }
	else
		-- Compact portrait / tablet portrait: a single vertical overlay stack
		-- below the complete top band and above the dock.
		local maxW = w - edge * 2
		local toastW = math.min(420, maxW)
		local bossW = math.min(440, maxW)
		local trialW = math.min(300, maxW)
		local gapY = if avail >= 170 then 5 else 4
		local toastH = if avail >= 170 then 42 elseif avail >= 120 then 38 else 34
		local bossH = if avail >= 170 then 52 elseif avail >= 120 then 46 else 40
		local fixed = toastH + bossH + gapY * 2
		local availTrial = overlayBottom - (overlayTop + fixed)
		local trialH = 140
		if availTrial >= 140 then
			trialH = 140
		else
			trialCompact = true
			if availTrial >= 72 then
				trialH = 72
			elseif availTrial >= 56 then
				trialH = math.floor(availTrial)
			else
				trialH = math.max(32, math.floor(availTrial))
			end
		end
		toast = { X = centerX(w, toastW), Y = overlayTop, W = toastW, H = toastH }
		boss = { X = centerX(w, bossW), Y = overlayTop + toastH + gapY, W = bossW, H = bossH }
		trial = {
			X = centerX(w, trialW),
			Y = overlayTop + toastH + gapY + bossH + gapY,
			W = trialW, H = trialH,
		}
	end

	-- === MODALS / PANELS: fit inside the usable viewport ===
	local panelW = math.max(160, math.min(560, w - edge * 2))
	local panelH = math.max(160, math.min(410, h - edge * 2))
	local panel: HUDZone = {
		X = centerX(w, panelW), Y = centerX(h, panelH), W = panelW, H = panelH,
	}

	return {
		Mode = mode,
		Compact = compact,
		ShortLandscape = short and w > h,
		TwoColumn = twoColumn,
		Edge = edge,
		Safe = { X = edge, Y = edge, W = w - edge * 2, H = h - edge * 2 },
		Profile = profile,
		Nav = nav,
		Currency = currency,
		Dock = dock,
		Panel = panel,
		OverlayTop = overlayTop,
		OverlayBottom = overlayBottom,
		TopBandBottom = topBandBottom,
		TopStackBottom = topBandBottom,
		DockTop = dockTop,
		Toast = toast,
		Boss = boss,
		Trial = trial,
		TrialCompact = trialCompact,
	}
end

local function usableViewportSize(): Vector2
	if screenGui then
		local as = screenGui.AbsoluteSize
		if as.X >= 240 and as.Y >= 240 then
			return as
		end
	end
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	return Vector2.new(math.max(240, vp.X), math.max(240, vp.Y))
end

local function currentOverlayLayout(): HUDLayout
	local vp = usableViewportSize()
	return computeHUDLayout(math.max(240, vp.X), math.max(240, vp.Y))
end

-- In compact landscape the toast sits under the boss bar when the boss bar is
-- visible, and moves up into the same top-left slot when it is hidden.
local function activeToastY(layout: HUDLayout): number
	if layout.TwoColumn and (not bossFrame or not bossFrame.Visible) then
		return layout.OverlayTop
	end
	return layout.Toast.Y
end

local function updateAbilityHud()
	if magnetStatusLabel then
		local rawRadius = localPlayer:GetAttribute("MagnetRadius")
		local radius = if typeof(rawRadius) == "number" then rawRadius else 6.2
		magnetStatusLabel.Text = string.format("AUTO R%.1f", radius)
		magnetStatusLabel.TextColor3 = Theme.Colors.Green
	end
	if magnetStroke then
		magnetStroke.Color = Theme.Colors.Green
		magnetStroke.Transparency = 0.2
	end

	local holdHint = "HOLD JUMP"
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		holdHint = "HOLD HERE"
	elseif UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		holdHint = "HOLD A"
	end
	local unlocked = localPlayer:GetAttribute("HasGlide") == true
	if glideStatusLabel and glideTitleLabel and glideStroke and glideSlot then
		if not unlocked then
			glideTitleLabel.TextColor3 = Theme.Colors.MutedText
			glideStatusLabel.Text = "LOCKED"
			glideStatusLabel.TextColor3 = Theme.Colors.MutedText
			glideStroke.Color = Theme.Colors.MutedText
			glideStroke.Transparency = 0.6
		elseif glideActive then
			glideTitleLabel.TextColor3 = Theme.Colors.White
			glideStatusLabel.Text = "GLIDING"
			glideStatusLabel.TextColor3 = Theme.Colors.Cyan
			glideStroke.Color = Theme.Colors.Cyan
			glideStroke.Transparency = 0.05
		else
			glideTitleLabel.TextColor3 = Theme.Colors.White
			glideStatusLabel.Text = holdHint
			glideStatusLabel.TextColor3 = Theme.Colors.Green
			glideStroke.Color = Theme.Colors.Green
			glideStroke.Transparency = 0.2
		end
	end
end

function HUDController.SetGlideState(active: boolean)
	local unlocked = localPlayer:GetAttribute("HasGlide") == true
	local nextActive = active and unlocked
	if nextActive == glideActive then
		return
	end
	glideActive = nextActive
	updateAbilityHud()
end

function HUDController.IsGlideHeld(): boolean
	return glideHoldActive
end

function HUDController.BindGlideHoldCallback(cb: (boolean) -> ())
	onGlideHoldChanged = cb
end

function HUDController.GetGlideButton(): TextButton?
	return glideSlot
end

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

local function updateDashKeyLabel()
	if not dashKeyLabel then
		return
	end
	local pref = UserInputService.PreferredInput
	if pref == Enum.PreferredInput.Touch then
		dashKeyLabel.Text = "TAP"
	elseif pref == Enum.PreferredInput.Gamepad then
		dashKeyLabel.Text = "X"
	else
		dashKeyLabel.Text = "Q / SHIFT"
	end
end

local isCompact = false
local function compactViewport(): boolean
	return isCompact
end

local function showModal(title: string, body: string)
	if not infoModal or not infoModalTitle or not infoModalBody then
		return
	end
	infoModalTitle.Text = title
	infoModalBody.Text = body
	infoModal.Visible = true
end

function HUDController.ShowToast(message: string, kind: string?)
	if not toastFrame or not toastLabel or not toastStroke then
		return
	end
	toastToken += 1
	local myToken = toastToken

	local accent = Theme.Colors.Cyan
	if kind == "warning" then
		accent = Theme.Colors.Coral
	elseif kind == "success" then
		accent = Theme.Colors.Green
	end
	toastStroke.Color = accent
	toastLabel.Text = message
	toastFrame.Visible = true
	-- Slide into the shared overlay layout slot (never collides with boss bar or trial HUD).
	local layout = currentOverlayLayout()
	local rect = layout.Toast
	local targetY = activeToastY(layout)
	-- Slide a few pixels down into the slot from just above it rather than
	-- crossing the top band, boss bar, or trial slot during enter/exit.
	local startY = targetY - 6
	toastFrame.Position = UDim2.new(0, rect.X, 0, startY)
	TweenService:Create(toastFrame, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0, rect.X, 0, targetY),
	}):Play()

	task.delay(3.4, function()
		if toastToken ~= myToken or not toastFrame then
			return
		end
		local hideLayout = currentOverlayLayout()
		local hideRect = hideLayout.Toast
		local hideY = activeToastY(hideLayout) - 6
		local tw = TweenService:Create(toastFrame, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0, hideRect.X, 0, hideY),
		})
		tw:Play()
		tw.Completed:Wait()
		if toastToken == myToken and toastFrame then
			toastFrame.Visible = false
		end
	end)
end

function HUDController.PlayPortalTransition(title: string, subtitle: string)
	if not transitionFrame or not transitionTitle or not transitionSub then
		return
	end
	transitionTitle.Text = string.upper(title)
	transitionSub.Text = subtitle
	transitionFrame.Visible = true
	transitionFrame.BackgroundTransparency = 1
	transitionTitle.TextTransparency = 1
	transitionSub.TextTransparency = 1

	TweenService:Create(transitionFrame, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0,
	}):Play()
	TweenService:Create(transitionTitle, TweenInfo.new(0.28), { TextTransparency = 0 }):Play()
	TweenService:Create(transitionSub, TweenInfo.new(0.28), { TextTransparency = 0.15 }):Play()

	task.delay(0.85, function()
		if not transitionFrame or not transitionTitle or not transitionSub then
			return
		end
		local fade = TweenService:Create(transitionFrame, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
		})
		TweenService:Create(transitionTitle, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
		TweenService:Create(transitionSub, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
		fade:Play()
		fade.Completed:Wait()
		transitionFrame.Visible = false
	end)
end

function HUDController.TriggerDashCooldown(duration: number)
	if not dashCooldownOverlay then
		return
	end
	dashCooldownOverlay.Size = UDim2.fromScale(1, 1)
	dashCooldownOverlay.Visible = true
	local tw = TweenService:Create(dashCooldownOverlay, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
		Size = UDim2.fromScale(1, 0),
	})
	tw:Play()
	tw.Completed:Once(function()
		if dashCooldownOverlay then
			dashCooldownOverlay.Visible = false
		end
	end)
end

function HUDController.SetDoubleJumpReady(ready: boolean)
	if not doubleJumpIndicator or not doubleJumpStatusText then
		return
	end
	local stroke = doubleJumpIndicator:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = ready and Theme.Colors.Cyan or Theme.Colors.MutedText
		stroke.Transparency = ready and 0.1 or 0.65
	end
	doubleJumpStatusText.Text = ready and "READY" or "AIR USED"
	doubleJumpStatusText.TextColor3 = ready and Theme.Colors.Green or Theme.Colors.MutedText
end

function HUDController.BindDashCallback(cb: () -> ())
	onDashRequested = cb
end

function HUDController.BindTabCallback(cb: (string) -> ())
	onOpenTab = cb
end

function HUDController.BindDoubleJumpCallback(cb: () -> ())
	onDoubleJumpRequested = cb
end

function HUDController.BindRecordsCallback(cb: () -> ())
	onOpenRecords = cb
end

function HUDController.GetScreenGui(): ScreenGui?
	return screenGui
end

function HUDController.GetTopStackBottom(): number
	return topStackBottom
end

function HUDController.GetOverlayLayout(): HUDLayout
	return currentOverlayLayout()
end

-- Full HUD layout (top zones, dock, overlays and panel bounds). Consumers such
-- as TimeTrialController and ProgressionUIController subscribe here instead of
-- each maintaining their own independent viewport breakpoints.
function HUDController.GetHUDLayout(): HUDLayout
	return currentOverlayLayout()
end

function HUDController.GetPanelBounds(): HUDZone
	return currentOverlayLayout().Panel
end

function HUDController.BindLayoutChanged(cb: () -> ()): () -> ()
	table.insert(layoutListeners, cb)
	local active = true
	return function()
		if not active then
			return
		end
		active = false
		for i = #layoutListeners, 1, -1 do
			if layoutListeners[i] == cb then
				table.remove(layoutListeners, i)
			end
		end
	end
end

function HUDController.SetBossState(visible: boolean, name: string, hp: number, maxHp: number)
	if not bossFrame or not bossNameLabel or not bossHPFill or not bossHPText then
		return
	end
	bossFrame.Visible = visible
	if visible then
		bossNameLabel.Text = name
		local ratio = math.clamp(hp / math.max(1, maxHp), 0, 1)
		TweenService:Create(bossHPFill, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(ratio, 1),
		}):Play()
		bossHPText.Text = string.format("%d / %d HP", math.max(0, math.floor(hp)), math.floor(maxHp))
	end
	-- In compact landscape the toast shares the left column with the boss bar.
	if refreshResponsiveLayout then
		refreshResponsiveLayout()
	end
end

function HUDController.Init()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("MainHUD")
	if existing then
		existing:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "MainHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Verified available in this Roblox build; CoreUISafeInsets keeps the HUD
	-- inside the usable area below the topbar. Device notch insets are still
	-- handled with the layout's edge padding fallback.
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end)
	gui.Parent = playerGui
	screenGui = gui

	-- HUD uses a real responsive layout (no shrinking UIScale) so text and touch
	-- targets stay readable on phones, tablets, and desktop.

	-- === TOP-LEFT: Player Level, XP Bar & Location Pill ===
	local profileCard = Instance.new("Frame")
	profileCard.Name = "ProfileCard"
	profileCard.Size = UDim2.new(0, 290, 0, 82)
	profileCard.Position = UDim2.new(0, 18, 0, 14)
	profileCard.BackgroundColor3 = Theme.Colors.Panel
	profileCard.BackgroundTransparency = Theme.Transparency.PanelGlass
	profileCard.Parent = gui
	makeCorner(profileCard, Theme.CornerRadius.Medium)
	makeStroke(profileCard, Theme.Colors.Cyan, 1.5, 0.25)

	local lvBadge = Instance.new("Frame")
	lvBadge.Size = UDim2.new(0, 56, 0, 56)
	lvBadge.Position = UDim2.new(0, 12, 0.5, -28)
	lvBadge.BackgroundColor3 = Theme.Colors.SecondaryBackground
	lvBadge.Parent = profileCard
	makeCorner(lvBadge, Theme.CornerRadius.Medium)
	makeStroke(lvBadge, Theme.Colors.Blue, 2, 0.05)

	local lvTitle = Instance.new("TextLabel")
	lvTitle.Size = UDim2.new(1, 0, 0, 16)
	lvTitle.Position = UDim2.new(0, 0, 0, 7)
	lvTitle.BackgroundTransparency = 1
	lvTitle.Font = Theme.Fonts.Body
	lvTitle.Text = "LEVEL"
	lvTitle.TextColor3 = Theme.Colors.Cyan
	lvTitle.TextSize = 10
	lvTitle.Parent = lvBadge

	local lvValue = Instance.new("TextLabel")
	lvValue.Size = UDim2.new(1, 0, 0, 28)
	lvValue.Position = UDim2.new(0, 0, 0, 21)
	lvValue.BackgroundTransparency = 1
	lvValue.Font = Theme.Fonts.Heading
	lvValue.Text = "1"
	lvValue.TextColor3 = Theme.Colors.White
	lvValue.TextSize = 24
	lvValue.Parent = lvBadge

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -86, 0, 22)
	nameLabel.Position = UDim2.new(0, 78, 0, 12)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Heading
	nameLabel.Text = localPlayer.DisplayName
	nameLabel.TextColor3 = Theme.Colors.White
	nameLabel.TextSize = 16
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.Parent = profileCard

	local xpBg = Instance.new("Frame")
	xpBg.Size = UDim2.new(1, -92, 0, 12)
	xpBg.Position = UDim2.new(0, 78, 0, 38)
	xpBg.BackgroundColor3 = Theme.Colors.Background
	xpBg.Parent = profileCard
	makeCorner(xpBg, Theme.CornerRadius.Pill)

	local xpFill = Instance.new("Frame")
	xpFill.Size = UDim2.fromScale(0.08, 1)
	xpFill.BackgroundColor3 = Theme.Colors.Cyan
	xpFill.Parent = xpBg
	makeCorner(xpFill, Theme.CornerRadius.Pill)
	local xpGrad = Instance.new("UIGradient")
	xpGrad.Color = ColorSequence.new(Theme.Colors.Cyan, Theme.Colors.Blue)
	xpGrad.Parent = xpFill

	local xpText = Instance.new("TextLabel")
	xpText.Size = UDim2.new(1, -92, 0, 16)
	xpText.Position = UDim2.new(0, 78, 0, 54)
	xpText.BackgroundTransparency = 1
	xpText.Font = Theme.Fonts.Mono
	xpText.Text = "XP 0/100"
	xpText.TextColor3 = Theme.Colors.MutedText
	xpText.TextSize = 9
	xpText.TextXAlignment = Enum.TextXAlignment.Left
	xpText.TextScaled = true
	local xpTextConstraint = Instance.new("UITextSizeConstraint")
	xpTextConstraint.MinTextSize = 7
	xpTextConstraint.MaxTextSize = 9
	xpTextConstraint.Parent = xpText
	xpText.Parent = profileCard

	-- Location chip lives inside the profile card so the responsive top band
	-- stays compact instead of stacking a separate pill underneath.
	local locPill = Instance.new("Frame")
	locPill.Name = "LocationPill"
	locPill.Size = UDim2.new(0, 120, 0, 14)
	locPill.Position = UDim2.new(0, 60, 0, 44)
	locPill.BackgroundColor3 = Theme.Colors.SecondaryBackground
	locPill.BackgroundTransparency = 0.3
	locPill.Parent = profileCard
	makeCorner(locPill, Theme.CornerRadius.Pill)
	makeStroke(locPill, Theme.Colors.Purple, 1, 0.4)

	local locDot = Instance.new("Frame")
	locDot.Size = UDim2.new(0, 6, 0, 6)
	locDot.Position = UDim2.new(0, 5, 0.5, -3)
	locDot.BackgroundColor3 = Theme.Colors.Cyan
	locDot.Parent = locPill
	makeCorner(locDot, Theme.CornerRadius.Pill)

	local locLabel = Instance.new("TextLabel")
	locLabel.Size = UDim2.new(1, -16, 1, 0)
	locLabel.Position = UDim2.new(0, 13, 0, 0)
	locLabel.BackgroundTransparency = 1
	locLabel.Font = Theme.Fonts.Heading
	locLabel.Text = "THE NEON SANCTUARY"
	locLabel.TextColor3 = Theme.Colors.Cyan
	locLabel.TextSize = 8
	locLabel.TextScaled = true
	locLabel.TextXAlignment = Enum.TextXAlignment.Left
	locLabel.Parent = locPill

	-- === TOP-RIGHT: Horizontal Currencies Bar (zero PlayerList overlap!) ===
	local currContainer = Instance.new("Frame")
	currContainer.Name = "Currencies"
	currContainer.Size = UDim2.new(0, 496, 0, 36)
	currContainer.AnchorPoint = Vector2.new(1, 0)
	currContainer.Position = UDim2.new(1, -210, 0, 14)
	currContainer.BackgroundTransparency = 1
	currContainer.Parent = gui

	local currLayout = Instance.new("UIListLayout")
	currLayout.FillDirection = Enum.FillDirection.Horizontal
	currLayout.SortOrder = Enum.SortOrder.LayoutOrder
	currLayout.Padding = UDim.new(0, 8)
	currLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	currLayout.Parent = currContainer

	local currencyValues: { [string]: TextLabel } = {}
	local currencyLabels: { [string]: TextLabel } = {}
	local currencyGems: { [string]: Frame } = {}
	local currencyPills: { Frame } = {}
	local currencySpecs = {
		{ Attr = "RelicEnergy", Label = "ENERGY", Short = "NRG", Color = Theme.Colors.Cyan },
		{ Attr = "StarTokens", Label = "STARS", Short = "STR", Color = Theme.Colors.Gold },
		{ Attr = "DimensionFragments", Label = "SHARDS", Short = "SHR", Color = Theme.Colors.Pink },
	}
	for i, spec in ipairs(currencySpecs) do
		local pill = Instance.new("Frame")
		pill.LayoutOrder = i
		pill.Size = UDim2.new(0, 156, 0, 34)
		pill.BackgroundColor3 = Theme.Colors.Panel
		pill.BackgroundTransparency = Theme.Transparency.PanelGlass
		pill.Parent = currContainer
		makeCorner(pill, Theme.CornerRadius.Pill)
		makeStroke(pill, spec.Color, 1.4, 0.28)
		table.insert(currencyPills, pill)

		local gem = Instance.new("Frame")
		gem.Size = UDim2.new(0, 12, 0, 12)
		gem.Position = UDim2.new(0, 13, 0.5, -6)
		gem.Rotation = 45
		gem.BackgroundColor3 = spec.Color
		gem.Parent = pill
		currencyGems[spec.Attr] = gem

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(0.55, 0, 1, 0)
		lbl.Position = UDim2.new(0, 32, 0, 0)
		lbl.BackgroundTransparency = 1
		lbl.Font = Theme.Fonts.Body
		lbl.Text = spec.Label
		lbl.TextColor3 = Theme.Colors.MutedText
		lbl.TextSize = 10
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Parent = pill
		currencyLabels[spec.Attr] = lbl

		local val = Instance.new("TextLabel")
		val.Size = UDim2.new(0.4, -14, 1, 0)
		val.Position = UDim2.new(0.6, 0, 0, 0)
		val.BackgroundTransparency = 1
		val.Font = Theme.Fonts.Heading
		val.Text = "0"
		val.TextColor3 = Theme.Colors.White
		val.TextSize = 15
		val.TextScaled = true
		val.TextXAlignment = Enum.TextXAlignment.Right
		local valConstraint = Instance.new("UITextSizeConstraint")
		valConstraint.MaxTextSize = 14
		valConstraint.MinTextSize = 8
		valConstraint.Parent = val
		val.Parent = pill
		currencyValues[spec.Attr] = val
	end

	-- Reactive attribute bindings
	local function refreshStats()
		local lv = localPlayer:GetAttribute("Level") or 1
		local xp = localPlayer:GetAttribute("XP") or 0
		local xpNext = localPlayer:GetAttribute("XPToNext") or 100
		lvValue.Text = tostring(lv)
		xpText.Text = string.format("XP %d/%d", xp, xpNext)
		local ratio = math.clamp(xp / math.max(1, xpNext), 0.04, 1)
		TweenService:Create(xpFill, TweenInfo.new(0.25), { Size = UDim2.fromScale(ratio, 1) }):Play()

		for _, spec in ipairs(currencySpecs) do
			currencyValues[spec.Attr].Text = tostring(localPlayer:GetAttribute(spec.Attr) or 0)
		end

		local curDim = localPlayer:GetAttribute("CurrentDimension")
		if curDim == "CrystalKingdom" then
			locLabel.Text = "CRYSTAL KINGDOM"
			locLabel.TextColor3 = Theme.Colors.Cyan
			locDot.BackgroundColor3 = Theme.Colors.Green
		else
			locLabel.Text = "THE NEON SANCTUARY"
			locLabel.TextColor3 = Theme.Colors.Cyan
			locDot.BackgroundColor3 = Theme.Colors.Cyan
		end
		updateAbilityHud()
	end
	refreshStats()
	for _, attr in ipairs({ "Level", "XP", "XPToNext", "RelicEnergy", "StarTokens", "DimensionFragments", "CurrentDimension", "MagnetRadius", "HasGlide" }) do
		localPlayer:GetAttributeChangedSignal(attr):Connect(refreshStats)
	end

	-- === TOP NAVIGATION BAND: single horizontal row on wide layouts, 3x2 grid on narrow portrait ===
	local sideRail = Instance.new("Frame")
	sideRail.Name = "SideRail"
	sideRail.Size = UDim2.new(0, 430, 0, 34)
	sideRail.AnchorPoint = Vector2.new(0, 0)
	sideRail.Position = UDim2.new(0, 12, 0, 12)
	sideRail.BackgroundTransparency = 1
	sideRail.Parent = gui
	sideRailRef = sideRail

	-- One UIGridLayout drives both responsive arrangements: a single 6-cell
	-- row on wide/compact-landscape screens and a 3x2 grid on narrow portrait.
	-- (UIGridLayout/UIListLayout have no Enabled property, so a single layout
	-- with a dynamic FillDirectionMaxCells avoids stacked competing layouts.)
	local sideGrid = Instance.new("UIGridLayout")
	sideGrid.Name = "NavGrid"
	sideGrid.SortOrder = Enum.SortOrder.LayoutOrder
	sideGrid.FillDirection = Enum.FillDirection.Horizontal
	sideGrid.FillDirectionMaxCells = 6
	sideGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	sideGrid.VerticalAlignment = Enum.VerticalAlignment.Center
	sideGrid.CellSize = UDim2.fromOffset(66, 34)
	sideGrid.CellPadding = UDim2.fromOffset(4, 4)
	sideGrid.Parent = sideRail

	local navButtonFrames: { TextButton } = {}

	local navButtons = {
		{
			Label = "WORLDS",
			Color = Theme.Colors.Cyan,
			OnClick = function()
				if onOpenTab then onOpenTab("WORLDS") end
			end,
		},
		{
			Label = "UPGRADES",
			Color = Theme.Colors.Blue,
			OnClick = function()
				if onOpenTab then onOpenTab("UPGRADES") end
			end,
		},
		{
			Label = "MISSIONS",
			Color = Theme.Colors.Green,
			OnClick = function()
				if onOpenTab then onOpenTab("MISSIONS") end
			end,
		},
		{
			Label = "PETS",
			Color = Theme.Colors.Pink,
			OnClick = function()
				if onOpenTab then onOpenTab("PETS") end
			end,
		},
		{
			Label = "COLLECTION",
			Color = Theme.Colors.Purple,
			OnClick = function()
				if onOpenTab then onOpenTab("COLLECTION") end
			end,
		},
		{
			Label = "RECORDS",
			Color = Theme.Colors.Gold,
			OnClick = function()
				if onOpenRecords then onOpenRecords() end
			end,
		},
	}

	for i, nav in ipairs(navButtons) do
		local btn = Instance.new("TextButton")
		btn.Name = "Nav" .. nav.Label
		btn.LayoutOrder = i
		btn.Size = UDim2.new(0, 100, 0, 34)
		btn.BackgroundColor3 = Theme.Colors.Panel
		btn.BackgroundTransparency = Theme.Transparency.PanelGlass
		btn.AutoButtonColor = true
		btn.Font = Theme.Fonts.Heading
		btn.Text = nav.Label
		btn.TextColor3 = Theme.Colors.White
		btn.TextSize = 12
		btn.Parent = sideRail
		makeCorner(btn, Theme.CornerRadius.Small)
		makeStroke(btn, nav.Color, 1.4, 0.3)

		local stripe = Instance.new("Frame")
		stripe.Size = UDim2.new(0, 4, 0.6, 0)
		stripe.Position = UDim2.new(0, 6, 0.2, 0)
		stripe.BackgroundColor3 = nav.Color
		stripe.Parent = btn
		makeCorner(stripe, Theme.CornerRadius.Pill)
		table.insert(navButtonFrames, btn)

		btn.Activated:Connect(nav.OnClick)
	end

	-- === BOTTOM-CENTER: Ability Dock ===
	local dock = Instance.new("Frame")
	dock.Name = "AbilityDock"
	dock.Size = UDim2.new(0, 470, 0, 74)
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -18)
	dock.BackgroundColor3 = Theme.Colors.SecondaryBackground
	dock.BackgroundTransparency = 0.2
	dock.Parent = gui
	makeCorner(dock, Theme.CornerRadius.Large)
	makeStroke(dock, Theme.Colors.Blue, 1.4, 0.35)

	local dockLayout = Instance.new("UIListLayout")
	dockLayout.FillDirection = Enum.FillDirection.Horizontal
	dockLayout.SortOrder = Enum.SortOrder.LayoutOrder
	dockLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	dockLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	dockLayout.Padding = UDim.new(0, 10)
	dockLayout.Parent = dock

	-- Double Jump button slot (touch-friendly on mobile)
	local djSlot = Instance.new("TextButton")
	djSlot.Name = "DoubleJumpSlot"
	djSlot.LayoutOrder = 1
	djSlot.Size = UDim2.new(0, 86, 0, 56)
	djSlot.BackgroundColor3 = Theme.Colors.Panel
	djSlot.AutoButtonColor = false
	djSlot.Parent = dock
	makeCorner(djSlot, Theme.CornerRadius.Medium)
	makeStroke(djSlot, Theme.Colors.Cyan, 1.6, 0.1)
	doubleJumpIndicator = djSlot

	local djTitle = Instance.new("TextLabel")
	djTitle.Size = UDim2.new(1, -6, 0, 18)
	djTitle.Position = UDim2.new(0, 3, 0, 6)
	djTitle.BackgroundTransparency = 1
	djTitle.Font = Theme.Fonts.Heading
	djTitle.Text = "2x JUMP"
	djTitle.TextColor3 = Theme.Colors.White
	djTitle.TextSize = 11
	djTitle.Parent = djSlot

	local djSub = Instance.new("TextLabel")
	djSub.Size = UDim2.new(1, -6, 0, 18)
	djSub.Position = UDim2.new(0, 3, 0, 28)
	djSub.BackgroundTransparency = 1
	djSub.Font = Theme.Fonts.Mono
	djSub.Text = "READY"
	djSub.TextColor3 = Theme.Colors.Green
	djSub.TextSize = 10
	djSub.Parent = djSlot
	doubleJumpStatusText = djSub

	-- Double jump button click/tap handler
	djSlot.Activated:Connect(function()
		if onDoubleJumpRequested then
			onDoubleJumpRequested()
		end
	end)

	-- Dash clickable button (Desktop + Mobile + Gamepad visual)
	local dashBtn = Instance.new("TextButton")
	dashBtn.Name = "DashButton"
	dashBtn.LayoutOrder = 2
	dashBtn.Size = UDim2.new(0, 108, 0, 56)
	dashBtn.BackgroundColor3 = Theme.Colors.PanelElevated
	dashBtn.Text = ""
	dashBtn.ClipsDescendants = true
	dashBtn.Parent = dock
	makeCorner(dashBtn, Theme.CornerRadius.Medium)
	makeStroke(dashBtn, Theme.Colors.Pink, 2, 0.08)

	local cdOverlay = Instance.new("Frame")
	cdOverlay.Name = "CooldownOverlay"
	cdOverlay.AnchorPoint = Vector2.new(0, 1)
	cdOverlay.Position = UDim2.fromScale(0, 1)
	cdOverlay.Size = UDim2.fromScale(1, 0)
	cdOverlay.BackgroundColor3 = Theme.Colors.Background
	cdOverlay.BackgroundTransparency = 0.25
	cdOverlay.Visible = false
	cdOverlay.ZIndex = 2
	cdOverlay.Parent = dashBtn
	dashCooldownOverlay = cdOverlay

	local dashTitle = Instance.new("TextLabel")
	dashTitle.Size = UDim2.new(1, 0, 0, 20)
	dashTitle.Position = UDim2.new(0, 0, 0, 7)
	dashTitle.BackgroundTransparency = 1
	dashTitle.Font = Theme.Fonts.Heading
	dashTitle.Text = "NEON DASH"
	dashTitle.TextColor3 = Theme.Colors.White
	dashTitle.TextSize = 12
	dashTitle.ZIndex = 3
	dashTitle.Parent = dashBtn

	local dashKey = Instance.new("TextLabel")
	dashKey.Size = UDim2.new(1, 0, 0, 18)
	dashKey.Position = UDim2.new(0, 0, 0, 29)
	dashKey.BackgroundTransparency = 1
	dashKey.Font = Theme.Fonts.Mono
	dashKey.Text = "Q / SHIFT"
	dashKey.TextColor3 = Theme.Colors.Pink
	dashKey.TextSize = 10
	dashKey.ZIndex = 3
	dashKey.Parent = dashBtn
	dashKeyLabel = dashKey

	dashBtn.Activated:Connect(function()
		if onDashRequested then
			onDashRequested()
		end
	end)

	updateDashKeyLabel()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		updateDashKeyLabel()
		updateAbilityHud()
	end)

	-- === REAL ABILITY SLOTS: Relic Magnet (passive radius) & Energy Glide ===
	local mSlot = Instance.new("Frame")
	mSlot.Name = "MagnetSlot"
	mSlot.LayoutOrder = 3
	mSlot.Size = UDim2.new(0, 78, 0, 56)
	mSlot.BackgroundColor3 = Theme.Colors.Panel
	mSlot.Parent = dock
	makeCorner(mSlot, Theme.CornerRadius.Medium)
	magnetStroke = makeStroke(mSlot, Theme.Colors.Green, 1.4, 0.2)
	magnetSlot = mSlot

	local mTitle = Instance.new("TextLabel")
	mTitle.Size = UDim2.new(1, -4, 0, 18)
	mTitle.Position = UDim2.new(0, 2, 0, 8)
	mTitle.BackgroundTransparency = 1
	mTitle.Font = Theme.Fonts.Heading
	mTitle.Text = "MAGNET"
	mTitle.TextColor3 = Theme.Colors.White
	mTitle.TextSize = 10
	mTitle.Parent = mSlot

	local mStatus = Instance.new("TextLabel")
	mStatus.Size = UDim2.new(1, -4, 0, 18)
	mStatus.Position = UDim2.new(0, 2, 0, 29)
	mStatus.BackgroundTransparency = 1
	mStatus.Font = Theme.Fonts.Mono
	mStatus.Text = "AUTO R6.2"
	mStatus.TextColor3 = Theme.Colors.Green
	mStatus.TextSize = 8
	mStatus.TextScaled = true
	mStatus.Parent = mSlot
	magnetStatusLabel = mStatus

	local gSlot = Instance.new("TextButton")
	gSlot.Name = "GlideSlot"
	gSlot.LayoutOrder = 4
	gSlot.Size = UDim2.new(0, 88, 0, 56)
	gSlot.BackgroundColor3 = Theme.Colors.Panel
	gSlot.AutoButtonColor = false
	gSlot.Text = ""
	gSlot.Parent = dock
	makeCorner(gSlot, Theme.CornerRadius.Medium)
	glideStroke = makeStroke(gSlot, Theme.Colors.MutedText, 1.4, 0.6)
	glideSlot = gSlot

	local gTitle = Instance.new("TextLabel")
	gTitle.Size = UDim2.new(1, -4, 0, 18)
	gTitle.Position = UDim2.new(0, 2, 0, 8)
	gTitle.BackgroundTransparency = 1
	gTitle.Font = Theme.Fonts.Heading
	gTitle.Text = "GLIDE"
	gTitle.TextColor3 = Theme.Colors.MutedText
	gTitle.TextSize = 10
	gTitle.Parent = gSlot
	glideTitleLabel = gTitle

	local gStatus = Instance.new("TextLabel")
	gStatus.Size = UDim2.new(1, -6, 0, 18)
	gStatus.Position = UDim2.new(0, 3, 0, 29)
	gStatus.BackgroundTransparency = 1
	gStatus.Font = Theme.Fonts.Mono
	gStatus.Text = "LOCKED"
	gStatus.TextColor3 = Theme.Colors.MutedText
	gStatus.TextSize = 8
	gStatus.TextScaled = true
	gStatus.Parent = gSlot
	glideStatusLabel = gStatus

	local function setGlideHold(held: boolean)
		if glideHoldActive == held then
			return
		end
		glideHoldActive = held
		if onGlideHoldChanged then
			onGlideHoldChanged(held)
		end
	end

	gSlot.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			setGlideHold(true)
		end
	end)
	gSlot.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			setGlideHold(false)
		end
	end)
	gSlot.MouseLeave:Connect(function()
		if not UserInputService.TouchEnabled then
			setGlideHold(false)
		end
	end)
	updateAbilityHud()

	-- === TOAST NOTIFICATION BANNER ===
	local toast = Instance.new("Frame")
	toast.Name = "ToastBanner"
	toast.Size = UDim2.new(0, 420, 0, 46)
	toast.AnchorPoint = Vector2.new(0, 0)
	toast.Position = UDim2.new(0, 0, 0, -70)
	toast.BackgroundColor3 = Theme.Colors.Panel
	toast.BackgroundTransparency = 0.08
	toast.Visible = false
	toast.ZIndex = 20
	toast.Parent = gui
	makeCorner(toast, Theme.CornerRadius.Pill)
	toastStroke = makeStroke(toast, Theme.Colors.Cyan, 1.8, 0.1)
	toastFrame = toast

	local tLabel = Instance.new("TextLabel")
	tLabel.Size = UDim2.new(1, -30, 1, 0)
	tLabel.Position = UDim2.new(0, 15, 0, 0)
	tLabel.BackgroundTransparency = 1
	tLabel.Font = Theme.Fonts.Body
	tLabel.Text = ""
	tLabel.TextColor3 = Theme.Colors.White
	tLabel.TextSize = 13
	tLabel.TextWrapped = true
	tLabel.ZIndex = 21
	tLabel.Parent = toast
	toastLabel = tLabel

	-- === INFO MODAL ===
	local modal = Instance.new("Frame")
	modal.Name = "InfoModal"
	modal.Size = UDim2.new(0, 440, 0, 310)
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.BackgroundColor3 = Theme.Colors.Panel
	modal.BackgroundTransparency = 0.04
	modal.Visible = false
	modal.ZIndex = 30
	modal.Parent = gui
	makeCorner(modal, Theme.CornerRadius.Large)
	makeStroke(modal, Theme.Colors.Cyan, 2, 0.15)
	infoModal = modal

	local mTitle = Instance.new("TextLabel")
	mTitle.Size = UDim2.new(1, -74, 0, 38)
	mTitle.Position = UDim2.new(0, 22, 0, 14)
	mTitle.BackgroundTransparency = 1
	mTitle.Font = Theme.Fonts.Heading
	mTitle.Text = "INFO"
	mTitle.TextColor3 = Theme.Colors.Cyan
	mTitle.TextSize = 18
	mTitle.TextXAlignment = Enum.TextXAlignment.Left
	mTitle.ZIndex = 31
	mTitle.Parent = modal
	infoModalTitle = mTitle

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.new(0, 36, 0, 36)
	closeBtn.Position = UDim2.new(1, -48, 0, 16)
	closeBtn.BackgroundColor3 = Theme.Colors.SecondaryBackground
	closeBtn.Font = Theme.Fonts.Heading
	closeBtn.Text = "X"
	closeBtn.TextColor3 = Theme.Colors.White
	closeBtn.TextSize = 14
	closeBtn.ZIndex = 31
	closeBtn.Parent = modal
	makeCorner(closeBtn, Theme.CornerRadius.Small)
	makeStroke(closeBtn, Theme.Colors.Pink, 1.2, 0.3)
	closeBtn.Activated:Connect(function()
		modal.Visible = false
	end)

	local mBody = Instance.new("TextLabel")
	mBody.Size = UDim2.new(1, -44, 1, -76)
	mBody.Position = UDim2.new(0, 22, 0, 58)
	mBody.BackgroundTransparency = 1
	mBody.Font = Theme.Fonts.Body
	mBody.Text = ""
	mBody.TextColor3 = Theme.Colors.White
	mBody.TextSize = 13
	mBody.TextWrapped = true
	mBody.TextXAlignment = Enum.TextXAlignment.Left
	mBody.TextYAlignment = Enum.TextYAlignment.Top
	mBody.ZIndex = 31
	mBody.Parent = modal
	infoModalBody = mBody

	-- === PORTAL TRANSITION FADE OVERLAY ===
	local trans = Instance.new("Frame")
	trans.Name = "PortalTransition"
	trans.Size = UDim2.fromScale(1, 1)
	trans.BackgroundColor3 = Theme.Colors.Background
	trans.BackgroundTransparency = 1
	trans.Visible = false
	trans.ZIndex = 50
	trans.Parent = gui
	transitionFrame = trans

	local trTitle = Instance.new("TextLabel")
	trTitle.Size = UDim2.new(1, -40, 0, 54)
	trTitle.AnchorPoint = Vector2.new(0.5, 0.5)
	trTitle.Position = UDim2.fromScale(0.5, 0.46)
	trTitle.BackgroundTransparency = 1
	trTitle.Font = Theme.Fonts.Heading
	trTitle.Text = ""
	trTitle.TextColor3 = Theme.Colors.Cyan
	trTitle.TextSize = 34
	trTitle.ZIndex = 51
	trTitle.Parent = trans
	transitionTitle = trTitle

	local trSub = Instance.new("TextLabel")
	trSub.Size = UDim2.new(1, -40, 0, 28)
	trSub.AnchorPoint = Vector2.new(0.5, 0.5)
	trSub.Position = UDim2.fromScale(0.5, 0.53)
	trSub.BackgroundTransparency = 1
	trSub.Font = Theme.Fonts.Body
	trSub.Text = ""
	trSub.TextColor3 = Theme.Colors.White
	trSub.TextSize = 15
	trSub.ZIndex = 51
	trSub.Parent = trans
	transitionSub = trSub

	-- === GUARDIAN BOSS HEALTH BAR ===
	local bf = Instance.new("Frame")
	bf.Name = "BossHealthBar"
	bf.Size = UDim2.new(0, 440, 0, 62)
	bf.AnchorPoint = Vector2.new(0, 0)
	bf.Position = UDim2.new(0, 0, 0, 114)
	bf.BackgroundColor3 = Theme.Colors.Panel
	bf.BackgroundTransparency = 0.08
	bf.Visible = false
	bf.ZIndex = 18
	bf.Parent = gui
	makeCorner(bf, Theme.CornerRadius.Medium)
	makeStroke(bf, Theme.Colors.Pink, 2, 0.12)
	bossFrame = bf

	local bName = Instance.new("TextLabel")
	bName.Size = UDim2.new(0.66, -12, 0, 22)
	bName.Position = UDim2.new(0, 14, 0, 7)
	bName.BackgroundTransparency = 1
	bName.Font = Theme.Fonts.Heading
	bName.Text = "THE CRYSTAL SENTINEL"
	bName.TextColor3 = Theme.Colors.White
	bName.TextSize = 13
	bName.TextXAlignment = Enum.TextXAlignment.Left
	bName.ZIndex = 19
	bName.Parent = bf
	bossNameLabel = bName

	local bHpTxt = Instance.new("TextLabel")
	bHpTxt.Size = UDim2.new(0.34, -14, 0, 22)
	bHpTxt.Position = UDim2.new(0.66, 0, 0, 7)
	bHpTxt.BackgroundTransparency = 1
	bHpTxt.Font = Theme.Fonts.Mono
	bHpTxt.Text = "300 / 300 HP"
	bHpTxt.TextColor3 = Theme.Colors.Pink
	bHpTxt.TextSize = 12
	bHpTxt.TextXAlignment = Enum.TextXAlignment.Right
	bHpTxt.ZIndex = 19
	bHpTxt.Parent = bf
	bossHPText = bHpTxt

	local bBg = Instance.new("Frame")
	bBg.Size = UDim2.new(1, -28, 0, 16)
	bBg.Position = UDim2.new(0, 14, 0, 34)
	bBg.BackgroundColor3 = Theme.Colors.Background
	bBg.ZIndex = 19
	bBg.Parent = bf
	makeCorner(bBg, Theme.CornerRadius.Pill)

	local bFill = Instance.new("Frame")
	bFill.Size = UDim2.fromScale(1, 1)
	bFill.BackgroundColor3 = Theme.Colors.Pink
	bFill.ZIndex = 20
	bFill.Parent = bBg
	makeCorner(bFill, Theme.CornerRadius.Pill)
	local bGrad = Instance.new("UIGradient")
	bGrad.Color = ColorSequence.new(Theme.Colors.Coral, Theme.Colors.Pink)
	bGrad.Parent = bFill
	bossHPFill = bFill

	-- === RESPONSIVE LAYOUT (no shrinking UIScale; real zone reflow for phones/tablets/desktop) ===
	local function applyResponsiveLayout()
		local vp = usableViewportSize()
		local w = math.max(240, vp.X)
		local h = math.max(240, vp.Y)
		local layout = computeHUDLayout(w, h)
		isCompact = layout.Compact

		-- --- Profile card: upper-left, compact on phones, location chip embedded ---
		local p = layout.Profile
		profileCard.AnchorPoint = Vector2.new(0, 0)
		profileCard.Position = UDim2.fromOffset(p.X, p.Y)
		profileCard.Size = UDim2.fromOffset(p.W, p.H)
		local compactProfile = p.H <= 50
		local badgeSize = math.clamp(p.H - 6, 34, 44)
		local badgeX = if compactProfile then 6 else 8
		local badgeY = math.floor((p.H - badgeSize) / 2)
		lvBadge.AnchorPoint = Vector2.new(0, 0)
		lvBadge.Position = UDim2.fromOffset(badgeX, badgeY)
		lvBadge.Size = UDim2.fromOffset(badgeSize, badgeSize)
		lvTitle.Size = UDim2.new(1, 0, 0, math.max(10, math.floor(badgeSize * 0.26)))
		lvTitle.Position = UDim2.new(0, 0, 0, math.max(1, math.floor(badgeSize * 0.08)))
		lvTitle.TextSize = if badgeSize <= 38 then 8 else 9
		lvValue.Position = UDim2.new(0, 0, 0, math.floor(badgeSize * 0.34))
		lvValue.Size = UDim2.new(1, 0, 0, math.floor(badgeSize * 0.56))
		lvValue.TextSize = math.clamp(math.floor(badgeSize * 0.46), 14, 22)

		local rightX = badgeX + badgeSize + 8
		local rightW = math.max(60, p.W - rightX - (if compactProfile then 6 else 8))
		local nameY = if compactProfile then 4 else 7
		local nameH = if compactProfile then 15 else 18
		nameLabel.Position = UDim2.fromOffset(rightX, nameY)
		nameLabel.Size = UDim2.fromOffset(rightW, nameH)
		nameLabel.TextSize = if compactProfile then 12 elseif p.W < 250 then 13 else 15
		local xpBgH = if compactProfile then 7 else 8
		local xpY = nameY + nameH + 1
		xpBg.Position = UDim2.fromOffset(rightX, xpY)
		xpBg.Size = UDim2.fromOffset(rightW, xpBgH)
		local bottomY = xpY + xpBgH + 2
		local bottomH = if compactProfile then 12 else 15
		local locW = math.max(54, math.floor(rightW * 0.57))
		locPill.Position = UDim2.fromOffset(rightX, bottomY)
		locPill.Size = UDim2.fromOffset(locW, bottomH)
		local dotSize = if compactProfile then 4 else 5
		locDot.Size = UDim2.fromOffset(dotSize, dotSize)
		locDot.Position = UDim2.new(0, 4, 0.5, -dotSize / 2)
		locLabel.Position = UDim2.fromOffset(4 + dotSize + 3, 0)
		locLabel.Size = UDim2.new(1, -(4 + dotSize + 3 + 3), 1, 0)
		local xpW = math.max(24, rightW - locW - 4)
		xpText.Position = UDim2.fromOffset(rightX + locW + 4, bottomY)
		xpText.Size = UDim2.fromOffset(xpW, bottomH)
		xpTextConstraint.MaxTextSize = if compactProfile then 8 else 9
		xpText.TextSize = if compactProfile then 8 else 9

		-- --- Currencies: compact top-right cluster (vertical on narrow portrait) ---
		local c = layout.Currency
		currContainer.AnchorPoint = Vector2.new(0, 0)
		currContainer.Position = UDim2.fromOffset(c.X, c.Y)
		currContainer.Size = UDim2.fromOffset(c.W, c.H)
		currLayout.FillDirection = if c.Vertical then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
		currLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		currLayout.VerticalAlignment = Enum.VerticalAlignment.Top
		currLayout.Padding = UDim.new(0, c.Gap)
		for _, pill in ipairs(currencyPills) do
			pill.Size = UDim2.fromOffset(c.PillW, c.PillH)
		end
		local desktopCurrency = layout.Mode == "desktop"
		for _, spec in ipairs(currencySpecs) do
			local lbl = currencyLabels[spec.Attr]
			local val = currencyValues[spec.Attr]
			local gem = currencyGems[spec.Attr]
			if lbl and val and gem then
				local iconSize = if desktopCurrency then 10 elseif c.Vertical then 6 else 7
				local iconX = if desktopCurrency then 10 elseif c.Vertical then 6 else 5
				gem.Size = UDim2.fromOffset(iconSize, iconSize)
				gem.Position = UDim2.new(0, iconX, 0.5, -iconSize / 2)
				local labelX = iconX + iconSize + 3
				local labelW = math.max(16, math.floor((c.PillW - labelX - 5) * 0.56))
				lbl.Text = if c.ShortLabel then spec.Short else spec.Label
				lbl.TextSize = if desktopCurrency then 10 else 9
				lbl.Position = UDim2.fromOffset(labelX, 0)
				lbl.Size = UDim2.new(0, labelW, 1, 0)
				val.Position = UDim2.fromOffset(labelX + labelW + 2, 0)
				val.Size = UDim2.new(1, -(labelX + labelW + 2) - 5, 1, 0)
				val.TextSize = if desktopCurrency then 14 elseif c.Vertical then 11 else 12
			end
		end

		-- --- Navigation: dedicated top band; single row or 3x2 grid ---
		local n = layout.Nav
		sideRail.AnchorPoint = Vector2.new(0, 0)
		sideRail.Position = UDim2.fromOffset(n.X, n.Y)
		sideRail.Size = UDim2.fromOffset(n.W, n.H)
		sideGrid.CellSize = UDim2.fromOffset(n.ButtonW, n.ButtonH)
		sideGrid.CellPadding = UDim2.fromOffset(n.Gap, if n.Grid then n.Gap else 0)
		sideGrid.FillDirectionMaxCells = n.Columns
		sideGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
		sideGrid.VerticalAlignment = if n.Grid then Enum.VerticalAlignment.Top else Enum.VerticalAlignment.Center
		for _, btn in ipairs(navButtonFrames) do
			btn.Size = UDim2.fromOffset(n.ButtonW, n.ButtonH)
			btn.TextScaled = false
			btn.TextSize = n.FontSize
			btn.TextTruncate = Enum.TextTruncate.None
		end

		-- --- Ability dock: bottom-right on mobile/tablet, bottom-center on desktop ---
		local d = layout.Dock
		dock.AnchorPoint = Vector2.new(0, 0)
		dock.Position = UDim2.fromOffset(d.X, d.Y)
		dock.Size = UDim2.fromOffset(d.W, d.H)
		dockLayout.Padding = UDim.new(0, d.Gap)
		djSlot.Size = UDim2.fromOffset(d.SlotW[1], d.SlotH)
		dashBtn.Size = UDim2.fromOffset(d.SlotW[2], d.SlotH)
		mSlot.Size = UDim2.fromOffset(d.SlotW[3], d.SlotH)
		gSlot.Size = UDim2.fromOffset(d.SlotW[4], d.SlotH)
		if d.Compact then
			local mainSize = if d.SlotH < 54 then 10 else 11
			djTitle.TextSize = mainSize
			djSub.TextSize = 9
			dashTitle.TextSize = mainSize
			dashKey.TextSize = 9
			mTitle.TextSize = 9
			mStatus.TextSize = 9
			gTitle.TextSize = 9
			gStatus.TextSize = 9
		else
			djTitle.TextSize = 11
			djSub.TextSize = 10
			dashTitle.TextSize = 12
			dashKey.TextSize = 10
			mTitle.TextSize = 10
			mStatus.TextSize = 9
			gTitle.TextSize = 10
			gStatus.TextSize = 9
		end

		-- --- Shared overlays: toast, boss bar and trial HUD ---
		topStackBottom = layout.TopStackBottom
		local toastRect = layout.Toast
		local toastY = activeToastY(layout)
		toast.AnchorPoint = Vector2.new(0, 0)
		toast.Position = UDim2.fromOffset(toastRect.X, toastY)
		toastVisibleY = toastY
		toast.Size = UDim2.fromOffset(toastRect.W, toastRect.H)
		toastLabel.TextSize = if toastRect.W < 230 or toastRect.H <= 36 then 10 elseif toastRect.W < 300 or toastRect.H <= 38 then 11 else 13

		local bossRect = layout.Boss
		bf.AnchorPoint = Vector2.new(0, 0)
		bf.Position = UDim2.fromOffset(bossRect.X, bossRect.Y)
		bf.Size = UDim2.fromOffset(bossRect.W, bossRect.H)
		local narrowBoss = bossRect.W < 300
		local tightBoss = bossRect.H < 46
		local compactBoss = bossRect.H < 56
		local rowY = if tightBoss then 1 elseif compactBoss then 4 else 7
		local rowH = if tightBoss then (if bossRect.H < 40 then 13 else 15) elseif compactBoss then 17 else 21
		local barY = rowY + rowH + 2
		local barH = math.max(6, math.min(12, bossRect.H - barY - 4))
		local scaledBossText = narrowBoss or tightBoss or compactBoss
		bName.Position = UDim2.new(0, 12, 0, rowY)
		bName.Size = if narrowBoss then UDim2.new(0.60, -10, 0, rowH) else UDim2.new(0.66, -12, 0, rowH)
		bName.TextScaled = scaledBossText
		if not scaledBossText then
			bName.TextSize = 13
		end
		bHpTxt.Position = UDim2.new(if narrowBoss then 0.60 else 0.66, 0, 0, rowY)
		bHpTxt.Size = if narrowBoss then UDim2.new(0.40, -10, 0, rowH) else UDim2.new(0.34, -14, 0, rowH)
		bHpTxt.TextScaled = scaledBossText
		if not scaledBossText then
			bHpTxt.TextSize = 12
		end
		bBg.Position = UDim2.fromOffset(12, barY)
		bBg.Size = UDim2.new(1, -24, 0, barH)

		modal.AnchorPoint = Vector2.new(0.5, 0.5)
		modal.Position = UDim2.fromScale(0.5, 0.5)
		modal.Size = UDim2.fromOffset(math.min(440, layout.Panel.W), math.min(310, layout.Panel.H))
		transitionTitle.TextSize = if layout.Compact then 24 else 34
		transitionSub.TextSize = if layout.Compact then 13 else 15

		for _, cb in ipairs(layoutListeners) do
			local ok, err = pcall(cb)
			if not ok then
				warn("[HUDController] layout listener error: " .. tostring(err))
			end
		end
	end

	refreshResponsiveLayout = applyResponsiveLayout

	-- Viewport bindings are created once per screen and the previous camera
	-- connection is always disconnected before re-binding on camera changes.
	local cameraConnection: RBXScriptConnection? = nil
	local function bindViewport(cam: Camera)
		if cameraConnection then
			cameraConnection:Disconnect()
			cameraConnection = nil
		end
		if cam then
			cameraConnection = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyResponsiveLayout)
		end
		applyResponsiveLayout()
	end
	screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyResponsiveLayout)
	if workspace.CurrentCamera then
		bindViewport(workspace.CurrentCamera)
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if workspace.CurrentCamera then
			bindViewport(workspace.CurrentCamera)
		end
	end)
	applyResponsiveLayout()
end

return HUDController
