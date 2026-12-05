--!strict
-- ServerScriptService/DeliveryCartManager.luau
-- The goofy spring-suspended delivery cart. Teammates load harvested crates
-- onto the cart bed, drive across the rainbow bridge to the Cloud Market
-- zone, and cash out for a Team Combo multiplied payout. Crates that fall
-- off never despawn — a proximity prompt lets anyone pick them back up.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))
local TeamSessionManager = require(script.Parent:WaitForChild("TeamSessionManager"))

local DeliveryCartManager = {}

export type CartCrate = {
	part: Part,
	crop: string,
	constraint: ElasticConstraint?,
	fallbackWeld: WeldConstraint?,
	attached: boolean,
	slotIndex: number,
}

local cartModel: Model?
local cartBody: Part?
local cartSeat: VehicleSeat?
local bedSlots: { Attachment } = {}
local occupiedSlots: { [number]: boolean } = {}
local cartCrates: { [Part]: CartCrate } = {}
local marketZone: Part?
local mixerGear: Part?
local mixerRotation = 0
local cashoutCooldown = 0
local lastCartState = { crates = -1, driverUserId = -1 }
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

local function withinDistance(player: Player, position: Vector3, maxDistance: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and (root.Position - position).Magnitude <= maxDistance
end

local function onMix(player: Player, productName: string)
	if not GameConfig.TreatProducts[productName] or not withinDistance(
		player,
		GameConfig.Delivery.mixerPosition,
		12
	) then
		return
	end
	local data = DataManager.GetData(player)
	if not data then return end
	local cropName: string?
	for name, count in pairs(data.crates) do
		if count > 0 and GameConfig.Crops[name] then
			cropName = name
			break
		end
	end
	if not cropName then
		notify(player, "Bring a harvested fruit crate to the Sky Juicer first.", "Info")
		return
	end
	local product = GameConfig.TreatProducts[productName]
	if not product then return end
	if not DataManager.ConvertCrate(player, cropName, productName) then return end
	DataManager.NotifyChanged(player)
	notify(player, product.displayName .. " ready for the cart! 2.5x delivery value.", "Success")
end

local function updateCartState()
	local driver: Player? = nil
	if cartSeat and cartSeat.Occupant then
		driver = Players:GetPlayerFromCharacter(cartSeat.Occupant.Parent)
	end
	local count = 0
	for _ in pairs(cartCrates) do
		count += 1
	end
	local driverUserId = if driver then driver.UserId else -1
	if driverUserId ~= lastCartState.driverUserId or count ~= lastCartState.crates then
		lastCartState = { crates = count, driverUserId = driverUserId }
		local event = RemoteManager.GetEvent("CartUpdated")
		if event then
			event:FireAllClients({
				crates = count,
				driverUserId = driverUserId,
				celebrate = false,
			})
		end
	end
end

local function ensureMarket()
	-- Destroy stale objects from .rbxlx before recreating
	for _, name in ipairs({
		"CloudMarketZone",
		"RainbowBridge",
		"CloudMarketPlatform",
		"CloudMarketArch",
		"MarketDecor",
	}) do
		local old = Workspace:FindFirstChild(name)
		if old then old:Destroy() end
	end

	local zone = Instance.new("Part")
	zone.Name = "CloudMarketZone"
	zone.Size = GameConfig.Delivery.marketZoneSize
	zone.Position = GameConfig.Delivery.marketZone
	zone.Anchored = true
	zone.CanCollide = false
	zone.Transparency = 1
	zone:SetAttribute("Zone", "CloudMarket")
	zone.Parent = Workspace
	marketZone = zone

	local bridge = Instance.new("Model")
	bridge.Name = "RainbowBridge"
	bridge.Parent = Workspace
	local deck = Instance.new("Part")
	deck.Name = "Deck"
	deck.Size = GameConfig.Delivery.bridgeSize
	deck.Position = GameConfig.Delivery.bridge
	deck.Material = Enum.Material.SmoothPlastic
	deck.Color = GameConfig.Visual.stone
	deck.Anchored = true
	deck.CanCollide = true
	deck.Parent = bridge
	-- Raised curb on both sides of the deck for a finished bridge look
	for _, side in ipairs({ -1, 1 }) do
		local curb = Instance.new("Part")
		curb.Name = "DeckCurb"
		curb.Size = Vector3.new(0.6, 0.8, GameConfig.Delivery.bridgeSize.Z)
		curb.Position = Vector3.new(
			GameConfig.Delivery.bridge.X + side * (GameConfig.Delivery.bridgeSize.X / 2 - 0.3),
			GameConfig.Delivery.bridge.Y + 0.4,
			GameConfig.Delivery.bridge.Z
		)
		curb.Material = Enum.Material.SmoothPlastic
		curb.Color = GameConfig.Visual.stoneDark
		curb.Anchored = true
		curb.CanCollide = true
		curb.Parent = bridge
	end
	local stripeWidth = GameConfig.Delivery.bridgeSize.X / #GameConfig.Visual.bridge
	for index, color in ipairs(GameConfig.Visual.bridge) do
		local stripe = Instance.new("Part")
		stripe.Name = "RainbowStripe" .. tostring(index)
		stripe.Size = Vector3.new(stripeWidth + 0.04, 0.12, GameConfig.Delivery.bridgeSize.Z - 1)
		stripe.Position = Vector3.new(
			GameConfig.Delivery.bridge.X - GameConfig.Delivery.bridgeSize.X / 2
				+ stripeWidth * (index - 0.5),
			GameConfig.Delivery.bridge.Y + 0.56,
			GameConfig.Delivery.bridge.Z
		)
		stripe.Material = Enum.Material.Neon
		stripe.Color = color
		stripe.Transparency = 0.15
		stripe.Anchored = true
		stripe.CanCollide = false
		stripe.Parent = bridge
	end
	-- Cloud guardrails (fluffy bumps along both sides)
	for _, side in ipairs({ -1, 1 }) do
		for segment = 1, 8 do
			local rail = Instance.new("Part")
			rail.Name = "CloudGuardrail"
			rail.Shape = Enum.PartType.Ball
			rail.Size = Vector3.new(5, 4, 7)
			rail.Position = Vector3.new(
				GameConfig.Delivery.bridge.X + side * (GameConfig.Delivery.bridgeSize.X / 2 + 1.5),
				GameConfig.World.islandTopY + 1.5,
				GameConfig.Delivery.bridge.Z - 23 + (segment - 1) * 6.5
			)
			rail.Material = Enum.Material.SmoothPlastic
			rail.Color = if segment % 2 == 0 then GameConfig.Visual.blush else GameConfig.Visual.cloud
			rail.Anchored = true
			rail.CanCollide = true
			rail.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.25, 0.75)
			rail.Parent = bridge
		end
	end
	local bouncePad = Instance.new("Part")
	bouncePad.Name = "CloudBouncePad"
	bouncePad.Size = Vector3.new(58, 4, 58)
	bouncePad.Position = Vector3.new(0, GameConfig.World.islandTopY - 26, GameConfig.Delivery.bridge.Z)
	bouncePad.Material = Enum.Material.SmoothPlastic
	bouncePad.Color = GameConfig.Visual.cloud
	bouncePad.Transparency = 0.06
	bouncePad.Anchored = true
	bouncePad.CanCollide = true
	bouncePad.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.25, 0.95)
	bouncePad.Parent = bridge
	local bounceCooldown: { [BasePart]: number } = {}
	local function bounce(target: BasePart)
		local now = os.clock()
		if (bounceCooldown[target] or 0) > now then return end
		bounceCooldown[target] = now + 0.75
		local velocity = target.AssemblyLinearVelocity
		target.AssemblyLinearVelocity = Vector3.new(velocity.X, math.max(velocity.Y, 52), velocity.Z)
	end
	bouncePad.Touched:Connect(function(hit: BasePart)
		if hit:GetAttribute("NoDespawn") == true then
			bounce(hit)
			return
		end
		local character = hit:FindFirstAncestorOfClass("Model")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if humanoid and root and root:IsA("BasePart") and root.AssemblyLinearVelocity.Y < 15 then
			bounce(root)
		end
	end)

	if not Workspace:FindFirstChild("CloudMarketPlatform") then
		local platform = Instance.new("Part")
		platform.Name = "CloudMarketPlatform"
		platform.Size = GameConfig.Delivery.marketZoneSize
		platform.Position = GameConfig.Delivery.marketPlatform
		platform.Material = Enum.Material.SmoothPlastic
		platform.Color = Color3.fromRGB(220, 230, 245)
		platform.Anchored = true
		platform.CanCollide = true
		platform.Parent = Workspace
	end

	if not Workspace:FindFirstChild("CloudMarketArch") then
		local arch = Instance.new("Model")
		arch.Name = "CloudMarketArch"
		local archColor = Color3.fromRGB(255, 180, 100)
		for _, x in ipairs({ -8, 8 }) do
			local pillar = Instance.new("Part")
			pillar.Name = if x < 0 then "LeftPillar" else "RightPillar"
			pillar.Size = Vector3.new(2, 8, 2)
			pillar.Position = Vector3.new(x, GameConfig.World.islandTopY + 4, GameConfig.Delivery.marketZone.Z)
			pillar.Material = Enum.Material.SmoothPlastic
			pillar.Color = archColor
			pillar.Anchored = true
			pillar.CanCollide = true
			pillar.Parent = arch
			-- Pillar capital
			local cap = Instance.new("Part")
			cap.Name = "PillarCap"
			cap.Size = Vector3.new(2.4, 0.4, 2.4)
			cap.Position = Vector3.new(x, GameConfig.World.islandTopY + 8.2, GameConfig.Delivery.marketZone.Z)
			cap.Material = Enum.Material.SmoothPlastic
			cap.Color = GameConfig.Visual.woodDark
			cap.Anchored = true
			cap.CanCollide = true
			cap.Parent = arch
		end
		local header = Instance.new("Part")
		header.Name = "Header"
		header.Size = Vector3.new(18, 2, 2)
		header.Position = Vector3.new(0, GameConfig.World.islandTopY + 9, GameConfig.Delivery.marketZone.Z)
		header.Material = Enum.Material.SmoothPlastic
		header.Color = archColor
		header.Anchored = true
		header.CanCollide = true
		header.Parent = arch
		local signGui = Instance.new("SurfaceGui")
		signGui.Face = Enum.NormalId.Front
		signGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		signGui.PixelsPerStud = 40
		signGui.Parent = header
		local sign = Instance.new("TextLabel")
		sign.Size = UDim2.fromScale(1, 1)
		sign.BackgroundColor3 = GameConfig.Visual.wood
		sign.Text = "CLOUD MARKET  ·  TEAM DELIVERY"
		sign.TextColor3 = GameConfig.Visual.gold
		sign.Font = Enum.Font.GothamBold
		sign.TextScaled = true
		sign.Parent = signGui
		arch.Parent = Workspace
	end
	local marketDecor = Instance.new("Folder")
	marketDecor.Name = "MarketDecor"
	marketDecor.Parent = Workspace
	-- Golden dropoff pad
	local dropPad = Instance.new("Part")
	dropPad.Name = "GoldenDropoffPad"
	dropPad.Shape = Enum.PartType.Cylinder
	dropPad.Size = Vector3.new(0.5, 22, 22)
	dropPad.CFrame = CFrame.new(
		GameConfig.Delivery.marketZone.X,
		GameConfig.World.islandTopY + 0.25,
		GameConfig.Delivery.marketZone.Z
	) * CFrame.Angles(0, 0, math.rad(90))
	dropPad.Material = Enum.Material.Neon
	dropPad.Color = GameConfig.Visual.gold
	dropPad.Transparency = 0.3
	dropPad.Anchored = true
	dropPad.CanCollide = false
	dropPad.Parent = marketDecor

	-- Market stalls (two side stalls with roofs)
	for _, stall in ipairs({
		{ x = -12, color = GameConfig.Visual.blush },
		{ x = 12, color = GameConfig.Visual.bridge[3] },
	}) do
		local stallModel = Instance.new("Model")
		stallModel.Name = "MarketStall"
		local zBase = GameConfig.Delivery.marketZone.Z
		-- Stall counter
		local counter = Instance.new("Part")
		counter.Name = "Counter"
		counter.Size = Vector3.new(6, 2, 2)
		counter.Position = Vector3.new(stall.x, GameConfig.World.islandTopY + 1, zBase - 6)
		counter.Material = Enum.Material.SmoothPlastic
		counter.Color = GameConfig.Visual.wood
		counter.Anchored = true
		counter.CanCollide = true
		counter.Parent = stallModel
		-- Stall roof
		local roof = Instance.new("Part")
		roof.Name = "Roof"
		roof.Size = Vector3.new(7, 0.5, 3)
		roof.Position = Vector3.new(stall.x, GameConfig.World.islandTopY + 3.2, zBase - 6)
		roof.Material = Enum.Material.SmoothPlastic
		roof.Color = stall.color
		roof.Anchored = true
		roof.CanCollide = false
		roof.Parent = stallModel
		-- Stall sign
		local ssign = Instance.new("Part")
		ssign.Name = "StallSign"
		ssign.Size = Vector3.new(4, 2, 0.3)
		ssign.Position = Vector3.new(stall.x, GameConfig.World.islandTopY + 4.5, zBase - 6)
		ssign.Material = Enum.Material.SmoothPlastic
		ssign.Color = GameConfig.Visual.cream
		ssign.Anchored = true
		ssign.CanCollide = false
		ssign.Parent = stallModel
		local sGui = Instance.new("SurfaceGui")
		sGui.Face = Enum.NormalId.Front
		sGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sGui.PixelsPerStud = 40
		sGui.Parent = ssign
		local sText = Instance.new("TextLabel")
		sText.Size = UDim2.fromScale(1, 1)
		sText.BackgroundTransparency = 1
		sText.Text = "FRESH DELIVERY"
		sText.TextColor3 = GameConfig.Visual.wood
		sText.Font = Enum.Font.GothamBold
		sText.TextScaled = true
		sText.Parent = sGui
		stallModel.Parent = marketDecor
	end

	-- Lanterns on poles (string lights feel)
	for _, pos in ipairs({
		Vector3.new(-6, 0, GameConfig.Delivery.marketZone.Z - 8),
		Vector3.new(0, 0, GameConfig.Delivery.marketZone.Z - 9),
		Vector3.new(6, 0, GameConfig.Delivery.marketZone.Z - 8),
		Vector3.new(-6, 0, GameConfig.Delivery.marketZone.Z + 8),
		Vector3.new(0, 0, GameConfig.Delivery.marketZone.Z + 9),
		Vector3.new(6, 0, GameConfig.Delivery.marketZone.Z + 8),
	}) do
		local pole = Instance.new("Part")
		pole.Name = "LanternPole"
		pole.Size = Vector3.new(0.4, 5, 0.4)
		pole.Position = Vector3.new(pos.X, GameConfig.World.islandTopY + 2.5, pos.Z)
		pole.Material = Enum.Material.Metal
		pole.Color = GameConfig.Visual.metalDark
		pole.Anchored = true
		pole.CanCollide = false
		pole.Parent = marketDecor
		local lantern = Instance.new("Part")
		lantern.Name = "Lantern"
		lantern.Shape = Enum.PartType.Ball
		lantern.Size = Vector3.new(1.2, 1.2, 1.2)
		lantern.Position = Vector3.new(pos.X, GameConfig.World.islandTopY + 5.5, pos.Z)
		lantern.Material = Enum.Material.Neon
		lantern.Color = GameConfig.Visual.gold
		lantern.Transparency = 0.2
		lantern.Anchored = true
		lantern.CanCollide = false
		lantern.Parent = marketDecor
	end

	-- Confetti cannons
	for _, x in ipairs({ -15, 15 }) do
		local cannon = Instance.new("Part")
		cannon.Name = "ConfettiCannon"
		cannon.Size = Vector3.new(2, 4, 2)
		cannon.Position = Vector3.new(x, GameConfig.World.islandTopY + 2, GameConfig.Delivery.marketZone.Z - 8)
		cannon.Material = Enum.Material.SmoothPlastic
		cannon.Color = GameConfig.Visual.blush
		cannon.Anchored = true
		cannon.CanCollide = false
		cannon.Parent = marketDecor
	end
end

local function ensureMixer()
	local existing = Workspace:FindFirstChild("SkyJuicer")
	if existing then existing:Destroy() end
	local mixer = Instance.new("Model")
	mixer.Name = "SkyJuicer"

	local function part(
		name: string,
		size: Vector3,
		position: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		local item = Instance.new("Part")
		item.Name = name
		item.Size = size
		item.Position = position
		item.Color = color
		item.Material = material
		item.Anchored = true
		item.CanCollide = true
		if shape then item.Shape = shape end
		item.Parent = mixer
		return item
	end

	local center = GameConfig.Delivery.mixerPosition
	-- Metal base platform
	part(
		"BasePlatform",
		Vector3.new(12, 1, 10),
		center + Vector3.new(0, -0.5, 0),
		GameConfig.Visual.metalDark,
		Enum.Material.Metal,
		nil
	)
	-- Wooden deck on top of base
	part(
		"WoodDeck",
		Vector3.new(10, 0.6, 8),
		center + Vector3.new(0, 0.05, 0),
		GameConfig.Visual.wood,
		Enum.Material.SmoothPlastic,
		nil
	)
	-- Main juicer body (cylindrical column)
	local body = part(
		"JuicerBody",
		Vector3.new(4, 5, 4),
		center + Vector3.new(0, 3, 0),
		GameConfig.Visual.metal,
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)
	-- Glass bowl (transparent juicing chamber)
	local glass = part(
		"JuicerBowl",
		Vector3.new(5, 4, 5),
		center + Vector3.new(0, 3.5, 0),
		GameConfig.Visual.glass,
		Enum.Material.Glass,
		Enum.PartType.Cylinder
	)
	glass.Transparency = 0.3
	glass.CanCollide = false
	-- Neon glow tube inside
	part(
		"GlowTube",
		Vector3.new(1, 4, 1),
		center + Vector3.new(0, 3.5, 0),
		GameConfig.Visual.bridge[4],
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	).CanCollide = false
	-- Lid / cap on top
	part(
		"Lid",
		Vector3.new(5.2, 0.5, 5.2),
		center + Vector3.new(0, 5.75, 0),
		GameConfig.Visual.metalDark,
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)
	-- Spinning gear on the front face
	local gear = part(
		"SpinningGear",
		Vector3.new(3, 0.6, 3),
		center + Vector3.new(0, 2, 2.6),
		GameConfig.Visual.gold,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	gear.CanCollide = false
	mixerGear = gear

	-- Spout / chute on the front
	part(
		"Spout",
		Vector3.new(2, 1.2, 2),
		center + Vector3.new(0, 2.5, 2.7),
		GameConfig.Visual.metalDark,
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)

	-- Sign post
	local sign = part(
		"MixerSign",
		Vector3.new(12, 2, 0.5),
		center + Vector3.new(0, 7, 0),
		GameConfig.Visual.wood,
		Enum.Material.SmoothPlastic,
		nil
	)
	local signGui = Instance.new("SurfaceGui")
	signGui.Face = Enum.NormalId.Front
	signGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	signGui.PixelsPerStud = 40
	signGui.Parent = sign
	local signText = Instance.new("TextLabel")
	signText.Size = UDim2.fromScale(1, 1)
	signText.BackgroundTransparency = 1
	signText.Text = "SKY JUICER  ·  2.5x VALUE"
	signText.TextColor3 = GameConfig.Visual.gold
	signText.Font = Enum.Font.GothamBold
	signText.TextScaled = true
	signText.Parent = signGui

	-- Two product buttons with clear labels
	for index, productName in ipairs({ "SkyJam", "StarCake" }) do
		local x = if index == 1 then -4 else 4
		local button = part(
			productName .. "Button",
			Vector3.new(2.5, 1.2, 2.5),
			center + Vector3.new(x, 1.2, 0),
			if index == 1 then GameConfig.Visual.gold else GameConfig.Visual.blush,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder
		)
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = productName .. "Prompt"
		prompt.ActionText = if index == 1 then "Make Sky Jam" else "Bake Star Cake"
		prompt.ObjectText = "Sky Juicer"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = button
		prompt.Triggered:Connect(function(player: Player)
			onMix(player, productName)
		end)
	end
	mixer.Parent = Workspace
end

local function addWheel(body: Part, offsetX: number, offsetZ: number, spin: boolean)
	local wheel = Instance.new("Part")
	wheel.Name = "Wheel"
	wheel.Shape = Enum.PartType.Cylinder
	wheel.Size = Vector3.new(1.8, 0.6, 1.8)
	wheel.CFrame = body.CFrame * CFrame.new(offsetX, -1.4, offsetZ)
		* CFrame.Angles(math.rad(90), 0, 0)
	wheel.Material = Enum.Material.Metal
	wheel.Color = GameConfig.Visual.metalDark
	wheel.CanCollide = false
	wheel.Anchored = false
	wheel.Parent = cartModel

	-- Hub cap for a finished wheel look
	local hub = Instance.new("Part")
	hub.Name = "Hub"
	hub.Shape = Enum.PartType.Cylinder
	hub.Size = Vector3.new(1.0, 0.62, 1.0)
	hub.CFrame = wheel.CFrame
	hub.Material = Enum.Material.Metal
	hub.Color = GameConfig.Visual.gold
	hub.CanCollide = false
	hub.Anchored = false
	hub.Parent = cartModel

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = wheel
	weld.Parent = body
	local hubWeld = Instance.new("WeldConstraint")
	hubWeld.Part0 = wheel
	hubWeld.Part1 = hub
	hubWeld.Parent = wheel
end

local function ensureCart()
	local existing = Workspace:FindFirstChild("DeliveryCart")
	if existing then existing:Destroy() end
	bedSlots = {}
	occupiedSlots = {}
	cartCrates = {}

	cartModel = Instance.new("Model")
	cartModel.Name = "DeliveryCart"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(6, 2, 10)
	body.CFrame = CFrame.new(GameConfig.Delivery.cartSpawn) * CFrame.Angles(0, math.pi, 0)
	body.Material = Enum.Material.SmoothPlastic
	body.Color = Color3.fromRGB(150, 100, 55)
	body.CanCollide = true
	body.Anchored = false
	body.Parent = cartModel
	cartBody = body

	-- Wooden bed floor (raised, with plank lines via a second part)
	local bed = Instance.new("Part")
	bed.Name = "Bed"
	bed.Size = Vector3.new(5.6, 0.3, 9.6)
	bed.CFrame = body.CFrame * CFrame.new(0, 1.15, 0)
	bed.Material = Enum.Material.SmoothPlastic
	bed.Color = GameConfig.Visual.woodDark
	bed.CanCollide = false
	bed.Anchored = false
	bed.Parent = cartModel
	local bedWeld = Instance.new("WeldConstraint")
	bedWeld.Part0 = body
	bedWeld.Part1 = bed
	bedWeld.Parent = body

	-- Canopy (striped fabric roof) for a real cart feel
	local canopy = Instance.new("Part")
	canopy.Name = "Canopy"
	canopy.Size = Vector3.new(6.4, 0.3, 8.8)
	canopy.CFrame = body.CFrame * CFrame.new(0, 2.4, 0)
	canopy.Material = Enum.Material.SmoothPlastic
	canopy.Color = GameConfig.Visual.blush
	canopy.Transparency = 0.15
	canopy.CanCollide = false
	canopy.Anchored = false
	canopy.Parent = cartModel
	local canopyWeld = Instance.new("WeldConstraint")
	canopyWeld.Part0 = body
	canopyWeld.Part1 = canopy
	canopyWeld.Parent = body

	-- Canopy support poles
	for _, pole in ipairs({
		Vector3.new(-2.6, 0, -3.8), Vector3.new(2.6, 0, -3.8),
		Vector3.new(-2.6, 0, 3.8), Vector3.new(2.6, 0, 3.8),
	}) do
		local polePart = Instance.new("Part")
		polePart.Name = "Pole"
		polePart.Size = Vector3.new(0.3, 1.5, 0.3)
		polePart.CFrame = body.CFrame * CFrame.new(pole.X, 1.75, pole.Z)
		polePart.Material = Enum.Material.Metal
		polePart.Color = GameConfig.Visual.metal
		polePart.CanCollide = false
		polePart.Anchored = false
		polePart.Parent = cartModel
		local poleWeld = Instance.new("WeldConstraint")
		poleWeld.Part0 = body
		poleWeld.Part1 = polePart
		poleWeld.Parent = body
	end

	local seat = Instance.new("VehicleSeat")
	seat.Name = "Seat"
	seat.Size = Vector3.new(1.5, 1, 1.5)
	seat.CFrame = body.CFrame * CFrame.new(0, 1.5, -2.5)
	seat.CanCollide = false
	seat.Parent = cartModel
	cartSeat = seat

	local seatWeld = Instance.new("WeldConstraint")
	seatWeld.Part0 = body
	seatWeld.Part1 = seat
	seatWeld.Parent = body

	local slotPositions = {
		Vector3.new(-1.25, 1.2, -2.7),
		Vector3.new(1.25, 1.2, -2.7),
		Vector3.new(-1.25, 1.2, 0),
		Vector3.new(1.25, 1.2, 0),
		Vector3.new(-1.25, 1.2, 2.7),
		Vector3.new(1.25, 1.2, 2.7),
	}
	for index, position in ipairs(slotPositions) do
		local attachment = Instance.new("Attachment")
		attachment.Name = "BedSlot" .. tostring(index)
		attachment.CFrame = CFrame.new(position)
		attachment.Parent = body
		table.insert(bedSlots, attachment)

		local marker = Instance.new("Part")
		marker.Name = "CrateSlot" .. tostring(index)
		marker.Size = Vector3.new(2.2, 0.12, 2.2)
		marker.CFrame = body.CFrame * CFrame.new(position.X, 1.04, position.Z)
		marker.Material = Enum.Material.Neon
		marker.Color = GameConfig.Visual.gold
		marker.Transparency = 0.5
		marker.Anchored = false
		marker.CanCollide = false
		marker.Massless = true
		marker.Parent = cartModel
		local markerWeld = Instance.new("WeldConstraint")
		markerWeld.Part0 = body
		markerWeld.Part1 = marker
		markerWeld.Parent = marker
	end

	addWheel(body, -2.5, 3.5, true)
	addWheel(body, 2.5, 3.5, true)
	addWheel(body, -2.5, -3.5, true)
	addWheel(body, 2.5, -3.5, true)

	cartModel.PrimaryPart = body
	cartModel.Parent = Workspace
	body:SetNetworkOwner(nil)
end

local function spawnCartCrate(crateName: string): boolean
	if not cartBody or not cartModel or #bedSlots == 0 then
		return false
	end
	local cropName = GameConfig.GetCrateCropName(crateName)
	if not cropName then return false end
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return false
	end
	local slotIndex: number? = nil
	for index = 1, #bedSlots do
		if not occupiedSlots[index] then
			slotIndex = index
			break
		end
	end
	if not slotIndex then return false end

	local productName = GameConfig.GetTreatProduct(crateName)
	local crateColor = crop.color
	if productName == "SkyJam" then
		crateColor = GameConfig.Visual.gold
	elseif productName == "StarCake" then
		crateColor = GameConfig.Visual.blush
	end
	local part = Instance.new("Part")
	part.Name = "CartCrate_" .. crateName
	part.Size = Vector3.new(2.5, 2.5, 2.5)
	part.CFrame = bedSlots[slotIndex].WorldCFrame * CFrame.new(0, 1.3, 0)
	part.Material = Enum.Material.SmoothPlastic
	part.Color = GameConfig.Visual.woodDark
	part.CanCollide = true
	part.Anchored = false
	part:SetAttribute("CartCrate", crateName)
	part:SetAttribute("NoDespawn", true)

	-- Wooden crate body (visual box, follows the physics crate)
	local crateBody = Instance.new("Part")
	crateBody.Name = "CrateBody"
	crateBody.Size = Vector3.new(2.5, 2.5, 2.5)
	crateBody.CFrame = CFrame.new(0, 0, 0)
	crateBody.Material = Enum.Material.SmoothPlastic
	crateBody.Color = GameConfig.Visual.woodDark
	crateBody.CanCollide = false
	crateBody.Anchored = true
	crateBody.Massless = true
	crateBody.Parent = part

	-- Colored fruit crate insert (visible through the open top)
	local crateInsert = Instance.new("Part")
	crateInsert.Name = "CrateInsert"
	crateInsert.Size = Vector3.new(2.1, 2.1, 2.1)
	crateInsert.CFrame = CFrame.new(0, 0, 0)
	crateInsert.Material = Enum.Material.SmoothPlastic
	crateInsert.Color = crateColor
	crateInsert.CanCollide = false
	crateInsert.Anchored = true
	crateInsert.Massless = true
	crateInsert.Parent = part

	local attachment = Instance.new("Attachment")
	attachment.CFrame = CFrame.new(0, -1.3, 0)
	attachment.Parent = part
	part.Parent = Workspace

	local constraint: ElasticConstraint? = nil
	local fallbackWeld: WeldConstraint? = nil
	local attached = false
	local ok, springResult = pcall(function()
		local spring = Instance.new("ElasticConstraint")
		spring.Attachment0 = bedSlots[slotIndex]
		spring.Attachment1 = attachment
		spring.Stiffness = 0.55
		spring.Damping = 0.2
		spring.Visible = false
		spring.Parent = cartModel
		return spring
	end)
	if ok then
		constraint = springResult :: ElasticConstraint
		attached = true
	else
		local weldOk, weldResult = pcall(function()
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = cartBody
			weld.Part1 = part
			weld.Parent = cartModel
			return weld
		end)
		if weldOk then
			fallbackWeld = weldResult :: WeldConstraint
			attached = true
		else
			warn("[CoOp] DeliveryCartManager: crate attachment failed: " .. tostring(weldResult))
		end
	end
	if not attached then
		part:Destroy()
		return false
	end
	occupiedSlots[slotIndex] = true
	cartCrates[part] = {
		part = part,
		crop = crateName,
		constraint = constraint,
		fallbackWeld = fallbackWeld,
		attached = attached,
		slotIndex = slotIndex,
	}
	updateCartState()
	return true
end

local function onLoadCart(player: Player)
	if not cartBody then
		return
	end
	local count = 0
	for _ in pairs(cartCrates) do
		count += 1
	end
	if count >= GameConfig.Delivery.cartCapacity then
		notify(player, "The cart is full — cash out at the Cloud Market first.", "Warning")
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	local cropName: string?
	for name, crateCount in pairs(data.crates) do
		if crateCount > 0 then
			cropName = name
			break
		end
	end
	if not cropName then
		notify(player, "No crates to load. Harvest crops and pick up the glowing pickups first.", "Info")
		return
	end
	if not DataManager.RemoveCrate(player, cropName) then
		return
	end
	if not spawnCartCrate(cropName) then
		DataManager.AddCrate(player, cropName)
		notify(player, "The cart could not load that crate. It is still in your inventory.", "Warning")
		return
	end
	TeamSessionManager.BumpCombo(player, "load")
	DataManager.NotifyChanged(player)
end

local function ensureLoadPrompt()
	if not cartBody then
		return
	end
	local existingPrompt = cartBody:FindFirstChild("LoadPrompt")
	local prompt: ProximityPrompt
	if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
		prompt = existingPrompt
	else
		if existingPrompt then
			existingPrompt:Destroy()
		end
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "LoadPrompt"
		prompt.Parent = cartBody
	end
	prompt.ActionText = "Load Crate"
	prompt.ObjectText = "cart bed"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	if prompt:GetAttribute("LoadHandlerConnected") ~= true then
		prompt:SetAttribute("LoadHandlerConnected", true)
		prompt.Triggered:Connect(onLoadCart)
	end
end

local function onPickupGroundCrate(player: Player, part: Part)
	if not part.Parent or part:GetAttribute("Collected") == true then
		return
	end
	local crateName = part:GetAttribute("CartCrate")
	if type(crateName) ~= "string" or not GameConfig.GetCrateCropName(crateName) then
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	part:SetAttribute("Collected", true)
	DataManager.AddCrate(player, crateName)
	DataManager.NotifyChanged(player)
	notify(player, "Crate recovered!", "Success")
	part:Destroy()
end

local function ensurePickupPrompt(part: Part)
	if part:FindFirstChild("PickupPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = "Pick up crate"
	prompt.ObjectText = "crate"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.Parent = part
	prompt.Triggered:Connect(function(player: Player)
		onPickupGroundCrate(player, part)
	end)
end

local function detachCrate(part: Part)
	local crate = cartCrates[part]
	if not crate then
		return
	end
	if crate.constraint then
		pcall(function()
			crate.constraint:Destroy()
		end)
	end
	if crate.fallbackWeld then
		crate.fallbackWeld:Destroy()
	end
	occupiedSlots[crate.slotIndex] = nil
	crate.constraint = nil
	crate.fallbackWeld = nil
	cartCrates[part] = nil
	part:SetAttribute("Dropped", true)
	ensurePickupPrompt(part)
	updateCartState()
end

local function spawnFireworks()
	if not marketZone then
		return
	end
	for _ = 1, 7 do
		task.spawn(function()
			local part = Instance.new("Part")
			part.Size = Vector3.new(1, 1, 1)
			part.Position = marketZone.Position
				+ Vector3.new(math.random(-16, 16), math.random(6, 22), math.random(-16, 16))
			part.Anchored = true
			part.CanCollide = false
			local emitter = Instance.new("ParticleEmitter")
			emitter.Rate = 60
			emitter.Lifetime = NumberRange.new(1.2, 2.2)
			emitter.Speed = NumberRange.new(4, 12)
			emitter.Size = NumberSequence.new(0.2, 0.7)
			-- Rainbow multi-color burst for a vibrant celebration
			emitter.Color = ColorSequence.new(table.unpack(GameConfig.Visual.bridge))
			emitter.Transparency = NumberSequence.new(0, 1)
			emitter.Shape = Enum.ParticleEmitterShape.Sphere
			emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
			emitter.Parent = part
			part.Parent = Workspace
			task.wait(2.8)
			emitter:Destroy()
			part:Destroy()
		end)
	end
end

local function cashout()
	local count = 0
	local baseTotal = 0
	for _, crate in pairs(cartCrates) do
		local cropName = GameConfig.GetCrateCropName(crate.crop)
		local crop = if cropName then GameConfig.Crops[cropName] else nil
		if crop then
			baseTotal += crop.sellValue
				* GameConfig.Economy.deliveryBonusMultiplier
				* GameConfig.GetCrateValueMultiplier(crate.crop)
		end
		count += 1
	end
	if count == 0 then
		return
	end

	-- VIP Golden Cart: generous social purchase — the whole team benefits
	local vipActive = false
	for _, player in ipairs(Players:GetPlayers()) do
		if DataManager.GetPassFlag(player, "VIPGoldenCart") then
			vipActive = true
			break
		end
	end
	if vipActive then
		baseTotal = math.floor(baseTotal * GameConfig.Delivery.vipGoldenCartMultiplier)
	end

	local combo = TeamSessionManager.GetMultiplier()
	local total = math.floor(baseTotal * combo)
	local recipients: { Player } = {}
	for _, player in ipairs(TeamSessionManager.GetOnlinePlayers()) do
		if DataManager.GetData(player) then
			table.insert(recipients, player)
		end
	end
	if #recipients == 0 then
		return
	end
	cashoutCooldown = GameConfig.Delivery.cashoutCooldownSeconds
	local share = math.floor(total / math.max(1, #recipients))
	local remainder = total - share * #recipients
	for index, player in ipairs(recipients) do
		DataManager.AddCoins(player, share + if index == 1 then remainder else 0)
		DataManager.NotifyChanged(player)
	end

	for part in pairs(cartCrates) do
		part:Destroy()
	end
	cartCrates = {}
	occupiedSlots = {}
	if cartModel and cartModel.Parent and cartBody and cartBody.Parent then
		cartModel:PivotTo(
			CFrame.new(GameConfig.Delivery.cartSpawn) * CFrame.Angles(0, math.pi, 0)
		)
		cartBody.AssemblyLinearVelocity = Vector3.zero
		cartBody.AssemblyAngularVelocity = Vector3.zero
	end
	updateCartState()
	spawnFireworks()
	task.spawn(function()
		for _, player in ipairs(recipients) do
			DataManager.SavePlayer(player)
		end
	end)

	local event = RemoteManager.GetEvent("CartUpdated")
	if event then
		event:FireAllClients({
			crates = 0,
			driverUserId = lastCartState.driverUserId,
			celebrate = true,
			total = total,
		})
	end
	notify(nil, "Cloud Market payout: +" .. tostring(total) .. " team coins!", "Success")
end

local function onHeartbeat(dt: number)
	mixerRotation += dt * 1.5
	if mixerGear and mixerGear.Parent then
		mixerGear.CFrame = CFrame.new(mixerGear.Position) * CFrame.Angles(0, mixerRotation, 0)
	end
	if cashoutCooldown > 0 then
		cashoutCooldown -= dt
	end
	if not cartBody then
		return
	end

	if cartSeat then
		local throttle = cartSeat.ThrottleFloat
		local forward = Vector3.new(cartBody.CFrame.LookVector.X, 0, cartBody.CFrame.LookVector.Z)
		local velocity = cartBody.AssemblyLinearVelocity
		if forward.Magnitude > 0 then
			forward = forward.Unit
		end
		cartBody.AssemblyLinearVelocity = Vector3.new(
			forward.X * throttle * GameConfig.Delivery.cartDriveSpeed,
			velocity.Y,
			forward.Z * throttle * GameConfig.Delivery.cartDriveSpeed
		)
		cartBody.AssemblyAngularVelocity = Vector3.new(
			0,
			cartSeat.SteerFloat * GameConfig.Delivery.cartTurnSpeed,
			0
		)
	end

	for part in pairs(cartCrates) do
		if not part.Parent then
			local crate = cartCrates[part]
			if crate then occupiedSlots[crate.slotIndex] = nil end
			cartCrates[part] = nil
		else
			local position = part.Position
			local center = cartBody.Position
			local distance = (position - center).Magnitude
			if distance > GameConfig.Delivery.cartCrateMaxDistance
				or position.Y < center.Y - GameConfig.Delivery.cartCrateDropYOffset
			then
				detachCrate(part)
			end
		end
	end

	if marketZone and cashoutCooldown <= 0 and next(cartCrates) then
		local dx = cartBody.Position.X - marketZone.Position.X
		local dz = cartBody.Position.Z - marketZone.Position.Z
		if math.abs(dx) <= marketZone.Size.X / 2 and math.abs(dz) <= marketZone.Size.Z / 2 then
			cashout()
		end
	end

	updateCartState()
end

function DeliveryCartManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()
	TeamSessionManager.Init()

	ensureMarket()
	ensureMixer()
	ensureCart()
	ensureLoadPrompt()

	RunService.Heartbeat:Connect(onHeartbeat)
end

local ok, e = pcall(DeliveryCartManager.Init)
if not ok then
	warn("[CoOp] DeliveryCartManager.Init threw: " .. tostring(e))
else
	print("[CoOp] DeliveryCartManager: boot complete")
end
return DeliveryCartManager
