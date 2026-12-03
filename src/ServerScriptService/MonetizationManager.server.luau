--!strict
-- ServerScriptService/MonetizationManager.luau
-- 2026 monetization: Game Passes and Developer Products with prices resolved
-- dynamically through MarketplaceService:GetProductInfoAsync (never
-- hardcoded, so Roblox Plus 10-20% subscriber discounts display accurately).
--
-- Policy: NO paid random loot boxes or paid mystery eggs — every egg and pet
-- is earned through gameplay milestones, keeping the experience unlocked for
-- all ages globally and avoiding PaidRandomItems regional restrictions.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local PassService = game:GetService("PassService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))
local WeatherManager = require(script.Parent:WaitForChild("WeatherManager"))

local MonetizationManager = {}

export type ProductInfo = {
	id: number,
	name: string,
	priceInRobux: number?,
	description: string,
}

local passInfos: { [string]: ProductInfo } = {}
local productInfos: { [string]: ProductInfo } = {}
local initialized = false

local function notify(player: Player, message: string, kind: string)
	local event = RemoteManager.GetEvent("Notify")
	if event then
		event:FireClient(player, message, kind)
	end
end

local function fetchInfo(id: number): ProductInfo?
	if id <= 0 then
		return nil
	end
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id)
	end)
	if not ok or type(info) ~= "table" then
		return nil
	end
	local raw: any = info
	return {
		id = id,
		name = tostring(raw.Name or "Product"),
		priceInRobux = if type(raw.PriceInRobux) == "number" then raw.PriceInRobux else nil,
		description = tostring(raw.Description or ""),
	}
end

local function buildCatalog()
	for name, entry in pairs(GameConfig.Monetization.passes) do
		local info = fetchInfo(entry.productId)
		if info then
			passInfos[name] = info
		end
	end
	for name, entry in pairs(GameConfig.Monetization.products) do
		local info = fetchInfo(entry.productId)
		if info then
			productInfos[name] = info
		end
	end
end

local function onPassBought(player: Player, passId: number)
	for name, info in pairs(passInfos) do
		if info.id == passId then
			local data = DataManager.GetData(player)
			if data then
				data.passFlags[name] = true
				if name == "ExtraPlotSlot" then
					data.unlockedPlots = (data.unlockedPlots or 0) + 1
				end
				DataManager.NotifyChanged(player)
				DataManager.SavePlayer(player)
			end
			notify(player, "Thank you for supporting Co-Op Sky Greenhouse! " .. info.name .. " is now active.", "Success")
			return
		end
	end
end

local function onBuyDevProduct(player: Player, productName: string)
	local info = productInfos[productName]
	if not info then
		return
	end
	local purchased = false
	local ok = pcall(function()
		purchased = MarketplaceService:PromptProductAsync(player, info.id)
	end)
	if not ok or not purchased then
		return
	end

	if productName == "TriggerRainbowRain" then
		WeatherManager.TriggerRainbowRain()
	elseif productName == "TriggerStarfallEvent" then
		WeatherManager.TriggerStarfall()
	elseif productName == "StarterCoinPack" then
		local data = DataManager.GetData(player)
		if data then
			DataManager.AddCoins(player, GameConfig.Monetization.products.StarterCoinPack.coins :: number)
			DataManager.NotifyChanged(player)
			DataManager.SavePlayer(player)
		end
	end
	notify(player, "Purchase complete — thank you for supporting the game!", "Success")
end

local function onPromptPrivateServer(player: Player)
	local passId = GameConfig.Monetization.privateServerPassId
	if passId > 0 then
		local ok = pcall(function()
			MarketplaceService:PromptGamePassPurchaseAsync(player, passId)
		end)
		if ok then
			return
		end
	end
	-- No pass configured: politely guide the player to Roblox's built-in
	-- private server UI. Roblox Plus subscribers playing 60+ minutes in
	-- private servers support the game through the subscriber payout stream.
	notify(
		player,
		'Open the server menu (...) in the Roblox player and choose "Create Private Server" — a private island is the perfect spot for friends, and Roblox Plus subscribers help support the game!',
		"Info"
	)
end

local function onGetStoreInfo(_: Player): any
	local policyNote = "No paid random items. Eggs and pets are earned 100% through gameplay milestones."
	return {
		passes = passInfos,
		products = productInfos,
		policy = policyNote,
	}
end

function MonetizationManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()
	WeatherManager.Init()

	buildCatalog()

	PassService.BoughtGamePassAsync:Connect(onPassBought)

	local buyEvent = RemoteManager.GetEvent("BuyDevProduct")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuyDevProduct)
	end
	local privateEvent = RemoteManager.GetEvent("PromptPrivateServer")
	if privateEvent then
		privateEvent.OnServerEvent:Connect(onPromptPrivateServer)
	end
	local storeFunction = RemoteManager.GetFunction("GetStoreInfo")
	if storeFunction then
		storeFunction.OnServerInvoke = onGetStoreInfo
	end
end

local ok, e = pcall(MonetizationManager.Init)
if not ok then
	warn("[CoOp] MonetizationManager.Init threw: " .. tostring(e))
end
return MonetizationManager
