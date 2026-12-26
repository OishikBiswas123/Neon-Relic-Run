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
local toastToken = 0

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
	toastFrame.Position = UDim2.new(0.5, 0, 0, -64)
	TweenService:Create(toastFrame, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, 0, 62),
	}):Play()

	task.delay(3.4, function()
		if toastToken ~= myToken or not toastFrame then
			return
		end
		local tw = TweenService:Create(toastFrame, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0.5, 0, 0, -70),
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

	-- Responsive UIScale helper
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = gui
	local function updateScale()
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local w = cam.ViewportSize.X
		if w < 700 then
			uiScale.Scale = 0.78
		elseif w < 1050 then
			uiScale.Scale = 0.9
		else
			uiScale.Scale = 1.0
		end
	end
	updateScale()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end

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
	local currencySpecs = {
		{ Attr = "RelicEnergy", Label = "ENERGY", Color = Theme.Colors.Cyan },
		{ Attr = "StarTokens", Label = "STARS", Color = Theme.Colors.Gold },
		{ Attr = "DimensionFragments", Label = "SHARDS", Color = Theme.Colors.Pink },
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

		local gem = Instance.new("Frame")
		gem.Size = UDim2.new(0, 12, 0, 12)
		gem.Position = UDim2.new(0, 13, 0.5, -6)
		gem.Rotation = 45
		gem.BackgroundColor3 = spec.Color
		gem.Parent = pill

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
	end
	refreshStats()
	for _, attr in ipairs({ "Level", "XP", "XPToNext", "RelicEnergy", "StarTokens", "DimensionFragments", "CurrentDimension" }) do
		localPlayer:GetAttributeChangedSignal(attr):Connect(refreshStats)
	end

	-- === LEFT SIDE RAIL: Navigation Buttons ===
	local sideRail = Instance.new("Frame")
	sideRail.Name = "SideRail"
	sideRail.Size = UDim2.new(0, 134, 0, 200)
	sideRail.AnchorPoint = Vector2.new(0, 0.5)
	sideRail.Position = UDim2.new(0, 20, 0.52, 0)
	sideRail.BackgroundTransparency = 1
	sideRail.Parent = gui

	local sideLayout = Instance.new("UIListLayout")
	sideLayout.Padding = UDim.new(0, 9)
	sideLayout.Parent = sideRail

	local navButtons = {
		{
			Label = "WORLDS",
			Color = Theme.Colors.Cyan,
			OnClick = function()
				local lines = {}
				for _, d in ipairs(DimensionsConfig) do
					local tag = d.UnlockedByDefault and "[OPEN]" or "[LOCKED]"
					table.insert(lines, string.format("%d. %s %s — %s", d.Order, d.Name, tag, d.UnlockRequirementText))
				end
				showModal("LOST DIMENSIONS", table.concat(lines, "\n\n"))
			end,
		},
		{
			Label = "MISSIONS",
			Color = Theme.Colors.Green,
			OnClick = function()
				showModal("DAILY MISSIONS", "Missions & Star Token rewards arrive in Phase 3.\n\nExplore The Neon Sanctuary and step through the Crystal Kingdom portal straight ahead!")
			end,
		},
		{
			Label = "PETS",
			Color = Theme.Colors.Pink,
			OnClick = function()
				showModal("PET SANCTUARY", "Collectible companions (Crystal Bunny, Electric Fox, Cyber Dragon, Ancient Relic Guardian & more) unlock in Phase 3.")
			end,
		},
		{
			Label = "COLLECTION",
			Color = Theme.Colors.Purple,
			OnClick = function()
				showModal("RELIC COLLECTION", "Your Relic Museum & achievement index will track every Relic Fragment and hidden treasure starting in Phase 2–3.")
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

	-- Double Jump indicator slot
	local djSlot = Instance.new("Frame")
	djSlot.Name = "DoubleJumpSlot"
	djSlot.LayoutOrder = 1
	djSlot.Size = UDim2.new(0, 86, 0, 56)
	djSlot.BackgroundColor3 = Theme.Colors.Panel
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
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateDashKeyLabel)

	-- 3 Locked Future Ability Preview Slots
	for idx, spec in ipairs({
		{ Name = "MAGNET", Req = "LV 3" },
		{ Name = "GLIDE", Req = "LV 5" },
		{ Name = "WARP", Req = "LV 8" },
	}) do
		local slot = Instance.new("Frame")
		slot.LayoutOrder = 2 + idx
		slot.Size = UDim2.new(0, 72, 0, 56)
		slot.BackgroundColor3 = Theme.Colors.Background
		slot.BackgroundTransparency = 0.28
		slot.Parent = dock
		makeCorner(slot, Theme.CornerRadius.Medium)
		makeStroke(slot, Theme.Colors.MutedText, 1, 0.72)

		local t1 = Instance.new("TextLabel")
		t1.Size = UDim2.new(1, 0, 0, 18)
		t1.Position = UDim2.new(0, 0, 0, 10)
		t1.BackgroundTransparency = 1
		t1.Font = Theme.Fonts.Heading
		t1.Text = spec.Name
		t1.TextColor3 = Theme.Colors.MutedText
		t1.TextSize = 10
		t1.Parent = slot

		local t2 = Instance.new("TextLabel")
		t2.Size = UDim2.new(1, 0, 0, 14)
		t2.Position = UDim2.new(0, 0, 0, 30)
		t2.BackgroundTransparency = 1
		t2.Font = Theme.Fonts.Mono
		t2.Text = spec.Req
		t2.TextColor3 = Theme.Colors.MutedText
		t2.TextTransparency = 0.35
		t2.TextSize = 9
		t2.Parent = slot
	end

	-- === TOAST NOTIFICATION BANNER ===
	local toast = Instance.new("Frame")
	toast.Name = "ToastBanner"
	toast.Size = UDim2.new(0, 420, 0, 46)
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.new(0.5, 0, 0, -70)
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
	bf.AnchorPoint = Vector2.new(0.5, 0)
	bf.Position = UDim2.new(0.5, 0, 0, 114)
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
end

return HUDController

