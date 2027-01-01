--!strict
-- ProgressionUIController.luau
-- Interactive Neon Futuristic modals for UPGRADES, PETS, MISSIONS, COLLECTION (Museum), and WORLDS.
-- Fully responsive for phones, tablets, and desktop with live daily missions and duplicate pet slots.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(ReplicatedStorage.Configurations.ThemeConfig)
local DimensionsConfig = require(ReplicatedStorage.Configurations.DimensionsConfig)
local UpgradesConfig = require(ReplicatedStorage.Configurations.UpgradesConfig)
local PetsConfig = require(ReplicatedStorage.Configurations.PetsConfig)
local MissionsConfig = require(ReplicatedStorage.Configurations.MissionsConfig)

local ProgressionUIController = {}

local modalRoot: Frame? = nil
local titleLabel: TextLabel? = nil
local scrollFrame: ScrollingFrame? = nil
local activeTab: string? = nil
local latestData: any = nil
local remotesRef: Folder? = nil
local hudRef: any = nil

local petById: { [string]: any } = {}
for _, p in ipairs(PetsConfig.Pets) do
	petById[p.Id] = p
end

local actionBtnWidth = 128

local function refreshMetrics()
	if not modalRoot then
		return
	end
	actionBtnWidth = if modalRoot.AbsoluteSize.X < 430 then 96 else 128
end

local function rowTextWidth(extraOffset: number?): UDim
	-- Row text leaves room for left padding, action button, right padding, and a gap.
	return UDim.new(1, -(14 + actionBtnWidth + 18 + (extraOffset or 0)))
end

local function makeCorner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function makeStroke(parent: Instance, color: Color3, thickness: number?, trans: number?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1.4
	s.Transparency = trans or 0.25
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

local function clearList()
	if not scrollFrame then
		return
	end
	for _, ch in ipairs(scrollFrame:GetChildren()) do
		if not ch:IsA("UIListLayout") and not ch:IsA("UIPadding") then
			ch:Destroy()
		end
	end
end

local function makeRow(height: number, borderCol: Color3, name: string?): Frame
	local f = Instance.new("Frame")
	if name then
		f.Name = name
	end
	f.Size = UDim2.new(1, -12, 0, height)
	f.BackgroundColor3 = Theme.Colors.SecondaryBackground
	f.BackgroundTransparency = 0.08
	f.Parent = scrollFrame
	makeCorner(f, Theme.CornerRadius.Medium)
	makeStroke(f, borderCol, 1.3, 0.35)
	return f
end

local function makeActionBtn(parent: Instance, text: string, bg: Color3, enabled: boolean, onClick: () -> ())
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(actionBtnWidth, 34)
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.Position = UDim2.new(1, -12, 0.5, 0)
	btn.BackgroundColor3 = enabled and bg or Theme.Colors.Panel
	btn.Font = Theme.Fonts.Heading
	btn.Text = text
	btn.TextColor3 = enabled and Theme.Colors.Background or Theme.Colors.MutedText
	btn.TextSize = 11
	btn.TextScaled = true
	btn.AutoButtonColor = enabled
	btn.Parent = parent
	makeCorner(btn, Theme.CornerRadius.Small)
	if enabled then
		btn.Activated:Connect(onClick)
	end
	return btn
end

local function renderUpgrades(d: any)
	if not titleLabel or not remotesRef then return end
	titleLabel.Text = "ABILITY UPGRADES"
	titleLabel.TextColor3 = Theme.Colors.Cyan

	local reqUpgrade = remotesRef:WaitForChild("RequestUpgrade") :: RemoteEvent
	for _, u in ipairs(UpgradesConfig) do
		local curLv = (d.Upgrades and d.Upgrades[u.Id]) or 1
		local isMax = curLv >= u.MaxLevel
		local cost = u.BaseCost + (curLv - 1) * u.CostStep
		local row = makeRow(74, u.AccentColor)

		local name = Instance.new("TextLabel")
		name.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 24)
		name.Position = UDim2.new(0, 14, 0, 8)
		name.BackgroundTransparency = 1
		name.Font = Theme.Fonts.Heading
		name.Text = string.format("%s  •  LV %d / %d", u.Name, curLv, u.MaxLevel)
		name.TextColor3 = Theme.Colors.White
		name.TextSize = 14
		name.TextXAlignment = Enum.TextXAlignment.Left
		name.Parent = row

		local desc = Instance.new("TextLabel")
		desc.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 32)
		desc.Position = UDim2.new(0, 14, 0, 33)
		desc.BackgroundTransparency = 1
		desc.Font = Theme.Fonts.Body
		desc.Text = u.Description
		desc.TextColor3 = Theme.Colors.MutedText
		desc.TextSize = 11
		desc.TextWrapped = true
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.Parent = row

		if isMax then
			makeActionBtn(row, "MAXED", Theme.Colors.Green, false, function() end)
		else
			local canAfford = d.RelicEnergy >= cost
			makeActionBtn(row, string.format("UPGRADE • %d", cost), canAfford and u.AccentColor or Theme.Colors.MutedText, canAfford, function()
				reqUpgrade:FireServer(u.Id)
			end)
		end
	end
end

local function renderPets(d: any)
	if not titleLabel or not remotesRef then return end
	local reqAdopt = remotesRef:WaitForChild("RequestAdoptPet") :: RemoteEvent
	local reqEquip = remotesRef:WaitForChild("RequestEquipPet") :: RemoteEvent
	local reqUnequip = remotesRef:WaitForChild("RequestUnequipPet") :: RemoteEvent

	local ownedMap: { [string]: number } = {}
	local equippedMap: { [string]: number } = {}
	local uniqueCount = 0
	for _, pid in ipairs(d.Pets or {}) do
		if petById[pid] then
			if not ownedMap[pid] then
				uniqueCount += 1
			end
			ownedMap[pid] = (ownedMap[pid] or 0) + 1
		end
	end
	for _, pid in ipairs(d.EquippedPets or {}) do
		if petById[pid] then
			equippedMap[pid] = (equippedMap[pid] or 0) + 1
		end
	end
	local equippedTotal = #(d.EquippedPets or {})
	local slotsFull = equippedTotal >= PetsConfig.MaxEquippedSlots

	titleLabel.Text = string.format("PET SANCTUARY  •  %d / %d SPECIES", uniqueCount, #PetsConfig.Pets)
	titleLabel.TextColor3 = Theme.Colors.Pink

	-- Transparent Adopt Card with exact % odds
	local header = makeRow(102, Theme.Colors.Pink)
	local hTitle = Instance.new("TextLabel")
	hTitle.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 24)
	hTitle.Position = UDim2.new(0, 14, 0, 8)
	hTitle.BackgroundTransparency = 1
	hTitle.Font = Theme.Fonts.Heading
	hTitle.Text = string.format("Equipped Slots: %d / %d", equippedTotal, PetsConfig.MaxEquippedSlots)
	hTitle.TextColor3 = Theme.Colors.White
	hTitle.TextSize = 14
	hTitle.TextXAlignment = Enum.TextXAlignment.Left
	hTitle.Parent = header

	local hOdds = Instance.new("TextLabel")
	hOdds.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 58)
	hOdds.Position = UDim2.new(0, 14, 0, 34)
	hOdds.BackgroundTransparency = 1
	hOdds.Font = Theme.Fonts.Body
	hOdds.Text = "In-game Relic Energy only (no Robux):\nCommon 46% • Uncommon 26% • Rare 15% • Epic 8% • Legendary 4% • Mythic 1%"
	hOdds.TextColor3 = Theme.Colors.MutedText
	hOdds.TextSize = 10
	hOdds.TextWrapped = true
	hOdds.TextXAlignment = Enum.TextXAlignment.Left
	hOdds.TextYAlignment = Enum.TextYAlignment.Top
	hOdds.Parent = header

	local canAdopt = d.RelicEnergy >= PetsConfig.AdoptCostEnergy
	makeActionBtn(header, string.format("ADOPT • %d", PetsConfig.AdoptCostEnergy), canAdopt and Theme.Colors.Pink or Theme.Colors.MutedText, canAdopt, function()
		reqAdopt:FireServer()
	end)

	-- Duplicate pets can each occupy a separate slot; equip/unequip one copy at a time.
	if uniqueCount == 0 then
		local empty = makeRow(54, Theme.Colors.MutedText)
		local l = Instance.new("TextLabel")
		l.Size = UDim2.new(1, -24, 1, 0)
		l.Position = UDim2.new(0, 12, 0, 0)
		l.BackgroundTransparency = 1
		l.Font = Theme.Fonts.Body
		l.Text = "No companions yet! Gather 75 Relic Energy in Crystal Kingdom to adopt your first pet."
		l.TextColor3 = Theme.Colors.MutedText
		l.TextSize = 12
		l.TextWrapped = true
		l.Parent = empty
	else
		for _, def in ipairs(PetsConfig.Pets) do
			local count = ownedMap[def.Id]
			if count and count > 0 then
				local eqCount = equippedMap[def.Id] or 0
				local row = makeRow(62, def.Color)
				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 48)
				lbl.Position = UDim2.new(0, 14, 0, 7)
				lbl.BackgroundTransparency = 1
				lbl.Font = Theme.Fonts.Heading
				if eqCount > 0 then
					lbl.Text = string.format("%s (x%d)  •  Equipped %d/%d\n%s  •  +%d%% Energy each", def.Name, count, eqCount, count, def.Rarity, def.BonusPct)
					lbl.TextColor3 = Theme.Colors.Green
				else
					lbl.Text = string.format("%s (x%d)\n%s  •  +%d%% Energy each", def.Name, count, def.Rarity, def.BonusPct)
					lbl.TextColor3 = Theme.Colors.White
				end
				lbl.TextSize = 11
				lbl.TextWrapped = true
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.TextYAlignment = Enum.TextYAlignment.Top
				lbl.Parent = row

				if eqCount > 0 and (eqCount >= count or slotsFull) then
					makeActionBtn(row, "UNEQUIP", Theme.Colors.Coral, true, function()
						reqUnequip:FireServer(def.Id)
					end)
				elseif not slotsFull then
					local label = if eqCount > 0 then "EQUIP +1" else "EQUIP"
					makeActionBtn(row, label, Theme.Colors.Cyan, true, function()
						reqEquip:FireServer(def.Id)
					end)
				else
					makeActionBtn(row, "SLOTS FULL", Theme.Colors.MutedText, false, function() end)
				end
			end
		end

		local hint = makeRow(44, Theme.Colors.MutedText)
		local hl = Instance.new("TextLabel")
		hl.Size = UDim2.new(1, -24, 1, 0)
		hl.Position = UDim2.new(0, 12, 0, 0)
		hl.BackgroundTransparency = 1
		hl.Font = Theme.Fonts.Body
		hl.Text = "Duplicate pets are separate companions — equip each copy to fill a slot (+Energy% each)."
		hl.TextColor3 = Theme.Colors.MutedText
		hl.TextSize = 10
		hl.TextWrapped = true
		hl.TextXAlignment = Enum.TextXAlignment.Left
		hl.Parent = hint
	end
end

local function getStat(d: any, key: string): number
	if key == "PetCount" then
		return #(d.Pets or {})
	end
	local v = d[key]
	if typeof(v) == "number" then return v end
	if typeof(v) == "boolean" then return v and 1 or 0 end
	return 0
end

local function getDailyValue(d: any, track: string): number
	local progress = d.DailyProgress
	if typeof(progress) ~= "table" then
		return 0
	end
	local v = progress[track]
	if typeof(v) == "number" then
		return math.max(0, math.floor(v))
	end
	return 0
end

local function renderMissions(d: any)
	if not titleLabel or not remotesRef then return end
	titleLabel.Text = "DAILY MISSIONS"
	titleLabel.TextColor3 = Theme.Colors.Green

	local claimRemote = remotesRef:WaitForChild("RequestClaimMission") :: RemoteEvent

	local note = makeRow(42, Theme.Colors.MutedText)
	local noteLbl = Instance.new("TextLabel")
	noteLbl.Size = UDim2.new(1, -24, 1, 0)
	noteLbl.Position = UDim2.new(0, 12, 0, 0)
	noteLbl.BackgroundTransparency = 1
	noteLbl.Font = Theme.Fonts.Body
	noteLbl.Text = "Daily objectives reset every day at 00:00 UTC. Claim each reward once per day."
	noteLbl.TextColor3 = Theme.Colors.MutedText
	noteLbl.TextSize = 10
	noteLbl.TextWrapped = true
	noteLbl.Parent = note

	for _, m in ipairs(MissionsConfig.DailyMissions) do
		local cur = math.min(m.Goal, getDailyValue(d, m.Track or ""))
		local claimed = d.ClaimedMissions and d.ClaimedMissions[m.Id] == true
		local done = cur >= m.Goal
		local row = makeRow(68, done and Theme.Colors.Green or Theme.Colors.Blue)

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 24)
		title.Position = UDim2.new(0, 14, 0, 9)
		title.BackgroundTransparency = 1
		title.Font = Theme.Fonts.Heading
		title.Text = m.Title
		title.TextColor3 = Theme.Colors.White
		title.TextSize = 13
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = row

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(1, -(32 + actionBtnWidth), 0, 22)
		sub.Position = UDim2.new(0, 14, 0, 35)
		sub.BackgroundTransparency = 1
		sub.Font = Theme.Fonts.Mono
		sub.Text = string.format("Today: %d / %d  •  +%d Stars, +%d XP", cur, m.Goal, m.RewardStars, m.RewardXP)
		sub.TextColor3 = done and Theme.Colors.Green or Theme.Colors.MutedText
		sub.TextSize = 10
		sub.TextXAlignment = Enum.TextXAlignment.Left
		sub.Parent = row

		if claimed then
			makeActionBtn(row, "CLAIMED", Theme.Colors.MutedText, false, function() end)
		elseif done then
			makeActionBtn(row, "CLAIM REWARD", Theme.Colors.Green, true, function()
				claimRemote:FireServer(m.Id)
			end)
		else
			makeActionBtn(row, "IN PROGRESS", Theme.Colors.Panel, false, function() end)
		end
	end
end

local function renderCollection(d: any)
	if not titleLabel then return end
	titleLabel.Text = "RELIC MUSEUM & ACHIEVEMENTS"
	titleLabel.TextColor3 = Theme.Colors.Purple

	local statsRow = makeRow(56, Theme.Colors.Cyan)
	local sTxt = Instance.new("TextLabel")
	sTxt.Size = UDim2.new(1, -24, 1, 0)
	sTxt.Position = UDim2.new(0, 12, 0, 0)
	sTxt.BackgroundTransparency = 1
	sTxt.Font = Theme.Fonts.Mono
	sTxt.Text = string.format("Lifetime Energy: %d  •  Fragments: %d  •  Sentinel Defeats: %d", d.LifetimeEnergy or 0, d.LifetimeFragments or 0, d.TotalDefeats or 0)
	sTxt.TextColor3 = Theme.Colors.Cyan
	sTxt.TextSize = 11
	sTxt.TextWrapped = true
	sTxt.Parent = statsRow

	local rewardW = if actionBtnWidth < 110 then 82 else 100
	for _, ach in ipairs(MissionsConfig.Achievements) do
		local unlocked = d.Achievements and d.Achievements[ach.Id] == true
		local row = makeRow(60, unlocked and Theme.Colors.Gold or Theme.Colors.MutedText)
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -(28 + rewardW), 1, -8)
		lbl.Position = UDim2.new(0, 12, 0, 4)
		lbl.BackgroundTransparency = 1
		lbl.Font = Theme.Fonts.Heading
		lbl.Text = string.format("%s — %s\n%s", unlocked and "[UNLOCKED]" or "[LOCKED]", ach.Title, ach.Desc)
		lbl.TextColor3 = unlocked and Theme.Colors.Gold or Theme.Colors.MutedText
		lbl.TextSize = 11
		lbl.TextWrapped = true
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.TextYAlignment = Enum.TextYAlignment.Top
		lbl.Parent = row

		local rwd = Instance.new("TextLabel")
		rwd.Size = UDim2.new(0, rewardW, 1, 0)
		rwd.Position = UDim2.new(1, -(rewardW + 10), 0, 0)
		rwd.BackgroundTransparency = 1
		rwd.Font = Theme.Fonts.Mono
		rwd.Text = "+" .. tostring(ach.RewardStars) .. " STARS"
		rwd.TextColor3 = unlocked and Theme.Colors.Green or Theme.Colors.MutedText
		rwd.TextSize = 10
		rwd.TextWrapped = true
		rwd.TextXAlignment = Enum.TextXAlignment.Right
		rwd.Parent = row
	end
end

local function renderWorlds(d: any)
	if not titleLabel then return end
	titleLabel.Text = "THE LOST DIMENSIONS"
	titleLabel.TextColor3 = Theme.Colors.Cyan

	for _, dim in ipairs(DimensionsConfig) do
		local isDone = (dim.Id == "CrystalKingdom" and d.CompletedCrystalKingdom == true)
		local isOpen = dim.UnlockedByDefault == true or (dim.Id == "LavaAbyss" and d.UnlockedLavaAbyss == true)
		local badge = isDone and "COMPLETED" or (isOpen and "OPEN" or "LOCKED")
		local col = isDone and Theme.Colors.Green or (isOpen and dim.PrimaryColor or Theme.Colors.MutedText)

		local row = makeRow(62, col)
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.new(1, -(30 + actionBtnWidth), 1, -10)
		lbl.Position = UDim2.new(0, 14, 0, 5)
		lbl.BackgroundTransparency = 1
		lbl.Font = Theme.Fonts.Heading
		lbl.Text = string.format("%d. %s\n%s", dim.Order, dim.Name, dim.ShortDescription)
		lbl.TextColor3 = isOpen and Theme.Colors.White or Theme.Colors.MutedText
		lbl.TextSize = 12
		lbl.TextWrapped = true
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.Parent = row

		makeActionBtn(row, badge, col, false, function() end)
	end
end

local function refresh()
	if not modalRoot or not modalRoot.Visible or not activeTab or not latestData then
		return
	end
	refreshMetrics()
	clearList()
	if activeTab == "UPGRADES" then
		renderUpgrades(latestData)
	elseif activeTab == "PETS" then
		renderPets(latestData)
	elseif activeTab == "MISSIONS" then
		renderMissions(latestData)
	elseif activeTab == "COLLECTION" then
		renderCollection(latestData)
	elseif activeTab == "WORLDS" then
		renderWorlds(latestData)
	end
end

local function applyModalLayout()
	if not modalRoot then
		return
	end
	-- Prefer the shared HUD panel bounds so every modal/overlay uses the same
	-- usable-safe-area rectangle. Fall back to ScreenGui.AbsoluteSize, then to
	-- the camera viewport when the ScreenGui is unavailable.
	local panelW = 560
	local panelH = 410
	local bounds = nil
	if hudRef and hudRef.GetPanelBounds then
		bounds = hudRef.GetPanelBounds()
	end
	if bounds then
		panelW = math.min(560, bounds.W)
		panelH = math.min(410, bounds.H)
	else
		local usable = nil
		local parent = modalRoot.Parent
		if parent and parent:IsA("ScreenGui") then
			local as = parent.AbsoluteSize
			if as.X >= 200 and as.Y >= 200 then
				usable = as
			end
		end
		if not usable then
			local cam = workspace.CurrentCamera
			usable = if cam then cam.ViewportSize else Vector2.new(1280, 720)
		end
		panelW = math.min(560, math.max(200, usable.X - 24))
		panelH = math.min(410, math.max(160, usable.Y - 24))
	end
	modalRoot.Size = UDim2.fromOffset(panelW, panelH)
	if titleLabel then
		titleLabel.TextSize = if panelW < 430 then 16 else 18
	end
	if modalRoot.Visible then
		refresh()
	end
end

function ProgressionUIController.OpenTab(tabName: string)
	if not modalRoot then return end
	activeTab = tabName
	modalRoot.Visible = true
	refresh()
end

function ProgressionUIController.OnProgressionSynced(snapshot: any)
	latestData = snapshot
	refresh()
end

function ProgressionUIController.Init(screenGui: ScreenGui, remotes: Folder, hudController: any?)
	remotesRef = remotes
	hudRef = hudController

	local modal = Instance.new("Frame")
	modal.Name = "ProgressionModal"
	modal.Size = UDim2.new(0, 560, 0, 410)
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.BackgroundColor3 = Theme.Colors.Panel
	modal.BackgroundTransparency = 0.03
	modal.Visible = false
	modal.ZIndex = 35
	modal.Parent = screenGui
	makeCorner(modal, Theme.CornerRadius.Large)
	makeStroke(modal, Theme.Colors.Cyan, 2, 0.14)
	modalRoot = modal

	local tLbl = Instance.new("TextLabel")
	tLbl.Size = UDim2.new(1, -76, 0, 38)
	tLbl.Position = UDim2.new(0, 22, 0, 12)
	tLbl.BackgroundTransparency = 1
	tLbl.Font = Theme.Fonts.Heading
	tLbl.Text = "PROGRESSION"
	tLbl.TextColor3 = Theme.Colors.Cyan
	tLbl.TextSize = 18
	tLbl.TextXAlignment = Enum.TextXAlignment.Left
	tLbl.TextTruncate = Enum.TextTruncate.AtEnd
	tLbl.ZIndex = 36
	tLbl.Parent = modal
	titleLabel = tLbl

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.new(0, 36, 0, 36)
	closeBtn.Position = UDim2.new(1, -50, 0, 14)
	closeBtn.BackgroundColor3 = Theme.Colors.SecondaryBackground
	closeBtn.Font = Theme.Fonts.Heading
	closeBtn.Text = "X"
	closeBtn.TextColor3 = Theme.Colors.White
	closeBtn.TextSize = 14
	closeBtn.ZIndex = 36
	closeBtn.Parent = modal
	makeCorner(closeBtn, Theme.CornerRadius.Small)
	makeStroke(closeBtn, Theme.Colors.Pink, 1.3, 0.25)
	closeBtn.Activated:Connect(function()
		modal.Visible = false
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -72)
	scroll.Position = UDim2.new(0, 14, 0, 56)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 5
	scroll.ScrollBarImageColor3 = Theme.Colors.Cyan
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.ZIndex = 36
	scroll.Parent = modal
	scrollFrame = scroll

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.Parent = scroll

	-- Single shared layout subscription plus cleanup-safe camera rebinding.
	if hudRef and hudRef.BindLayoutChanged then
		hudRef.BindLayoutChanged(applyModalLayout)
	end
	screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyModalLayout)

	local cameraConnection: RBXScriptConnection? = nil
	local function bindViewport(cam: Camera)
		if cameraConnection then
			cameraConnection:Disconnect()
			cameraConnection = nil
		end
		if cam then
			cameraConnection = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyModalLayout)
		end
		applyModalLayout()
	end
	if workspace.CurrentCamera then
		bindViewport(workspace.CurrentCamera)
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if workspace.CurrentCamera then
			bindViewport(workspace.CurrentCamera)
		end
	end)
	applyModalLayout()
end

return ProgressionUIController
