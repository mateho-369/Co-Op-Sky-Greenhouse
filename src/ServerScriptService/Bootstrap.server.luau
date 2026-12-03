--!strict
-- ServerScriptService/Bootstrap.server.luau
-- Single server entry point. Every manager module defines an Init() that must
-- be called exactly once to start the game; without this script nothing boots
-- (no Remotes are created and the island/plots/cart are never built).
-- All Init() functions are idempotent (guarded by an `initialized` flag), so
-- calling them in order here is safe.

local ServerScriptService = game:GetService("ServerScriptService")

local RemoteManager = require(ServerScriptService:WaitForChild("RemoteManager"))
local DataManager = require(ServerScriptService:WaitForChild("DataManager"))
local TeamSessionManager = require(ServerScriptService:WaitForChild("TeamSessionManager"))
local WeatherManager = require(ServerScriptService:WaitForChild("WeatherManager"))
local FarmManager = require(ServerScriptService:WaitForChild("FarmManager"))
local SeedShopManager = require(ServerScriptService:WaitForChild("SeedShopManager"))
local DeliveryCartManager = require(ServerScriptService:WaitForChild("DeliveryCartManager"))
local MonetizationManager = require(ServerScriptService:WaitForChild("MonetizationManager"))

RemoteManager.Init()
DataManager.Init()
TeamSessionManager.Init()
WeatherManager.Init()
FarmManager.Init()
SeedShopManager.Init()
DeliveryCartManager.Init()
MonetizationManager.Init()

print("[Co-Op Sky Greenhouse] Server booted.")
