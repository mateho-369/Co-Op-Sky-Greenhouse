--!strict
-- ServerScriptService/SeedShopManager.luau
-- Global seed shop: restocks every 180 seconds with guaranteed common seeds
-- and random rare seeds, broadcasts the live stock + next restock time via
-- ReplicatedStorage.Remotes.ShopRestocked, and validates one-tap seed
-- purchases.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))

local SeedShopManager = {}

local stock: { [string]: number } = {}
local nextRestockAt = 0
local initialized = false
local shopTimerLabel: TextLabel? = nil
local timerAccumulator = 0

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

local function copyStock(): { [string]: number }
	local copy: { [string]: number } = {}
	for name, count in pairs(stock) do
		copy[name] = count
	end
	return copy
end

local function broadcast()
	local event = RemoteManager.GetEvent("ShopRestocked")
	if event then
		event:FireAllClients({
			stock = copyStock(),
			nextRestockAt = nextRestockAt,
		})
	end
end

local function createPart(
	parent: Instance,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = position
	part.Material = Enum.Material.SmoothPlastic
	part.Color = color
	part.Anchored = true
	part.CanCollide = true
	part.Parent = parent
	return part
end

local function addSurfaceSign(parent: Part, text: string, facingRight: boolean): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 45
	gui.Parent = parent
	local label = Instance.new("TextLabel")
	label.Name = "SignText"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = GameConfig.Visual.wood
	label.BackgroundTransparency = 0
	label.Text = text
	label.TextColor3 = GameConfig.Visual.cream
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = gui
	parent.CFrame = parent.CFrame * CFrame.Angles(0, math.rad(if facingRight then -90 else 90), 0)
	return label
end

local function buildStand(
	parent: Instance,
	name: string,
	center: Vector3,
	title: string,
	promptText: string,
	shopKind: string,
	colors: { Color3 }
): TextLabel?
	local wood = GameConfig.Visual.wood
	local woodDark = GameConfig.Visual.woodDark
	-- Stone base platform
	createPart(parent, name .. "Base", Vector3.new(12, 1, 8), center + Vector3.new(0, 0.5, 0), GameConfig.Visual.stone)
	-- Wooden counter (front section)
	local counter = createPart(parent, name .. "Counter", Vector3.new(10, 1, 4), center + Vector3.new(0, 1.5, 0), wood)
	-- Counter top (lighter wood)
	createPart(parent, name .. "CounterTop", Vector3.new(10.4, 0.3, 4.4), center + Vector3.new(0, 2.15, 0), woodDark)
	-- Back panel (a wall behind the counter for a real stall feel)
	createPart(parent, name .. "BackPanel", Vector3.new(10, 4, 0.4), center + Vector3.new(0, 3.5, -1.8), wood)
	-- Side panels
	for _, x in ipairs({ -4.7, 4.7 }) do
		createPart(parent, name .. "SidePanel", Vector3.new(0.4, 4, 8), center + Vector3.new(x, 3.5, 0), wood)
	end
	-- Awning support poles
	for _, x in ipairs({ -4.5, 4.5 }) do
		createPart(parent, name .. "Post", Vector3.new(0.7, 5, 0.7), center + Vector3.new(x, 3.5, 0), woodDark)
	end
	-- Awning roof
	createPart(parent, name .. "Awning", Vector3.new(12, 0.6, 6), center + Vector3.new(0, 6, 0), GameConfig.Visual.blush)
	for index, color in ipairs(colors) do
		local stripe = createPart(
			parent,
			name .. "AwningStripe" .. tostring(index),
			Vector3.new(12 / #colors, 0.62, 6),
			center + Vector3.new(-6 + (index - 0.5) * (12 / #colors), 6, 0),
			color
		)
		stripe.CanCollide = false
	end
	-- Sign board
	local sign = createPart(parent, name .. "Sign", Vector3.new(10, 2.5, 0.5), center + Vector3.new(0, 8, 0), wood)
	local signLabel = addSurfaceSign(sign, title, center.X < 0)
	-- Display crates on the counter (more of them, with a top surface)
	for index, color in ipairs(colors) do
		local crate = createPart(
			parent,
			name .. "DisplayCrate" .. tostring(index),
			Vector3.new(1.4, 1.1, 1.4),
			center + Vector3.new(-3.3 + (index - 1) * 2.2, 2.55, -1.1),
			color
		)
		crate.CanCollide = false
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenPrompt"
	prompt.ActionText = promptText
	prompt.ObjectText = title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	prompt.Triggered:Connect(function(player: Player)
		local event = RemoteManager.GetEvent("OpenShop")
		if event then event:FireClient(player, shopKind) end
	end)
	return if shopKind == "Seeds" then signLabel else nil
end

local function ensureStalls()
	local existing = Workspace:FindFirstChild("ServiceStands")
	if existing then existing:Destroy() end
	local stands = Instance.new("Folder")
	stands.Name = "ServiceStands"
	stands.Parent = Workspace
	shopTimerLabel = buildStand(
		stands,
		"SeedStall",
		GameConfig.World.seedStall,
		"SEED SHOP\nRestocks in 03:00",
		"Browse seeds",
		"Seeds",
		{ Color3.fromRGB(255, 111, 145), Color3.fromRGB(255, 229, 120), Color3.fromRGB(110, 231, 135) }
	)
	buildStand(
		stands,
		"UpgradeStand",
		GameConfig.World.upgradeStand,
		"TOOL UPGRADES\nCopper · Gold · Rainbow",
		"View upgrades",
		"Upgrades",
		{ Color3.fromRGB(205, 215, 230), Color3.fromRGB(255, 215, 110), Color3.fromRGB(170, 145, 255) }
	)
end

local function restock()
	stock = {}
	for _, cropName in ipairs(GameConfig.CommonCrops) do
		stock[cropName] = GameConfig.Shop.commonStockPerRestock
	end
	for _, cropName in ipairs(GameConfig.UncommonCrops) do
		stock[cropName] = GameConfig.Shop.uncommonStockPerRestock
	end
	for _, cropName in ipairs(GameConfig.RareCrops) do
		if math.random() < GameConfig.Shop.rareStockChance then
			stock[cropName] = math.random(1, GameConfig.Shop.rareStockMax)
		end
	end
	for _, cropName in ipairs(GameConfig.EpicCrops) do
		if math.random() < GameConfig.Shop.epicStockChance then
			stock[cropName] = math.random(1, GameConfig.Shop.epicStockMax)
		end
	end
	for _, cropName in ipairs(GameConfig.LegendaryCrops) do
		if math.random() < GameConfig.Shop.legendaryStockChance then
			stock[cropName] = math.random(1, GameConfig.Shop.legendaryStockMax)
		end
	end
	nextRestockAt = Workspace:GetServerTimeNow() + GameConfig.Shop.restockIntervalSeconds
	if shopTimerLabel then
		shopTimerLabel.Text = "SEED SHOP\nRestocks in 03:00"
	end
	broadcast()
end

local function onBuySeed(player: Player, cropName: string)
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return
	end
	if (stock[cropName] or 0) <= 0 then
		notify(player, cropName .. " is sold out. Wait for the next restock.", "Warning")
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	if data.coins < crop.seedCost then
		notify(player, "Not enough coins for " .. cropName .. " seeds.", "Warning")
		return
	end
	data.coins -= crop.seedCost
	DataManager.AddSeed(player, cropName, 1)
	DataManager.SetUnlockedSeed(player, cropName, true)
	stock[cropName] = (stock[cropName] or 0) - 1
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	broadcast()
end

function SeedShopManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()

	ensureStalls()
	restock()
	-- late joiners need the current stock, not just the startup broadcast
	Players.PlayerAdded:Connect(function(_: Player)
		broadcast()
	end)

	local buyEvent = RemoteManager.GetEvent("BuySeed")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuySeed)
	end

	RunService.Heartbeat:Connect(function(dt: number)
		timerAccumulator += dt
		if timerAccumulator >= 1 then
			timerAccumulator = 0
			if shopTimerLabel then
				local remaining = math.max(0, math.ceil(nextRestockAt - Workspace:GetServerTimeNow()))
				shopTimerLabel.Text = string.format("SEED SHOP\nRestocks in %02d:%02d", math.floor(remaining / 60), remaining % 60)
			end
		end
		if Workspace:GetServerTimeNow() >= nextRestockAt then
			restock()
		end
	end)
end

local ok, e = pcall(SeedShopManager.Init)
if not ok then
	warn("[CoOp] SeedShopManager.Init threw: " .. tostring(e))
end
return SeedShopManager
