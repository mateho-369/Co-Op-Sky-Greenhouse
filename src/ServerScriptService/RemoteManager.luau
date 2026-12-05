--!strict
-- ServerScriptService/RemoteManager.luau
-- Idempotently creates every RemoteEvent / RemoteFunction used by the game
-- under ReplicatedStorage.Remotes. All server modules require this module and
-- call RemoteManager.Init() first, so script load order does not matter.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteManager = {}

local REMOTE_EVENTS: { string } = {
	-- client -> server actions
	"PlantSeed",
	"WaterPlant",
	"HarvestPlant",
	"BuySeed",
	"BuyTool",
	"BuyDevProduct",
	"PromptPrivateServer",
	"BuyWeather",
	"ActivateWeather",
	"UseConsumable",
	"BuyPet",
	"TogglePet",
	"BuyLand",
	"PetUpdated",
	"LandUpdated",
	"RequestTrade",
	"RespondTrade",
	"SetTradeOffer",
	"CompleteTrade",
	"CancelTrade",
	"OpenTradeUI",
	-- server -> client pushes
	"OpenShop",
	"OpenWorldStore",
	"PlayerDataUpdated",
	"ComboUpdated",
	"ShopRestocked",
	"PlotUpdated",
	"WeatherUpdated",
	"CartUpdated",
	"TradeUpdated",
	"WorldPlayers",
	"Notify",
}

local REMOTE_FUNCTIONS: { string } = {
	"GetPlayerData",
	"GetStoreInfo",
}

local remotes: { [string]: RemoteEvent } = {}
local functions: { [string]: RemoteFunction } = {}
local remoteFolder: Folder?
local initialized = false

local function createRemote(name: string, isFunction: boolean): Instance
	local className = if isFunction then "RemoteFunction" else "RemoteEvent"
	local existing = if remoteFolder then remoteFolder:FindFirstChild(name) else nil
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then
		existing:Destroy()
	end

	local remote = Instance.new(className)
	remote.Name = name
	if remoteFolder then
		remote.Parent = remoteFolder
	end
	return remote
end

function RemoteManager.Init(): Folder?
	if initialized then
		return remoteFolder
	end
	initialized = true

	local existingFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if existingFolder and existingFolder:IsA("Folder") then
		remoteFolder = existingFolder
	elseif existingFolder then
		existingFolder:Destroy()
	end
	if not remoteFolder then
		remoteFolder = Instance.new("Folder")
		remoteFolder.Name = "Remotes"
		remoteFolder.Parent = ReplicatedStorage
	end

	for _, name in ipairs(REMOTE_EVENTS) do
		remotes[name] = createRemote(name, false) :: RemoteEvent
	end
	for _, name in ipairs(REMOTE_FUNCTIONS) do
		functions[name] = createRemote(name, true) :: RemoteFunction
	end
	return remoteFolder
end

function RemoteManager.GetEvent(name: string): RemoteEvent?
	return remotes[name]
end

function RemoteManager.GetFunction(name: string): RemoteFunction?
	return functions[name]
end

return RemoteManager
