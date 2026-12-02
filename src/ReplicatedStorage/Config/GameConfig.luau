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

-- Mutation sell-value multipliers (Normal 1x, Golden 3x, Galaxy 5x).
local mutationMultipliers: MutationMultipliers = {
	normal = 1,
	golden = 3,
	galaxy = 5,
}
GameConfig.Mutation = mutationMultipliers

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
	baseCount = 4,
	maxCount = 8, -- ExtraPlotSlot passes add 1 each (capped)
	spacing = 8,
	center = Vector3.new(0, 4.5, 0),
	size = Vector3.new(5, 1, 5),
	maxInteractionDistance = 14,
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
	cartCapacity = 8,
	marketZone = Vector3.new(0, 4, 90),
	marketZoneSize = Vector3.new(44, 2, 44),
	bridge = Vector3.new(0, 3, 45),
	bridgeSize = Vector3.new(10, 1, 70),
	cartSpawn = Vector3.new(0, 8, 12),
	cartCrateMaxDistance = 14, -- a crate farther than this from the cart is "dropped"
	cartCrateDropYOffset = 12, -- a crate this far below the cart is "dropped"
	cashoutCooldownSeconds = 2,
	vipGoldenCartMultiplier = 2, -- team-wide delivery bonus while a VIP is online
}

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
