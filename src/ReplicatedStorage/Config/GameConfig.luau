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
	-- Core surface palette (pastel, cozy, all-ages)
	grass = Color3.fromRGB(110, 231, 135),
	grassDark = Color3.fromRGB(92, 198, 112),
	soil = Color3.fromRGB(214, 168, 124),
	soilDark = Color3.fromRGB(150, 110, 74),
	wood = Color3.fromRGB(139, 90, 43),
	woodDark = Color3.fromRGB(96, 60, 30),
	cream = Color3.fromRGB(255, 248, 231),
	cloud = Color3.fromRGB(248, 250, 252),
	blush = Color3.fromRGB(252, 231, 243),
	gold = Color3.fromRGB(255, 215, 110),
	-- Glass / greenhouse
	glass = Color3.fromRGB(180, 235, 250),
	glassTint = Color3.fromRGB(150, 215, 245),
	-- Stone / path
	stone = Color3.fromRGB(196, 190, 178),
	stoneDark = Color3.fromRGB(140, 134, 122),
	-- Nature decor
	leaf = Color3.fromRGB(74, 190, 106),
	leafDark = Color3.fromRGB(48, 130, 70),
	bark = Color3.fromRGB(102, 68, 42),
	flowerPink = Color3.fromRGB(255, 140, 180),
	flowerYellow = Color3.fromRGB(255, 225, 110),
	flowerWhite = Color3.fromRGB(255, 255, 255),
	-- Metal / mechanical
	metal = Color3.fromRGB(120, 124, 132),
	metalDark = Color3.fromRGB(70, 72, 78),
	-- Rainbow bridge stripes (7 colors)
	bridge = {
		Color3.fromRGB(255, 111, 145),
		Color3.fromRGB(255, 170, 105),
		Color3.fromRGB(255, 229, 120),
		Color3.fromRGB(110, 231, 135),
		Color3.fromRGB(105, 210, 255),
		Color3.fromRGB(135, 155, 255),
		Color3.fromRGB(200, 145, 255),
	},
	-- Lighting (cozy midday)
	lighting = {
		brightness = 2.6,
		ambient = Color3.fromRGB(165, 175, 200),
		outdoorAmbient = Color3.fromRGB(145, 160, 195),
		colorShiftTop = Color3.fromRGB(255, 235, 195),
	},
	-- Sky gradient colors (used for the skybox feel)
	sky = {
		top = Color3.fromRGB(120, 190, 255),
		bottom = Color3.fromRGB(200, 230, 255),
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

-- The 8 crops from the design document, ordered from common to rare.
local crops: { [string]: CropData } = {
	Sunberry = makeCrop("Sunberry", 10, 15, 40, 255, 215, 0), -- common
	Glowmelon = makeCrop("Glowmelon", 20, 25, 90, 120, 255, 140), -- common
	Cloudpuff = makeCrop("Cloudpuff", 25, 30, 110, 200, 180, 255), -- common
	Honeydew = makeCrop("Honeydew", 35, 40, 160, 180, 255, 170), -- uncommon
	Moonbean = makeCrop("Moonbean", 50, 55, 240, 190, 220, 255), -- rare
	Starfruit = makeCrop("Starfruit", 60, 60, 300, 255, 255, 120), -- rare
	RainbowRose = makeCrop("RainbowRose", 80, 75, 420, 255, 120, 200), -- rare
	Dragonpeach = makeCrop("Dragonpeach", 100, 90, 600, 255, 120, 90), -- rare
}
GameConfig.Crops = crops

-- Ordered shop list used by the seed shop UI.
local cropList: { string } = {
	"Sunberry",
	"Glowmelon",
	"Cloudpuff",
	"Honeydew",
	"Moonbean",
	"Starfruit",
	"RainbowRose",
	"Dragonpeach",
}
GameConfig.CropList = cropList

-- Seeds guaranteed to restock vs. seeds that only appear on a random chance.
local commonCrops: { string } = { "Sunberry", "Glowmelon", "Cloudpuff", "Honeydew" }
local rareCrops: { string } = { "Moonbean", "Starfruit", "RainbowRose", "Dragonpeach" }
GameConfig.CommonCrops = commonCrops
GameConfig.RareCrops = rareCrops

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
	rareStockMax = 4,
	rareStockChance = 0.6,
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
	},
}

-- Player-to-player trading (Growtopia-style). Players meet at a Trade Post
-- and exchange coins. Trades are distance-checked and peer-reviewed.
GameConfig.Trade = {
	maxDistance = 18, -- both traders must be within this to trade
	tradeCooldownSeconds = 2, -- min gap between trades per player
	maxTradeAmount = 100000, -- safety cap per single trade
}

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
			{ name = "Gold", cost = 600 },
			{ name = "Rainbow", cost = 2500 },
		},
	},
	harvestBasket = {
		name = "Harvest Basket",
		tiers = {
			{ name = "Copper", cost = 200 },
			{ name = "Gold", cost = 800 },
			{ name = "Rainbow", cost = 3000 },
		},
	},
}
GameConfig.Tools = tools

-- Numeric effects derived from tool tiers (1-indexed tier arrays).
GameConfig.ToolEffects = {
	waterBaseGrowth = 0.5, -- growth added by one watering at tier 1
	waterTierGrowthBonus = 0.15, -- extra growth per tier above 1
	waterAoeRadiusByTier = { 0, 9, 13 }, -- tier -> splash radius in studs
	basketAoeRadiusByTier = { 4, 9, 13 }, -- tier -> harvest radius in studs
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
