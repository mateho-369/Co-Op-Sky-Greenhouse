--!strict
-- ServerScriptService/SeedShopManager.luau
-- Global seed shop: restocks every 180 seconds with guaranteed common seeds
-- and random rare seeds, broadcasts the live stock + next restock time via
-- ReplicatedStorage.Remotes.ShopRestocked, and validates one-tap seed
-- purchases.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))

local SeedShopManager = {}

local stock: { [string]: number } = {}
local nextRestockAt = 0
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

local function restock()
	stock = {}
	for _, cropName in ipairs(GameConfig.CommonCrops) do
		stock[cropName] = GameConfig.Shop.commonStockPerRestock
	end
	for _, cropName in ipairs(GameConfig.RareCrops) do
		if math.random() < GameConfig.Shop.rareStockChance then
			stock[cropName] = math.random(1, GameConfig.Shop.rareStockMax)
		end
	end
	nextRestockAt = RunService.ServerTimeNow + GameConfig.Shop.restockIntervalSeconds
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

	restock()
	-- late joiners need the current stock, not just the startup broadcast
	Players.PlayerAdded:Connect(function(_: Player)
		broadcast()
	end)

	local buyEvent = RemoteManager.GetEvent("BuySeed")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuySeed)
	end

	RunService.Heartbeat:Connect(function(_: number)
		if RunService.ServerTimeNow >= nextRestockAt then
			restock()
		end
	end)
end

local ok, e = pcall(SeedShopManager.Init)
if not ok then
	warn("[CoOp] SeedShopManager.Init threw: " .. tostring(e))
end
return SeedShopManager
