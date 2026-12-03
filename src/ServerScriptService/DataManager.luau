--!strict
-- ServerScriptService/DataManager.luau
-- Player persistence layer. Saves Coins, Gems, TotalHarvests, Rebirths,
-- ToolLevel, UnlockedSeeds (plus a few extended fields) to a DataStore with
-- pcall retries, normalization for schema changes, and an auto-save every
-- 60 seconds.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))

local DataManager = {}

export type PassFlags = { [string]: boolean }

export type PlayerData = {
	coins: number,
	gems: number,
	totalHarvests: number,
	rebirths: number,
	toolLevel: number, -- watering can tier (1..3)
	basketLevel: number, -- harvest basket tier (1..3)
	unlockedSeeds: { [string]: boolean },
	seedInventory: { [string]: number },
	crates: { [string]: number }, -- carried crop crates awaiting delivery
	passFlags: PassFlags,
	unlockedPlots: number,
	firstHarvestCompleted: boolean,
}

local DATASTORE_NAME = "CoOpSkyGreenhouseData"
local SAVE_INTERVAL_SECONDS = 60
local MAX_SAVE_RETRIES = 3

local sessions: { [Player]: PlayerData } = {}
local dataStore: DataStore?
local autosaveAccumulator = 0
local initialized = false

local function defaultData(): PlayerData
	local starterSeed = GameConfig.Economy.freeStarterSeed
	return {
		coins = GameConfig.Economy.startCoins,
		gems = 0,
		totalHarvests = 0,
		rebirths = 0,
		toolLevel = 1,
		basketLevel = 1,
		unlockedSeeds = { [starterSeed] = true },
		seedInventory = { [starterSeed] = GameConfig.Economy.freeStarterSeedCount },
		crates = {},
		passFlags = {},
		unlockedPlots = 0,
		firstHarvestCompleted = false,
	}
end

local function normalize(raw: any): PlayerData
	local data = defaultData()
	if type(raw) == "table" then
		local dataAny: any = data
		for key, value in pairs(raw) do
			if type(key) == "string" then
				dataAny[key] = value
			end
		end
		local flagsAny: any = dataAny.passFlags
		if type(flagsAny) == "table" then
			for name, flag in pairs(flagsAny) do
				if type(name) == "string" and type(flag) == "boolean" then
					dataAny.passFlags[name] = flag
				end
			end
		end
		local seedsAny: any = dataAny.seedInventory
		if type(seedsAny) == "table" then
			for name, count in pairs(seedsAny) do
				if type(name) == "string" and type(count) == "number" and count > 0 then
					dataAny.seedInventory[name] = math.floor(count)
				end
			end
		end
		local unlockedAny: any = dataAny.unlockedSeeds
		if type(unlockedAny) == "table" then
			for name, has in pairs(unlockedAny) do
				if type(name) == "string" and type(has) == "boolean" then
					dataAny.unlockedSeeds[name] = has
				end
			end
		end
		local cratesAny: any = dataAny.crates
		if type(cratesAny) == "table" then
			for name, count in pairs(cratesAny) do
				if type(name) == "string" and type(count) == "number" and count > 0 then
					dataAny.crates[name] = math.floor(count)
				end
			end
		end
		-- clamp core numbers into valid ranges
		dataAny.coins = math.max(0, math.floor(dataAny.coins or 0))
		dataAny.gems = math.max(0, math.floor(dataAny.gems or 0))
		dataAny.totalHarvests = math.max(0, math.floor(dataAny.totalHarvests or 0))
		dataAny.rebirths = math.max(0, math.floor(dataAny.rebirths or 0))
		dataAny.toolLevel = math.clamp(math.floor(dataAny.toolLevel or 1), 1, 3)
		dataAny.basketLevel = math.clamp(math.floor(dataAny.basketLevel or 1), 1, 3)
		dataAny.unlockedPlots = math.max(0, math.floor(dataAny.unlockedPlots or 0))
		dataAny.firstHarvestCompleted = dataAny.firstHarvestCompleted == true
	end
	-- never trust incoming nested tables to have the right shape
	if type(data.passFlags) ~= "table" then
		data.passFlags = {}
	end
	if type(data.seedInventory) ~= "table" then
		data.seedInventory = {}
	end
	if type(data.unlockedSeeds) ~= "table" then
		data.unlockedSeeds = {}
	end
	if type(data.crates) ~= "table" then
		data.crates = {}
	end
	return data
end

local function saveWithRetry(player: Player, data: PlayerData): boolean
	local key = "player_" .. tostring(player.UserId)
	for attempt = 1, MAX_SAVE_RETRIES do
		local ok = pcall(function()
			dataStore:SetAsync(key, data)
		end)
		if ok then
			return true
		end
		task.wait(0.5 * attempt)
	end
	return false
end

function DataManager.SavePlayer(player: Player): boolean
	local data = sessions[player]
	if not data or not dataStore then
		return false
	end
	return saveWithRetry(player, data)
end

function DataManager.SaveAll()
	for player in pairs(sessions) do
		DataManager.SavePlayer(player)
	end
end

-- Broadcasts the player's own data to their client only (never other
-- players' data). Coins earned in loop are persisted by the 60s auto-save
-- and the leave-time save; purchases additionally call SavePlayer directly.
function DataManager.NotifyChanged(player: Player)
	local event = RemoteManager.GetEvent("PlayerDataUpdated")
	if event then
		event:FireClient(player, { data = sessions[player] })
	end
end

local function onPlayerAdded(player: Player)
	local raw: any
	local ok = pcall(function()
		raw = dataStore:GetAsync("player_" .. tostring(player.UserId))
	end)
	local data = normalize(ok and raw or nil)
	sessions[player] = data
	if ok and raw then
		DataManager.SavePlayer(player)
	end
end

local function onPlayerRemoving(player: Player)
	DataManager.SavePlayer(player)
	sessions[player] = nil
end

local function onGetPlayerData(player: Player): any
	local data = sessions[player]
	if data then
		return data
	end
	return defaultData()
end

function DataManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	dataStore = DataStoreService:GetDataStore(DATASTORE_NAME)

	local getPlayerData = RemoteManager.GetFunction("GetPlayerData")
	if getPlayerData then
		getPlayerData.OnServerInvoke = onGetPlayerData
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	RunService.Heartbeat:Connect(function(dt: number)
		autosaveAccumulator += dt
		if autosaveAccumulator >= SAVE_INTERVAL_SECONDS then
			autosaveAccumulator = 0
			DataManager.SaveAll()
		end
	end)
end

function DataManager.GetData(player: Player): PlayerData?
	return sessions[player]
end

function DataManager.AddCoins(player: Player, amount: number): number?
	local data = sessions[player]
	if not data then
		return nil
	end
	data.coins = math.max(0, data.coins + math.floor(amount))
	return data.coins
end

function DataManager.AddGems(player: Player, amount: number): number?
	local data = sessions[player]
	if not data then
		return nil
	end
	data.gems = math.max(0, data.gems + math.floor(amount))
	return data.gems
end

function DataManager.AddHarvest(player: Player)
	local data = sessions[player]
	if data then
		data.totalHarvests += 1
	end
end

function DataManager.SetFirstHarvest(player: Player)
	local data = sessions[player]
	if data and not data.firstHarvestCompleted then
		data.firstHarvestCompleted = true
	end
end

function DataManager.AddSeed(player: Player, cropName: string, count: number)
	local data = sessions[player]
	if not data then
		return
	end
	data.seedInventory[cropName] = (data.seedInventory[cropName] or 0) + count
end

function DataManager.RemoveSeed(player: Player, cropName: string): boolean
	local data = sessions[player]
	if not data then
		return false
	end
	local count = data.seedInventory[cropName] or 0
	if count <= 0 then
		return false
	end
	data.seedInventory[cropName] = count - 1
	if data.seedInventory[cropName] <= 0 then
		data.seedInventory[cropName] = nil
	end
	return true
end

function DataManager.SetUnlockedSeed(player: Player, cropName: string, unlocked: boolean)
	local data = sessions[player]
	if not data then
		return
	end
	data.unlockedSeeds[cropName] = unlocked
end

function DataManager.AddCrate(player: Player, cropName: string)
	local data = sessions[player]
	if not data then
		return
	end
	data.crates[cropName] = (data.crates[cropName] or 0) + 1
end

function DataManager.RemoveCrate(player: Player, cropName: string): boolean
	local data = sessions[player]
	if not data then
		return false
	end
	local count = data.crates[cropName] or 0
	if count <= 0 then
		return false
	end
	data.crates[cropName] = count - 1
	if data.crates[cropName] <= 0 then
		data.crates[cropName] = nil
	end
	return true
end

function DataManager.SetPassFlag(player: Player, flagName: string, enabled: boolean)
	local data = sessions[player]
	if not data then
		return
	end
	data.passFlags[flagName] = enabled
end

function DataManager.GetPassFlag(player: Player, flagName: string): boolean
	local data = sessions[player]
	return data ~= nil and data.passFlags[flagName] == true
end

function DataManager.GetRebirthMultiplier(data: PlayerData): number
	return 1 + data.rebirths * GameConfig.Economy.rebirthMultiplierPerLevel
end

function DataManager.CanRebirth(data: PlayerData): boolean
	return data.coins >= GameConfig.Economy.rebirthCost
end

function DataManager.Rebirth(player: Player): boolean
	local data = sessions[player]
	if not data or not DataManager.CanRebirth(data) then
		return false
	end
	data.coins -= GameConfig.Economy.rebirthCost
	data.rebirths += 1
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	return true
end

return DataManager
