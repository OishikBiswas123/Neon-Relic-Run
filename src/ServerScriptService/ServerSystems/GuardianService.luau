--!strict
-- GuardianService.luau
-- Fair, telegraphed boss encounter for THE CRYSTAL SENTINEL (Crystal Kingdom).
-- Players dodge Shockwave Rings & Shard Rain, then activate glowing Resonance Crystals
-- to fire energy beams into the Guardian (100% skill-based, zero paid weapons).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CheckpointService = require(script.Parent.CheckpointService)
local CurrencyService = require(script.Parent.CurrencyService)
local DataService = require(script.Parent.DataService)
local PlayerService = require(script.Parent.PlayerService)

local GuardianService = {}

local MAX_HP = 300
local PYLON_DAMAGE = 50
local ARENA_CENTER = Vector3.new(0, 28, -726)
local ARENA_RADIUS = 52

function GuardianService.Init(remotes: Folder)
	local bossStateRemote = remotes:WaitForChild("BossState") :: RemoteEvent
	local notifyRemote = remotes:WaitForChild("Notify") :: RemoteEvent

	local ck = Workspace:FindFirstChild("Dimensions") and Workspace.Dimensions:FindFirstChild("CrystalKingdom")
	local arena = ck and ck:FindFirstChild("GuardianArena")
	if not arena then
		return
	end

	local boss = arena:FindFirstChild("CrystalSentinel") :: Model?
	local resFolder = arena:FindFirstChild("ResonanceCrystals")
	local portalsFolder = ck:FindFirstChild("Portals")
	local victoryPortal = portalsFolder and portalsFolder:FindFirstChild("ReturnVictory") :: Model?
	if not boss or not resFolder then
		return
	end

	local coreBody = boss:FindFirstChild("CoreBody") :: BasePart?
	local innerHeart = boss:FindFirstChild("InnerHeart") :: BasePart?
	local bossStartCF = coreBody and coreBody.CFrame or CFrame.new(ARENA_CENTER + Vector3.new(0, 13, 0))

	local hp = MAX_HP
	local defeated = false
	local attackCooldown = 3.8
	local attackIndex = 0
	local engagedUsers: { [number]: boolean } = {}
	local rewardedUsers: { [number]: boolean } = {}
	local invulnUntil: { [number]: number } = {}

	Players.PlayerRemoving:Connect(function(player)
		engagedUsers[player.UserId] = nil
		rewardedUsers[player.UserId] = nil
		invulnUntil[player.UserId] = nil
	end)

	local function setVictoryPortalOpen(open: boolean)
		if not victoryPortal then
			return
		end
		for _, d in ipairs(victoryPortal:GetDescendants()) do
			if d:IsA("BasePart") then
				d.Transparency = open and ((d.Name == "ReturnGate") and 0.12 or 0) or 0.85
				d.CanCollide = open and (d.Name == "LeftPillar" or d.Name == "RightPillar" or d.Name == "ArchTop")
			elseif d:IsA("ProximityPrompt") then
				d.Enabled = open
			end
		end
	end
	setVictoryPortalOpen(false)

	local function getPlayersInArena(): { Player }
		local list = {}
		for _, p in ipairs(Players:GetPlayers()) do
			local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local flatDist = (Vector3.new(hrp.Position.X, ARENA_CENTER.Y, hrp.Position.Z) - ARENA_CENTER).Magnitude
				if flatDist <= ARENA_RADIUS and math.abs(hrp.Position.Y - ARENA_CENTER.Y) < 28 then
					table.insert(list, p)
				end
			end
		end
		return list
	end

	local function knockPlayerToGate(player: Player)
		local now = os.clock()
		if now < (invulnUntil[player.UserId] or 0) then
			return
		end
		invulnUntil[player.UserId] = now + 1.5
		local pos, look = CheckpointService.GetRespawnPos(player)
		PlayerService.TeleportCharacter(player, pos, look)
		notifyRemote:FireClient(player, "Hit by Sentinel attack! Jump/dash & strike the green Energy Pylons.", "warning")
	end

	local function firePylonBeam(crystal: BasePart)
		local origin = crystal.Position
		local target = coreBody and coreBody.Position or (ARENA_CENTER + Vector3.new(0, 13, 0))
		local dist = (target - origin).Magnitude
		local beam = Instance.new("Part")
		beam.Name = "ResonanceBeam"
		beam.Anchored = true
		beam.CanCollide = false
		beam.CastShadow = false
		beam.Material = Enum.Material.Neon
		beam.Color = Color3.fromHex("#45E4FF")
		beam.Size = Vector3.new(1.5, 1.5, dist)
		beam.CFrame = CFrame.lookAt((origin + target) / 2, target)
		beam.Parent = arena
		TweenService:Create(beam, TweenInfo.new(0.45), { Size = Vector3.new(0.1, 0.1, dist), Transparency = 1 }):Play()
		Debris:AddItem(beam, 0.5)
	end

	local function broadcastBossState(active: boolean)
		for _, p in ipairs(Players:GetPlayers()) do
			local inArena = engagedUsers[p.UserId] == true
			bossStateRemote:FireClient(p, inArena and active, "THE CRYSTAL SENTINEL", hp, MAX_HP, defeated)
		end
	end

	local function spawnShockwave()
		local ring = Instance.new("Part")
		ring.Name = "SentinelShockwave"
		ring.Anchored = true
		ring.CanCollide = false
		ring.CastShadow = false
		ring.Shape = Enum.PartType.Cylinder
		ring.Material = Enum.Material.Neon
		ring.Color = Color3.fromHex("#FF6B6B")
		ring.Transparency = 0.25
		ring.Size = Vector3.new(0.8, 12, 12)
		ring.CFrame = CFrame.new(ARENA_CENTER + Vector3.new(0, 1.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Parent = arena

		-- Telegraph warning pulse first
		task.wait(0.8)
		if defeated then
			ring:Destroy()
			return
		end

		local startR = 6
		local endR = 44
		local duration = 1.6
		local elapsed = 0
		while elapsed < duration and not defeated do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local r = startR + (endR - startR) * (elapsed / duration)
			ring.Size = Vector3.new(1.0, r * 2, r * 2)
			ring.Transparency = 0.2 + 0.55 * (elapsed / duration)

			for _, p in ipairs(getPlayersInArena()) do
				local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") then
					local flat = (Vector3.new(hrp.Position.X, ARENA_CENTER.Y, hrp.Position.Z) - ARENA_CENTER).Magnitude
					-- Player is hit only if near the expanding wave AND didn't jump over it!
					if math.abs(flat - r) < 2.0 and (hrp.Position.Y - ARENA_CENTER.Y) < 3.8 then
						knockPlayerToGate(p)
					end
				end
			end
		end
		ring:Destroy()
	end

	local function spawnShardRain()
		local inArena = getPlayersInArena()
		local spots: { Vector3 } = {}
		for i = 1, 3 do
			local base = inArena[((i - 1) % math.max(1, #inArena)) + 1]
			local targetPos
			if base and base.Character and base.Character:FindFirstChild("HumanoidRootPart") then
				local p = (base.Character.HumanoidRootPart :: BasePart).Position
				targetPos = Vector3.new(p.X + (i - 2) * 5, ARENA_CENTER.Y + 0.2, p.Z)
			else
				local a = math.random() * math.pi * 2
				local r = math.random(12, 32)
				targetPos = ARENA_CENTER + Vector3.new(math.sin(a) * r, 0.2, -math.cos(a) * r)
			end
			table.insert(spots, targetPos)
		end

		local markers: { BasePart } = {}
		for _, pos in ipairs(spots) do
			local warn = Instance.new("Part")
			warn.Anchored = true
			warn.CanCollide = false
			warn.Shape = Enum.PartType.Cylinder
			warn.Material = Enum.Material.Neon
			warn.Color = Color3.fromHex("#FF4FA3")
			warn.Transparency = 0.45
			warn.Size = Vector3.new(0.3, 11, 11)
			warn.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
			warn.Parent = arena
			table.insert(markers, warn)
		end

		task.wait(1.1)
		if defeated then
			for _, m in ipairs(markers) do m:Destroy() end
			return
		end

		for _, pos in ipairs(spots) do
			local shard = Instance.new("Part")
			shard.Anchored = true
			shard.CanCollide = false
			shard.Material = Enum.Material.Neon
			shard.Color = Color3.fromHex("#FF6B6B")
			shard.Size = Vector3.new(4, 14, 4)
			shard.CFrame = CFrame.new(pos + Vector3.new(0, 12, 0))
			shard.Parent = arena
			TweenService:Create(shard, TweenInfo.new(0.35), { Transparency = 1, Size = Vector3.new(7, 4, 7) }):Play()
			Debris:AddItem(shard, 0.4)

			for _, p in ipairs(getPlayersInArena()) do
				local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") then
					local flat = (Vector3.new(hrp.Position.X, ARENA_CENTER.Y, hrp.Position.Z) - Vector3.new(pos.X, ARENA_CENTER.Y, pos.Z)).Magnitude
					if flat <= 5.8 and (hrp.Position.Y - ARENA_CENTER.Y) < 8 then
						knockPlayerToGate(p)
					end
				end
			end
		end
		for _, m in ipairs(markers) do m:Destroy() end
	end

	local function damageBoss(amount: number, attacker: Player)
		if defeated then
			return
		end
		hp = math.max(0, hp - amount)
		if innerHeart then
			innerHeart.Color = Color3.fromHex("#FFFFFF")
			task.delay(0.18, function()
				if innerHeart and innerHeart.Parent and not defeated then
					innerHeart.Color = Color3.fromHex("#FF4FA3")
				end
			end)
		end
		broadcastBossState(true)

		if hp <= 0 then
			defeated = true
			setVictoryPortalOpen(true)
			for _, d in ipairs(boss:GetDescendants()) do
				if d:IsA("BasePart") then
					TweenService:Create(d, TweenInfo.new(0.8), { Transparency = 1 }):Play()
				end
			end
			local function grantVictory(player: Player)
				if rewardedUsers[player.UserId] then
					return
				end
				rewardedUsers[player.UserId] = true
				local d = DataService.Get(player)
				if d then
					DataService.EnsureDaily(player)
					d.CompletedCrystalKingdom = true
					d.UnlockedLavaAbyss = true
					d.TotalDefeats += 1
					d.DailyProgress.Boss += 1
				end
				player:SetAttribute("CompletedCrystalKingdom", true)
				player:SetAttribute("UnlockedLavaAbyss", true)
				CurrencyService.AddCurrency(player, "RelicEnergy", 250)
				CurrencyService.AddCurrency(player, "StarTokens", 25)
				CurrencyService.AddCurrency(player, "DimensionFragments", 5)
				CurrencyService.AddXP(player, 180)
				notifyRemote:FireClient(player, "VICTORY! The Crystal Sentinel is defeated! +250 Energy, +25 Stars, +5 Shards! Lava Abyss unlocked!", "success")
			end
			for _, p in ipairs(getPlayersInArena()) do
				if not rewardedUsers[p.UserId] then
					grantVictory(p)
				else
					notifyRemote:FireClient(p, "The Crystal Sentinel shattered! Step through the Victory Portal behind the arena.", "success")
				end
			end
			if attacker then
				grantVictory(attacker)
			end
			broadcastBossState(false)

			-- Allow clean replay after 14s
			task.delay(14, function()
				hp = MAX_HP
				defeated = false
				setVictoryPortalOpen(false)
				for _, d in ipairs(boss:GetDescendants()) do
					if d:IsA("BasePart") then
						d.Transparency = (d.Name == "LeftWing" or d.Name == "RightWing") and 0.25 or ((d.Name == "LeftShoulder" or d.Name == "RightShoulder") and 0.12 or 0)
					end
				end
			end)
		end
	end

	-- Wire Resonance Pylon ProximityPrompts AND touch-trigger (great for mobile players!)
	for _, crys in ipairs(resFolder:GetChildren()) do
		if crys:IsA("BasePart") and string.match(crys.Name, "^ResCrystal_") then
			local prompt = crys:FindFirstChildOfClass("ProximityPrompt")
			local function activatePylon(player: Player)
				if defeated or crys:GetAttribute("Ready") ~= true then
					return
				end
				crys:SetAttribute("Ready", false)
				crys.Color = Color3.fromHex("#3A486B")
				crys.Transparency = 0.55
				if prompt then
					prompt.Enabled = false
				end

				firePylonBeam(crys)
				damageBoss(PYLON_DAMAGE, player)

				task.delay(5.0, function()
					if crys.Parent then
						crys:SetAttribute("Ready", true)
						crys.Color = Color3.fromHex("#3AF2C6")
						crys.Transparency = 0
						if prompt then
							prompt.Enabled = true
						end
					end
				end)
			end
			if prompt then
				prompt.Triggered:Connect(activatePylon)
			end
			crys.Touched:Connect(function(hit)
				local char = hit.Parent
				local player = char and Players:GetPlayerFromCharacter(char)
				if player then
					activatePylon(player)
				end
			end)
		end
	end

	-- Idle float + arena engagement + attack loop
	local t = 0
	local checkAccum = 0
	RunService.Heartbeat:Connect(function(dt)
		t += dt
		if not defeated and coreBody then
			boss:PivotTo(bossStartCF * CFrame.new(0, math.sin(t * 1.4) * 1.8, 0) * CFrame.Angles(0, math.sin(t * 0.5) * 0.35, 0))
		end

		checkAccum += dt
		if checkAccum >= 0.35 then
			checkAccum = 0
			local inArena = getPlayersInArena()
			local newMap: { [number]: boolean } = {}
			for _, p in ipairs(inArena) do
				newMap[p.UserId] = true
				if not engagedUsers[p.UserId] and not defeated then
					engagedUsers[p.UserId] = true
					bossStateRemote:FireClient(p, true, "THE CRYSTAL SENTINEL", hp, MAX_HP, defeated)
					notifyRemote:FireClient(p, "GUARDIAN: Activate the glowing green Energy Pylons to shatter the Sentinel!", "info")
				end
			end
			for uid in pairs(engagedUsers) do
				if not newMap[uid] then
					engagedUsers[uid] = nil
					local p = Players:GetPlayerByUserId(uid)
					if p then
						bossStateRemote:FireClient(p, false, "THE CRYSTAL SENTINEL", hp, MAX_HP, defeated)
					end
				end
			end

			if #inArena > 0 and not defeated then
				attackCooldown -= 0.35
				if attackCooldown <= 0 then
					attackCooldown = 5.6
					attackIndex += 1
					if attackIndex % 2 == 1 then
						task.spawn(spawnShockwave)
					else
						task.spawn(spawnShardRain)
					end
				end
			end
		end
	end)
end

return GuardianService
