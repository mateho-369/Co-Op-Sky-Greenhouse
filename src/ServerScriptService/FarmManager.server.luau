--!strict
-- ServerScriptService/FarmManager.server.luau
-- The farming loop: garden plots on the shared island, planting, watering,
-- continuous growth, harvesting with mutation multipliers, tool upgrades,
-- and the physical crop pickups that feed the delivery cart.

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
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

local function characterRoot(player: Player): BasePart?
	local character = player.Character
	if not character then return nil end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then return root end
	return nil
end

local function withinDistance(player: Player, target: BasePart, maxDist: number): boolean
	local root = characterRoot(player)
	if not root then return false end
	return (root.Position - target.Position).Magnitude <= maxDist
end

-- force=true always sends; force=false throttles to once per 0.15s per plot
local function syncPlot(plot: PlotState, force: boolean?)
	local id = plot.part.Name
	local now = Workspace:GetServerTimeNow()
	if not force and now - (lastSync[id] or 0) < 0.15 then
		return
	end
	lastSync[id] = now
	plot.part:SetAttribute("Crop",     plot.crop)
	plot.part:SetAttribute("Growth",   plot.growth)
	plot.part:SetAttribute("Watered",  plot.watered)
	plot.part:SetAttribute("Mutation", plot.mutation)
	local event = RemoteManager.GetEvent("PlotUpdated")
	if event then
		event:FireAllClients({
			plotId   = id,
			crop     = plot.crop,
			growth   = plot.growth,
			watered  = plot.watered,
			mutation = plot.mutation,
		})
	end
end

-- ── World builder ────────────────────────────────────────────────────────────

local function ensureIsland()
	-- Remove any stale island from previous sessions so we always get a fresh one
	local old = Workspace:FindFirstChild("SkyIsland")
	if old then old:Destroy() end
	local oldDecor = Workspace:FindFirstChild("GreenhouseDecor")
	if oldDecor then oldDecor:Destroy() end
	local decor = Instance.new("Folder")
	decor.Name = "GreenhouseDecor"
	decor.Parent = Workspace

	local island = Instance.new("Part")
	island.Name       = "SkyIsland"
	island.Size       = Vector3.new(GameConfig.World.islandSize, 8, GameConfig.World.islandSize)
	island.Position   = Vector3.new(0, GameConfig.World.islandTopY - 4, 0)
	island.Material   = Enum.Material.SmoothPlastic
	island.Color      = GameConfig.Visual.grass
	island.Anchored   = true
	island.CanCollide = true
	island.Parent     = Workspace

	local plaza = Instance.new("Part")
	plaza.Name = "SpawnPlaza"
	plaza.Shape = Enum.PartType.Cylinder
	plaza.Size = Vector3.new(1, 18, 18)
	plaza.CFrame = CFrame.new(0, GameConfig.World.islandTopY + 0.45, 0)
		* CFrame.Angles(0, 0, math.rad(90))
	plaza.Material = Enum.Material.SmoothPlastic
	plaza.Color = GameConfig.Visual.cream
	plaza.Anchored = true
	plaza.CanCollide = true
	plaza.Parent = decor

	local centerPad = Instance.new("Part")
	centerPad.Name = "SpawnAccent"
	centerPad.Shape = Enum.PartType.Cylinder
	centerPad.Size = Vector3.new(0.25, 10, 10)
	centerPad.CFrame = CFrame.new(0, GameConfig.World.islandTopY + 1.05, 0)
		* CFrame.Angles(0, 0, math.rad(90))
	centerPad.Material = Enum.Material.Neon
	centerPad.Color = GameConfig.Visual.gold
	centerPad.Transparency = 0.18
	centerPad.Anchored = true
	centerPad.CanCollide = false
	centerPad.Parent = decor

	for index, position in ipairs({
		Vector3.new(-62, GameConfig.World.islandTopY - 10, -48),
		Vector3.new(62, GameConfig.World.islandTopY - 12, -48),
		Vector3.new(-64, GameConfig.World.islandTopY - 10, 44),
		Vector3.new(64, GameConfig.World.islandTopY - 12, 44),
		Vector3.new(-44, GameConfig.World.islandTopY - 14, 64),
		Vector3.new(44, GameConfig.World.islandTopY - 13, 64),
	}) do
		local cloud = Instance.new("Part")
		cloud.Name = "IslandCloud" .. tostring(index)
		cloud.Shape = Enum.PartType.Ball
		cloud.Size = Vector3.new(22, 10, 18)
		cloud.Position = position
		cloud.Material = Enum.Material.SmoothPlastic
		cloud.Color = if index % 2 == 0 then GameConfig.Visual.blush else GameConfig.Visual.cloud
		cloud.Transparency = 0.12
		cloud.Anchored = true
		cloud.CanCollide = false
		cloud.Parent = decor
	end

	local lighting = GameConfig.Visual.lighting
	Lighting.Brightness = lighting.brightness
	Lighting.Ambient = lighting.ambient
	Lighting.OutdoorAmbient = lighting.outdoorAmbient
	Lighting.ColorShift_Top = lighting.colorShiftTop
	Lighting.ClockTime = 10.5

	local bloom = Lighting:FindFirstChild("CozyBloom")
	if not bloom or not bloom:IsA("BloomEffect") then
		if bloom then bloom:Destroy() end
		bloom = Instance.new("BloomEffect")
		bloom.Name = "CozyBloom"
		bloom.Parent = Lighting
	end
	(bloom :: BloomEffect).Intensity = 0.25
	(bloom :: BloomEffect).Threshold = 1.1

	local atmosphere = Lighting:FindFirstChild("CozyAtmosphere")
	if not atmosphere or not atmosphere:IsA("Atmosphere") then
		if atmosphere then atmosphere:Destroy() end
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "CozyAtmosphere"
		atmosphere.Parent = Lighting
	end
	local cozyAtmosphere = atmosphere :: Atmosphere
	cozyAtmosphere.Density = 0.18
	cozyAtmosphere.Color = Color3.fromRGB(205, 225, 255)
	cozyAtmosphere.Decay = Color3.fromRGB(255, 232, 210)

	-- Move or create the SpawnLocation on top of the island
	local spawn = Workspace:FindFirstChild("SpawnLocation")
	if spawn and spawn:IsA("SpawnLocation") then
		spawn.Position = Vector3.new(0, GameConfig.World.islandTopY + 1, 0)
		spawn.Anchored = true
	else
		local s = Instance.new("SpawnLocation")
		s.Name      = "SpawnLocation"
		s.Size      = Vector3.new(6, 1, 6)
		s.Position  = Vector3.new(0, GameConfig.World.islandTopY + 1, 0)
		s.Anchored  = true
		s.Neutral   = true
		s.BrickColor = BrickColor.new("Bright green")
		s.Parent    = Workspace
	end

	-- Keep baseplate invisible but solid (safety net for dropped items)
	local bp = Workspace:FindFirstChild("Baseplate")
	if bp and bp:IsA("BasePart") then
		bp.Transparency = 1
		bp.CanCollide = true
		bp.Anchored = true
	end
end

local function gridPosition(index: number): Vector3
	local cfg = GameConfig.Plots
	local offset = cfg.layout[index]
	if not offset then
		error("[CoOp] FarmManager: missing plot layout at index " .. tostring(index))
	end
	return cfg.center + offset
end

local function attachPickupTouch(part: BasePart)
	part.Touched:Connect(function(hit: BasePart)
		if not hit:IsA("BasePart") then return end
		if part:GetAttribute("Collected") then return end
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character then return end
		local player = Players:GetPlayerFromCharacter(character)
		if not player then return end
		local cropName = part:GetAttribute("PickupCrop")
		if type(cropName) ~= "string" or not GameConfig.Crops[cropName] then return end
		local data = DataManager.GetData(player)
		if not data then return end
		part:SetAttribute("Collected", true)
		DataManager.AddCrate(player, cropName)
		DataManager.NotifyChanged(player)
		part:Destroy()
	end)
end

local function ensurePlots()
	local existingFolder = Workspace:FindFirstChild("GardenPlots")
	local folder: Folder
	if existingFolder and existingFolder:IsA("Folder") then
		folder = existingFolder
	else
		if existingFolder then existingFolder:Destroy() end
		folder = Instance.new("Folder")
		folder.Name = "GardenPlots"
		folder.Parent = Workspace
	end

	local desired = FarmManager.GetMaxPlotCount()
	for index = 1, desired do
		local name = "Plot" .. tostring(index)
		local part = folder:FindFirstChild(name)
		if not part or not part:IsA("Part") then
			if part then part:Destroy() end
			local p = Instance.new("Part")
			p.Name       = name
			p.Size       = GameConfig.Plots.size
			p.Position   = gridPosition(index)
			p.Material   = Enum.Material.SmoothPlastic
			p.Color      = GameConfig.Visual.soil
			p.Anchored   = true
			p.CanCollide = true
			p.Parent     = folder
			part = p

			-- Visible billboard label above each plot
			local bb = Instance.new("BillboardGui")
			bb.Name                    = "PlotLabel"
			bb.Size                    = UDim2.fromOffset(110, 30)
			bb.StudsOffsetWorldSpace   = Vector3.new(0, 2.4, 0)
			bb.AlwaysOnTop             = false
			bb.MaxDistance             = 45
			bb.Parent                  = p

			local lbl = Instance.new("TextLabel")
			lbl.Size                 = UDim2.fromScale(1, 1)
			lbl.BackgroundColor3     = GameConfig.Visual.wood
			lbl.BackgroundTransparency = 0.12
			lbl.Text                 = "🌱 Plot " .. tostring(index)
			lbl.TextColor3           = GameConfig.Visual.cream
			lbl.Font                 = Enum.Font.GothamBold
			lbl.TextScaled           = true
			lbl.TextWrapped          = true
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 8)
			corner.Parent = lbl
			lbl.Parent = bb
		end

		local p2 = part :: Part
		p2.Position = gridPosition(index)
		p2.Size = GameConfig.Plots.size
		p2.Material = Enum.Material.SmoothPlastic
		p2.Color = GameConfig.Visual.soil
		if not p2:FindFirstChild("PlanterFrame") then
			local frame = Instance.new("Model")
			frame.Name = "PlanterFrame"
			local railY = p2.Position.Y + p2.Size.Y / 2 - GameConfig.Plots.borderHeight / 2
			for _, rail in ipairs({
				{ "Front", Vector3.new(8, GameConfig.Plots.borderHeight, 0.8), Vector3.new(0, 0, -3.5) },
				{ "Back", Vector3.new(8, GameConfig.Plots.borderHeight, 0.8), Vector3.new(0, 0, 3.5) },
				{ "Left", Vector3.new(0.8, GameConfig.Plots.borderHeight, 6), Vector3.new(-3.5, 0, 0) },
				{ "Right", Vector3.new(0.8, GameConfig.Plots.borderHeight, 6), Vector3.new(3.5, 0, 0) },
			}) do
				local border = Instance.new("Part")
				border.Name = rail[1] :: string
				border.Size = rail[2] :: Vector3
				border.Position = p2.Position + Vector3.new(0, railY - p2.Position.Y, 0) + (rail[3] :: Vector3)
				border.Material = Enum.Material.SmoothPlastic
				border.Color = GameConfig.Visual.wood
				border.Anchored = true
				border.CanCollide = true
				border.Parent = frame
			end
			frame.Parent = p2
		end
		if not plots[name] or plots[name].part ~= p2 then
			local crop     = p2:GetAttribute("Crop")
			local growth   = p2:GetAttribute("Growth")
			local mutation = p2:GetAttribute("Mutation")
			plots[name] = {
				part     = p2,
				crop     = if type(crop)   == "string" then crop   else nil,
				growth   = if type(growth) == "number" then growth else 0,
				watered  = false,
				mutation = if type(mutation) == "string" then mutation else "Normal",
			}
			syncPlot(plots[name], true)
		end
	end

end

-- ── Public ───────────────────────────────────────────────────────────────────

function FarmManager.GetMaxPlotCount(): number
	local extra = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if DataManager.GetPassFlag(player, "ExtraPlotSlot") then
			extra += 1
		end
	end
	return math.min(GameConfig.Plots.maxCount, GameConfig.Plots.baseCount + extra)
end

-- ── Remotes ──────────────────────────────────────────────────────────────────

local function onPlantSeed(player: Player, plotId: string, cropName: string)
	local plot = plots[plotId]
	if not plot or plot.crop then return end
	local crop = GameConfig.Crops[cropName]
	if not crop then return end
	local data = DataManager.GetData(player)
	if not data then return end
	if (data.seedInventory[cropName] or 0) <= 0 then
		notify(player, "Buy " .. cropName .. " seeds first (press Seeds button).", "Warning")
		return
	end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then
		notify(player, "Move closer to the plot!", "Warning")
		return
	end
	if not DataManager.RemoveSeed(player, cropName) then return end
	DataManager.SetUnlockedSeed(player, cropName, true)
	plot.crop     = cropName
	plot.growth   = 0
	plot.watered  = false
	plot.mutation = "Normal"
	syncPlot(plot, true)
	DataManager.NotifyChanged(player)
end

local function onWaterPlant(player: Player, plotId: string)
	local plot = plots[plotId]
	if not plot or not plot.crop or plot.growth >= 1 then return end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then return end
	local data = DataManager.GetData(player)
	local tier  = if data then data.toolLevel else 1
	local boost = GameConfig.ToolEffects.waterBaseGrowth
		+ GameConfig.ToolEffects.waterTierGrowthBonus * (tier - 1)
	plot.growth  = math.min(1, plot.growth + boost)
	plot.watered = true
	TeamSessionManager.BumpCombo(player, "water")

	local aoe = GameConfig.ToolEffects.waterAoeRadiusByTier[tier] or 0
	if aoe > 0 then
		for _, other in pairs(plots) do
			if other ~= plot and other.crop and other.growth < 1 then
				if (other.part.Position - plot.part.Position).Magnitude <= aoe then
					other.growth  = math.min(1, other.growth + boost * 0.5)
					other.watered = true
				end
			end
		end
	end
	syncPlot(plot, true)
end

local function spawnCropPickup(plot: PlotState, cropName: string, mutation: string)
	local crop = GameConfig.Crops[cropName]
	if not crop then return end
	local part = Instance.new("Part")
	part.Name         = "CropPickup_" .. cropName
	part.Size         = Vector3.new(2, 2, 2)
	part.Position     = plot.part.Position + Vector3.new(0, 4, 0)
	part.Material     = Enum.Material.Neon
	part.Color        = crop.color
	part.CanCollide   = true
	part.Anchored     = false
	local physicalProperties = part.CurrentPhysicalProperties
	part.CustomPhysicalProperties = PhysicalProperties.new(
		physicalProperties.Density,
		physicalProperties.Friction,
		GameConfig.Plots.pickupElasticity,
		physicalProperties.FrictionWeight,
		physicalProperties.ElasticityWeight
	)
	part:SetAttribute("PickupCrop",     cropName)
	part:SetAttribute("PickupMutation", mutation)
	part:SetAttribute("NoDespawn",      true)
	part.AssemblyLinearVelocity = Vector3.new(0, 10, 0)
	part.Parent = Workspace
	attachPickupTouch(part)
end

local function awardHarvest(player: Player, plot: PlotState)
	local data = DataManager.GetData(player)
	if not data then return end
	local cropName = plot.crop
	if not cropName then return end
	local crop = GameConfig.Crops[cropName]
	if not crop then return end
	local mutMult = crop.mutation[string.lower(plot.mutation)] or 1
	local combo   = TeamSessionManager.GetMultiplier()
	local rebirth = DataManager.GetRebirthMultiplier(data)
	local reward  = math.floor(crop.sellValue * mutMult * combo * rebirth)

	DataManager.AddCoins(player, reward)
	DataManager.AddHarvest(player)
	DataManager.SetFirstHarvest(player)
	TeamSessionManager.BumpCombo(player, "harvest")
	spawnCropPickup(plot, cropName, plot.mutation)

	plot.crop     = nil
	plot.growth   = 0
	plot.watered  = false
	plot.mutation = "Normal"
	syncPlot(plot, true)
	DataManager.NotifyChanged(player)
end

local function onHarvestPlant(player: Player, plotId: string)
	local plot = plots[plotId]
	if not plot or not plot.crop or plot.growth < 1 then return end
	if not withinDistance(player, plot.part, GameConfig.Plots.maxInteractionDistance) then return end
	local data = DataManager.GetData(player)
	if not data then return end
	local root   = characterRoot(player)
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
	for _, target in ipairs(targets) do awardHarvest(player, target) end
	if #targets > 1 then
		notify(player, "Mega harvest!  " .. tostring(#targets) .. " crops!", "Success")
	end
end

local function onBuyTool(player: Player, toolName: string)
	local data = DataManager.GetData(player)
	if not data then return end
	local tool = GameConfig.Tools[toolName]
	if not tool then return end
	local cur = if toolName == "wateringCan" then data.toolLevel else data.basketLevel
	if cur >= #tool.tiers then
		notify(player, tool.name .. " is already maxed.", "Info")
		return
	end
	local next = tool.tiers[cur + 1]
	if not next then return end
	if data.coins < next.cost then
		notify(player, "Not enough coins.", "Warning")
		return
	end
	data.coins -= next.cost
	if toolName == "wateringCan" then data.toolLevel = cur + 1 else data.basketLevel = cur + 1 end
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)
	notify(player, tool.name .. " → " .. next.name .. "!", "Success")
end

-- ── Weather reactions ─────────────────────────────────────────────────────────

local function applyBubbleRain()
	for _, plot in pairs(plots) do
		if plot.crop and plot.growth < 1 and plot.part.Parent then
			plot.growth  = math.min(1, plot.growth + 0.5)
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
	notify(nil, "Starfall!  Mature crops may have mutated.", "Info")
end

-- ── Heartbeat ────────────────────────────────────────────────────────────────

local function onHeartbeat(dt: number)
	for _, plot in pairs(plots) do
		if plot.crop and plot.part.Parent then
			local crop = GameConfig.Crops[plot.crop]
			if crop then
				plot.growth = math.min(1,
					plot.growth + (dt / crop.growTime) * WeatherManager.GetGrowthBoost())
				syncPlot(plot) -- throttled (force=nil → false)
			end
		end
	end

	local wt = WeatherManager.GetCurrentType()
	if wt ~= lastWeatherType then
		if wt == "BubbleRain" then applyBubbleRain()
		elseif wt == "Starfall" then applyStarfall() end
		lastWeatherType = wt
	end
end

-- ── Init ─────────────────────────────────────────────────────────────────────

local function bindEvent(name: string, handler: (Player, ...any) -> ())
	local ev = RemoteManager.GetEvent(name)
	if ev then ev.OnServerEvent:Connect(handler) end
end

function FarmManager.Init()
	if initialized then return end
	initialized = true
	RemoteManager.Init()

	ensureIsland()
	ensurePlots()
	print("[CoOp] FarmManager: island + " .. tostring(FarmManager.GetMaxPlotCount()) .. " plots created")

	local function safe(label: string, fn: () -> ())
		local ok, err = pcall(fn)
		if not ok then warn("[CoOp] " .. label .. " failed: " .. tostring(err)) end
	end
	safe("DataManager", DataManager.Init)
	safe("TeamSessionManager", TeamSessionManager.Init)
	safe("WeatherManager",     WeatherManager.Init)

	bindEvent("PlantSeed",    onPlantSeed)
	bindEvent("WaterPlant",   onWaterPlant)
	bindEvent("HarvestPlant", onHarvestPlant)
	bindEvent("BuyTool",      onBuyTool)

	Players.PlayerAdded:Connect(function()
		ensurePlots() -- re-run if ExtraPlotSlot pass holder joins
	end)

	RunService.Heartbeat:Connect(onHeartbeat)
	print("[CoOp] FarmManager: boot complete")
end

local ok, err = pcall(FarmManager.Init)
if not ok then warn("[CoOp] FarmManager.Init threw: " .. tostring(err)) end
return FarmManager
