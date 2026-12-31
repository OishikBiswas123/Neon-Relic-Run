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
local topStackBottom = 0   -- Bottom Y of the top UI stack (profile + location + currency), for responsive overlay placement
local toastVisibleY = 62   -- Visible Y position of the toast banner, set by applyResponsiveLayout

type OverlayRect = { X: number, Y: number, W: number, H: number }
type OverlayLayout = {
	Compact: boolean,
	ShortLandscape: boolean,
	TopStackBottom: number,
	DockTop: number,
	Toast: OverlayRect,
	Boss: OverlayRect,
	Trial: OverlayRect,
	TrialCompact: boolean,
}

-- Single source of truth for overlay placement. Toast, boss health bar and
-- time-trial HUD are laid out together so they never overlap each other, the
-- top UI stack, or the ability dock on compact / short-landscape viewports.
local function computeOverlayLayout(w: number, h: number): OverlayLayout
	local compact = w < 1040
	local short = h < 520
	local margin = if compact then 12 else 18
	local profileW = math.min(290, w - margin * 2)
	local profileH = if short then 74 else 82
	if short and w >= 560 then
		profileW = math.min(250, w - margin * 2)
	end
	local profileY = if short then 10 else 14
	local locH = if short then 24 else 28
	local stackBottom = profileY + profileH + 6 + locH + 6 + 32
	local dockTop = h - (if short then 8 else 14) - 70
	local shortLandscape = short and w > h

	local toast: OverlayRect = { X = 0, Y = 0, W = 0, H = 46 }
	local boss: OverlayRect = { X = 0, Y = 0, W = 0, H = 62 }
	local trial: OverlayRect = { X = 0, Y = 0, W = 300, H = 140 }
	local trialCompact = false

	if shortLandscape then
		-- Short landscape: toast slots under the horizontal top nav (top-right),
		-- boss bar sits in a left column, trial HUD in a right column. This keeps
		-- all three readable without touching the bottom-center ability dock.
		local pRight = margin + profileW
		local toastMaxW = math.max(160, w - margin - (pRight + 8))
		local toastW = math.min(420, toastMaxW)
		toast = { X = w - margin - toastW, Y = 50, W = toastW, H = 46 }
		local trialW = math.min(300, w - margin * 2)
		local trialX = w - margin - trialW
		local leftColW = math.max(120, trialX - 8 - margin)
		local bossW = math.min(440, leftColW)
		local bandTop = stackBottom + 6
		local bandBottom = dockTop - 6
		local avail = math.max(36, bandBottom - bandTop)
		local bossH = math.min(62, math.floor(avail))
		boss = { X = margin, Y = bandTop, W = bossW, H = bossH }
		local trialH = 140
		if avail < 140 then
			trialCompact = true
			trialH = math.min(72, math.max(36, math.floor(avail)))
		end
		trial = { X = trialX, Y = bandTop, W = trialW, H = trialH }
	elseif compact then
		-- Compact portrait/tablet: vertical stack below the top UI stack.
		-- On narrow portrait screens the vertical side rail occupies the left
		-- edge, so overlays use the column to its right instead of covering it.
		local useRightColumn = w < 716
		local railW = 118
		local colX = margin + railW + 8
		local colW = w - margin - colX
		local maxW = if useRightColumn then math.max(120, colW) else w - margin * 2
		local function place(desiredW: number, y: number, h: number): OverlayRect
			local rw = math.min(desiredW, maxW)
			local x = if useRightColumn then colX + math.floor((math.max(120, colW) - rw) / 2) else math.floor((w - rw) / 2)
			return { X = x, Y = y, W = rw, H = h }
		end
		local toastY = stackBottom + 8
		local bossY = stackBottom + 62
		local trialY = stackBottom + 132
		local trialH = 140
		local maxBottom = dockTop - 8
		if trialY + trialH > maxBottom then
			trialH = 72
			trialCompact = true
			if trialY + trialH > maxBottom then
				trialY = math.max(stackBottom + 8, maxBottom - trialH)
			end
		end
		toast = place(420, toastY, 46)
		boss = place(440, bossY, 62)
		trial = place(300, trialY, trialH)
	else
		-- Desktop: toast, then boss bar, then trial HUD below the boss bar.
		local toastW = math.min(420, w - margin * 2)
		local bossW = math.min(440, w - margin * 2)
		toast = { X = math.floor((w - toastW) / 2), Y = 62, W = toastW, H = 46 }
		boss = { X = math.floor((w - bossW) / 2), Y = 114, W = bossW, H = 62 }
		trial = { X = math.floor((w - 300) / 2), Y = 184, W = 300, H = 140 }
	end

	return {
		Compact = compact,
		ShortLandscape = shortLandscape,
		TopStackBottom = stackBottom,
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

local function currentOverlayLayout(): OverlayLayout
	local vp = usableViewportSize()
	return computeOverlayLayout(math.max(240, vp.X), math.max(240, vp.Y))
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
	-- Slide a few pixels down into the slot from just above it rather than
	-- crossing the top stack, boss bar, or trial slot during enter/exit.
	local startY = rect.Y - 6
	toastFrame.Position = UDim2.new(0, rect.X, 0, startY)
	TweenService:Create(toastFrame, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0, rect.X, 0, rect.Y),
	}):Play()

	task.delay(3.4, function()
		if toastToken ~= myToken or not toastFrame then
			return
		end
		local hideY = rect.Y - 6
		local tw = TweenService:Create(toastFrame, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0, rect.X, 0, hideY),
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

function HUDController.GetOverlayLayout(): OverlayLayout
	return currentOverlayLayout()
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
	xpText.Text = "XP 0 / 100"
	xpText.TextColor3 = Theme.Colors.MutedText
	xpText.TextSize = 11
	xpText.TextXAlignment = Enum.TextXAlignment.Left
	xpText.Parent = profileCard

	-- Location pill under profile card
	local locPill = Instance.new("Frame")
	locPill.Size = UDim2.new(0, 290, 0, 28)
	locPill.Position = UDim2.new(0, 18, 0, 104)
	locPill.BackgroundColor3 = Theme.Colors.SecondaryBackground
	locPill.BackgroundTransparency = 0.2
	locPill.Parent = gui
	makeCorner(locPill, Theme.CornerRadius.Pill)
	makeStroke(locPill, Theme.Colors.Purple, 1.2, 0.35)

	local locDot = Instance.new("Frame")
	locDot.Size = UDim2.new(0, 8, 0, 8)
	locDot.Position = UDim2.new(0, 12, 0.5, -4)
	locDot.BackgroundColor3 = Theme.Colors.Cyan
	locDot.Parent = locPill
	makeCorner(locDot, Theme.CornerRadius.Pill)

	local locLabel = Instance.new("TextLabel")
	locLabel.Size = UDim2.new(1, -30, 1, 0)
	locLabel.Position = UDim2.new(0, 26, 0, 0)
	locLabel.BackgroundTransparency = 1
	locLabel.Font = Theme.Fonts.Heading
	locLabel.Text = "THE NEON SANCTUARY"
	locLabel.TextColor3 = Theme.Colors.Cyan
	locLabel.TextSize = 11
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
		val.TextXAlignment = Enum.TextXAlignment.Right
		val.Parent = pill
		currencyValues[spec.Attr] = val
	end

	-- Reactive attribute bindings
	local function refreshStats()
		local lv = localPlayer:GetAttribute("Level") or 1
		local xp = localPlayer:GetAttribute("XP") or 0
		local xpNext = localPlayer:GetAttribute("XPToNext") or 100
		lvValue.Text = tostring(lv)
		xpText.Text = string.format("XP %d / %d", xp, xpNext)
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

	-- === LEFT SIDE RAIL: Navigation Buttons ===
	local sideRail = Instance.new("Frame")
	sideRail.Name = "SideRail"
	sideRail.Size = UDim2.new(0, 134, 0, 240)
	sideRail.AnchorPoint = Vector2.new(0, 0.5)
	sideRail.Position = UDim2.new(0, 20, 0.52, 0)
	sideRail.BackgroundTransparency = 1
	sideRail.Parent = gui
	sideRailRef = sideRail

	local sideLayout = Instance.new("UIListLayout")
	sideLayout.Padding = UDim.new(0, 9)
	sideLayout.Parent = sideRail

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

	for _, nav in ipairs(navButtons) do
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(1, 0, 0, 38)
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
	mTitle.Size = UDim2.new(1, -60, 0, 38)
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
	closeBtn.Size = UDim2.new(0, 32, 0, 32)
	closeBtn.Position = UDim2.new(1, -44, 0, 16)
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

	-- === RESPONSIVE LAYOUT (no shrinking UIScale; real reflow for phones/tablets/desktop) ===
	local function applyResponsiveLayout()
		local vp = usableViewportSize()
		local w = math.max(240, vp.X)
		local h = math.max(240, vp.Y)
		local compact = w < 1040
		local short = h < 520
		local margin = if compact then 12 else 18
		isCompact = compact
		local overlayLayout = computeOverlayLayout(w, h)

		local profileW = math.min(290, w - margin * 2)
		local profileH = if short then 74 else 82
		if short and w >= 560 then
			profileW = math.min(250, w - margin * 2)
		end
		profileCard.Size = UDim2.fromOffset(profileW, profileH)
		profileCard.Position = UDim2.new(0, margin, 0, if short then 10 else 14)

		locPill.Size = UDim2.fromOffset(profileW, if short then 24 else 28)
		locPill.Position = UDim2.new(0, margin, 0, profileCard.Position.Y.Offset + profileH + 6)

		local stackBottom = locPill.Position.Y.Offset + locPill.Size.Y.Offset

		if compact or short then
			local currW = math.min(w - margin * 2, 496)
			currContainer.AnchorPoint = Vector2.new(0, 0)
			currContainer.Position = UDim2.new(0, margin, 0, stackBottom + 6)
			currContainer.Size = UDim2.fromOffset(currW, 32)
			currLayout.Padding = UDim.new(0, 6)
			local pillW = math.floor((currW - 12) / 3)
			local mini = pillW < 125
			for _, pill in ipairs(currencyPills) do
				pill.Size = UDim2.fromOffset(pillW, 30)
			end
			for _, spec in ipairs(currencySpecs) do
				local lbl = currencyLabels[spec.Attr]
				local val = currencyValues[spec.Attr]
				local gem = currencyGems[spec.Attr]
				if lbl and val and gem then
					if mini then
						gem.Size = UDim2.fromOffset(9, 9)
						gem.Position = UDim2.new(0, 8, 0.5, -5)
						lbl.Text = spec.Short
						lbl.TextSize = 8
						lbl.Position = UDim2.new(0, 22, 0, 0)
						lbl.Size = UDim2.new(0.34, 0, 1, 0)
						val.Position = UDim2.new(0.36, 4, 0, 0)
						val.Size = UDim2.new(0.64, -10, 1, 0)
						val.TextSize = if pillW < 100 then 12 else 13
					else
						gem.Size = UDim2.fromOffset(11, 11)
						gem.Position = UDim2.new(0, 11, 0.5, -5)
						lbl.Text = spec.Label
						lbl.TextSize = 10
						lbl.Position = UDim2.new(0, 25, 0, 0)
						lbl.Size = UDim2.new(0.42, 0, 1, 0)
						val.Position = UDim2.new(0.44, 2, 0, 0)
						val.Size = UDim2.new(0.56, -12, 1, 0)
						val.TextSize = 14
					end
				end
			end
		else
			currContainer.AnchorPoint = Vector2.new(1, 0)
			currContainer.Position = UDim2.new(1, -210, 0, 14)
			currContainer.Size = UDim2.fromOffset(496, 36)
			currLayout.Padding = UDim.new(0, 8)
			for _, pill in ipairs(currencyPills) do
				pill.Size = UDim2.fromOffset(156, 34)
			end
			for _, spec in ipairs(currencySpecs) do
				local lbl = currencyLabels[spec.Attr]
				local val = currencyValues[spec.Attr]
				local gem = currencyGems[spec.Attr]
				if lbl and val and gem then
					gem.Size = UDim2.fromOffset(12, 12)
					gem.Position = UDim2.new(0, 13, 0.5, -6)
					lbl.Text = spec.Label
					lbl.TextSize = 10
					lbl.Position = UDim2.new(0, 32, 0, 0)
					lbl.Size = UDim2.new(0.55, 0, 1, 0)
					val.Position = UDim2.new(0.6, 0, 0, 0)
					val.Size = UDim2.new(0.4, -14, 1, 0)
					val.TextSize = 15
				end
			end
		end

		-- Remember the bottom of the top UI stack so overlays (toast, boss bar,
		-- trial HUD) share one non-overlapping layout computed above.
		topStackBottom = overlayLayout.TopStackBottom
		toastVisibleY = overlayLayout.Toast.Y

		-- Navigation rail: horizontal top-right on short landscape, vertical left otherwise.
		if short and w >= 560 then
			local navW = math.clamp(w - profileW - margin * 3, 210, 430)
			sideRail.AnchorPoint = Vector2.new(1, 0)
			sideRail.Position = UDim2.new(1, -margin, 0, 10)
			sideRail.Size = UDim2.fromOffset(navW, 34)
			sideLayout.FillDirection = Enum.FillDirection.Horizontal
			sideLayout.Padding = UDim.new(0, 5)
			sideLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
			local navCount = math.max(1, #navButtonFrames)
			local navPad = sideLayout.Padding.Offset
			for _, btn in ipairs(navButtonFrames) do
				btn.Size = UDim2.new(1 / navCount, -(navPad * (navCount - 1)) / navCount, 1, 0)
				btn.TextSize = 10
				btn.TextScaled = true
			end
		else
			local railW = if compact then 118 else 134
			local btnH = if compact then 34 else 38
			local gap = if compact then 7 else 9
			sideRail.AnchorPoint = Vector2.new(0, 0.5)
			sideRail.Position = UDim2.new(0, margin, if short then 0.58 else 0.54, 0)
			local navCount = math.max(1, #navButtonFrames)
			sideRail.Size = UDim2.fromOffset(railW, navCount * btnH + (navCount - 1) * gap)
			sideLayout.FillDirection = Enum.FillDirection.Vertical
			sideLayout.Padding = UDim.new(0, gap)
			sideLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
			for _, btn in ipairs(navButtonFrames) do
				btn.Size = UDim2.new(1, 0, 0, btnH)
				btn.TextSize = 12
				btn.TextScaled = true
			end
		end

		-- Ability dock: bottom-right on mobile portrait (right-thumb reach, away from
		-- center gameplay area and left thumbstick), bottom-center on desktop/tablet.
		local isMobilePortrait = compact and h > w
		local dockW = math.min(470, w - margin * 2)
		local dockH = 70
		if isMobilePortrait then
			dock.AnchorPoint = Vector2.new(1, 1)
			dock.Position = UDim2.new(1, -margin, 1, -(if short then 8 else 14))
			dock.Size = UDim2.fromOffset(math.min(300, w - margin * 2), dockH)
			dockLayout.Padding = UDim.new(0, 6)
			local inner = dock.Size.X.Offset - 12
			local wDj = math.floor(inner * 0.26)
			local wDash = math.floor(inner * 0.36)
			local wMag = math.floor(inner * 0.18)
			local wGlide = inner - wDj - wDash - wMag
			djSlot.Size = UDim2.fromOffset(math.max(wDj, 62), 54)
			dashBtn.Size = UDim2.fromOffset(math.max(wDash, 76), 54)
			mSlot.Size = UDim2.fromOffset(math.max(wMag, 52), 54)
			gSlot.Size = UDim2.fromOffset(math.max(wGlide, 62), 54)
		else
			dock.AnchorPoint = Vector2.new(0.5, 1)
			dock.Position = UDim2.new(0.5, 0, 1, -(if short then 8 else 14))
			dock.Size = UDim2.fromOffset(dockW, dockH)
			if compact then
				dockLayout.Padding = UDim.new(0, 6)
				local inner = dockW - 18
				local wDj = math.floor(inner * 0.22)
				local wDash = math.floor(inner * 0.30)
				local wMag = math.floor(inner * 0.22)
				local wGlide = inner - wDj - wDash - wMag
				djSlot.Size = UDim2.fromOffset(wDj, 54)
				dashBtn.Size = UDim2.fromOffset(wDash, 54)
				mSlot.Size = UDim2.fromOffset(wMag, 54)
				gSlot.Size = UDim2.fromOffset(wGlide, 54)
			else
				dockLayout.Padding = UDim.new(0, 10)
				djSlot.Size = UDim2.fromOffset(86, 56)
				dashBtn.Size = UDim2.fromOffset(108, 56)
				mSlot.Size = UDim2.fromOffset(78, 56)
				gSlot.Size = UDim2.fromOffset(88, 56)
			end
		end

		-- Other overlays share the coordinated layout (no mutual overlap, clear of dock).
		toast.AnchorPoint = Vector2.new(0, 0)
		toast.Position = UDim2.new(0, overlayLayout.Toast.X, 0, overlayLayout.Toast.Y)
		toast.Size = UDim2.fromOffset(overlayLayout.Toast.W, overlayLayout.Toast.H)
		if toastLabel then
			toastLabel.TextSize = if overlayLayout.Toast.W < 260 then 11 else 13
		end
		bf.AnchorPoint = Vector2.new(0, 0)
		bf.Position = UDim2.new(0, overlayLayout.Boss.X, 0, overlayLayout.Boss.Y)
		bf.Size = UDim2.fromOffset(overlayLayout.Boss.W, overlayLayout.Boss.H)
		local narrowBoss = overlayLayout.Boss.W < 300
		local compactBoss = overlayLayout.Boss.H < 58
		local rowY = if compactBoss then 2 else 7
		local rowH = if compactBoss then 18 else 22
		bName.Position = UDim2.new(0, 14, 0, rowY)
		bName.Size = if narrowBoss then UDim2.new(0.62, -12, 0, rowH) else UDim2.new(0.66, -12, 0, rowH)
		bName.TextScaled = narrowBoss
		bHpTxt.Position = UDim2.new(if narrowBoss then 0.62 else 0.66, 0, 0, rowY)
		bHpTxt.Size = if narrowBoss then UDim2.new(0.38, -12, 0, rowH) else UDim2.new(0.34, -14, 0, rowH)
		bHpTxt.TextScaled = narrowBoss
		bBg.Position = UDim2.new(0, 14, 0, if compactBoss then 22 else 34)
		bBg.Size = UDim2.new(1, -28, 0, if compactBoss then 12 else 16)
		modal.Size = UDim2.fromOffset(math.min(440, w - margin * 2), math.min(310, h - 110))
		transitionTitle.TextSize = if compact then 24 else 34
		transitionSub.TextSize = if compact then 13 else 15
	end

	local function bindViewport(cam: Camera)
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyResponsiveLayout)
		screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyResponsiveLayout)
		applyResponsiveLayout()
	end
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
