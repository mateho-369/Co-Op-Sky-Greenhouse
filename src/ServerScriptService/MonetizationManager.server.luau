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

local function fetchInfo(id: number, infoType: Enum.InfoType): ProductInfo?
	if id <= 0 then
		return nil
	end
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id, infoType)
	end)
	if not ok or type(info) ~= "table" then
		warn("[CoOp] MonetizationManager: failed to resolve configured product "
			.. tostring(id) .. ": " .. tostring(info))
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
		local info = fetchInfo(entry.productId, Enum.InfoType.GamePass)
		if info then
			passInfos[name] = info
		end
	end
	for name, entry in pairs(GameConfig.Monetization.products) do
		local info = fetchInfo(entry.productId, Enum.InfoType.Product)
		if info then
			productInfos[name] = info
		end
	end
end

local function onPassBought(player: Player, passId: number, wasPurchased: boolean)
	if not wasPurchased then
		return
	end
	for name, info in pairs(passInfos) do
		if info.id == passId then
			local data = DataManager.GetData(player)
			if data and not data.passFlags[name] then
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
		notify(player, "That purchase is not configured yet.", "Info")
		return
	end
	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, info.id)
	end)
	if not ok then
		warn("[CoOp] MonetizationManager: product prompt failed: " .. tostring(err))
	end
end

local processingReceipts: { [string]: boolean } = {}

local function processReceipt(receiptInfo: any): Enum.ProductPurchaseDecision
	local productName: string? = nil
	for name, info in pairs(productInfos) do
		if info.id == receiptInfo.ProductId then
			productName = name
			break
		end
	end
	if not productName then
		warn("[CoOp] MonetizationManager: receipt references an unconfigured product "
			.. tostring(receiptInfo.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = DataManager.GetData(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(receiptInfo.PurchaseId)
	if data.processedReceipts[purchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	if processingReceipts[purchaseId] then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	processingReceipts[purchaseId] = true

	local originalCoins = data.coins
	if productName == "StarterCoinPack" then
		data.coins += GameConfig.Monetization.products.StarterCoinPack.coins or 0
	end
	data.processedReceipts[purchaseId] = true
	if not DataManager.SavePlayer(player) then
		data.coins = originalCoins
		data.processedReceipts[purchaseId] = nil
		processingReceipts[purchaseId] = nil
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if productName == "TriggerRainbowRain" then
		WeatherManager.TriggerRainbowRain()
	elseif productName == "TriggerStarfallEvent" then
		WeatherManager.TriggerStarfall()
	end
	DataManager.NotifyChanged(player)
	notify(player, "Purchase complete — thank you for supporting the game!", "Success")
	processingReceipts[purchaseId] = nil
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function onPromptPrivateServer(player: Player)
	local passId = GameConfig.Monetization.privateServerPassId
	if passId > 0 then
		local ok = pcall(function()
			MarketplaceService:PromptGamePassPurchase(player, passId)
		end)
		if ok then
			return
		end
		warn("[CoOp] MonetizationManager: private-server pass prompt failed")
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

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPassBought)
	MarketplaceService.ProcessReceipt = processReceipt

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
