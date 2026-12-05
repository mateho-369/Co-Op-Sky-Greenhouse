--!strict
-- ServerScriptService/WorldStoreManager.server.luau
-- The World Store's Weather Shop. Players visit the World Store in the
-- lobby and buy weather tickets with coins; each ticket can then be
-- activated to trigger that weather effect across the world. Also
-- broadcasts the live list of players in the world so clients can show a
-- multiplayer roster (Growtopia-style shared room).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))
local WeatherManager = require(script.Parent:WaitForChild("WeatherManager"))

local WorldStoreManager = {}

local lastPlayerListBroadcast = 0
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

-- ── Buy a weather ticket from the World Store ────────────────────────────────
local function onBuyWeather(player: Player, key: string)
	local item = GameConfig.GetWeatherItem(key)
	if not item then
		notify(player, "That weather is not available in the shop.", "Warning")
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	if data.coins < item.cost then
		notify(player, "Not enough coins for " .. item.label .. ".", "Warning")
		return
	end
	data.coins -= item.cost
	DataManager.AddWeatherTicket(player, key, 1)
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	notify(player, item.label .. " ticket purchased! Activate it from the Weather Shop.", "Success")
end

-- ── Activate a purchased weather ticket ─────────────────────────────────────
local function onActivateWeather(player: Player, key: string)
	local item = GameConfig.GetWeatherItem(key)
	if not item then
		notify(player, "That weather is not available.", "Warning")
		return
	end
	if not DataManager.RemoveWeatherTicket(player, key) then
		notify(player, "You don't have a " .. item.label .. " ticket. Buy one first.", "Warning")
		return
	end
	if not WeatherManager.ActivatePlayerWeather(key, item.duration, item.boost) then
		-- Refund the ticket if activation failed for any reason.
		DataManager.AddWeatherTicket(player, key, 1)
		DataManager.NotifyChanged(player)
		notify(player, "Could not activate " .. item.label .. ". Ticket refunded.", "Error")
		return
	end
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	notify(player, item.label .. " activated across the world!", "Success")
end

-- ── Broadcast the live world player roster ────────────────────────────────────
local function buildPlayerList(): { any }
	local list: { any } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		local character = p.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		table.insert(list, {
			userId = p.UserId,
			name = p.Name,
			position = if root and root:IsA("BasePart") then root.Position else nil,
		})
	end
	return list
end

local function broadcastPlayerList()
	local event = RemoteManager.GetEvent("WorldPlayers")
	if event then
		event:FireAllClients({ players = buildPlayerList() })
	end
end

function WorldStoreManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()
	WeatherManager.Init()

	local buyEvent = RemoteManager.GetEvent("BuyWeather")
	if buyEvent then
		buyEvent.OnServerEvent:Connect(onBuyWeather)
	end
	local activateEvent = RemoteManager.GetEvent("ActivateWeather")
	if activateEvent then
		activateEvent.OnServerEvent:Connect(onActivateWeather)
	end

	-- Broadcast the roster when players join/leave, and periodically so
	-- positions stay current for the multiplayer room feel.
	Players.PlayerAdded:Connect(function()
		broadcastPlayerList()
	end)
	Players.PlayerRemoving:Connect(function()
		broadcastPlayerList()
	end)
	for _, _ in ipairs(Players:GetPlayers()) do
		broadcastPlayerList()
	end

	RunService.Heartbeat:Connect(function()
		local now = Workspace:GetServerTimeNow()
		if now - lastPlayerListBroadcast >= 1 then
			lastPlayerListBroadcast = now
			broadcastPlayerList()
		end
	end)

	print("[CoOp] WorldStoreManager: weather shop + player roster ready")
end

local ok, e = pcall(WorldStoreManager.Init)
if not ok then
	warn("[CoOp] WorldStoreManager.Init threw: " .. tostring(e))
end
return WorldStoreManager
