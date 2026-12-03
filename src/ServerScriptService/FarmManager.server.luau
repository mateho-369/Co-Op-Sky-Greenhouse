--!strict
-- ServerScriptService/FarmManager.luau
-- The farming loop: garden plots on the shared island, planting, watering,
-- continuous growth, harvesting with mutation multipliers, tool upgrades,
-- and the physical crop pickups that feed the delivery cart.
-- All remote calls are validated with distance checks so exploiters cannot
-- spam actions from across the map.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))
local TeamSessionManager = require(script.Parent:WaitForChild("TeamSessionManager"))
local WeatherManager = require(script.Parent:WaitForChild("WeatherManager"))

local FarmManager = {}

export type PlotState = {
	part: Part,
	crop: string?,
	growth: number,
	watered: boolean,
	mutation: string,
}

local plots: { [string]: PlotState } = {}
local lastSync: { [string]: number } = {}
local lastWeatherType = "None"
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

local function characterRoot(player: Player): Part?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart")
end

local function withinDistance(player: Player, target: Part, maxDistance: number): boolean
	local root = characterRoot(player)
	if not root then
		return false
	end
	return (root.Position - target.Position).Magnitude <= maxDistance
end

local function syncPlot(plot: PlotState, force: boolean)
	local id = plot.part.Name
	if not force and RunService.ServerTimeNow - (lastSync[id] or 0) < 0.15 then
		return
	end
	lastSync[id] = RunService.ServerTimeNow
	plot.part:SetAttribute("Crop", plot.crop)
	plot.part:SetAttribute("Growth", plot.growth)
	plot.part:SetAttribute("Watered", plot.watered)
	plot.part:SetAttribute("Mutation", plot.mutation)
	local event = RemoteManager.GetEvent("PlotUpdated")
	if event then
		event:FireAllClients({
			plotId = id,
			crop = plot.crop,
			growth = plot.growth,
			watered = plot.watered,
			mutation = plot.mutation,
		})
	end
end

local function ensureIsland()
	if Workspace:FindFirstChild("SkyIsland") then
		return
	end
	local island = Instance.new("Part")
	island.Name = "SkyIsland"
	island.Size = Vector3.new(60, 8, 60)
	island.Position = Vector3.new(0, -2, 0)
	island.Material = Enum.Material.Grass
	island.Color = Color3.fromRGB(120, 190, 90)
	island.Anchored = true
	island.CanCollide = true
	island.Parent = Workspace
end

local function gridPosition(index: number): Vector3
	local cfg = GameConfig.Plots
	local columns = 2
	local row = math.floor((index - 1) / columns)
	local column = (index - 1) % columns
	return cfg.center + Vector3.new(
		(column - (columns - 1) / 2) * cfg.spacing,
		0,
		row * cfg.spacing
	)
end

local function ensurePlots()
	local folder = Workspace:FindFirstChild("GardenPlots")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "GardenPlots"
		folder.Parent = Workspace
	end

	local desired = FarmManager.GetMaxPlotCount()
	for index = 1, desired do
		local name = "Plot" .. tostring(index)
		local part = folder:FindFirstChild(name)
		if not part then
			part = Instance.new("Part")
			part.Name = name
			part.Size = GameConfig.Plots.size
			part.Position = gridPosition(index)
			part.Material = Enum.Material.Grass
			part.Color = Color3.fromRGB(96, 150, 70)
			part.Anchored = true
			part.CanCollide = true
			part.Parent = folder
		end
		local plot = plots[name]
		if not plot then
			local crop = part:GetAttribute("Crop")
			local growth = part:GetAttribute("Growth")
			plot = {
				part = part,
				crop = if type(crop) == "string" then crop else nil,
				growth = if type(growth) == "number" then growth else 0,
				watered = false,
				mutation = (part:GetAttribute("Mutation") :: string?) or "Normal",
			}
			plots[name] = plot
			syncPlot(plot, true)
		end
	end
end

function FarmManager.GetMaxPlotCount(): number
	local extra = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if DataManager.GetPassFlag(player, "ExtraPlotSlot") then
			extra += 1
		end
	end
	return math.min(GameConfig.Plots.maxCount, GameConfig.Plots.baseCount + extra)
end

local function onPlantSeed(player: Player, plotId: string, cropName: string)
	local plot = plots[plotId]
	if not plot or plot.crop then
		return
	end
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	if (data.seedInventory[cropName] or 0) <= 0 then
		notify(player, "Buy " .. cropName .. " seeds at the Seed Shop first.", "Warning")
		return
	end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then
		return
	end
	if not DataManager.RemoveSeed(player, cropName) then
		return
	end
	DataManager.SetUnlockedSeed(player, cropName, true)
	plot.crop = cropName
	plot.growth = 0
	plot.watered = false
	plot.mutation = "Normal"
	syncPlot(plot, true)
	DataManager.NotifyChanged(player)
end

local function onWaterPlant(player: Player, plotId: string)
	local plot = plots[plotId]
	if not plot or not plot.crop or plot.growth >= 1 then
		return
	end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then
		return
	end
	local data = DataManager.GetData(player)
	local tier = data and data.toolLevel or 1
	local boost = GameConfig.ToolEffects.waterBaseGrowth
		+ GameConfig.ToolEffects.waterTierGrowthBonus * (tier - 1)
	plot.growth = math.min(1, plot.growth + boost)
	plot.watered = true
	TeamSessionManager.BumpCombo(player, "water")

	local aoeRadius = GameConfig.ToolEffects.waterAoeRadiusByTier[tier] or 0
	if aoeRadius > 0 then
		for _, other in pairs(plots) do
			if other ~= plot and other.crop and other.growth < 1 then
				if (other.part.Position - plot.part.Position).Magnitude <= aoeRadius then
					other.growth = math.min(1, other.growth + boost * 0.5)
					other.watered = true
				end
			end
		end
	end
	syncPlot(plot, true)
end

local function spawnCropPickup(plot: PlotState, cropName: string, mutation: string)
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return
	end
	local part = Instance.new("Part")
	part.Name = "CropPickup_" .. cropName
	part.Size = Vector3.new(2, 2, 2)
	part.Position = plot.part.Position + Vector3.new(0, 4, 0)
	part.Material = Enum.Material.Neon
	part.Color = crop.color
	part.Restitution = 0.9
	part.Friction = 1
	part.CanCollide = true
	part.Anchored = false
	part:SetAttribute("PickupCrop", cropName)
	part:SetAttribute("PickupMutation", mutation)
	part:SetAttribute("NoDespawn", true)
	part.Velocity = Vector3.new(0, 8, 0)
	part.Parent = Workspace
end

local function awardHarvest(player: Player, plot: PlotState)
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	local cropName = plot.crop
	if not cropName then
		return
	end
	local crop = GameConfig.Crops[cropName]
	if not crop then
		return
	end
	local mutationMultiplier = crop.mutation[plot.mutation] or 1
	local combo = TeamSessionManager.GetMultiplier()
	local rebirth = DataManager.GetRebirthMultiplier(data)
	local reward = math.floor(crop.sellValue * mutationMultiplier * combo * rebirth)

	DataManager.AddCoins(player, reward)
	DataManager.AddHarvest(player)
	DataManager.SetFirstHarvest(player)
	TeamSessionManager.BumpCombo(player, "harvest")
	spawnCropPickup(plot, cropName, plot.mutation)

	plot.crop = nil
	plot.growth = 0
	plot.watered = false
	plot.mutation = "Normal"
	syncPlot(plot, true)
	DataManager.NotifyChanged(player)
end

local function onHarvestPlant(player: Player, plotId: string)
	local plot = plots[plotId]
	if not plot or not plot.crop or plot.growth < 1 then
		return
	end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	local root = characterRoot(player)
	local radius = GameConfig.ToolEffects.basketAoeRadiusByTier[data.basketLevel] or 0
	local targets: { PlotState } = { plot }
	if root then
		for _, other in pairs(plots) do
			if other ~= plot and other.crop and other.growth >= 1 then
				if (other.part.Position - root.Position).Magnitude <= radius then
					table.insert(targets, other)
				end
			end
		end
	end
	for _, target in ipairs(targets) do
		awardHarvest(player, target)
	end
	if #targets > 1 then
		notify(player, "Mega harvest! " .. tostring(#targets) .. " crops at once.", "Success")
	end
end

local function onBuyTool(player: Player, toolName: string)
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	local tool = GameConfig.Tools[toolName]
	if not tool then
		return
	end
	local currentLevel = if toolName == "wateringCan" then data.toolLevel else data.basketLevel
	if currentLevel >= #tool.tiers then
		notify(player, tool.name .. " is already maxed out.", "Info")
		return
	end
	local nextTier = tool.tiers[currentLevel + 1]
	if not nextTier then
		return
	end
	if data.coins < nextTier.cost then
		notify(player, "Not enough coins for this upgrade.", "Warning")
		return
	end
	data.coins -= nextTier.cost
	if toolName == "wateringCan" then
		data.toolLevel = currentLevel + 1
	else
		data.basketLevel = currentLevel + 1
	end
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	notify(player, tool.name .. " upgraded to " .. nextTier.name .. "!", "Success")
end

local function applyBubbleRain()
	for _, plot in pairs(plots) do
		if plot.crop and plot.growth < 1 and plot.part.Parent then
			plot.growth = math.min(1, plot.growth + 0.5)
			plot.watered = true
			syncPlot(plot, true)
		end
	end
	notify(nil, "Bubble Rain auto-watered all plants!", "Info")
end

local function applyStarfall()
	for _, plot in pairs(plots) do
		if plot.crop and plot.growth >= 1 and plot.mutation == "Normal" and plot.part.Parent then
			local roll = math.random()
			if roll < GameConfig.Weather.starfallGalaxyChance then
				plot.mutation = "Galaxy"
			elseif roll < GameConfig.Weather.starfallGalaxyChance + GameConfig.Weather.starfallGoldenChance then
				plot.mutation = "Golden"
			end
			syncPlot(plot, true)
		end
	end
	notify(nil, "Starfall! Mature crops may have mutated.", "Info")
end

local function onHeartbeat(dt: number)
	-- continuous growth, boosted by active weather
	for _, plot in pairs(plots) do
		if plot.crop and plot.part.Parent then
			local crop = GameConfig.Crops[plot.crop]
			if crop then
				plot.growth = math.min(
					1,
					plot.growth + (dt / crop.growTime) * WeatherManager.GetGrowthBoost()
				)
				syncPlot(plot)
			end
		end
	end

	-- react to weather transitions (Bubble Rain auto-water, Starfall mutation)
	local weatherType = WeatherManager.GetCurrentType()
	if weatherType ~= lastWeatherType then
		if weatherType == "BubbleRain" then
			applyBubbleRain()
		elseif weatherType == "Starfall" then
			applyStarfall()
		end
		lastWeatherType = weatherType
	end
end

local function bindEvent(name: string, handler: (Player, ...any) -> ())
	local event = RemoteManager.GetEvent(name)
	if event then
		event.OnServerEvent:Connect(handler)
	end
end

function FarmManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()

	-- Build the world FIRST so it always appears, even if a later system errors.
	ensureIsland()
	ensurePlots()
	print("[CoOp] FarmManager: island + " .. tostring(FarmManager.GetMaxPlotCount()) .. " plot(s) created")

	-- Later systems are non-fatal: if one errors, the island/plots still exist.
	local function safe(name: string, fn: () -> ())
		local ok, e = pcall(fn)
		if not ok then
			warn("[CoOp] " .. name .. " failed: " .. tostring(e))
		end
	end
	safe("TeamSessionManager", TeamSessionManager.Init)
	safe("WeatherManager", WeatherManager.Init)

	bindEvent("PlantSeed", onPlantSeed)
	bindEvent("WaterPlant", onWaterPlant)
	bindEvent("HarvestPlant", onHarvestPlant)
	bindEvent("BuyTool", onBuyTool)

	-- plots can grow when a pass-holder with ExtraPlotSlot joins
	Players.PlayerAdded:Connect(function(_: Player)
		ensurePlots()
	end)

	-- physical crop pickups: touch to collect a delivery crate
	Workspace.Touched:Connect(function(hit: Instance)
		if not hit:IsA("Part") then
			return
		end
		if not hit:GetAttribute("PickupCrop") or hit:GetAttribute("Collected") then
			return
		end
		local character = hit.Parent
		if not character or not character:IsA("Model") then
			return
		end
		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		hit:SetAttribute("Collected", true)
		local cropName = hit:GetAttribute("PickupCrop")
		if type(cropName) ~= "string" then
			return
		end
		local data = DataManager.GetData(player)
		if data then
			DataManager.AddCrate(player, cropName)
		end
		hit:Destroy()
	end)

	RunService.Heartbeat:Connect(onHeartbeat)
	print("[CoOp] FarmManager: boot complete")
end

local ok, e = pcall(FarmManager.Init)
if not ok then
	warn("[CoOp] FarmManager.Init threw: " .. tostring(e))
end
return FarmManager
