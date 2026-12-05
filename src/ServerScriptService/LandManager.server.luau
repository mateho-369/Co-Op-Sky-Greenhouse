--!strict
-- ServerScriptService/LandManager.server.luau
-- World land expansion. Players buy land slots with coins; each purchase
-- builds a new region (platform + connecting path + decor) attached to the
-- shared world, expanding it for everyone. Ownership is global (world data
-- store), so any purchase benefits the whole world and is saved safely.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))

local LandManager = {}

local builtSlots: { [string]: boolean } = {}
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

-- Broadcast the current owned-land list to all clients so the Land UI
-- reflects the shared world state.
local function pushLandState()
	local event = RemoteManager.GetEvent("LandUpdated")
	if event then
		event:FireAllClients({ land = DataManager.GetOwnedLand() })
	end
end

-- Helper to build a decorative anchored part (mirrors WorldManager style).
local function decorPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	if shape then p.Shape = shape end
	p.Anchored = true
	p.CanCollide = canCollide
	p.Parent = parent
	return p
end

-- Connect a path of parts from the island edge toward the new region center.
local function buildPath(region: Model, slot: any)
	local center = slot.center
	local length = (center - Vector3.new(0, center.Y, 0)).Magnitude
	local steps = math.max(3, math.floor(length / 8))
	for index = 1, steps do
		-- Walk from the island center outward to the region center.
		local t = index / steps
		local pathPos = Vector3.new(0, center.Y, 0) * (1 - t) + center * t
		pathPos = Vector3.new(pathPos.X, center.Y + 0.15, pathPos.Z)
		decorPart(region, "Path" .. tostring(index),
			Vector3.new(4, 0.3, 4),
			CFrame.new(pathPos),
			if index % 2 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone,
			Enum.Material.SmoothPlastic, true)
	end
end

-- Build a single land region: platform + path + decor.
local function buildRegion(slot: any)
	if builtSlots[slot.id] then
		return
	end
	local region = Instance.new("Model")
	region.Name = "LandRegion_" .. slot.id

	-- Main platform.
	local platform = Instance.new("Part")
	platform.Name = "Platform"
	platform.Size = slot.size
	platform.Position = slot.center
	platform.Material = Enum.Material.SmoothPlastic
	platform.Color = GameConfig.Visual.grass
	platform.Anchored = true
	platform.CanCollide = true
	platform.Parent = region

	-- Stone border ring.
	local halfX = slot.size.X / 2
	local halfZ = slot.size.Z / 2
	for index = 1, 28 do
		local angle = (index - 1) * (math.pi * 2 / 28)
		local radius = math.min(halfX, halfZ) - 2
		local x = math.cos(angle) * radius
		local z = math.sin(angle) * radius
		decorPart(region, "Border" .. tostring(index),
			Vector3.new(3, 1.4, 3),
			CFrame.new(slot.center.X + x, slot.center.Y + 0.7, slot.center.Z + z),
			if index % 3 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone,
			Enum.Material.SmoothPlastic, true)
	end

	-- Connecting path to the island.
	buildPath(region, slot)

	-- Trees and bushes for a lived-in region.
	local treeCount = 4
	for index = 1, treeCount do
		local tx = math.random(-halfX + 6, halfX - 6)
		local tz = math.random(-halfZ + 6, halfZ - 6)
		decorPart(region, "TreeTrunk" .. tostring(index), Vector3.new(1.4, 6, 1.4),
			CFrame.new(slot.center.X + tx, slot.center.Y + 3, slot.center.Z + tz),
			GameConfig.Visual.bark, Enum.Material.SmoothPlastic, true)
		for _, off in ipairs({ Vector3.new(0, 4, 0), Vector3.new(2, 3.5, 0), Vector3.new(-2, 3.5, 0) }) do
			decorPart(region, "Canopy" .. tostring(index), Vector3.new(3, 3, 3),
				CFrame.new(slot.center.X + tx + off.X, slot.center.Y + 5 + off.Y, slot.center.Z + tz),
				GameConfig.Visual.leaf, Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
		end
	end

	-- Bushes.
	for index = 1, 6 do
		local bx = math.random(-halfX + 5, halfX - 5)
		local bz = math.random(-halfZ + 5, halfZ - 5)
		decorPart(region, "Bush" .. tostring(index), Vector3.new(2.4, 1.6, 2.4),
			CFrame.new(slot.center.X + bx, slot.center.Y + 0.8, slot.center.Z + bz),
			GameConfig.Visual.leaf, Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
	end

	-- A small sign so players know the region name.
	local signPost = decorPart(region, "SignPost", Vector3.new(0.4, 3, 0.4),
		CFrame.new(slot.center.X, slot.center.Y + 1.5, slot.center.Z + halfZ - 1),
		GameConfig.Visual.woodDark, Enum.Material.SmoothPlastic, true)
	local signTop = decorPart(region, "SignTop", Vector3.new(4, 1.4, 0.4),
		CFrame.new(slot.center.X, slot.center.Y + 3.4, slot.center.Z + halfZ - 1),
		GameConfig.Visual.wood, Enum.Material.SmoothPlastic, false)

	region.Parent = Workspace
	builtSlots[slot.id] = true
end

-- Build all regions that are already owned (on load / restart).
local function buildAllOwned()
	for _, id in ipairs(DataManager.GetOwnedLand()) do
		local slot = GameConfig.GetLandSlot(id)
		if slot then
			buildRegion(slot)
		end
	end
end

-- ── Buy land ───────────────────────────────────────────────────────────────
local function onBuyLand(player: Player, slotId: string)
	local slot = GameConfig.GetLandSlot(slotId)
	if not slot then
		notify(player, "That land is not available.", "Warning")
		return
	end
	-- Already owned (globally)?
	for _, owned in ipairs(DataManager.GetOwnedLand()) do
		if owned == slotId then
			notify(player, slot.label .. " is already part of the world.", "Info")
			return
		end
	end
	local data = DataManager.GetData(player)
	if not data then return end
	if data.coins < slot.price then
		notify(player, "Not enough coins to buy " .. slot.label .. ".", "Warning")
		return
	end
	data.coins -= slot.price
	DataManager.OwnLand(slotId)
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	buildRegion(slot)
	pushLandState()
	notify(nil, slot.label .. " has been added to the world!", "Success")
	notify(player, "Thank you! " .. slot.label .. " now belongs to the world.", "Success")
end

function LandManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()
	DataManager.LoadWorldLand()

	buildAllOwned()
	pushLandState()

	local buyEvent = RemoteManager.GetEvent("BuyLand")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuyLand)
	end

	print("[CoOp] LandManager: land expansion ready (" .. tostring(#DataManager.GetOwnedLand()) .. " regions built)")
end

local ok, e = pcall(LandManager.Init)
if not ok then
	warn("[CoOp] LandManager.Init threw: " .. tostring(e))
end
return LandManager
