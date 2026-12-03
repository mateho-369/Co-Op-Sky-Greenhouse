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
	attached: boolean,
}

local cartModel: Model?
local cartBody: Part?
local cartSeat: VehicleSeat?
local bedAttachment: Attachment?
local cartCrates: { [Part]: CartCrate } = {}
local marketZone: Part?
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

local function updateCartState()
	local driver: Player? = if cartSeat then cartSeat.Occupant else nil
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
	local existingZone = Workspace:FindFirstChild("CloudMarketZone")
	if existingZone and existingZone:IsA("Part") then
		marketZone = existingZone
	else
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
	end

	if not Workspace:FindFirstChild("RainbowBridge") then
		local bridge = Instance.new("Part")
		bridge.Name = "RainbowBridge"
		bridge.Size = GameConfig.Delivery.bridgeSize
		bridge.Position = GameConfig.Delivery.bridge
		bridge.Material = Enum.Material.Concrete
		bridge.Color = Color3.fromRGB(255, 130, 180)
		bridge.Anchored = true
		bridge.CanCollide = true
		bridge.Parent = Workspace
	end

	if not Workspace:FindFirstChild("CloudMarketArch") then
		local arch = Instance.new("Part")
		arch.Name = "CloudMarketArch"
		arch.Size = Vector3.new(14, 8, 2)
		arch.Position = Vector3.new(0, 8, GameConfig.Delivery.marketZone.Z)
		arch.Material = Enum.Material.Wood
		arch.Color = Color3.fromRGB(255, 200, 120)
		arch.Anchored = true
		arch.CanCollide = true
		arch.Parent = Workspace
	end
end

local function addWheel(body: Part, bodyAttachment: Attachment, offsetX: number, offsetZ: number)
	local wheel = Instance.new("Part")
	wheel.Name = "Wheel"
	wheel.Size = Vector3.new(1.6, 1.6, 0.6)
	wheel.Position = body.Position + Vector3.new(offsetX, -1.4, offsetZ)
	wheel.Material = Enum.Material.Metal
	wheel.Color = Color3.fromRGB(60, 60, 70)
	wheel.CanCollide = true
	wheel.Anchored = false
	wheel.Parent = cartModel

	local wheelAttachment = Instance.new("Attachment")
	wheelAttachment.Parent = wheel

	local align = Instance.new("AlignOrientation")
	align.Attachment = wheelAttachment
	align.RefAttachment = bodyAttachment
	align.Parent = body

	-- optional bouncy spring suspension (goofy physics comedy); the cart
	-- still drives fine if this fails
	pcall(function()
		local spring = Instance.new("ElasticConstraint")
		spring.Attachment0 = bodyAttachment
		spring.Attachment1 = wheelAttachment
		spring.Stiffness = 0.35
		spring.Damping = 0.25
		spring.Visible = false
		spring.Parent = cartModel
	end)
end

local function ensureCart()
	local existing = Workspace:FindFirstChild("DeliveryCart")
	if existing and existing:IsA("Model") then
		cartModel = existing
		cartBody = existing:FindFirstChild("Body") :: Part?
		cartSeat = existing:FindFirstChild("Seat") :: VehicleSeat?
		bedAttachment = existing:FindFirstChild("BedAttachment") :: Attachment?
		return
	end

	cartModel = Instance.new("Model")
	cartModel.Name = "DeliveryCart"

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(6, 2, 10)
	body.Position = GameConfig.Delivery.cartSpawn
	body.Material = Enum.Material.Wood
	body.Color = Color3.fromRGB(160, 110, 60)
	body.CanCollide = true
	body.Anchored = false
	body.Parent = cartModel
	cartBody = body

	local seat = Instance.new("VehicleSeat")
	seat.Name = "Seat"
	seat.Size = Vector3.new(1.5, 1, 1.5)
	seat.CFrame = body.CFrame * CFrame.new(0, 1.5, -2.5)
	seat.Parent = cartModel
	cartSeat = seat

	bedAttachment = Instance.new("Attachment")
	bedAttachment.Name = "BedAttachment"
	bedAttachment.CFrame = body.CFrame * CFrame.new(0, 1.5, 2)
	bedAttachment.Parent = body

	addWheel(body, bedAttachment, -2.5, 3.5)
	addWheel(body, bedAttachment, 2.5, 3.5)
	addWheel(body, bedAttachment, -2.5, -3.5)
	addWheel(body, bedAttachment, 2.5, -3.5)

	cartModel.Parent = Workspace
end

local function spawnCartCrate(cropName: string)
	if not cartBody or not cartModel or not bedAttachment then
		return
	end
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return
	end
	local part = Instance.new("Part")
	part.Name = "CartCrate_" .. cropName
	part.Size = Vector3.new(2.5, 2.5, 2.5)
	part.Position = cartBody.Position + Vector3.new(0, 3, 0)
	part.Material = Enum.Material.Neon
	part.Color = crop.color
	part.CanCollide = true
	part.Anchored = false
	part:SetAttribute("CartCrate", cropName)
	part:SetAttribute("NoDespawn", true)

	local attachment = Instance.new("Attachment")
	attachment.Parent = part

	local constraint: ElasticConstraint? = nil
	local attached = false
	local ok = pcall(function()
		local spring = Instance.new("ElasticConstraint")
		spring.Attachment0 = bedAttachment
		spring.Attachment1 = attachment
		spring.Stiffness = 0.55
		spring.Damping = 0.2
		spring.Visible = false
		spring.Parent = cartModel
		constraint = spring
		attached = true
	end)
	if not ok or not attached then
		-- fallback: the crate follows the cart and cannot fall off
		part.Parent = cartBody
		attached = true
	else
		part.Parent = Workspace
	end
	cartCrates[part] = { part = part, crop = cropName, constraint = constraint, attached = attached }
	updateCartState()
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
	spawnCartCrate(cropName)
end

local function ensureLoadPrompt()
	if not cartBody or cartBody:FindFirstChild("LoadPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LoadPrompt"
	prompt.ActionText = "Load Crate"
	prompt.ObjectText = "cart bed"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.Parent = cartBody
	prompt.Triggered:Connect(function(player: Player)
		onLoadCart(player)
	end)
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

local function onPickupGroundCrate(player: Player, part: Part)
	local cropName = part:GetAttribute("CartCrate")
	if type(cropName) ~= "string" then
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	DataManager.AddCrate(player, cropName)
	notify(player, "Crate recovered!", "Success")
	part:Destroy()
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
	crate.constraint = nil
	cartCrates[part] = nil
	part:SetAttribute("Dropped", true)
	ensurePickupPrompt(part)
	updateCartState()
end

local function spawnFireworks()
	if not marketZone then
		return
	end
	for _ = 1, 5 do
		task.spawn(function()
			local part = Instance.new("Part")
			part.Size = Vector3.new(1, 1, 1)
			part.Position = marketZone.Position
				+ Vector3.new(math.random(-16, 16), math.random(6, 22), math.random(-16, 16))
			part.Anchored = true
			part.CanCollide = false
			local emitter = Instance.new("ParticleEmitter")
			emitter.Rate = 40
			emitter.Lifetime = NumberSequence.new(1, 2)
			emitter.Speed = NumberSequence.new(4, 10)
			emitter.Size = NumberSequence.new(0.2, 0.6)
			emitter.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120))
			emitter.Transparency = NumberSequence.new(0, 1)
			emitter.Parent = part
			part.Parent = Workspace
			task.wait(2.5)
			emitter:Destroy()
			part:Destroy()
		end)
	end
end

local function cashout()
	local count = 0
	local baseTotal = 0
	for _, crate in pairs(cartCrates) do
		local crop = GameConfig.Crops[crate.crop]
		if crop then
			baseTotal += crop.sellValue * GameConfig.Economy.deliveryBonusMultiplier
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
	local online = TeamSessionManager.GetOnlinePlayers()
	local share = math.floor(total / math.max(1, #online))
	for _, player in ipairs(online) do
		DataManager.AddCoins(player, share)
	end

	for part in pairs(cartCrates) do
		part:Destroy()
	end
	cartCrates = {}
	cashoutCooldown = GameConfig.Delivery.cashoutCooldownSeconds
	updateCartState()
	spawnFireworks()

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
	if cashoutCooldown > 0 then
		cashoutCooldown -= dt
	end
	if not cartBody then
		return
	end

	for part in pairs(cartCrates) do
		if not part.Parent then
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
	ensureCart()
	ensureLoadPrompt()

	RunService.Heartbeat:Connect(onHeartbeat)
end

local ok, e = pcall(DeliveryCartManager.Init)
if not ok then
	warn("[CoOp] DeliveryCartManager.Init threw: " .. tostring(e))
end
return DeliveryCartManager
