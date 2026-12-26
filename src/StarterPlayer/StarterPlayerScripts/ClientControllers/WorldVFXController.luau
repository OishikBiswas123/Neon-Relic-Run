--!strict
-- WorldVFXController.luau
-- Runs silky 60fps client-side environmental animations in The Neon Sanctuary.
-- Streaming-safe: uses WaitForChild + dynamic registration.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local WorldVFXController = {}

function WorldVFXController.Init()
	task.spawn(function()
		local hub = Workspace:WaitForChild("Hub", 25)
		if not hub then
			warn("[WorldVFXController] Hub folder did not stream in.")
			return
		end

		local coreFolder = hub:WaitForChild("RelicCore", 15)
		local stationsFolder = hub:WaitForChild("Stations", 15)
		local floatingFolder = hub:WaitForChild("FloatingPlatforms", 15)
		local portalsFolder = Workspace:WaitForChild("Portals", 15)

		local coreCrystal = coreFolder and coreFolder:WaitForChild("CoreCrystal", 10)
		local coreShell = coreFolder and coreFolder:WaitForChild("CoreShell", 10)
		local coreCrystalBaseY = coreCrystal and (coreCrystal:GetAttribute("BaseY") or 19) or 19
		local coreShellBaseY = coreShell and (coreShell:GetAttribute("BaseY") or 19) or 19

		local gyroRings: { { model: Model, baseCF: CFrame, speed: number } } = {}
		local orbitShards: { { part: BasePart, angle: number, radius: number, baseY: number } } = {}

		local function registerCoreChild(child: Instance)
			if child:IsA("Model") and string.match(child.Name, "^GyroRing") then
				local p = child.PrimaryPart or child:FindFirstChild("Pivot")
				if p and p:IsA("BasePart") then
					child.PrimaryPart = p
					table.insert(gyroRings, {
						model = child,
						baseCF = p.CFrame,
						speed = child:GetAttribute("SpinSpeed") or 0.5,
					})
				end
			elseif child:IsA("BasePart") and string.match(child.Name, "^OrbitShard") then
				table.insert(orbitShards, {
					part = child,
					angle = child:GetAttribute("OrbitAngle") or 0,
					radius = child:GetAttribute("OrbitRadius") or 19,
					baseY = child:GetAttribute("OrbitBaseY") or 11,
				})
			end
		end

		if coreFolder then
			for _, child in ipairs(coreFolder:GetChildren()) do
				registerCoreChild(child)
			end
			coreFolder.ChildAdded:Connect(registerCoreChild)
		end

		local stationIcons: { { part: BasePart, baseCF: CFrame, baseY: number, phase: number } } = {}
		if stationsFolder then
			for i, st in ipairs(stationsFolder:GetChildren()) do
				local icon = st:FindFirstChild("FloatingIcon")
				if icon and icon:IsA("BasePart") then
					table.insert(stationIcons, {
						part = icon,
						baseCF = icon.CFrame,
						baseY = icon:GetAttribute("BaseY") or 6.3,
						phase = i * 1.1,
					})
				end
			end
		end

		local floatingPads: { { part: BasePart, basePos: Vector3, phase: number } } = {}
		if floatingFolder then
			for _, child in ipairs(floatingFolder:GetChildren()) do
				if child:IsA("BasePart") and string.match(child.Name, "^ParkourPad_") then
					local idx = string.match(child.Name, "%d+")
					local trim = idx and floatingFolder:FindFirstChild("Trim_" .. idx)
					table.insert(floatingPads, {
						part = child,
						basePos = child.Position,
						phase = child:GetAttribute("BobPhase") or 0,
					})
					if trim and trim:IsA("BasePart") then
						table.insert(floatingPads, {
							part = trim,
							basePos = trim.Position,
							phase = child:GetAttribute("BobPhase") or 0,
						})
					end
				end
			end
		end

		local crystalPortal = portalsFolder and portalsFolder:FindFirstChild("CrystalKingdom")
		local vortexInner = crystalPortal and crystalPortal:FindFirstChild("VortexInner")

		local t = 0
		RunService.Heartbeat:Connect(function(dt)
			t += dt

			if coreCrystal and coreCrystal.Parent and coreCrystal:IsA("BasePart") then
				coreCrystal.CFrame = CFrame.new(0, coreCrystalBaseY + math.sin(t * 1.4) * 1.2, 0)
					* CFrame.Angles(math.rad(35) + t * 0.35, t * 0.75, math.rad(35))
			end
			if coreShell and coreShell.Parent and coreShell:IsA("BasePart") then
				coreShell.CFrame = CFrame.new(0, coreShellBaseY + math.sin(t * 1.4) * 1.2, 0)
					* CFrame.Angles(math.rad(45) - t * 0.25, -t * 0.45, math.rad(45))
			end

			for _, g in ipairs(gyroRings) do
				if g.model.Parent and g.model.PrimaryPart then
					g.model:PivotTo(g.baseCF * CFrame.Angles(0, t * g.speed, 0))
				end
			end

			for idx, s in ipairs(orbitShards) do
				if s.part.Parent then
					local a = s.angle + t * 0.55
					local y = s.baseY + math.sin(t * 1.8 + idx) * 1.4
					s.part.CFrame = CFrame.new(math.sin(a) * s.radius, y, -math.cos(a) * s.radius)
						* CFrame.Angles(math.rad(18), a + t, math.rad(12))
				end
			end

			for _, icon in ipairs(stationIcons) do
				if icon.part.Parent then
					local y = icon.baseY + math.sin(t * 2.0 + icon.phase) * 0.55
					local pos = icon.baseCF.Position
					icon.part.CFrame = CFrame.new(pos.X, y, pos.Z) * CFrame.Angles(math.rad(45), t * 1.2 + icon.phase, math.rad(45))
				end
			end

			for _, fp in ipairs(floatingPads) do
				if fp.part.Parent then
					local offset = math.sin(t * 1.1 + fp.phase) * 0.65
					fp.part.Position = Vector3.new(fp.basePos.X, fp.basePos.Y + offset, fp.basePos.Z)
				end
			end

			if vortexInner and vortexInner.Parent and vortexInner:IsA("BasePart") then
				vortexInner.Transparency = 0.42 + math.sin(t * 2.8) * 0.14
			end
		end)
	end)
end

return WorldVFXController

