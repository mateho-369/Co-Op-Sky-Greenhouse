--!strict
-- ReplicatedStorage/Modules/ClientRemotes.luau
-- Client-safe accessor for the remotes created by the server's RemoteManager.
-- Waits for ReplicatedStorage.Remotes to exist, then resolves every remote
-- the client scripts need.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClientRemotes = {}

local REMOTE_NAMES: { string } = {
	"PlantSeed",
	"WaterPlant",
	"HarvestPlant",
	"BuySeed",
	"BuyTool",
	"BuyDevProduct",
	"PromptPrivateServer",
	"OpenShop",
	"PlayerDataUpdated",
	"ComboUpdated",
	"ShopRestocked",
	"PlotUpdated",
	"WeatherUpdated",
	"CartUpdated",
	"Notify",
	"GetPlayerData",
	"GetStoreInfo",
}

local remotes: { [string]: RemoteEvent | RemoteFunction } = {}

local remoteFolder = ReplicatedStorage:WaitForChild("Remotes")
for _, name in ipairs(REMOTE_NAMES) do
	remotes[name] = remoteFolder:WaitForChild(name)
end

function ClientRemotes.Get(name: string): (RemoteEvent | RemoteFunction)?
	return remotes[name]
end

return ClientRemotes
