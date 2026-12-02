--!strict
-- StarterPlayer/StarterPlayerScripts/FarmVisuals.client.luau
-- Client-side farm visuals: smooth crop growth via TweenService, cheery SFX,
-- floating popups, and a bright progress ring above every plot. Reacts to
-- server PlotUpdated pushes and plays sounds for the local player's own
-- actions so every interaction feels snappy on mobile and PC.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
	},
} = {}

local connections: { RBXScriptConnection } = {}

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
	return Color3.white
end

local function buildCropModel(cropName: string, mutation: string): Model
	local crop = GameConfig.Crops[cropName]
	local model = Instance.new("Model")
	model.Name = "CropVisual"

	local stem = Instance.new("Part")
	stem.Name = "Stem"
	stem.Size = Vector3.new(0.4, 2, 0.4)
	stem.Position = Vector3.new(0, 1, 0)
	stem.Material = Enum.Material.Plant
	stem.Color = Color3.fromRGB(70, 140, 60)
	stem.CanCollide = false
	stem.Anchored = true
	stem.Parent = model

	local fruit = Instance.new("Part")
	fruit.Name = "Fruit"
	fruit.Size = Vector3.new(1.4, 1.4, 1.4)
	fruit.Position = Vector3.new(0, 2.6, 0)
	fruit.Material = Enum.Material.Neon
	fruit.Color = if mutation == "Normal" then (if crop then crop.color else Color3.white) else mutationColor(mutation)
	fruit.CanCollide = false
	fruit.Anchored = true
	fruit.Parent = model

	return model
end

local function buildRing(plot: Part): (BillboardGui, Frame, TextLabel)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ProgressRing"
	billboard.MaxDistance = 45
	billboard.Size = UDim2.fromScale(0.05, 0.05)
	billboard.StudsOffsetWorldSpace = plot.Position + Vector3.new(0, 6.5, 0)

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.new(0.15, 0.1, 0.2)
	frame.BackgroundTransparency = 0.35
	frame.Parent = billboard

	local corner = Instance.new("UICorner", frame)
	corner.CornerRadius = UDim.new(0, 12)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.AnchorPoint = Vector2.new(0, 0)
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(255, 220, 80)
	fill.Parent = frame

	local fillCorner = Instance.new("UICorner", fill)
	fillCorner.CornerRadius = UDim.new(0, 8)

	local label = Instance.new("TextLabel")
	label.Name = "Percent"
	label.Text = "0%"
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.white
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
		}
		plotVisuals[plot] = state
	end

	if not cropName then
		if state.crop then
			state.crop:Destroy()
			state.crop = nil
		end
		setFill(state, 0)
		return
	end

	local cropModel = state.crop
	if not cropModel then
		cropModel = buildCropModel(cropName, mutation)
		cropModel.Parent = plot
		state.crop = cropModel
	end

	if state.lastMutation ~= mutation and cropModel then
		local fruit = cropModel:FindFirstChild("Fruit")
		if fruit and fruit:IsA("Part") then
			fruit.Color = mutationColor(mutation)
		end
		state.lastMutation = mutation
	end

	local targetScale = 0.35 + growth * 0.75
	TweenService:Create(
		cropModel,
		TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = Vector3.new(targetScale, targetScale, targetScale) }
	):Play()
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

function FarmVisuals.Init()
	local plotFolder = Workspace:FindFirstChild("GardenPlots")
	if plotFolder then
		for _, child in ipairs(plotFolder:GetChildren()) do
			if child:IsA("Part") then
				local cropName = child:GetAttribute("Crop")
				local growth = child:GetAttribute("Growth")
				local mutation = child:GetAttribute("Mutation")
				updateVisual(
					child,
					if type(cropName) == "string" then cropName else nil,
					if type(growth) == "number" then growth else 0,
					false,
					if type(mutation) == "string" then mutation else "Normal"
				)
			end
		end
		local childAdded = plotFolder.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Part") then
				local cropName = child:GetAttribute("Crop")
				updateVisual(
					child,
					if type(cropName) == "string" then cropName else nil,
					0,
					false,
					"Normal"
				)
			end
		end)
		table.insert(connections, childAdded)
	end

	local plotRemote = ClientRemotes.Get("PlotUpdated")
	if plotRemote and plotRemote:IsA("RemoteEvent") then
		local connection = (plotRemote :: RemoteEvent).OnClientEvent:Connect(onPlotUpdated)
		table.insert(connections, connection)
	end

	bindActionSound("PlantSeed", "plant", "Planted!", Color3.fromRGB(150, 255, 150))
	bindActionSound("WaterPlant", "water", "Splash!", Color3.fromRGB(120, 180, 255))
	bindActionSound("HarvestPlant", "harvest", "+Coins!", Color3.fromRGB(255, 215, 0))
end

FarmVisuals.Init()
