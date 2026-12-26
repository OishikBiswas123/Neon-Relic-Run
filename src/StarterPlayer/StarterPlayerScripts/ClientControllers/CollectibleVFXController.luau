--!strict
-- CollectibleVFXController.luau
-- Smoothly rotates/bobs collectibles client-side and hides claimed pickups per player
-- (so in multiplayer every player can collect their own Relic Energy & Crystal Fragments!).

local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CollectibleVFXController = {}

local itemsById: { [string]: { part: BasePart, baseY: number, phase: number } } = {}
local claimedIds: { [string]: boolean } = {}

local function registerPart(obj: Instance)
	if not obj:IsA("BasePart") then
		return
	end
	local id = obj:GetAttribute("CollectibleId")
	if typeof(id) ~= "string" then
		return
	end
	if claimedIds[id] then
		obj.Transparency = 1
		obj.CanCollide = false
		return
	end
	itemsById[id] = {
		part = obj,
		baseY = obj:GetAttribute("BaseY") or obj.Position.Y,
		phase = math.random() * math.pi * 2,
	}
end

local function spawnPickupBurst(pos: Vector3, kind: string)
	local color = if kind == "SecretChest"
		then Color3.fromHex("#FFD166")
		elseif kind == "CrystalFragment" then Color3.fromHex("#FF4FA3")
		else Color3.fromHex("#45E4FF")
	local ring = Instance.new("Part")
	ring.Anchored = true
	ring.CanCollide = false
	ring.CastShadow = false
	ring.Shape = Enum.PartType.Ball
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.2
	ring.Size = Vector3.new(1.5, 1.5, 1.5)
	ring.CFrame = CFrame.new(pos)
	ring.Parent = Workspace
	TweenService:Create(ring, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(7.5, 7.5, 7.5),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.4)
end

function CollectibleVFXController.OnClaimed(id: string, pos: Vector3, kind: string)
	claimedIds[id] = true
	local entry = itemsById[id]
	if entry and entry.part.Parent then
		entry.part.Transparency = 1
		entry.part.CanCollide = false
		for _, child in ipairs(entry.part:GetChildren()) do
			if child:IsA("ParticleEmitter") then
				child.Enabled = false
			elseif child:IsA("BillboardGui") then
				child.Enabled = false
			end
		end
	end
	spawnPickupBurst(pos, kind)
end

function CollectibleVFXController.Init()
	task.spawn(function()
		local dimensions = Workspace:WaitForChild("Dimensions", 20)
		if not dimensions then
			return
		end
		local function watchDim(dimFolder: Instance)
			local colFolder = dimFolder:FindFirstChild("Collectibles") or dimFolder:WaitForChild("Collectibles", 10)
			if not colFolder then
				return
			end
			for _, obj in ipairs(colFolder:GetChildren()) do
				registerPart(obj)
			end
			colFolder.ChildAdded:Connect(registerPart)
		end
		for _, d in ipairs(dimensions:GetChildren()) do
			task.spawn(watchDim, d)
		end
		dimensions.ChildAdded:Connect(function(d)
			task.spawn(watchDim, d)
		end)
	end)

	local t = 0
	RunService.Heartbeat:Connect(function(dt)
		t += dt
		for id, item in pairs(itemsById) do
			if not claimedIds[id] and item.part.Parent then
				local p = item.part.Position
				item.part.CFrame = CFrame.new(p.X, item.baseY + math.sin(t * 2.4 + item.phase) * 0.55, p.Z)
					* CFrame.Angles(math.rad(20), t * 1.8 + item.phase, math.rad(15))
			end
		end
	end)
end

return CollectibleVFXController

