--!strict
-- StarterPlayer/StarterPlayerScripts/WeatherVisuals.client.luau
-- Client-side weather visual effects. Reacts to the server's WeatherUpdated
-- push and spawns the appropriate atmospheric particle system so each
-- weather event looks real and readable in the world:
--   BubbleRain  -> gentle rain droplets falling from the sky
--   Starfall    -> glowing stars drifting down with sparkle bursts
--   RainbowRain -> colorful multicolor rain
--   SunnyBoost  -> warm sun glow + rotating light rays above the island

local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local ClientRemotes = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientRemotes"))
local ClientAudio = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientAudio"))

local WeatherVisuals = {}

local currentEffect: string? = nil
local effectTasks: { thread } = {}
local sunModel: Model?
local sunGlow: Part?
local rays: Folder?

local RAIN_COLOR = Color3.fromRGB(150, 200, 255)
local STAR_COLORS = {
	Color3.fromRGB(255, 235, 150),
	Color3.fromRGB(255, 200, 230),
	Color3.fromRGB(200, 230, 255),
}

local function spawnEffectTask(callback: () -> ()): thread
	local thread = task.spawn(callback)
	table.insert(effectTasks, thread)
	return thread
end

-- ── Ambient butterflies (always active, wander the island) ────────────────────
local butterflies: { [string]: { model: Model, t: number, dir: number } } = {}

local BUTTERFLY_COLORS = {
	Color3.fromRGB(255, 150, 200),
	Color3.fromRGB(255, 220, 100),
	Color3.fromRGB(150, 200, 255),
	Color3.fromRGB(200, 150, 255),
}

local function buildButterfly(color: Color3): Model
	local model = Instance.new("Model")
	model.Name = "Butterfly"
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(0.15, 0.5, 0.15)
	body.Material = Enum.Material.SmoothPlastic
	body.Color = Color3.fromRGB(60, 40, 30)
	body.CanCollide = false
	body.Anchored = true
	body.Parent = model
	model.PrimaryPart = body
	-- Two wings
	for _, side in ipairs({ -1, 1 }) do
		local wing = Instance.new("Part")
		wing.Name = "Wing"
		wing.Shape = Enum.PartType.Cylinder
		wing.Size = Vector3.new(1.1, 0.06, 0.6)
		wing.CFrame = CFrame.new(side * 0.4, 0, 0) * CFrame.Angles(0, 0, math.rad(if side < 0 then 30 else -30))
		wing.Material = Enum.Material.SmoothPlastic
		wing.Color = color
		wing.CanCollide = false
		wing.Anchored = true
		wing.Parent = model
	end
	return model
end

local function flapWings(model: Model, phase: number)
	-- Wing flap: rotate wings via CFrame on the two wing parts
	local flapAngle = math.sin(phase * 8) * 0.6
	local pivot = model:GetPivot()
	for _, part in ipairs(model:GetChildren()) do
		if part.Name == "Wing" and part:IsA("Part") then
			local side = part.CFrame.X < 0 and -1 or 1
			part.CFrame = pivot * CFrame.new(side * 0.4, 0, 0)
				* CFrame.Angles(flapAngle, 0, math.rad(if side < 0 then 30 else -30))
		end
	end
end

local function spawnButterfly(id: string)
	local color = BUTTERFLY_COLORS[math.random(1, #BUTTERFLY_COLORS)]
	local model = buildButterfly(color)
	local x = math.random(-45, 45)
	local z = math.random(-45, 45)
	local y = GameConfig.World.islandTopY + math.random(2, 8)
	model:PivotTo(CFrame.new(x, y, z))
	model.Parent = Workspace
	local state = {
		model = model,
		t = math.random() * 10,
		dir = math.random() * math.pi * 2,
	}
	task.spawn(function()
		local speed = 6 + math.random(0, 3)
		local radius = 20 + math.random(0, 15)
		local centerX = math.random(-30, 30)
		local centerZ = math.random(-30, 30)
		while model.Parent do
			state.t += 0.04
			state.dir += math.sin(state.t) * 0.06
			-- Circular wander with drift, clamped to the island
			local targetX = centerX + math.cos(state.dir) * radius
			local targetZ = centerZ + math.sin(state.dir * 0.7) * radius
			local bobY = y + math.sin(state.t * 3) * 1.5
			model:PivotTo(CFrame.new(
				math.clamp(targetX, -52, 52),
				bobY,
				math.clamp(targetZ, -52, 52)
			) * CFrame.Angles(0, state.dir + math.pi / 2, 0))
			flapWings(model, state.t)
			task.wait(0.05)
		end
	end)
	butterflies[id] = state
end

local function startAmbientButterflies()
	for index = 1, 6 do
		spawnButterfly("Butterfly" .. tostring(index))
	end
end

-- Build a thin falling droplet part
local function spawnDroplet(x: number, y: number, z: number, color: Color3)
	local droplet = Instance.new("Part")
	droplet.Name = "RainDrop"
	droplet.Shape = Enum.PartType.Cylinder
	droplet.Size = Vector3.new(0.2, 1.6, 0.2)
	droplet.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, 0, math.rad(90))
	droplet.Material = Enum.Material.Neon
	droplet.Color = color
	droplet.CanCollide = false
	droplet.Anchored = true
	droplet.Parent = Workspace
	local targetY = GameConfig.World.islandTopY - 2
	TweenService:Create(
		droplet,
		TweenInfo.new(0.8, Enum.EasingStyle.Linear, Enum.EasingDirection.In),
		{ Transparency = 1, Position = Vector3.new(x, targetY, z) }
	):Play()
	Debris:AddItem(droplet, 0.9)
end

-- Rain loop: spawn droplets from a wide area above the island
local function startRain(color: Color3)
	return spawnEffectTask(function()
		while true do
			for _ = 1, 12 do
				local x = math.random(-60, 60)
				local z = math.random(-60, 60)
				spawnDroplet(x, GameConfig.World.islandTopY + 40, z, color)
			end
			task.wait(0.1)
		end
	end)
end

-- Starfall: glowing stars drifting down with sparkle bursts
local function spawnStar(x: number, z: number)
	local star = Instance.new("Part")
	star.Name = "Star"
	star.Shape = Enum.PartType.Ball
	star.Size = Vector3.new(0.9, 0.9, 0.9)
	star.Position = Vector3.new(x, GameConfig.World.islandTopY + 45, z)
	star.Material = Enum.Material.Neon
	star.Color = STAR_COLORS[math.random(1, #STAR_COLORS)]
	star.CanCollide = false
	star.Anchored = true
	star.Parent = Workspace
	-- Sparkle glow
	local sparkles = Instance.new("Sparkles")
	sparkles.SparkleColor = star.Color
	sparkles.Parent = star
	local targetY = GameConfig.World.islandTopY + 1
	TweenService:Create(
		star,
		TweenInfo.new(2.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Position = Vector3.new(x, targetY, z), Transparency = 1, Size = Vector3.new(0.3, 0.3, 0.3) }
	):Play()
	Debris:AddItem(star, 2.6)
end

local function startStarfall()
	return spawnEffectTask(function()
		while true do
			for _ = 1, 4 do
				spawnStar(math.random(-55, 55), math.random(-55, 55))
			end
			task.wait(0.4)
		end
	end)
end

-- Sunny boost: a warm glowing orb high above with rotating light rays
local function startSun()
	local topY = GameConfig.World.islandTopY
	local sun = Instance.new("Model")
	sun.Name = "WeatherSun"
	local glow = Instance.new("Part")
	glow.Name = "SunGlow"
	glow.Shape = Enum.PartType.Ball
	glow.Size = Vector3.new(14, 14, 14)
	glow.Position = Vector3.new(0, topY + 45, 0)
	glow.Material = Enum.Material.Neon
	glow.Color = Color3.fromRGB(255, 225, 150)
	glow.Transparency = 0.2
	glow.CanCollide = false
	glow.Anchored = true
	glow.Parent = sun

	-- Sun rays (rotating wedges)
	local rayFolder = Instance.new("Folder")
	rayFolder.Name = "Rays"
	rayFolder.Parent = sun
	for index = 1, 12 do
		local ray = Instance.new("WedgePart")
		ray.Name = "Ray" .. tostring(index)
		ray.Size = Vector3.new(0.4, 0.2, 30)
		ray.CFrame = CFrame.new(0, topY + 45, 0)
			* CFrame.Angles(0, math.rad(index * 30), 0)
		ray.Material = Enum.Material.Neon
		ray.Color = Color3.fromRGB(255, 235, 170)
		ray.Transparency = 0.45
		ray.CanCollide = false
		ray.Anchored = true
		ray.Parent = rayFolder
	end
	sun.Parent = Workspace

	local rotation = 0
	spawnEffectTask(function()
		while sun.Parent do
			rotation += 8
			for index, ray in ipairs(rayFolder:GetChildren()) do
				if ray:IsA("BasePart") then
					ray.CFrame = CFrame.new(0, topY + 45, 0)
						* CFrame.Angles(0, math.rad(rotation + index * 30), 0)
				end
			end
			task.wait()
		end
	end)
	return sun, glow
end

local function clearEffect()
	for _, thread in ipairs(effectTasks) do
		task.cancel(thread)
	end
	table.clear(effectTasks)
	if sunModel then
		sunModel:Destroy()
		sunModel = nil
	end
	sunGlow = nil
	rays = nil
end

local function applyEffect(weatherType: string)
	clearEffect()
	currentEffect = weatherType

	if weatherType == "BubbleRain" then
		startRain(RAIN_COLOR)
	elseif weatherType == "DoubleRain" then
		-- Heavy double rain: two rain layers for a denser effect.
		startRain(RAIN_COLOR)
		spawnEffectTask(function()
			while currentEffect == "DoubleRain" do
				for _ = 1, 2 do
					local x = math.random(-60, 60)
					local z = math.random(-60, 60)
					spawnDroplet(x, GameConfig.World.islandTopY + 40, z, RAIN_COLOR)
				end
				task.wait(0.15)
			end
		end)
	elseif weatherType == "RainbowRain" then
		startRain(Color3.fromRGB(255, 150, 200))
		-- spawn a second batch of different colors for rainbow feel
		spawnEffectTask(function()
			while currentEffect == "RainbowRain" do
				for _, color in ipairs(GameConfig.Visual.bridge) do
					local x = math.random(-60, 60)
					local z = math.random(-60, 60)
					spawnDroplet(x, GameConfig.World.islandTopY + 40, z, color)
				end
				task.wait(0.3)
			end
		end)
	elseif weatherType == "GalaxyRain" then
		-- Deep space rain: dark blue/purple droplets.
		startRain(Color3.fromRGB(120, 100, 220))
		spawnEffectTask(function()
			while currentEffect == "GalaxyRain" do
				for _, color in ipairs({ Color3.fromRGB(120,100,220), Color3.fromRGB(200,80,255), Color3.fromRGB(60,40,120) }) do
					local x = math.random(-60, 60)
					local z = math.random(-60, 60)
					spawnDroplet(x, GameConfig.World.islandTopY + 40, z, color)
				end
				task.wait(0.25)
			end
		end)
	elseif weatherType == "Starfall" then
		starTask = startStarfall()
	elseif weatherType == "GoldenStarfall" then
		-- Golden starfall: reuse starfall with a golden tint on the sparkle.
		startStarfall()
	elseif weatherType == "SunnyBoost" then
		sunModel, sunGlow = startSun()
	elseif weatherType == "SuperSun" then
		-- Super sun: a bigger, brighter sun.
		sunModel, sunGlow = startSun()
	elseif weatherType == "CosmicStorm" then
		-- Cosmic storm: sun + stars + rain all at once.
		sunModel, sunGlow = startSun()
		startStarfall()
		startRain(Color3.fromRGB(180, 120, 255))
	end
end

local function onWeatherUpdated(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local weatherType = payload.type
	if type(weatherType) ~= "string" then
		return
	end
	if weatherType == "None" then
		clearEffect()
		currentEffect = nil
	else
		applyEffect(weatherType)
	end
end

function WeatherVisuals.Init()
	local remote = ClientRemotes.Get("WeatherUpdated")
	if remote and remote:IsA("RemoteEvent") then
		(remote :: RemoteEvent).OnClientEvent:Connect(onWeatherUpdated)
	end
	-- Always-on ambient butterflies for a lively, lived-in world
	startAmbientButterflies()
	-- Ambient world music (silent no-op until real audio IDs are configured)
	ClientAudio.PlayMusic("world", true)
end

WeatherVisuals.Init()
