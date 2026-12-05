--!strict
-- ServerScriptService/PetManager.server.luau
-- Flying companion pets. Each active pet is a server-owned model in
-- Workspace, so every client sees it (multiplayer). The pet flies above and
-- around its owner — wing-flapping animation + smooth orbit motion — and can
-- follow the owner anywhere in the world (lobby, bridge, island). Because
-- the model lives in Workspace, it naturally flies to any part of the world
-- as the owner travels.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))

local PetManager = {}

export type PetInstance = {
	owner: Player,
	petKey: string,
	model: Model,
	wings: { Part },
	flapPhase: number,
}

local pets: { [Player]: PetInstance } = {}
local initialized = false

local function notify(player: Player?, message: string, kind: string)
	local event = RemoteManager.GetEvent("Notify")
	if event then
		if player then
			event:FireClient(player, message, kind)
		else
			event:FireAllClients(message, kind)
		end
	end
end

-- Push the owner's pet state (pets + activePet) to the client so the Pet
-- Shop UI refreshes after a buy/toggle.
local function pushPetState(player: Player)
	local event = RemoteManager.GetEvent("PetUpdated")
	if event then
		local data = DataManager.GetData(player)
		if data then
			event:FireClient(player, { pets = data.pets, activePet = data.activePet })
		end
	end
end

-- Build the pet model: body, head, two wings, tail. All parts anchored so
-- the server can animate them (wings flap via CFrame). Parented to Workspace
-- so all clients see it.
local function buildPetModel(petKey: string): (Model, { Part })
	local petType = GameConfig.GetPetType(petKey)
	local model = Instance.new("Model")
	model.Name = "Pet_" .. petKey

	local bodySize = petType.bodySize
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(bodySize * 2, bodySize, bodySize)
	body.Shape = Enum.PartType.Cylinder
	body.Material = Enum.Material.SmoothPlastic
	body.Color = petType.bodyColor
	body.Anchored = true
	body.CanCollide = false
	body.Parent = model
	model.PrimaryPart = body

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(bodySize * 0.9, bodySize * 0.9, bodySize * 0.9)
	head.Shape = Enum.PartType.Ball
	head.Material = Enum.Material.SmoothPlastic
	head.Color = petType.bodyColor
	head.Anchored = true
	head.CanCollide = false
	head.CFrame = CFrame.new(0, bodySize * 0.5, -bodySize * 1.1)
	head.Parent = model

	-- Two wings (left/right) that flap.
	local wingSize = petType.wingSize
	local wings: { Part } = {}
	for index, side in ipairs({ 1, -1 }) do
		local wing = Instance.new("Part")
		wing.Name = "Wing" .. tostring(index)
		wing.Size = Vector3.new(wingSize, wingSize * 0.18, wingSize * 0.5)
		wing.Material = Enum.Material.SmoothPlastic
		wing.Color = petType.wingColor
		wing.Anchored = true
		wing.CanCollide = false
		wing.CFrame = CFrame.new(side * (bodySize + wingSize * 0.3), bodySize * 0.4, 0)
			* CFrame.Angles(0, 0, side * math.rad(30))
		wing.Parent = model
		table.insert(wings, wing)
	end

	-- Tail
	local tail = Instance.new("Part")
	tail.Name = "Tail"
	tail.Size = Vector3.new(bodySize * 0.4, bodySize * 0.4, bodySize * 2)
	tail.Shape = Enum.PartType.Cylinder
	tail.Material = Enum.Material.SmoothPlastic
	tail.Color = petType.wingColor
	tail.Anchored = true
	tail.CanCollide = false
	tail.CFrame = CFrame.new(0, bodySize * 0.2, bodySize * 1.4)
	tail.Parent = model

	model.Parent = Workspace
	return model, wings
end

local function spawnPet(player: Player, petKey: string)
	if pets[player] then
		return
	end
	local petType = GameConfig.GetPetType(petKey)
	if not petType then
		return
	end
	local model, wings = buildPetModel(petKey)
	pets[player] = {
		owner = player,
		petKey = petKey,
		model = model,
		wings = wings,
		flapPhase = 0,
	}
	notify(player, petType.name .. " is flying with you!", "Success")
end

local function despawnPet(player: Player)
	local pet = pets[player]
	if not pet then
		return
	end
	pet.model:Destroy()
	pets[player] = nil
end

local function getOwnerRoot(player: Player): Vector3?
	local char = player.Character
	if not char then return nil end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then return nil end
	return root.Position
end

-- Heartbeat: flap wings + move the pet to orbit above the owner.
local function onHeartbeat(dt: number)
	for player, pet in pairs(pets) do
		local rootPos = getOwnerRoot(player)
		if rootPos then
			pet.flapPhase += dt * 12 -- flap speed
			local petType = GameConfig.GetPetType(pet.petKey)
			local flap = math.sin(pet.flapPhase) * 0.5 -- wing angle amplitude

			-- Smoothly move the pet toward its orbit position above the owner.
			local angle = pet.flapPhase * 0.5
			local targetX = rootPos.X + math.cos(angle) * petType.orbitRadius
			local targetZ = rootPos.Z + math.sin(angle) * petType.orbitRadius
			local targetY = rootPos.Y + petType.flightHeight
			local target = Vector3.new(targetX, targetY, targetZ)

			local currentPos = pet.model:GetPivot().Position
			local newPos = currentPos:Lerp(target, math.clamp(dt * petType.flightSpeed * 0.12, 0, 1))
			pet.model:PivotTo(CFrame.new(newPos))

			-- Flap the wings around their rest angle.
			for index, wing in ipairs(pet.wings) do
				local side = index == 1 and 1 or -1
				local rest = side * math.rad(30)
				local wingAngle = rest + side * flap * math.rad(45)
				wing.CFrame = pet.model:GetPivot()
					* CFrame.new(side * (petType.bodySize + petType.wingSize * 0.3), petType.bodySize * 0.4, 0)
					* CFrame.Angles(0, 0, wingAngle)
			end
		end
	end
end

-- ── Remote handlers ────────────────────────────────────────────────────────
local function onBuyPet(player: Player, petKey: string)
	local petType = GameConfig.GetPetType(petKey)
	if not petType then
		notify(player, "That pet is not available.", "Warning")
		return
	end
	if DataManager.HasPet(player, petKey) then
		notify(player, "You already own the " .. petType.name .. ".", "Info")
		return
	end
	local data = DataManager.GetData(player)
	if not data then return end
	if data.coins < petType.cost then
		notify(player, "Not enough coins for the " .. petType.name .. ".", "Warning")
		return
	end
	data.coins -= petType.cost
	DataManager.AddPet(player, petKey)
	-- Summon the new pet immediately.
	DataManager.SetActivePet(player, petKey)
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	spawnPet(player, petKey)
	pushPetState(player)
	notify(player, "You bought and summoned the " .. petType.name .. "!", "Success")
end

local function onTogglePet(player: Player)
	local data = DataManager.GetData(player)
	if not data then return end
	local owned: { string } = {}
	for key in pairs(data.pets) do
		table.insert(owned, key)
	end
	if #owned == 0 then
		notify(player, "Buy a pet from the Pet Shop first!", "Warning")
		return
	end
	if pets[player] then
		-- Despawn current pet and pick a different one (cycle to next).
		despawnPet(player)
		local current = data.activePet
		local nextPet = nil
		for _, key in ipairs(owned) do
			if key ~= current then
				nextPet = key
				break
			end
		end
		if nextPet then
			DataManager.SetActivePet(player, nextPet)
			DataManager.NotifyChanged(player)
			DataManager.SavePlayer(player)
			spawnPet(player, nextPet)
			pushPetState(player)
			local petType = GameConfig.GetPetType(nextPet)
			notify(player, petType.name .. " is now flying with you!", "Success")
		else
			DataManager.SetActivePet(player, nil)
			DataManager.NotifyChanged(player)
			DataManager.SavePlayer(player)
			pushPetState(player)
			notify(player, "Pet returned to its nest.", "Info")
		end
	else
		local active = data.activePet
		if active then
			spawnPet(player, active)
		else
			spawnPet(player, owned[1])
			DataManager.SetActivePet(player, owned[1])
			DataManager.NotifyChanged(player)
			DataManager.SavePlayer(player)
			pushPetState(player)
		end
	end
end

local function onPlayerRemoving(player: Player)
	if pets[player] then
		despawnPet(player)
	end
end

local function restoreActivePet(player: Player)
	task.spawn(function()
		local deadline = os.clock() + 15
		local data = DataManager.GetData(player)
		while not data and player.Parent == Players and os.clock() < deadline do
			task.wait(0.1)
			data = DataManager.GetData(player)
		end
		if not data or player.Parent ~= Players or not data.activePet or pets[player] then
			return
		end
		spawnPet(player, data.activePet)
	end)
end

function PetManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()

	local buyEvent = RemoteManager.GetEvent("BuyPet")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuyPet)
	end
	local toggleEvent = RemoteManager.GetEvent("TogglePet")
	if toggleEvent then
		toggleEvent.OnServerEvent:Connect(onTogglePet)
	end

	Players.PlayerRemoving:Connect(onPlayerRemoving)
	RunService.Heartbeat:Connect(onHeartbeat)

	-- Wait for profile loading before restoring pets, including late script starts.
	Players.PlayerAdded:Connect(restoreActivePet)
	for _, player in ipairs(Players:GetPlayers()) do
		restoreActivePet(player)
	end

	print("[CoOp] PetManager: flying pets ready")
end

local ok, e = pcall(PetManager.Init)
if not ok then
	warn("[CoOp] PetManager.Init threw: " .. tostring(e))
end
return PetManager
