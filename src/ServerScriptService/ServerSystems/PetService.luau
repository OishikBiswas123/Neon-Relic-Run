--!strict
-- PetService.luau
-- Server-authoritative Pet adoption (in-game Relic Energy, transparent odds),
-- equipping (up to 3 slots), live following 3D companion models, and balanced Energy bonus.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PetsConfig = require(ReplicatedStorage.Configurations.PetsConfig)
local DataService = require(script.Parent.DataService)
local SecurityService = require(script.Parent.SecurityService)

local PetService = {}

local petById: { [string]: any } = {}
local petsByRarity: { [string]: { any } } = {}
for _, p in ipairs(PetsConfig.Pets) do
	petById[p.Id] = p
	petsByRarity[p.Rarity] = petsByRarity[p.Rarity] or {}
	table.insert(petsByRarity[p.Rarity], p)
end

local petsFolder: Folder
local activeModels: { [number]: { Model } } = {}
local onPetAdoptedCallbacks: { (Player) -> () } = {}

function PetService.OnPetAdopted(cb: (Player) -> ())
	table.insert(onPetAdoptedCallbacks, cb)
end

function PetService.GetEnergyMultiplier(player: Player): number
	local d = DataService.Get(player)
	if not d then
		return 1.0
	end
	local bonusPct = 0
	for _, petId in ipairs(d.EquippedPets) do
		local def = petById[petId]
		if def then
			bonusPct += def.BonusPct
		end
	end
	return 1.0 + (bonusPct / 100)
end

local function buildPetModel(def: any): Model
	local m = Instance.new("Model")
	m.Name = "Pet_" .. def.Id

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Anchored = true
	body.CanCollide = false
	body.CastShadow = false
	body.Material = Enum.Material.Neon
	body.Color = def.Color
	body.Size = (def.Archetype == "Guardian") and Vector3.new(2.2, 2.2, 2.2) or Vector3.new(1.65, 1.65, 1.65)
	body.Shape = (def.Archetype == "Orb" or def.Archetype == "Cat" or def.Archetype == "Bunny") and Enum.PartType.Ball or Enum.PartType.Block
	body.Parent = m
	m.PrimaryPart = body

	-- Cute silhouette accents by archetype!
	if def.Archetype == "Bunny" or def.Archetype == "Cat" or def.Archetype == "Fox" then
		for _, side in ipairs({ -1, 1 }) do
			local ear = Instance.new("Part")
			ear.Anchored = true
			ear.CanCollide = false
			ear.CastShadow = false
			ear.Material = Enum.Material.Neon
			ear.Color = def.Color
			ear.Size = (def.Archetype == "Bunny") and Vector3.new(0.42, 1.25, 0.42) or Vector3.new(0.45, 0.72, 0.45)
			ear.CFrame = CFrame.new(side * 0.52, 1.05, 0) * CFrame.Angles(0, 0, math.rad(side * -14))
			ear.Parent = m
		end
	elseif def.Archetype == "Winged" or def.Archetype == "Dragon" then
		for _, side in ipairs({ -1, 1 }) do
			local wing = Instance.new("Part")
			wing.Anchored = true
			wing.CanCollide = false
			wing.CastShadow = false
			wing.Material = Enum.Material.Neon
			wing.Color = def.Color:Lerp(Color3.new(1, 1, 1), 0.25)
			wing.Size = Vector3.new(1.4, 0.75, 0.25)
			wing.CFrame = CFrame.new(side * 1.2, 0.25, 0.4) * CFrame.Angles(0, math.rad(side * 25), math.rad(side * 18))
			wing.Parent = m
		end
	elseif def.Archetype == "Guardian" then
		local halo = Instance.new("Part")
		halo.Anchored = true
		halo.CanCollide = false
		halo.Shape = Enum.PartType.Cylinder
		halo.Material = Enum.Material.Neon
		halo.Color = Color3.fromHex("#FFD166")
		halo.Size = Vector3.new(0.22, 3.2, 3.2)
		halo.CFrame = CFrame.new(0, 1.7, 0) * CFrame.Angles(0, 0, math.rad(90))
		halo.Parent = m
	end

	-- Eyes
	for _, side in ipairs({ -1, 1 }) do
		local eye = Instance.new("Part")
		eye.Anchored = true
		eye.CanCollide = false
		eye.CastShadow = false
		eye.Material = Enum.Material.SmoothPlastic
		eye.Color = Color3.fromHex("#05060B")
		eye.Size = Vector3.new(0.26, 0.34, 0.2)
		eye.CFrame = CFrame.new(side * 0.36, 0.18, -0.82)
		eye.Parent = m
	end

	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(3.8, 0, 1.0, 0)
	bb.StudsOffset = Vector3.new(0, 1.8, 0)
	bb.MaxDistance = 36
	bb.LightInfluence = 0
	bb.Parent = body
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = def.Name
	lbl.TextColor3 = def.Color
	lbl.TextScaled = true
	lbl.Parent = bb

	return m
end

function PetService.RebuildVisuals(player: Player)
	local old = activeModels[player.UserId]
	if old then
		for _, m in ipairs(old) do
			m:Destroy()
		end
	end
	local list: { Model } = {}
	activeModels[player.UserId] = list

	local d = DataService.Get(player)
	if not d then
		return
	end
	for _, petId in ipairs(d.EquippedPets) do
		local def = petById[petId]
		if def then
			local m = buildPetModel(def)
			m.Parent = petsFolder
			table.insert(list, m)
		end
	end
end

local function rollRandomPet(): any
	local total = 0
	for _, rw in ipairs(PetsConfig.RarityWeights) do
		total += rw.Weight
	end
	local pick = math.random() * total
	local running = 0
	local chosenRarity = "Common"
	for _, rw in ipairs(PetsConfig.RarityWeights) do
		running += rw.Weight
		if pick <= running then
			chosenRarity = rw.Rarity
			break
		end
	end
	local pool = petsByRarity[chosenRarity] or petsByRarity.Common
	return pool[math.random(1, #pool)]
end

function PetService.Init(remotes: Folder)
	petsFolder = Workspace:FindFirstChild("Pets") or Instance.new("Folder")
	petsFolder.Name = "Pets"
	petsFolder.Parent = Workspace

	local reqAdopt = remotes:WaitForChild("RequestAdoptPet") :: RemoteEvent
	local reqEquip = remotes:WaitForChild("RequestEquipPet") :: RemoteEvent
	local reqUnequip = remotes:WaitForChild("RequestUnequipPet") :: RemoteEvent
	local notify = remotes:WaitForChild("Notify") :: RemoteEvent

	DataService.OnPlayerLoaded(function(player)
		PetService.RebuildVisuals(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local list = activeModels[player.UserId]
		if list then
			for _, m in ipairs(list) do
				m:Destroy()
			end
			activeModels[player.UserId] = nil
		end
	end)

	reqAdopt.OnServerEvent:Connect(function(player)
		if not SecurityService.Allow(player, "AdoptPet", 2) then
			return
		end
		local d = DataService.Get(player)
		if not d then
			return
		end
		if d.RelicEnergy < PetsConfig.AdoptCostEnergy then
			notify:FireClient(player, string.format("Need %d Relic Energy to adopt a Pet!", PetsConfig.AdoptCostEnergy), "warning")
			return
		end
		d.RelicEnergy -= PetsConfig.AdoptCostEnergy
		local pet = rollRandomPet()
		table.insert(d.Pets, pet.Id)
		-- Auto-equip if player has an open slot (duplicate pets can each fill a slot).
		if #d.EquippedPets < PetsConfig.MaxEquippedSlots then
			table.insert(d.EquippedPets, pet.Id)
			PetService.RebuildVisuals(player)
		end
		DataService.SyncClient(player)
		for _, cb in ipairs(onPetAdoptedCallbacks) do
			task.spawn(cb, player)
		end
		notify:FireClient(player, string.format("NEW PET! %s (%s • +%d%% Energy)!", pet.Name, pet.Rarity, pet.BonusPct), "success")
	end)

	reqEquip.OnServerEvent:Connect(function(player, petId)
		if not SecurityService.Allow(player, "EquipPet", 4) or typeof(petId) ~= "string" then
			return
		end
		local d = DataService.Get(player)
		if not d or not petById[petId] then
			return
		end
		local ownedCount = 0
		for _, id in ipairs(d.Pets) do
			if id == petId then
				ownedCount += 1
			end
		end
		local equippedCount = 0
		for _, id in ipairs(d.EquippedPets) do
			if id == petId then
				equippedCount += 1
			end
		end
		if equippedCount >= ownedCount then
			return
		end
		if #d.EquippedPets >= PetsConfig.MaxEquippedSlots then
			notify:FireClient(player, string.format("All %d pet slots are full! Unequip one first.", PetsConfig.MaxEquippedSlots), "warning")
			return
		end
		table.insert(d.EquippedPets, petId)
		PetService.RebuildVisuals(player)
		DataService.SyncClient(player)
	end)

	reqUnequip.OnServerEvent:Connect(function(player, petId)
		if not SecurityService.Allow(player, "EquipPet", 4) or typeof(petId) ~= "string" then
			return
		end
		local d = DataService.Get(player)
		if not d then
			return
		end
		local idx = table.find(d.EquippedPets, petId)
		if idx then
			table.remove(d.EquippedPets, idx)
			PetService.RebuildVisuals(player)
			DataService.SyncClient(player)
		end
	end)

	-- Smooth floating follow loop
	local t = 0
	RunService.Heartbeat:Connect(function(dt)
		t += dt
		for _, player in ipairs(Players:GetPlayers()) do
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local list = activeModels[player.UserId]
			if hrp and hrp:IsA("BasePart") and list and #list > 0 then
				for i, model in ipairs(list) do
					if model.PrimaryPart then
						local angleOffset = (i - ((#list + 1) / 2)) * 3.4
						local targetPos = (hrp.CFrame * CFrame.new(angleOffset, 2.2 + math.sin(t * 2.8 + i) * 0.55, 4.6)).Position
						local curCF = model.PrimaryPart.CFrame
						local newPos = curCF.Position:Lerp(targetPos, math.clamp(dt * 7.5, 0, 1))
						local lookAt = hrp.Position + Vector3.new(0, 1.5, 0)
						model:PivotTo(CFrame.lookAt(newPos, Vector3.new(lookAt.X, newPos.Y, lookAt.Z)))
					end
				end
			end
		end
	end)
end

return PetService
