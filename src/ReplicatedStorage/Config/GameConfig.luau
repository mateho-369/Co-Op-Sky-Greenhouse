--!strict
-- ReplicatedStorage/Config/GameConfig.luau
-- Co-Op Sky Greenhouse — central tunables.
-- Every system (farming, shop, cart, weather, monetization) reads from this
-- single table so the whole game can be rebalanced without touching logic.

local GameConfig = {}

export type MutationMultipliers = { [string]: number }

export type CropData = {
	name: string,
	seedCost: number, -- coins to buy one seed of this crop
	growTime: number, -- seconds from plant to mature (10..90)
	sellValue: number, -- base coins awarded when harvested
	color: Color3, -- base color used by client-side visuals
	mutation: MutationMultipliers,
}

export type ToolTier = {
	name: string,
	cost: number,
}

export type ToolData = {
	name: string,
	tiers: { ToolTier },
}

export type PassEntry = {
	name: string,
	description: string,
	productId: number, -- set in Studio; 0 = not configured
}

export type ProductEntry = {
	name: string,
	description: string,
	productId: number,
	coins: number?,
}

export type TreatProduct = {
	displayName: string,
	valueMultiplier: number,
}

-- Mutation sell-value multipliers (Normal 1x, Golden 3x, Galaxy 5x).
local mutationMultipliers: MutationMultipliers = {
	normal = 1,
	golden = 3,
	galaxy = 5,
}
GameConfig.Mutation = mutationMultipliers

-- Shared world anchor: the y of the island's walking surface. Every part of
-- the sky-island assembly (island, plots, cart, bridge, market, spawn) is
-- built relative to this so the play area clearly floats above the default
-- Studio Baseplate instead of being buried inside it.
GameConfig.World = {
	islandTopY = 50,
	islandSize = 140,
	seedStall = Vector3.new(22, 50.5, 0),
	upgradeStand = Vector3.new(-22, 50.5, 0),
	-- World Lobby: a shared gathering room (Growtopia-style) where players
	-- meet, access the World Store, Weather Shop, and Trade Posts.
	-- The island spans Z from -70 to +70; the lobby sits north of it (Z < -70).
	lobbyTopY = 50,
	lobbyCenter = Vector3.new(0, 48, -110),
	lobbySize = Vector3.new(80, 6, 56),
	-- Bridge connecting the lobby to the farm island (shared world room).
	lobbyBridge = Vector3.new(0, 50, -90),
	lobbyBridgeSize = Vector3.new(14, 1, 44),
	-- World Store building position (in the lobby, west side).
	worldStore = Vector3.new(-26, 51, -108),
	-- Weather Shop is part of the World Store (same building, separate prompt).
	weatherShop = Vector3.new(-26, 51, -100),
	-- Trade Posts: where players initiate trades (east side of the lobby).
	tradePost1 = Vector3.new(22, 51, -104),
	tradePost2 = Vector3.new(22, 51, -116),
	-- Spawn in the lobby (so players gather in the shared room first).
	lobbySpawn = Vector3.new(0, 52, -92),
}

GameConfig.Visual = {
	-- ── Core surface palette (premium, cohesive, warm-cool balanced) ────────
	grass = Color3.fromRGB(96, 200, 110),       -- rich living green
	grassDark = Color3.fromRGB(70, 168, 88),     -- deeper grass variation
	soil = Color3.fromRGB(198, 150, 104),        -- warm rich earth
	soilDark = Color3.fromRGB(138, 96, 60),
	wood = Color3.fromRGB(148, 96, 50),          -- warm aged wood
	woodDark = Color3.fromRGB(96, 58, 32),
	cream = Color3.fromRGB(255, 250, 238),       -- warm off-white
	cloud = Color3.fromRGB(250, 252, 255),       -- soft cloud white
	blush = Color3.fromRGB(250, 224, 240),       -- gentle pink
	gold = Color3.fromRGB(255, 206, 84),         -- rich warm gold
	-- ── Glass / greenhouse ────────────────────────────────────────────────
	glass = Color3.fromRGB(168, 228, 252),       -- icy translucent glass
	glassTint = Color3.fromRGB(140, 208, 244),
	-- ── Stone / path ───────────────────────────────────────────────────────
	stone = Color3.fromRGB(206, 200, 188),       -- warm soft stone
	stoneDark = Color3.fromRGB(148, 142, 128),
	-- ── Nature decor ───────────────────────────────────────────────────────
	leaf = Color3.fromRGB(64, 178, 96),          -- vibrant leaf
	leafDark = Color3.fromRGB(42, 120, 62),
	bark = Color3.fromRGB(108, 72, 46),
	flowerPink = Color3.fromRGB(255, 130, 170),
	flowerYellow = Color3.fromRGB(255, 220, 96),
	flowerWhite = Color3.fromRGB(255, 255, 255),
	flowerBlue = Color3.fromRGB(120, 190, 255),
	-- ── Metal / mechanical ─────────────────────────────────────────────────
	metal = Color3.fromRGB(128, 132, 140),
	metalDark = Color3.fromRGB(74, 78, 86),
	copper = Color3.fromRGB(204, 130, 74),
	-- ── Water / sky accents ────────────────────────────────────────────────
	water = Color3.fromRGB(90, 170, 230),
	-- Rainbow bridge stripes (7 colors, vivid)
	bridge = {
		Color3.fromRGB(255, 104, 138),
		Color3.fromRGB(255, 168, 96),
		Color3.fromRGB(255, 228, 110),
		Color3.fromRGB(104, 228, 130),
		Color3.fromRGB(104, 208, 255),
		Color3.fromRGB(132, 150, 255),
		Color3.fromRGB(200, 140, 255),
	},
	-- ── Lighting (atmospheric golden midday) ───────────────────────────────
	lighting = {
		brightness = 2.9,
		ambient = Color3.fromRGB(170, 182, 210),
		outdoorAmbient = Color3.fromRGB(150, 166, 198),
		colorShiftTop = Color3.fromRGB(255, 236, 200),
		colorShiftBottom = Color3.fromRGB(255, 248, 235),
		sunBrightness = 1.6,
		sunColor = Color3.fromRGB(255, 238, 208),
		fillBrightness = 0.7,
		bloomIntensity = 0.35,
		atmosphereDensity = 0.16,
		atmosphereColor = Color3.fromRGB(200, 224, 255),
	},
	-- ── Sky gradient (deep, atmospheric) ───────────────────────────────────
	sky = {
		top = Color3.fromRGB(96, 168, 255),
		bottom = Color3.fromRGB(210, 234, 255),
	},
}

local function makeCrop(
	name: string,
	seedCost: number,
	growTime: number,
	sellValue: number,
	r: number,
	g: number,
	b: number
): CropData
	return {
		name = name,
		seedCost = seedCost,
		growTime = growTime,
		sellValue = sellValue,
		color = Color3.fromRGB(r, g, b),
		mutation = {
			normal = GameConfig.Mutation.normal,
			golden = GameConfig.Mutation.golden,
			galaxy = GameConfig.Mutation.galaxy,
		},
	}
end

-- 20 crops, ordered from common to legendary. More items = more things to
-- plant, harvest, mutate, sell, and trade. Every system (shop, plant, grow,
-- harvest, mutation, cart, crate, data) keys off the crop name, so new
-- crops are picked up automatically with no data-loss risk.
local crops: { [string]: CropData } = {
	-- ── Common ──────────────────────────────────────────────────────────────
	Sunberry = makeCrop("Sunberry", 10, 15, 40, 255, 215, 0),
	Glowmelon = makeCrop("Glowmelon", 20, 25, 90, 120, 255, 140),
	Cloudpuff = makeCrop("Cloudpuff", 25, 30, 110, 200, 180, 255),
	Honeydew = makeCrop("Honeydew", 35, 40, 160, 180, 255, 170),
	-- ── Uncommon ─────────────────────────────────────────────────────────────
	Moonbean = makeCrop("Moonbean", 50, 55, 240, 190, 220, 255),
	Starberry = makeCrop("Starberry", 55, 60, 280, 255, 230, 110),
	Mintleaf = makeCrop("Mintleaf", 65, 70, 340, 110, 230, 160),
	-- ── Rare ────────────────────────────────────────────────────────────────
	Starfruit = makeCrop("Starfruit", 80, 75, 420, 255, 255, 120),
	RainbowRose = makeCrop("RainbowRose", 100, 90, 600, 255, 120, 200),
	Dragonpeach = makeCrop("Dragonpeach", 120, 100, 720, 255, 120, 90),
	Firebloom = makeCrop("Firebloom", 140, 110, 850, 255, 140, 60),
	Icepetal = makeCrop("Icepetal", 160, 120, 980, 170, 230, 255),
	-- ── Epic ─────────────────────────────────────────────────────────────────
	Crystalvine = makeCrop("Crystalvine", 200, 140, 1200, 150, 240, 255),
	Goldsnap = makeCrop("Goldsnap", 240, 160, 1500, 255, 215, 90),
	Shadowroot = makeCrop("Shadowroot", 280, 180, 1800, 110, 90, 160),
	-- ── Legendary ────────────────────────────────────────────────────────────
	Stardustmelon = makeCrop("Stardustmelon", 340, 210, 2400, 200, 170, 255),
	Moonglow = makeCrop("Moonglow", 400, 240, 2900, 220, 240, 255),
	Sunfire = makeCrop("Sunfire", 480, 270, 3500, 255, 180, 60),
	Cosmosflower = makeCrop("Cosmosflower", 560, 300, 4200, 190, 120, 255),
	Galaxygrape = makeCrop("Galaxygrape", 680, 350, 5200, 160, 100, 220),
}
GameConfig.Crops = crops

-- Ordered shop list used by the seed shop UI.
local cropList: { string } = {
	"Sunberry", "Glowmelon", "Cloudpuff", "Honeydew",
	"Moonbean", "Starberry", "Mintleaf",
	"Starfruit", "RainbowRose", "Dragonpeach", "Firebloom", "Icepetal",
	"Crystalvine", "Goldsnap", "Shadowroot",
	"Stardustmelon", "Moonglow", "Sunfire", "Cosmosflower", "Galaxygrape",
}
GameConfig.CropList = cropList

-- Rarity tiers. Common always restocks; rarer tiers restock on a chance.
local commonCrops: { string } = { "Sunberry", "Glowmelon", "Cloudpuff", "Honeydew" }
local uncommonCrops: { string } = { "Moonbean", "Starberry", "Mintleaf" }
local rareCrops: { string } = { "Starfruit", "RainbowRose", "Dragonpeach", "Firebloom", "Icepetal" }
local epicCrops: { string } = { "Crystalvine", "Goldsnap", "Shadowroot" }
local legendaryCrops: { string } = { "Stardustmelon", "Moonglow", "Sunfire", "Cosmosflower", "Galaxygrape" }
GameConfig.CommonCrops = commonCrops
GameConfig.UncommonCrops = uncommonCrops
GameConfig.RareCrops = rareCrops
GameConfig.EpicCrops = epicCrops
GameConfig.LegendaryCrops = legendaryCrops

-- Teamwork combo multiplier (x1.5 -> x3.0).
GameConfig.Combo = {
	tiers = { 1.5, 2.25, 3.0 },
	windowSeconds = 10, -- bumps within this window stack
	decayIntervalSeconds = 2, -- one tier lost every 2s without a bump
}

-- Garden plots on the shared team island.
GameConfig.Plots = {
	baseCount = 6,
	maxCount = 8, -- ExtraPlotSlot passes add 1 each (capped)
	center = Vector3.new(0, GameConfig.World.islandTopY + 1.25, 0),
	layout = {
		Vector3.new(-18, 0, -32),
		Vector3.new(0, 0, -32),
		Vector3.new(18, 0, -32),
		Vector3.new(-18, 0, -16),
		Vector3.new(0, 0, -16),
		Vector3.new(18, 0, -16),
		Vector3.new(-36, 0, -24),
		Vector3.new(36, 0, -24),
	},
	size = Vector3.new(6, 0.5, 6),
	borderHeight = 1.5,
	maxInteractionDistance = 32,
	pickupElasticity = 0.9,
}

-- Seed shop restock behavior.
GameConfig.Shop = {
	restockIntervalSeconds = 180, -- 3 minutes
	commonStockPerRestock = 12,
	uncommonStockPerRestock = 8,
	rareStockMax = 5,
	rareStockChance = 0.65,
	epicStockMax = 3,
	epicStockChance = 0.4,
	legendaryStockMax = 2,
	legendaryStockChance = 0.2,
}

-- Server-wide weather events.
GameConfig.Weather = {
	intervalSeconds = 600, -- a new random event every 10 minutes
	durations = {
		sunny = 300,
		bubbleRain = 60,
		starfall = 180,
		rainbowRain = 120,
	},
	starfallGoldenChance = 0.4,
	starfallGalaxyChance = 0.1,
}

-- Weather Shop: weather effects players can buy from the World Store and
-- activate themselves (Growtopia-style control over the world's weather).
-- Each entry: cost in coins, the weather type it activates, duration (s),
-- growth boost multiplier, and a display label.
GameConfig.WeatherShop = {
	-- Ordered list of purchasable weather, common -> premium.
	items = {
		{
			key = "SunnyBoost",
			label = "☀️ Sunny Boost",
			description = "2x crop growth for 5 minutes.",
			cost = 150,
			duration = 300,
			boost = 2,
		},
		{
			key = "BubbleRain",
			label = "💧 Bubble Rain",
			description = "Gentle rain that auto-waters all crops for 2 min.",
			cost = 250,
			duration = 120,
			boost = 1,
		},
		{
			key = "RainbowRain",
			label = "🌈 Rainbow Rain",
			description = "3x growth + colorful rain for 4 min.",
			cost = 500,
			duration = 240,
			boost = 3,
		},
		{
			key = "Starfall",
			label = "✨ Starfall",
			description = "Stars fall and may mutate mature crops. 6 min.",
			cost = 800,
			duration = 360,
			boost = 1,
		},
		{
			key = "DoubleRain",
			label = "🌧 Double Rain",
			description = "Heavy rain, auto-waters crops twice. 4 min.",
			cost = 700,
			duration = 240,
			boost = 1,
		},
		{
			key = "SuperSun",
			label = "🔆 Super Sun",
			description = "3x crop growth for 5 minutes.",
			cost = 600,
			duration = 300,
			boost = 3,
		},
		{
			key = "GalaxyRain",
			label = "🌌 Galaxy Rain",
			description = "3x growth + deep space rain for 5 min.",
			cost = 1200,
			duration = 300,
			boost = 3,
		},
		{
			key = "GoldenStarfall",
			label = "⭐ Golden Starfall",
			description = "Golden stars fall, big mutations + 2x growth. 7 min.",
			cost = 1800,
			duration = 420,
			boost = 2,
		},
		{
			key = "CosmicStorm",
			label = "🌠 Cosmic Storm",
			description = "4x growth + stars + rain all at once. 6 min.",
			cost = 3000,
			duration = 360,
			boost = 4,
		},
	},
}

-- Player-to-player trading (Growtopia-style). Players meet at a Trade Post
-- and exchange coins. Trades are distance-checked and peer-reviewed.
GameConfig.Trade = {
	maxDistance = 18, -- both traders must be within this to trade
	tradeCooldownSeconds = 2, -- min gap between trades per player
	maxTradeAmount = 100000, -- safety cap per single trade
}

-- Consumable boosts purchasable at the World Store. These are instant-use:
-- buy, activate immediately, and the effect lasts for its duration. Cooldowns
-- are tracked server-side per player (no inventory field = no data-loss risk).
-- Each: key, label, description, cost, and effect type + parameters.
GameConfig.Consumables = {
	items = {
		{
			key = "instantGrow",
			label = "🌱 Instant Grow",
			description = "Instantly matures every planted crop.",
			cost = 300,
			cooldownSeconds = 30,
			effect = "instantGrow",
		},
		{
			key = "superWater",
			label = "💧 Super Water",
			description = "Waters every planted crop to full.",
			cost = 200,
			cooldownSeconds = 20,
			effect = "superWater",
		},
		{
			key = "doublePayout",
			label = "💰 Double Payout",
			description = "2x harvest coins for 5 minutes.",
			cost = 500,
			cooldownSeconds = 60,
			effect = "doublePayout",
			duration = 300,
		},
		{
			key = "luckBoost",
			label = "🍀 Luck Boost",
			description = "Higher mutation chances for 10 minutes.",
			cost = 600,
			cooldownSeconds = 60,
			effect = "luckBoost",
			duration = 600,
		},
		{
			key = "harvestFever",
			label = "🔥 Harvest Fever",
			description = "3x harvest coins for 4 minutes.",
			cost = 1000,
			cooldownSeconds = 90,
			effect = "harvestFever",
			duration = 240,
		},
	},
}

-- Look up a consumable by key.
function GameConfig.GetConsumable(key: string): (table?)
	for _, item in ipairs(GameConfig.Consumables.items) do
		if item.key == key then
			return item
		end
	end
	return nil
end

-- ── Pets ────────────────────────────────────────────────────────────────────
-- Flying companion pets. Each pet is a server-owned model in Workspace, so
-- every client sees it (multiplayer). Pets fly around the world following
-- their owner — they can soar across the lobby, over the bridge, and around
-- the whole island (fly to any part of the world).
GameConfig.PetTypes = {
	dragon = {
		name = "Sky Dragon",
		bodyColor = Color3.fromRGB(220, 70, 60),
		wingColor = Color3.fromRGB(120, 40, 30),
		wingSize = 7,
		bodySize = 3,
		flightSpeed = 22,
		flightHeight = 16,
		orbitRadius = 9,
		cost = 2500,
	},
	drake = {
		name = "Night Drake",
		bodyColor = Color3.fromRGB(90, 70, 140),
		wingColor = Color3.fromRGB(50, 35, 80),
		wingSize = 6,
		bodySize = 2.5,
		flightSpeed = 26,
		flightHeight = 14,
		orbitRadius = 8,
		cost = 1800,
	},
	griffin = {
		name = "Golden Griffin",
		bodyColor = Color3.fromRGB(230, 190, 90),
		wingColor = Color3.fromRGB(180, 140, 50),
		wingSize = 8,
		bodySize = 3,
		flightSpeed = 24,
		flightHeight = 15,
		orbitRadius = 10,
		cost = 3500,
	},
	phoenix = {
		name = "Phoenix",
		bodyColor = Color3.fromRGB(255, 130, 40),
		wingColor = Color3.fromRGB(255, 90, 20),
		wingSize = 7,
		bodySize = 3,
		flightSpeed = 28,
		flightHeight = 17,
		orbitRadius = 9,
		cost = 5000,
	},
	fairy = {
		name = "Sky Fairy",
		bodyColor = Color3.fromRGB(220, 150, 240),
		wingColor = Color3.fromRGB(170, 110, 210),
		wingSize = 5,
		bodySize = 2,
		flightSpeed = 30,
		flightHeight = 12,
		orbitRadius = 7,
		cost = 1200,
	},
}

-- Ordered list of pets for the shop UI (cheapest -> most expensive).
GameConfig.PetShop = { "fairy", "drake", "dragon", "griffin", "phoenix" }

-- Look up a pet type by key.
function GameConfig.GetPetType(key: string): (table?)
	return GameConfig.PetTypes[key]
end

-- ── Land expansion ─────────────────────────────────────────────────────────
-- Buyable land slots. Each purchase adds a new region to the shared world
-- (a platform with decor + a connecting path), expanding the world for
-- everyone. Ownership is tracked globally (world data store), not per
-- player, so any purchase benefits the whole shared world. Slots are
-- positioned around the island edges; buying one builds that region.
-- Each slot: id, label, description, region center, platform size, price.
GameConfig.LandSlots = {
	{
		id = "east1",
		label = "East Meadow",
		description = "A lush meadow east of the island with extra growing space.",
		center = Vector3.new(95, 48, 0),
		size = Vector3.new(40, 6, 40),
		price = 800,
	},
	{
		id = "west1",
		label = "West Meadow",
		description = "A quiet meadow west of the island with extra growing space.",
		center = Vector3.new(-95, 48, 0),
		size = Vector3.new(40, 6, 40),
		price = 800,
	},
	{
		id = "south1",
		label = "South Grove",
		description = "A wooded grove south of the island near the Cloud Market.",
		center = Vector3.new(0, 48, 98),
		size = Vector3.new(44, 6, 40),
		price = 1000,
	},
	{
		id = "se1",
		label = "Southeast Highlands",
		description = "Highlands to the southeast with open farming land.",
		center = Vector3.new(74, 48, 74),
		size = Vector3.new(36, 6, 36),
		price = 1400,
	},
	{
		id = "sw1",
		label = "Southwest Highlands",
		description = "Highlands to the southwest with open farming land.",
		center = Vector3.new(-74, 48, 74),
		size = Vector3.new(36, 6, 36),
		price = 1400,
	},
	{
		id = "far_east",
		label = "Far East Sanctuary",
		description = "A distant sanctuary reachable across the eastern bridge.",
		center = Vector3.new(145, 48, 0),
		size = Vector3.new(34, 6, 34),
		price = 2500,
	},
}

-- Look up a land slot by id.
function GameConfig.GetLandSlot(id: string): (table?)
	for _, slot in ipairs(GameConfig.LandSlots) do
		if slot.id == id then
			return slot
		end
	end
	return nil
end

-- Economy and progression.
GameConfig.Economy = {
	startCoins = 50, -- every new player's starting balance
	freeStarterSeed = "Sunberry", -- the free seed given in the first 30 seconds
	freeStarterSeedCount = 1,
	rebirthCost = 1_000_000, -- "Sky Ascension" threshold
	rebirthMultiplierPerLevel = 0.25, -- +25% coin multiplier per rebirth
	deliveryBonusMultiplier = 1.5, -- delivering a crate pays a bonus vs. harvesting in place
}

-- Tool upgrades (coin purchases, not Robux passes).
local tools: { [string]: ToolData } = {
	wateringCan = {
		name = "Watering Can",
		tiers = {
			{ name = "Copper", cost = 150 },
			{ name = "Iron", cost = 450 },
			{ name = "Gold", cost = 1200 },
			{ name = "Diamond", cost = 3500 },
			{ name = "Rainbow", cost = 9000 },
		},
	},
	harvestBasket = {
		name = "Harvest Basket",
		tiers = {
			{ name = "Copper", cost = 200 },
			{ name = "Iron", cost = 550 },
			{ name = "Gold", cost = 1500 },
			{ name = "Diamond", cost = 4500 },
			{ name = "Rainbow", cost = 11000 },
		},
	},
}
GameConfig.Tools = tools

-- Numeric effects derived from tool tiers (1-indexed tier arrays).
GameConfig.ToolEffects = {
	waterBaseGrowth = 0.5, -- growth added by one watering at tier 1
	waterTierGrowthBonus = 0.15, -- extra growth per tier above 1
	waterAoeRadiusByTier = { 0, 9, 13, 18, 24 }, -- tier -> splash radius in studs
	basketAoeRadiusByTier = { 4, 9, 13, 18, 24 }, -- tier -> harvest radius in studs
}

-- Delivery cart and Cloud Market.
GameConfig.Delivery = {
	cartCapacity = 6,
	treatValueMultiplier = 2.5,
	mixerPosition = Vector3.new(0, GameConfig.World.islandTopY + 1, 18),
	marketZone = Vector3.new(0, GameConfig.World.islandTopY + 1, 60),
	marketZoneSize = Vector3.new(44, 2, 44),
	bridge = Vector3.new(0, GameConfig.World.islandTopY - 0.5, 35),
	bridgeSize = Vector3.new(24, 1, 50),
	-- Solid floor under the Cloud Market so the cart has somewhere to drive
	-- once it leaves the bridge (the Baseplate is now far below the island).
	marketPlatform = Vector3.new(0, GameConfig.World.islandTopY - 1, 60),
	cartSpawn = Vector3.new(-16, GameConfig.World.islandTopY + 1, 14),
	cartCrateMaxDistance = 14, -- a crate farther than this from the cart is "dropped"
	cartCrateDropYOffset = 12, -- a crate this far below the cart is "dropped"
	cartDriveSpeed = 28,
	cartTurnSpeed = 1.5,
	cashoutCooldownSeconds = 2,
	vipGoldenCartMultiplier = 2, -- team-wide delivery bonus while a VIP is online
}

local treatProducts: { [string]: TreatProduct } = {
	SkyJam = { displayName = "Sky Jam Crate", valueMultiplier = GameConfig.Delivery.treatValueMultiplier },
	StarCake = { displayName = "Star Cake", valueMultiplier = GameConfig.Delivery.treatValueMultiplier },
}
GameConfig.TreatProducts = treatProducts

function GameConfig.GetCrateCropName(crateName: string): string?
	if GameConfig.Crops[crateName] then
		return crateName
	end
	for productName in pairs(GameConfig.TreatProducts) do
		local prefix = productName .. "_"
		if string.sub(crateName, 1, #prefix) == prefix then
			local cropName = string.sub(crateName, #prefix + 1)
			if GameConfig.Crops[cropName] then
				return cropName
			end
		end
	end
	return nil
end

function GameConfig.GetCrateValueMultiplier(crateName: string): number
	for productName, product in pairs(GameConfig.TreatProducts) do
		local prefix = productName .. "_"
		if string.sub(crateName, 1, #prefix) == prefix
			and GameConfig.Crops[string.sub(crateName, #prefix + 1)]
		then
			return product.valueMultiplier
		end
	end
	return 1
end

function GameConfig.GetTreatProduct(crateName: string): string?
	for productName in pairs(GameConfig.TreatProducts) do
		local prefix = productName .. "_"
		if string.sub(crateName, 1, #prefix) == prefix
			and GameConfig.Crops[string.sub(crateName, #prefix + 1)]
		then
			return productName
		end
	end
	return nil
end

-- Look up a purchasable weather item by its key.
function GameConfig.GetWeatherItem(key: string): (table?)
	for _, item in ipairs(GameConfig.WeatherShop.items) do
		if item.key == key then
			return item
		end
	end
	return nil
end

-- Build the list of weather shop items for the UI.
function GameConfig.GetWeatherShopList(): { table }
	local list: { table } = {}
	for _, item in ipairs(GameConfig.WeatherShop.items) do
		table.insert(list, item)
	end
	return list
end

-- Monetization catalog. Prices are never hardcoded: IDs are resolved at
-- runtime through MarketplaceService:GetProductInfoAsync so Roblox Plus
-- subscriber discounts display accurately.
local passes: { [string]: PassEntry } = {
	AutoWaterCan = {
		name = "Auto Water Can",
		description = "Plots water themselves while you are on the island.",
		productId = 0,
	},
	MegaHarvestBasket = {
		name = "Mega Harvest Basket",
		description = "Harvest every mature crop in a wide radius at once.",
		productId = 0,
	},
	VIPGoldenCart = {
		name = "VIP Golden Cart",
		description = "Doubles the team's Cloud Market payout while you play.",
		productId = 0,
	},
	ExtraPlotSlot = {
		name = "Extra Plot Slot",
		description = "Unlocks one extra garden plot for the whole team.",
		productId = 0,
	},
}

local products: { [string]: ProductEntry } = {
	TriggerRainbowRain = {
		name = "Rainbow Rain",
		description = "Trigger a server-wide 3x growth rain event.",
		productId = 0,
	},
	TriggerStarfallEvent = {
		name = "Starfall Event",
		description = "Trigger a server-wide starfall mutation event.",
		productId = 0,
	},
	StarterCoinPack = {
		name = "Starter Coin Pack",
		description = "A small bundle of coins to get started.",
		productId = 0,
		coins = 500,
	},
}

GameConfig.Monetization = {
	passes = passes,
	products = products,
	-- Optional paid "private island" pass. When 0 the game politely guides
	-- players to Roblox's built-in private server UI instead.
	privateServerPassId = 0,
}

return GameConfig
