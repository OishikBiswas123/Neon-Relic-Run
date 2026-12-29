--!strict
-- MovementController.luau
-- Responsive Double Jump + Neon Dash with VFX, cross-platform InputActionSystem,
-- and multiplayer VFX playback.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Configurations.GameConfig)
local Theme = require(ReplicatedStorage.Configurations.ThemeConfig)

local MovementController = {}

local localPlayer = Players.LocalPlayer
local requestDashRemote: RemoteEvent? = nil
local hudRef: any = nil

local humanoid: Humanoid? = nil
local hrp: BasePart? = nil

local hasDoubleJump = true
local lastGroundedTime = 0
local lastDashTime = -999
local isDashing = false
local glideActionHeld = false
local glideReported = false
local glideFx: { Instance } = {}

local function setGlideFx(active: boolean)
	if active and #glideFx == 0 and hrp then
		local a0 = Instance.new("Attachment")
		a0.Name = "GlideTrailA0"
		a0.Position = Vector3.new(0.9, 0.8, 0)
		a0.Parent = hrp
		local a1 = Instance.new("Attachment")
		a1.Name = "GlideTrailA1"
		a1.Position = Vector3.new(-0.9, -0.8, 0)
		a1.Parent = hrp
		local trail = Instance.new("Trail")
		trail.Name = "GlideTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime = 0.28
		trail.LightEmission = 0.85
		trail.Color = ColorSequence.new(Theme.Colors.Cyan, Theme.Colors.Blue)
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.Parent = hrp
		glideFx = { trail, a0, a1 }
	elseif not active and #glideFx > 0 then
		for _, obj in ipairs(glideFx) do
			obj:Destroy()
		end
		table.clear(glideFx)
	end
end

local function spawnJumpRing(position: Vector3, color: Color3)
	local ring = Instance.new("Part")
	ring.Name = "JumpRingVFX"
	ring.Anchored = true
	ring.CanCollide = false
	ring.CastShadow = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.22, 2.2, 2.2)
	ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace

	TweenService:Create(ring, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.08, 8.8, 8.8),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.36)
end

local function spawnDashBurst(root: BasePart, direction: Vector3)
	local burst = Instance.new("Part")
	burst.Name = "DashBurstVFX"
	burst.Anchored = true
	burst.CanCollide = false
	burst.CastShadow = false
	burst.Material = Enum.Material.Neon
	burst.Color = Theme.Colors.Pink
	burst.Transparency = 0.25
	burst.Size = Vector3.new(1.6, 1.6, 4.8)
	burst.CFrame = CFrame.lookAt(root.Position, root.Position + direction)
	burst.Parent = Workspace

	TweenService:Create(burst, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, 0.3, 12.0),
		Transparency = 1,
	}):Play()
	Debris:AddItem(burst, 0.32)

	-- Brief neon trail attached to character
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.2, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.2, 0)
	a1.Parent = root

	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.28
	trail.LightEmission = 1
	trail.Color = ColorSequence.new(Theme.Colors.Cyan, Theme.Colors.Pink)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Parent = root

	Debris:AddItem(trail, 0.45)
	Debris:AddItem(a0, 0.46)
	Debris:AddItem(a1, 0.46)
end

local function isGrounded(): boolean
	if not humanoid then
		return false
	end
	return humanoid.FloorMaterial ~= Enum.Material.Air
end

function MovementController.TriggerDash()
	if not humanoid or not hrp or humanoid.Health <= 0 then
		return
	end
	if isDashing then
		return
	end
	local now = os.clock()
	local cd = (localPlayer:GetAttribute("DashCooldown") or GameConfig.Movement.DashCooldown) :: number
	if now - lastDashTime < cd then
		return
	end
	lastDashTime = now
	isDashing = true

	-- Pick move direction, fallback to character facing direction
	local moveDir = humanoid.MoveDirection
	local dir = Vector3.new(moveDir.X, 0, moveDir.Z)
	if dir.Magnitude < 0.05 then
		local look = hrp.CFrame.LookVector
		dir = Vector3.new(look.X, 0, look.Z)
	end
	if dir.Magnitude < 0.05 then
		dir = Vector3.new(0, 0, -1)
	end
	dir = dir.Unit

	if hudRef then
		hudRef.TriggerDashCooldown(cd)
	end
	if requestDashRemote then
		requestDashRemote:FireServer(dir)
	end

	-- Crisp velocity dash with subtle FOV punch
	local att = Instance.new("Attachment")
	att.Parent = hrp
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = 95000
	lv.PlaneVelocity = Vector2.new(dir.X, dir.Z) * GameConfig.Movement.DashSpeed
	lv.Parent = hrp

	local cam = Workspace.CurrentCamera
	if cam then
		TweenService:Create(cam, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = 79 }):Play()
	end

	spawnDashBurst(hrp, dir)

	task.delay(GameConfig.Movement.DashDuration, function()
		lv:Destroy()
		att:Destroy()
		isDashing = false
		if cam then
			TweenService:Create(cam, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = 70 }):Play()
		end
	end)
end

function MovementController.TriggerDoubleJump()
	if not humanoid or not hrp or humanoid.Health <= 0 then
		return
	end
	local now = os.clock()
	if isGrounded() or (now - lastGroundedTime <= GameConfig.Movement.CoyoteTime) then
		return -- Let standard jump handle ground / coyote jump
	end
	if not hasDoubleJump then
		return
	end
	hasDoubleJump = false
	if hudRef then
		hudRef.SetDoubleJumpReady(false)
	end

	local vel = hrp.AssemblyLinearVelocity
	local djVel = (localPlayer:GetAttribute("DoubleJumpVelocity") or GameConfig.Movement.DoubleJumpVelocity) :: number
	hrp.AssemblyLinearVelocity = Vector3.new(vel.X, djVel, vel.Z)
	spawnJumpRing(hrp.Position - Vector3.new(0, 2.5, 0), Theme.Colors.Cyan)
end

local function onJumpRequest()
	MovementController.TriggerDoubleJump()
end

local function applyWalkSpeed()
	if not humanoid then
		return
	end
	local speedAttr = localPlayer:GetAttribute("WalkSpeedStat")
	humanoid.WalkSpeed = if typeof(speedAttr) == "number" then speedAttr else GameConfig.Movement.BaseWalkSpeed
end

local function bindCharacter(character: Model)
	setGlideFx(false)
	glideReported = false
	if hudRef then
		hudRef.SetGlideState(false)
	end
	humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	hrp = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	hasDoubleJump = true
	isDashing = false
	if hudRef then
		hudRef.SetDoubleJumpReady(true)
	end
	if humanoid then
		applyWalkSpeed()
		humanoid.UseJumpPower = false
		humanoid.JumpHeight = GameConfig.Movement.BaseJumpHeight
		humanoid.StateChanged:Connect(function(_, newState)
			if newState == Enum.HumanoidStateType.Landed or newState == Enum.HumanoidStateType.Running then
				hasDoubleJump = true
				if hudRef then
					hudRef.SetDoubleJumpReady(true)
				end
			end
		end)
	end
end

function MovementController.Init(remotes: Folder, hudController: any)
	hudRef = hudController
	requestDashRemote = remotes:WaitForChild("RequestDash") :: RemoteEvent
	local dashVFXRemote = remotes:WaitForChild("DashVFX") :: RemoteEvent

	hudController.BindDashCallback(function()
		MovementController.TriggerDash()
	end)
	hudController.BindDoubleJumpCallback(function()
		MovementController.TriggerDoubleJump()
	end)

	-- Bind modern Input Action System Dash action (Keyboard Q / Shift + Gamepad X)
	local inputFolder = ReplicatedStorage:FindFirstChild("Input")
	local ctx = inputFolder and inputFolder:FindFirstChild("GameplayInput")
	local dashAction = ctx and ctx:FindFirstChild("Dash")
	if dashAction and dashAction:IsA("InputAction") then
		dashAction.Pressed:Connect(function()
			MovementController.TriggerDash()
		end)
	end

	-- Cross-platform Energy Glide action (Keyboard Space, Gamepad A, HUD Glide touch button).
	local glideAction: InputAction? = nil
	if ctx then
		local existing = ctx:FindFirstChild("Glide")
		if existing and existing:IsA("InputAction") then
			glideAction = existing
		else
			local okCreate, created = pcall(function()
				local action = Instance.new("InputAction")
				action.Name = "Glide"
				action.Type = Enum.InputActionType.Bool
				action.Enabled = true
				action.Parent = ctx

				local kb = Instance.new("InputBinding")
				kb.Name = "KeyboardSpace"
				kb.KeyCode = Enum.KeyCode.Space
				kb.Parent = action

				local gamepad = Instance.new("InputBinding")
				gamepad.Name = "GamepadA"
				gamepad.KeyCode = Enum.KeyCode.ButtonA
				gamepad.Parent = action

				local glideButton = hudController.GetGlideButton and hudController.GetGlideButton()
				if glideButton then
					local touch = Instance.new("InputBinding")
					touch.Name = "TouchGlideButton"
					touch.UIButton = glideButton
					touch.Parent = action
				end
				return action
			end)
			if okCreate and created then
				glideAction = created :: InputAction
			end
		end
	end
	if glideAction then
		glideAction.StateChanged:Connect(function(state)
			glideActionHeld = state == true
		end)
		local okState, state = pcall(function()
			return glideAction:GetState()
		end)
		if okState then
			glideActionHeld = state == true
		end
	end

	local function isGlideInputHeld(): boolean
		if glideActionHeld then
			return true
		end
		if hudRef and hudRef.IsGlideHeld and hudRef.IsGlideHeld() then
			return true
		end
		return UserInputService:IsKeyDown(Enum.KeyCode.Space)
			or UserInputService:IsKeyDown(Enum.KeyCode.ButtonA)
	end

	-- Cross-platform double jump (Keyboard Space, Gamepad A, Mobile native Jump button)
	UserInputService.JumpRequest:Connect(onJumpRequest)

	-- Track grounded state for coyote time + cross-platform Energy Glide (once unlocked!)
	RunService.Heartbeat:Connect(function()
		local glidingNow = false
		if isGrounded() then
			lastGroundedTime = os.clock()
			if not hasDoubleJump then
				hasDoubleJump = true
				if hudRef then
					hudRef.SetDoubleJumpReady(true)
				end
			end
		elseif localPlayer:GetAttribute("HasGlide") == true and hrp and humanoid and humanoid.Health > 0 then
			if isGlideInputHeld() and hrp.AssemblyLinearVelocity.Y < -11 then
				local v = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(v.X, -11, v.Z)
				glidingNow = true
			end
		end

		if glidingNow ~= glideReported then
			glideReported = glidingNow
			setGlideFx(glidingNow)
			if hudRef then
				hudRef.SetGlideState(glidingNow)
			end
		end
	end)

	-- Play dash VFX for other multiplayer players
	dashVFXRemote.OnClientEvent:Connect(function(userId: number, dir: Vector3)
		if userId == localPlayer.UserId then
			return
		end
		local other = Players:GetPlayerByUserId(userId)
		local otherRoot = other and other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		if otherRoot and otherRoot:IsA("BasePart") and typeof(dir) == "Vector3" then
			spawnDashBurst(otherRoot, dir)
		end
	end)

	localPlayer.CharacterAdded:Connect(bindCharacter)
	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end
	localPlayer:GetAttributeChangedSignal("WalkSpeedStat"):Connect(applyWalkSpeed)
end

return MovementController
