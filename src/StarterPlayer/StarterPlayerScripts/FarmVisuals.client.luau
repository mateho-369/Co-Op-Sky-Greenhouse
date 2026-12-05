--!strict
-- StarterPlayer/StarterPlayerScripts/FarmVisuals.client.luau
-- Client-side farm visuals: smooth crop growth via TweenService, cheery SFX,
-- floating popups, and a bright progress ring above every plot. Reacts to
-- server PlotUpdated pushes and plays sounds for the local player's own
-- actions so every interaction feels snappy on mobile and PC.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local ClientRemotes = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientRemotes"))
local ClientAudio = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientAudio"))
local FloatingPopup = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("FloatingPopup"))

local FarmVisuals = {}

local player = Players.LocalPlayer

local plotVisuals: {
	[Part]: {
		crop: Model?,
		ring: BillboardGui?,
		fill: Frame?,
		percent: TextLabel?,
		lastMutation: string?,
		lastStage: number?,
		wasWatered: boolean,
	},
} = {}

local connections: { RBXScriptConnection } = {}

local seedInventory: { [string]: number } = {}
local actionCooldown: { [string]: number } = {}
local ACTION_COOLDOWN = 0.35

local function plotPart(plotId: string): Part?
	local folder = Workspace:FindFirstChild("GardenPlots")
	if not folder then
		return nil
	end
	local part = folder:FindFirstChild(plotId)
	if part and part:IsA("Part") then
		return part
	end
	return nil
end

local function mutationColor(mutation: string): Color3
	if mutation == "Golden" then
		return Color3.fromRGB(255, 200, 60)
	elseif mutation == "Galaxy" then
		return Color3.fromRGB(170, 120, 255)
	end
	return Color3.new(1, 1, 1)
end

local function buildCropModel(cropName: string, mutation: string, stage: number): Model
	local crop = GameConfig.Crops[cropName]
	local model = Instance.new("Model")
	model.Name = "CropVisual"

	local stemHeight = if stage == 1 then 0.8 elseif stage == 2 then 1.5 else 2.2
	local fruitSize = if stage == 1 then 0.65 elseif stage == 2 then 1.15 else 2.1
	-- Realistic stem color
	local stemColor = Color3.fromRGB(60, 120, 50)

	-- Thick stem
	local stem = Instance.new("Part")
	stem.Name = "Stem"
	stem.Size = Vector3.new(0.35, stemHeight, 0.35)
	stem.Position = Vector3.new(0, stemHeight / 2, 0)
	stem.Material = Enum.Material.SmoothPlastic
	stem.Color = stemColor
	stem.CanCollide = false
	stem.Anchored = true
	stem.Parent = model

	-- A second thinner top segment for a more natural stalk
	if stage >= 2 then
		local top = Instance.new("Part")
		top.Name = "TopStem"
		top.Size = Vector3.new(0.22, stemHeight * 0.4, 0.22)
		top.Position = Vector3.new(0, stemHeight + stemHeight * 0.2, 0)
		top.Material = Enum.Material.SmoothPlastic
		top.Color = stemColor
		top.CanCollide = false
		top.Anchored = true
		top.Parent = model
	end

	-- Small soil mound under the stem for a planted look
	local mound = Instance.new("Part")
	mound.Name = "SoilMound"
	mound.Shape = Enum.PartType.Cylinder
	mound.Size = Vector3.new(1.4, 0.3, 1.4)
	mound.Position = Vector3.new(0, 0.15, 0)
	mound.Material = Enum.Material.SmoothPlastic
	mound.Color = Color3.fromRGB(74, 50, 34)
	mound.CanCollide = false
	mound.Anchored = true
	mound.Parent = model

	-- Fruit / blossom: glossy material for a vibrant, premium look
	local fruit = Instance.new("Part")
	fruit.Name = "Fruit"
	fruit.Shape = Enum.PartType.Cylinder
	fruit.Size = Vector3.new(fruitSize, fruitSize * 0.9, fruitSize)
	fruit.Position = Vector3.new(0, stemHeight + fruitSize * 0.55, 0)
	fruit.Material = Enum.Material.Neon
	fruit.Color = if mutation == "Normal" then (if crop then crop.color else Color3.new(1, 1, 1)) else mutationColor(mutation)
	fruit.CanCollide = false
	fruit.Anchored = true
	fruit.Parent = model

	-- Realistic leaves: multiple angled leaves at different heights
	if stage >= 2 then
		local leafPositions = {
			{ x = -0.6, y = 0.5, z = 0, rot = -40 },
			{ x = 0.6, y = 0.5, z = 0, rot = 40 },
			{ x = 0, y = 0.75, z = -0.55, rot = 25 },
			{ x = 0, y = 0.75, z = 0.55, rot = -25 },
		}
		local count = if stage == 2 then 2 else 4
		for index = 1, count do
			local lp = leafPositions[index]
			local leaf = Instance.new("Part")
			leaf.Name = "Leaf" .. tostring(index)
			leaf.Shape = Enum.PartType.Cylinder
			leaf.Size = Vector3.new(0.9, 0.18, 0.45)
			leaf.CFrame = CFrame.new(lp.x, stemHeight * lp.y, lp.z)
				* CFrame.Angles(0, math.rad(lp.rot), 0)
			leaf.Material = Enum.Material.SmoothPlastic
			leaf.Color = Color3.fromRGB(50, 165, 80)
			leaf.CanCollide = false
			leaf.Anchored = true
			leaf.Parent = model
		end
	end

	if stage == 3 then
		local sparkles = Instance.new("Sparkles")
		sparkles.Name = "RipeSparkles"
		sparkles.SparkleColor = Color3.fromRGB(255, 245, 180)
		sparkles.Parent = fruit
	end

	return model
end

local function buildRing(plot: Part): (BillboardGui, Frame, TextLabel)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ProgressRing"
	billboard.MaxDistance = 50
	billboard.Size = UDim2.fromOffset(140, 36)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(40, 35, 55)
	frame.BackgroundTransparency = 0.25
	frame.Parent = billboard

	local corner = Instance.new("UICorner", frame)
	corner.CornerRadius = UDim.new(0, 14)

	local stroke = Instance.new("UIStroke", frame)
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Thickness = 2
	stroke.Transparency = 0.4

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.AnchorPoint = Vector2.new(0, 0)
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(255, 215, 90)
	fill.Parent = frame

	local fillCorner = Instance.new("UICorner", fill)
	fillCorner.CornerRadius = UDim.new(0, 10)

	local label = Instance.new("TextLabel")
	label.Name = "Percent"
	label.Text = "0%"
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.new(1, 1, 1)
	label.BackgroundTransparency = 1
	label.Parent = frame

	billboard.Parent = plot
	return billboard, fill, label
end

local function setFill(state: { fill: Frame?, percent: TextLabel? }, growth: number)
	if state.fill then
		state.fill.Size = UDim2.fromScale(growth, 1)
	end
	if state.percent then
		state.percent.Text = math.floor(growth * 100) .. "%"
	end
end

local function spawnWaterSplash(plot: Part)
	for _ = 1, 9 do
		local droplet = Instance.new("Part")
		droplet.Name = "WaterSplash"
		droplet.Shape = Enum.PartType.Ball
		droplet.Size = Vector3.new(0.22, 0.22, 0.22)
		local startX = math.random(-2, 2)
		local startZ = math.random(-2, 2)
		droplet.Position = plot.Position + Vector3.new(startX, plot.Size.Y / 2 + 1.2, startZ)
		droplet.Material = Enum.Material.Neon
		droplet.Color = Color3.fromRGB(120, 200, 255)
		droplet.Transparency = 0.3
		droplet.Anchored = true
		droplet.CanCollide = false
		droplet.Parent = Workspace
		TweenService:Create(
			droplet,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Position = droplet.Position + Vector3.new(0, -0.8, 0),
				Transparency = 1,
				Size = Vector3.new(0.1, 0.1, 0.1),
			}
		):Play()
		Debris:AddItem(droplet, 0.5)
	end
end

local function spawnHarvestSparkles(plot: Part, color: Color3)
	for _ = 1, 14 do
		local spark = Instance.new("Part")
		spark.Name = "HarvestSpark"
		spark.Shape = Enum.PartType.Ball
		spark.Size = Vector3.new(0.3, 0.3, 0.3)
		local angle = math.random() * math.pi * 2
		local radius = math.random(0.5, 2)
		spark.Position = plot.Position + Vector3.new(
			math.cos(angle) * radius,
			plot.Size.Y / 2 + 1.5,
			math.sin(angle) * radius
		)
		spark.Material = Enum.Material.Neon
		spark.Color = color
		spark.Transparency = 0.2
		spark.Anchored = true
		spark.CanCollide = false
		spark.Parent = Workspace
		local target = spark.Position + Vector3.new(
			math.cos(angle) * 2,
			math.random(3, 7),
			math.sin(angle) * 2
		)
		TweenService:Create(
			spark,
			TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = target, Transparency = 1, Size = Vector3.new(0.1, 0.1, 0.1) }
		):Play()
		Debris:AddItem(spark, 0.75)
	end
	-- A burst of Sparkles on the plot
	local burst = Instance.new("Sparkles")
	burst.Name = "HarvestBurst"
	burst.SparkleColor = color
	burst.Parent = plot
	Debris:AddItem(burst, 0.6)
end

local function spawnPlantBurst(plot: Part)
	for _ = 1, 6 do
		local spark = Instance.new("Part")
		spark.Name = "PlantSpark"
		spark.Shape = Enum.PartType.Ball
		spark.Size = Vector3.new(0.2, 0.2, 0.2)
		spark.Position = plot.Position + Vector3.new(math.random(-1, 1), plot.Size.Y / 2 + 1, math.random(-1, 1))
		spark.Material = Enum.Material.Neon
		spark.Color = Color3.fromRGB(150, 255, 150)
		spark.Transparency = 0.4
		spark.Anchored = true
		spark.CanCollide = false
		spark.Parent = Workspace
		TweenService:Create(
			spark,
			TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = spark.Position + Vector3.new(0, 3, 0), Transparency = 1 }
		):Play()
		Debris:AddItem(spark, 0.55)
	end
end

local function updateVisual(plot: Part, cropName: string?, growth: number, watered: boolean, mutation: string)
	local state = plotVisuals[plot]
	if not state then
		local ring, fill, percent = buildRing(plot)
		state = {
			crop = nil,
			ring = ring,
			fill = fill,
			percent = percent,
			lastMutation = nil,
			lastStage = nil,
			wasWatered = false,
		}
		plotVisuals[plot] = state
	end

	if not cropName then
		if state.crop then
			state.crop:Destroy()
			state.crop = nil
		end
		if state.ring then state.ring.Enabled = false end
		state.lastStage = nil
		state.lastMutation = nil
		state.wasWatered = false
		setFill(state, 0)
		return
	end

	if state.ring then state.ring.Enabled = true end
	if watered and not state.wasWatered then
		spawnWaterSplash(plot)
	end
	state.wasWatered = watered

	local targetScale = 0.35 + growth * 0.75
	local stage = if growth < 0.34 then 1 elseif growth < 0.7 then 2 else 3
	local cropModel = state.crop
	local rebuilt = not cropModel or state.lastStage ~= stage
	if rebuilt then
		if cropModel then cropModel:Destroy() end
		cropModel = buildCropModel(cropName, mutation, stage)
		cropModel.Parent = plot
		-- Parts are authored around the world origin, so move the whole model up
		-- onto the plot surface before scaling around its pivot.
		cropModel:PivotTo(CFrame.new(plot.Position + Vector3.new(0, plot.Size.Y / 2, 0)))
		local scaleValue = Instance.new("NumberValue")
		scaleValue.Name = "ScaleFactor"
		scaleValue.Value = 0.1
		scaleValue.Changed:Connect(function(value: number)
			if cropModel and cropModel.Parent then
				cropModel:ScaleTo(value)
			end
		end)
		scaleValue.Parent = cropModel
		cropModel:ScaleTo(0.1)
		state.crop = cropModel
		state.lastStage = stage
		local pop = TweenService:Create(
			scaleValue,
			TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Value = targetScale * 1.15 }
		)
		pop.Completed:Connect(function(playbackState: Enum.PlaybackState)
			if playbackState == Enum.PlaybackState.Completed and scaleValue.Parent then
				TweenService:Create(
					scaleValue,
					TweenInfo.new(0.16, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out),
					{ Value = targetScale }
				):Play()
			end
		end)
		pop:Play()
	end

	cropModel = state.crop
	if state.lastMutation ~= mutation and cropModel then
		local fruit = cropModel:FindFirstChild("Fruit")
		if fruit and fruit:IsA("Part") then
			local crop = GameConfig.Crops[cropName]
			fruit.Color = if mutation == "Normal"
				then (if crop then crop.color else Color3.new(1, 1, 1))
				else mutationColor(mutation)
		end
		state.lastMutation = mutation
	end

	local scaleValue = cropModel and cropModel:FindFirstChild("ScaleFactor")
	if not rebuilt and scaleValue and scaleValue:IsA("NumberValue") then
		TweenService:Create(
			scaleValue,
			TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Value = targetScale }
		):Play()
	end
	local fruit = cropModel:FindFirstChild("Fruit")
	if fruit and fruit:IsA("Part") then
		fruit.Transparency = growth < 0.3 and 1 or 0
	end

	if state.fill then
		state.fill.BackgroundColor3 = if watered
			then Color3.fromRGB(120, 200, 255)
			else Color3.fromRGB(255, 220, 80)
	end
	setFill(state, growth)
end

local function isLocalPlayer(sender: Player?): boolean
	return sender == player
end

local function plotPosition(plotId: any): Vector3?
	if type(plotId) ~= "string" then
		return nil
	end
	local plot = plotPart(plotId)
	if plot then
		return plot.Position
	end
	return nil
end

local function onPlotUpdated(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local plotId = payload.plotId
	if type(plotId) ~= "string" then
		return
	end
	local plot = plotPart(plotId)
	if not plot then
		return
	end
	local cropName = payload.crop
	local growth = payload.growth
	local watered = payload.watered
	local mutation = payload.mutation
	updateVisual(
		plot,
		if type(cropName) == "string" then cropName else nil,
		if type(growth) == "number" then growth else 0,
		watered == true,
		if type(mutation) == "string" then mutation else "Normal"
	)
end

local function bindActionSound(remoteName: string, soundName: string, popupText: string?, popupColor: Color3?)
	local remote = ClientRemotes.Get(remoteName)
	if not remote or not remote:IsA("RemoteEvent") then
		return
	end
	local remoteEvent = remote :: RemoteEvent
	local connection = remoteEvent.OnClientEvent:Connect(function(sender: Player?, plotId: any)
		if not isLocalPlayer(sender) then
			return
		end
		ClientAudio.Play(soundName)
		if popupText and popupColor then
			local position = plotPosition(plotId)
			if position then
				FloatingPopup.SpawnText(position, popupText, popupColor)
			end
		end
	end)
	table.insert(connections, connection)
end

local function pickSeed(): string?
	for _, name in ipairs(GameConfig.CropList) do
		if (seedInventory[name] or 0) > 0 then
			return name
		end
	end
	return nil
end

local function plotFromHit(instance: Instance?): Part?
	local folder = Workspace:FindFirstChild("GardenPlots")
	if not folder or not instance then
		return nil
	end
	local candidate = instance
	while candidate and candidate ~= folder do
		if candidate:IsA("BasePart") and candidate.Name:match("^Plot%d+$") and candidate.Parent == folder then
			return candidate :: Part
		end
		candidate = candidate.Parent
	end
	return nil
end

local function onPlotClick(plot: Part)
	local now = os.clock()
	if (actionCooldown[plot.Name] or 0) > now then
		return
	end
	actionCooldown[plot.Name] = now + ACTION_COOLDOWN

	local crop = plot:GetAttribute("Crop")
	local growth = plot:GetAttribute("Growth") or 0
	local popupPos = plot.Position + Vector3.new(0, 4, 0)

	if crop == nil then
		local seed = pickSeed()
		if not seed then
			ClientAudio.Play("error")
			FloatingPopup.SpawnText(popupPos, "Buy seeds!", Color3.fromRGB(255, 120, 120))
			return
		end
		local remote = ClientRemotes.Get("PlantSeed")
		if remote and remote:IsA("RemoteEvent") then
			(remote :: RemoteEvent):FireServer(plot.Name, seed)
		end
		ClientAudio.Play("plant")
		spawnPlantBurst(plot)
		FloatingPopup.SpawnText(popupPos, "Planted!", Color3.fromRGB(150, 255, 150))
	elseif growth < 1 then
		local remote = ClientRemotes.Get("WaterPlant")
		if remote and remote:IsA("RemoteEvent") then
			(remote :: RemoteEvent):FireServer(plot.Name)
		end
		ClientAudio.Play("water", nil, 1.15)
		spawnWaterSplash(plot)
		FloatingPopup.SpawnText(popupPos, "+Speed!", Color3.fromRGB(120, 180, 255))
	else
		local remote = ClientRemotes.Get("HarvestPlant")
		if remote and remote:IsA("RemoteEvent") then
			(remote :: RemoteEvent):FireServer(plot.Name)
		end
		ClientAudio.Play("harvest")
		spawnHarvestSparkles(plot, Color3.fromRGB(255, 215, 0))
		FloatingPopup.SpawnText(popupPos, "+Coins!", Color3.fromRGB(255, 215, 0))
	end
end

local function onInputBegan(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local screenPos = if input.UserInputType == Enum.UserInputType.Touch then input.Position else UserInputService:GetMouseLocation()
	local ray = camera:ScreenPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Blacklist
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	local result = Workspace:Raycast(ray.Origin, ray.Direction * 250, params)
	if result then
		local plot = plotFromHit(result.Instance)
		if plot then
			onPlotClick(plot)
		end
	end
end

local function onPlayerData(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local data = payload.data
	if type(data) == "table" and type(data.seedInventory) == "table" then
		seedInventory = data.seedInventory
	end
end

local observedPlotFolders: { [Instance]: boolean } = {}

local function watchPlotFolder(plotFolder: Instance)
	if observedPlotFolders[plotFolder] then
		return
	end
	observedPlotFolders[plotFolder] = true

	local function initializePlot(child: Instance)
		if not child:IsA("Part") then
			return
		end
		local cropName = child:GetAttribute("Crop")
		local growth = child:GetAttribute("Growth")
		local mutation = child:GetAttribute("Mutation")
		updateVisual(
			child,
			if type(cropName) == "string" then cropName else nil,
			if type(growth) == "number" then growth else 0,
			child:GetAttribute("Watered") == true,
			if type(mutation) == "string" then mutation else "Normal"
		)
	end

	for _, child in ipairs(plotFolder:GetChildren()) do
		initializePlot(child)
	end
	table.insert(connections, plotFolder.ChildAdded:Connect(initializePlot))
end

function FarmVisuals.Init()
	local plotFolder = Workspace:FindFirstChild("GardenPlots")
	if plotFolder then
		watchPlotFolder(plotFolder)
	end
	table.insert(connections, Workspace.ChildAdded:Connect(function(child: Instance)
		if child.Name == "GardenPlots" and child:IsA("Folder") then
			watchPlotFolder(child)
		end
	end))

	local plotRemote = ClientRemotes.Get("PlotUpdated")
	if plotRemote and plotRemote:IsA("RemoteEvent") then
		local connection = (plotRemote :: RemoteEvent).OnClientEvent:Connect(onPlotUpdated)
		table.insert(connections, connection)
	end

	-- Keep the local player's seed inventory current so click-to-plant can
	-- choose which seed to drop into an empty plot.
	local dataRemote = ClientRemotes.Get("PlayerDataUpdated")
	if dataRemote and dataRemote:IsA("RemoteEvent") then
		local connection = (dataRemote :: RemoteEvent).OnClientEvent:Connect(onPlayerData)
		table.insert(connections, connection)
	end

	local getFn = ClientRemotes.Get("GetPlayerData")
	if getFn and getFn:IsA("RemoteFunction") then
		local ok, data = pcall(function()
			return (getFn :: RemoteFunction):InvokeServer()
		end)
		if ok and type(data) == "table" and type(data.seedInventory) == "table" then
			seedInventory = data.seedInventory
		end
	end

	-- Click / tap a plot to plant, water, or harvest (action auto-chosen by plot state).
	UserInputService.InputBegan:Connect(onInputBegan)
end

FarmVisuals.Init()
