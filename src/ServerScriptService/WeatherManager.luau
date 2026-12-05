--!strict
-- ServerScriptService/WeatherManager.luau
-- Server-wide weather events on a 10-minute cadence: Sunny Boost (2x growth),
-- Bubble Rain (auto-waters all plants), Starfall (mutates mature crops into
-- Golden/Galaxy variants). Also exposes dev-product triggers for Rainbow
-- Rain and forced Starfall.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))

local WeatherManager = {}

local currentType = "None"
local growthBoost = 1
local expiresAt = 0
local nextEventAt = 0
local initialized = false

local function broadcast()
	local event = RemoteManager.GetEvent("WeatherUpdated")
	if event then
		event:FireAllClients({
			type = currentType,
			boost = growthBoost,
			expiresAt = expiresAt,
			nextEventIn = math.max(0, nextEventAt - Workspace:GetServerTimeNow()),
		})
	end
end

local function setWeather(newType: string, duration: number, newBoost: number)
	currentType = newType
	growthBoost = newBoost
	expiresAt = Workspace:GetServerTimeNow() + duration
	broadcast()
end

local function triggerRandomEvent()
	local choice = math.random(1, 3)
	if choice == 1 then
		setWeather("SunnyBoost", GameConfig.Weather.durations.sunny, 2)
	elseif choice == 2 then
		setWeather("BubbleRain", GameConfig.Weather.durations.bubbleRain, 1)
	else
		setWeather("Starfall", GameConfig.Weather.durations.starfall, 1)
	end
end

function WeatherManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	nextEventAt = Workspace:GetServerTimeNow() + GameConfig.Weather.intervalSeconds

	RunService.Heartbeat:Connect(function(_: number)
		local now = Workspace:GetServerTimeNow()
		if now >= nextEventAt then
			nextEventAt = now + GameConfig.Weather.intervalSeconds
			triggerRandomEvent()
		end
		if currentType ~= "None" and now >= expiresAt then
			currentType = "None"
			growthBoost = 1
			broadcast()
		end
	end)
end

function WeatherManager.GetCurrentType(): string
	return currentType
end

function WeatherManager.GetGrowthBoost(): number
	return growthBoost
end

function WeatherManager.IsStarfall(): boolean
	return currentType == "Starfall"
end

function WeatherManager.IsBubbleRain(): boolean
	return currentType == "BubbleRain"
end

function WeatherManager.TriggerRainbowRain()
	setWeather("RainbowRain", GameConfig.Weather.durations.rainbowRain, 3)
	nextEventAt = Workspace:GetServerTimeNow() + GameConfig.Weather.intervalSeconds
end

function WeatherManager.TriggerStarfall()
	setWeather("Starfall", GameConfig.Weather.durations.starfall, 1)
	nextEventAt = Workspace:GetServerTimeNow() + GameConfig.Weather.intervalSeconds
end

return WeatherManager
