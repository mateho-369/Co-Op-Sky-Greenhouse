--!strict
-- ServerScriptService/WorldManager.server.luau
-- Growtopia-style shared world room. Builds the World Lobby (a gathering
-- room where players meet), a bridge to the farm island, the World Store
-- (which hosts both the item shop and the Weather Shop), and Trade Posts
-- where players initiate player-to-player trades. Fires OpenWorldStore /
-- OpenTradeUI proximity prompts so the client opens the right UI.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))

local WorldManager = {}

local lobbyPart: Part?
local worldStorePrompt: ProximityPrompt?
local weatherShopPrompt: ProximityPrompt?
local tradePrompts: { ProximityPrompt } = {}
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

-- Helper to build a decorative part (mirrors FarmManager.buildDecorPart style)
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

local function addSign(parent: Part, text: string, color: Color3, textColor: Color3, pixelsPerStud: number)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.Parent = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = color
	label.BackgroundTransparency = 0
	label.Text = text
	label.TextColor3 = textColor
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = gui
end

local function buildLobby()
	local old = Workspace:FindFirstChild("WorldLobby")
	if old then old:Destroy() end
	local lobby = Instance.new("Model")
	lobby.Name = "WorldLobby"

	local cfg = GameConfig.World
	local topY = cfg.lobbyTopY

	-- Lobby platform (grass-topped floating floor)
	local platform = Instance.new("Part")
	platform.Name = "LobbyPlatform"
	platform.Size = cfg.lobbySize
	platform.Position = cfg.lobbyCenter
	platform.Material = Enum.Material.SmoothPlastic
	platform.Color = GameConfig.Visual.grass
	platform.Anchored = true
	platform.CanCollide = true
	platform.Parent = lobby
	lobbyPart = platform

	-- Stone border ring around the lobby
	local halfX = cfg.lobbySize.X / 2
	local halfZ = cfg.lobbySize.Z / 2
	for index = 1, 40 do
		local angle = (index - 1) * (math.pi * 2 / 40)
		local radius = math.min(halfX, halfZ) - 2
		local x = math.cos(angle) * radius
		local z = math.sin(angle) * radius
		decorPart(lobby, "LobbyStone" .. tostring(index),
			Vector3.new(3, 1.4, 3),
			CFrame.new(cfg.lobbyCenter.X + x, topY + 0.7, cfg.lobbyCenter.Z + z),
			if index % 3 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone,
			Enum.Material.SmoothPlastic, true)
	end

	-- A path from the bridge to the lobby center
	for index = 1, 5 do
		decorPart(lobby, "LobbyPath" .. tostring(index),
			Vector3.new(4, 0.3, 4),
			CFrame.new(cfg.lobbyCenter.X, topY + 0.15, cfg.lobbyCenter.Z - 20 + index * 8),
			if index % 2 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone,
			Enum.Material.SmoothPlastic, true)
	end

	-- Stone underlay beneath the lobby platform for depth
	local underlay = Instance.new("Part")
	underlay.Name = "LobbyUnderlay"
	underlay.Size = Vector3.new(cfg.lobbySize.X + 2, 2, cfg.lobbySize.Z + 2)
	underlay.Position = Vector3.new(cfg.lobbyCenter.X, topY - 3, cfg.lobbyCenter.Z)
	underlay.Material = Enum.Material.SmoothPlastic
	underlay.Color = GameConfig.Visual.stoneDark
	underlay.Anchored = true
	underlay.CanCollide = false
	underlay.Transparency = 0.2
	underlay.Parent = lobby

	-- Decorative trees and bushes in the lobby for a lived-in room feel
	for _, treePos in ipairs({
		Vector3.new(-32, 0, -110), Vector3.new(32, 0, -110),
		Vector3.new(-32, 0, -120), Vector3.new(32, 0, -120),
		Vector3.new(-20, 0, -128), Vector3.new(20, 0, -128),
	}) do
		local tx = cfg.lobbyCenter.X + treePos.X
		local tz = cfg.lobbyCenter.Z + treePos.Z
		decorPart(lobby, "LobbyTreeTrunk", Vector3.new(1.5, 7, 1.5),
			CFrame.new(tx, topY + 3.5, tz),
			GameConfig.Visual.bark, Enum.Material.Wood, true, Enum.PartType.Cylinder)
		-- two-layer canopy
		for _, off in ipairs({ Vector3.new(0, 4.5, 0), Vector3.new(2.2, 4, 0.5), Vector3.new(-2.2, 4, 0.5), Vector3.new(0.5, 4, 2.2), Vector3.new(-0.5, 4, -2.2) }) do
			decorPart(lobby, "LobbyCanopy", Vector3.new(3.2, 3.2, 3.2),
				CFrame.new(tx + off.X, topY + 5.5 + off.Y, tz + off.Z),
				if math.random() < 0.5 then GameConfig.Visual.leaf else GameConfig.Visual.leafDark,
				Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
		end
		for _, off in ipairs({ Vector3.new(0, 7, 0), Vector3.new(1.6, 6.5, 0), Vector3.new(-1.6, 6.5, 0) }) do
			decorPart(lobby, "LobbyCanopyTop", Vector3.new(2.4, 2.4, 2.4),
				CFrame.new(tx + off.X, topY + 7.5 + off.Y, tz + off.Z),
				GameConfig.Visual.leaf, Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
		end
	end

	-- Bushes around the lobby edges for greenery
	for index, pos in ipairs({
		Vector3.new(-30, 0, -96), Vector3.new(30, 0, -96),
		Vector3.new(-34, 0, -110), Vector3.new(34, 0, -110),
		Vector3.new(-30, 0, -124), Vector3.new(30, 0, -124),
		Vector3.new(-20, 0, -92), Vector3.new(20, 0, -92),
	}) do
		for _, off in ipairs({ Vector3.new(0, 0, 0), Vector3.new(1.4, 0, 0.3) }) do
			decorPart(lobby, "LobbyBush" .. tostring(index), Vector3.new(2.2, 1.7, 2.2),
				CFrame.new(cfg.lobbyCenter.X + pos.X + off.X, topY + 0.85 + off.Y, cfg.lobbyCenter.Z + pos.Z + off.Z),
				GameConfig.Visual.leaf, Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
		end
	end

	-- Flower beds along the lobby center for color (a lot of little things)
	local flowerColors = {
		GameConfig.Visual.flowerPink, GameConfig.Visual.flowerYellow,
		GameConfig.Visual.flowerBlue, GameConfig.Visual.flowerWhite,
		GameConfig.Visual.blush, GameConfig.Visual.gold,
	}
	for index = 1, 24 do
		local fx = math.random(-30, 30)
		local fz = math.random(-120, -96)
		decorPart(lobby, "LobbyFlower" .. tostring(index), Vector3.new(0.6, 0.6, 0.6),
			CFrame.new(cfg.lobbyCenter.X + fx, topY + 0.4, cfg.lobbyCenter.Z + fz),
			flowerColors[math.random(1, #flowerColors)], Enum.Material.Neon, false, Enum.PartType.Ball)
	end

	-- Lanterns along the lobby for warm ambient light (with real PointLights)
	for index, pos in ipairs({
		Vector3.new(-18, 0, -100), Vector3.new(18, 0, -100),
		Vector3.new(-18, 0, -110), Vector3.new(18, 0, -110),
		Vector3.new(-18, 0, -120), Vector3.new(18, 0, -120),
		Vector3.new(0, 0, -118),
	}) do
		decorPart(lobby, "LobbyPost" .. tostring(index), Vector3.new(0.3, 3, 0.3),
			CFrame.new(cfg.lobbyCenter.X + pos.X, topY + 1.5, cfg.lobbyCenter.Z + pos.Z),
			GameConfig.Visual.woodDark, Enum.Material.SmoothPlastic, true, Enum.PartType.Cylinder)
		local lantern = decorPart(lobby, "LobbyLantern" .. tostring(index), Vector3.new(1.1, 1.1, 1.1),
			CFrame.new(cfg.lobbyCenter.X + pos.X, topY + 3.2, cfg.lobbyCenter.Z + pos.Z),
			GameConfig.Visual.gold, Enum.Material.Neon, false, Enum.PartType.Ball)
		-- warm glow light so the lanterns actually illuminate the lobby
		local lanternLight = Instance.new("PointLight")
		lanternLight.Brightness = 3
		lanternLight.Range = 12
		lanternLight.Color = Color3.fromRGB(255, 190, 110)
		lanternLight.Shadows = true
		lanternLight.Parent = lantern
	end

	-- Cloud supports under the lobby (layered multi-puff)
	for index, pos in ipairs({
		Vector3.new(-30, 0, -110), Vector3.new(30, 0, -110),
		Vector3.new(-30, 0, -120), Vector3.new(30, 0, -120), Vector3.new(0, 0, -130),
	}) do
		local baseColor = if index % 2 == 0 then GameConfig.Visual.blush else GameConfig.Visual.cloud
		local px = cfg.lobbyCenter.X + pos.X
		local pz = cfg.lobbyCenter.Z + pos.Z
		for _, off in ipairs({ Vector3.new(0, 0, 0), Vector3.new(10, 1, 2), Vector3.new(-10, 1, -2) }) do
			decorPart(lobby, "LobbyCloud" .. tostring(index), Vector3.new(18, 9, 14),
				CFrame.new(px + off.X, topY - 8 + off.Y, pz + off.Z),
				baseColor, Enum.Material.SmoothPlastic, false, Enum.PartType.Ball)
		end
	end
	lobbyPart = platform
	lobby.Parent = Workspace
end

local function buildBridge()
	local old = Workspace:FindFirstChild("LobbyBridge")
	if old then old:Destroy() end
	local bridge = Instance.new("Model")
	bridge.Name = "LobbyBridge"
	local cfg = GameConfig.World
	local deck = Instance.new("Part")
	deck.Name = "Deck"
	deck.Size = cfg.lobbyBridgeSize
	deck.Position = cfg.lobbyBridge
	deck.Material = Enum.Material.SmoothPlastic
	deck.Color = GameConfig.Visual.stone
	deck.Anchored = true
	deck.CanCollide = true
	deck.Parent = bridge
	-- Rainbow stripes on the bridge (matches the farm bridge aesthetic)
	local stripeWidth = cfg.lobbyBridgeSize.X / #GameConfig.Visual.bridge
	for index, color in ipairs(GameConfig.Visual.bridge) do
		local stripe = Instance.new("Part")
		stripe.Name = "Stripe" .. tostring(index)
		stripe.Size = Vector3.new(stripeWidth + 0.04, 0.1, cfg.lobbyBridgeSize.Z - 1)
		stripe.Position = Vector3.new(
			cfg.lobbyBridge.X - cfg.lobbyBridgeSize.X / 2 + stripeWidth * (index - 0.5),
			cfg.lobbyBridge.Y + 0.55,
			cfg.lobbyBridge.Z
		)
		stripe.Material = Enum.Material.Neon
		stripe.Color = color
		stripe.Transparency = 0.15
		stripe.Anchored = true
		stripe.CanCollide = false
		stripe.Parent = bridge
	end
	bridge.Parent = Workspace
end

local function buildWorldStore()
	local old = Workspace:FindFirstChild("WorldStoreBuilding")
	if old then old:Destroy() end
	local store = Instance.new("Model")
	store.Name = "WorldStoreBuilding"
	local cfg = GameConfig.World
	local wood = GameConfig.Visual.wood
	local woodDark = GameConfig.Visual.woodDark

	local storeCenter = cfg.worldStore

	-- Stone base
	decorPart(store, "Base", Vector3.new(18, 1, 12), storeCenter + Vector3.new(0, 0.5, 0),
		GameConfig.Visual.stone, Enum.Material.SmoothPlastic, true)
	-- Counter
	local counter = decorPart(store, "Counter", Vector3.new(14, 1, 5), storeCenter + Vector3.new(0, 1.5, 0),
		wood, Enum.Material.SmoothPlastic, true)
	-- Counter top
	decorPart(store, "CounterTop", Vector3.new(14.4, 0.3, 5.4), storeCenter + Vector3.new(0, 2.15, 0),
		woodDark, Enum.Material.SmoothPlastic, true)
	-- Back + side panels
	decorPart(store, "BackPanel", Vector3.new(14, 4, 0.4), storeCenter + Vector3.new(0, 3.5, -2.3),
		wood, Enum.Material.SmoothPlastic, true)
	for _, x in ipairs({ -6.7, 6.7 }) do
		decorPart(store, "SidePanel", Vector3.new(0.4, 4, 12), storeCenter + Vector3.new(x, 3.5, 0),
			wood, Enum.Material.SmoothPlastic, true)
	end
	-- Awning poles + roof
	for _, x in ipairs({ -6.5, 6.5 }) do
		decorPart(store, "Post", Vector3.new(0.7, 5, 0.7), storeCenter + Vector3.new(x, 3.5, 0),
			woodDark, Enum.Material.SmoothPlastic, true, Enum.PartType.Cylinder)
	end
	local awning = decorPart(store, "Awning", Vector3.new(16, 0.6, 10), storeCenter + Vector3.new(0, 6, 0),
		GameConfig.Visual.gold, Enum.Material.Neon, false)
	-- A roof peak above the awning for a proper building silhouette
	decorPart(store, "Roof", Vector3.new(16, 0.6, 4), storeCenter + Vector3.new(0, 7.5, -1),
		GameConfig.Visual.woodDark, Enum.Material.SmoothPlastic, false)
	-- Warm sign light
	local signLight = Instance.new("PointLight")
	signLight.Brightness = 4
	signLight.Range = 10
	signLight.Color = Color3.fromRGB(255, 200, 120)
	signLight.Shadows = true
	signLight.Parent = awning
	-- Sign board
	local sign = decorPart(store, "Sign", Vector3.new(14, 2.5, 0.5), storeCenter + Vector3.new(0, 8, 2.6),
		wood, Enum.Material.SmoothPlastic, false)
	addSign(sign, "🌍 WORLD STORE", woodDark, GameConfig.Visual.gold, 45)
	-- Display crates
	for index, color in ipairs(GameConfig.Visual.bridge) do
		decorPart(store, "DisplayCrate" .. tostring(index), Vector3.new(1.2, 1, 1.2),
			storeCenter + Vector3.new(-4.5 + (index - 1) * 1.8, 2.5, -1.6),
			color, Enum.Material.SmoothPlastic, false)
	end

	-- World Store prompt (opens the full world store UI)
	worldStorePrompt = Instance.new("ProximityPrompt")
	worldStorePrompt.Name = "WorldStorePrompt"
	worldStorePrompt.ActionText = "Visit World Store"
	worldStorePrompt.ObjectText = "World Store"
	worldStorePrompt.HoldDuration = 0
	worldStorePrompt.MaxActivationDistance = 12
	worldStorePrompt.RequiresLineOfSight = false
	worldStorePrompt.Parent = counter
	worldStorePrompt.Triggered:Connect(function(player: Player)
		local event = RemoteManager.GetEvent("OpenWorldStore")
		if event then event:FireClient(player, "store") end
	end)

	-- Weather Shop prompt (same building, opens the weather shop tab)
	local weatherCounter = decorPart(store, "WeatherCounter", Vector3.new(8, 1, 4), cfg.weatherShop + Vector3.new(0, 1.5, 0),
		GameConfig.Visual.wood, Enum.Material.SmoothPlastic, true)
	local weatherSign = decorPart(store, "WeatherSign", Vector3.new(8, 2, 0.4), cfg.weatherShop + Vector3.new(0, 4, 2.2),
		GameConfig.Visual.blush, Enum.Material.SmoothPlastic, false)
	addSign(weatherSign, "🌦 WEATHER SHOP", woodDark, GameConfig.Visual.cream, 45)
	weatherShopPrompt = Instance.new("ProximityPrompt")
	weatherShopPrompt.Name = "WeatherShopPrompt"
	weatherShopPrompt.ActionText = "Open Weather Shop"
	weatherShopPrompt.ObjectText = "Weather Shop"
	weatherShopPrompt.HoldDuration = 0
	weatherShopPrompt.MaxActivationDistance = 12
	weatherShopPrompt.RequiresLineOfSight = false
	weatherShopPrompt.Parent = weatherCounter
	weatherShopPrompt.Triggered:Connect(function(player: Player)
		local event = RemoteManager.GetEvent("OpenWorldStore")
		if event then event:FireClient(player, "weather") end
	end)

	store.Parent = Workspace
end

local function buildTradePosts()
	local old = Workspace:FindFirstChild("TradePosts")
	if old then old:Destroy() end
	local folder = Instance.new("Folder")
	folder.Name = "TradePosts"
	tradePrompts = {}

	for index, pos in ipairs({ GameConfig.World.tradePost1, GameConfig.World.tradePost2 }) do
		local post = Instance.new("Model")
		post.Name = "TradePost" .. tostring(index)
		-- Post base
		local base = decorPart(post, "Base", Vector3.new(8, 1, 8), pos + Vector3.new(0, 0.5, 0),
			GameConfig.Visual.stone, Enum.Material.SmoothPlastic, true)
		-- Two trade pillars (a pair of players stand on either side)
		for _, side in ipairs({ -1, 1 }) do
			local pillar = decorPart(post, "Pillar", Vector3.new(2, 3, 2), pos + Vector3.new(side * 2.5, 2, 0),
				GameConfig.Visual.wood, Enum.Material.SmoothPlastic, true)
			decorPart(post, "PillarTop", Vector3.new(2.4, 0.3, 2.4), pos + Vector3.new(side * 2.5, 3.65, 0),
				GameConfig.Visual.woodDark, Enum.Material.SmoothPlastic, true)
		end
		-- Canopy roof over the trade pillars
		local roof = decorPart(post, "Roof", Vector3.new(10, 0.5, 4), pos + Vector3.new(0, 4.2, 0),
			if index == 1 then GameConfig.Visual.blush else GameConfig.Visual.bridge[5],
			Enum.Material.SmoothPlastic, false)
		-- Warm lantern light hanging from the canopy
		local lantern = decorPart(post, "Lantern", Vector3.new(1, 1, 1), pos + Vector3.new(0, 3.4, 0),
			GameConfig.Visual.gold, Enum.Material.Neon, false, Enum.PartType.Ball)
		local light = Instance.new("PointLight")
		light.Brightness = 3.5
		light.Range = 10
		light.Color = Color3.fromRGB(255, 190, 110)
		light.Shadows = true
		light.Parent = lantern
		-- Sign
		local sign = decorPart(post, "Sign", Vector3.new(6, 1.6, 0.4), pos + Vector3.new(0, 5, 2.2),
			GameConfig.Visual.cream, Enum.Material.SmoothPlastic, false)
		addSign(sign, "🤝 TRADE POST", GameConfig.Visual.wood, GameConfig.Visual.woodDark, 45)

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TradePrompt"
		prompt.ActionText = "Trade"
		prompt.ObjectText = "Trade Post"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = base
		prompt.Triggered:Connect(function(player: Player)
			local event = RemoteManager.GetEvent("OpenTradeUI")
			if event then event:FireClient(player) end
		end)
		table.insert(tradePrompts, prompt)
		post.Parent = folder
	end
	folder.Parent = Workspace
end

function WorldManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()

	buildLobby()
	buildBridge()
	buildWorldStore()
	buildTradePosts()

	print("[CoOp] WorldManager: lobby + world store + trade posts built")
end

function WorldManager.GetLobbySpawn(): Vector3
	return GameConfig.World.lobbySpawn
end

local ok, e = pcall(WorldManager.Init)
if not ok then
	warn("[CoOp] WorldManager.Init threw: " .. tostring(e))
end
return WorldManager
