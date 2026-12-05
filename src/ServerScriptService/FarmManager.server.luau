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

local function buildDecorPart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	shape: Enum.PartType?,
	canCollide: boolean
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	if shape then p.Shape = shape end
	p.Anchored = true
	p.CanCollide = canCollide
	p.Parent = parent
	return p
end

local function buildTree(parent: Instance, x: number, z: number, topY: number, scale: number)
	local top = topY
	local s = scale
	-- Trunk: a taller, slightly tapered cylinder for a natural look.
	buildDecorPart("Trunk", Vector3.new(1.5 * s, 8 * s, 1.5 * s),
		CFrame.new(x, top - 4 * s, z), GameConfig.Visual.bark,
		Enum.Material.Wood, parent, Enum.PartType.Cylinder, true)
	-- Lower canopy layer (dense, wide)
	for _, offset in ipairs({
		Vector3.new(0, 4.5 * s, 0),
		Vector3.new(2.4 * s, 4.0 * s, 0.6 * s),
		Vector3.new(-2.4 * s, 4.0 * s, 0.6 * s),
		Vector3.new(0.6 * s, 4.0 * s, 2.3 * s),
		Vector3.new(-0.6 * s, 4.0 * s, -2.3 * s),
	}) do
		local r = 3.6 * s
		buildDecorPart("Canopy", Vector3.new(r, r, r),
			CFrame.new(x + offset.X, top + offset.Y, z + offset.Z),
			if math.random() < 0.5 then GameConfig.Visual.leaf else GameConfig.Visual.leafDark,
			Enum.Material.SmoothPlastic, parent, Enum.PartType.Ball, false)
	end
	-- Upper canopy layer (taller, lighter) for depth
	for _, offset in ipairs({
		Vector3.new(0, 7 * s, 0),
		Vector3.new(1.8 * s, 6.5 * s, 0),
		Vector3.new(-1.8 * s, 6.5 * s, 0),
		Vector3.new(0, 6.5 * s, 1.8 * s),
	}) do
		local r = 2.8 * s
		buildDecorPart("CanopyTop", Vector3.new(r, r, r),
			CFrame.new(x + offset.X, top + offset.Y, z + offset.Z),
			GameConfig.Visual.leaf,
			Enum.Material.SmoothPlastic, parent, Enum.PartType.Ball, false)
	end
end

local function buildFlowerPatch(parent: Instance, x: number, z: number, topY: number)
	local flowerColors = { GameConfig.Visual.flowerPink, GameConfig.Visual.flowerYellow, GameConfig.Visual.flowerWhite, GameConfig.Visual.flowerBlue, GameConfig.Visual.blush }
	for _, offset in ipairs({
		Vector3.new(0, 0, 0), Vector3.new(1.5, 0, 0.5), Vector3.new(-1.5, 0, 0.7),
		Vector3.new(0.8, 0, -1.5), Vector3.new(-0.8, 0, -1.2), Vector3.new(1.2, 0, 1.2),
	}) do
		-- stem
		buildDecorPart("Stem", Vector3.new(0.2, 1.0, 0.2),
			CFrame.new(x + offset.X, topY + 0.5, z + offset.Z),
			GameConfig.Visual.leaf, Enum.Material.SmoothPlastic, parent, Enum.PartType.Cylinder, false)
		-- bloom
		buildDecorPart("Bloom", Vector3.new(0.8, 0.8, 0.8),
			CFrame.new(x + offset.X, topY + 1.2, z + offset.Z),
			flowerColors[math.random(1, #flowerColors)],
			Enum.Material.Neon, parent, Enum.PartType.Ball, false)
	end
end

local function buildBush(parent: Instance, x: number, z: number, topY: number, scale: number)
	local s = scale
	for _, offset in ipairs({
		Vector3.new(0, 0, 0), Vector3.new(1.6 * s, 0, 0.4 * s),
		Vector3.new(-1.6 * s, 0, 0.4 * s), Vector3.new(0, 0, 1.6 * s),
		Vector3.new(0.6 * s, 0.4 * s, -1.2 * s), Vector3.new(-0.8 * s, 0.5 * s, 1.0 * s),
	}) do
		buildDecorPart("Bush", Vector3.new(2.3 * s, 2.3 * s, 2.3 * s),
			CFrame.new(x + offset.X, topY + 1.15 * s, z + offset.Z),
			if math.random() < 0.5 then GameConfig.Visual.leaf else GameConfig.Visual.leafDark,
			Enum.Material.SmoothPlastic, parent, Enum.PartType.Ball, false)
	end
end

local function ensureIsland()
	-- Remove any stale island from previous sessions so we always get a fresh one
	local old = Workspace:FindFirstChild("SkyIsland")
	if old then old:Destroy() end
	local oldDecor = Workspace:FindFirstChild("GreenhouseDecor")
	if oldDecor then oldDecor:Destroy() end
	local decor = Instance.new("Folder")
	decor.Name = "GreenhouseDecor"
	decor.Parent = Workspace

	local topY = GameConfig.World.islandTopY
	local half = GameConfig.World.islandSize / 2

	-- Main grass island body
	local island = Instance.new("Part")
	island.Name       = "SkyIsland"
	island.Size       = Vector3.new(GameConfig.World.islandSize, 8, GameConfig.World.islandSize)
	island.Position   = Vector3.new(0, topY - 4, 0)
	island.Material   = Enum.Material.SmoothPlastic
	island.Color      = GameConfig.Visual.grass
	island.Anchored   = true
	island.CanCollide = true
	island.Parent     = Workspace

	-- A darker grass patch variation for visual depth
	local patch = Instance.new("Part")
	patch.Name = "GrassPatch"
	patch.Size = Vector3.new(50, 8.2, 50)
	patch.Position = Vector3.new(-20, topY - 3.9, 10)
	patch.Material = Enum.Material.SmoothPlastic
	patch.Color = GameConfig.Visual.grassDark
	patch.Anchored = true
	patch.CanCollide = false
	patch.Transparency = 0.25
	patch.Parent = decor

	-- Stone border ring around the island edge (a low stone wall for a real garden feel)
	for index = 1, 56 do
		local angle = (index - 1) * (math.pi * 2 / 56)
		local radius = half - 2
		local x = math.cos(angle) * radius
		local z = math.sin(angle) * radius
		local sz = if index % 4 == 0 then 4 else 3
		buildDecorPart("BorderStone" .. tostring(index),
			Vector3.new(sz, 1.6, sz),
			CFrame.new(x, topY + 0.8, z),
			if index % 3 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone,
			Enum.Material.SmoothPlastic, decor, nil, true)
	end

	-- Spawn plaza (stone circle)
	local plaza = Instance.new("Part")
	plaza.Name = "SpawnPlaza"
	plaza.Shape = Enum.PartType.Cylinder
	plaza.Size = Vector3.new(1, 18, 18)
	plaza.CFrame = CFrame.new(0, topY + 0.45, 0) * CFrame.Angles(0, 0, math.rad(90))
	plaza.Material = Enum.Material.SmoothPlastic
	plaza.Color = GameConfig.Visual.stone
	plaza.Anchored = true
	plaza.CanCollide = true
	plaza.Parent = decor

	-- Center accent pad
	local centerPad = Instance.new("Part")
	centerPad.Name = "SpawnAccent"
	centerPad.Shape = Enum.PartType.Cylinder
	centerPad.Size = Vector3.new(0.25, 10, 10)
	centerPad.CFrame = CFrame.new(0, topY + 1.05, 0) * CFrame.Angles(0, 0, math.rad(90))
	centerPad.Material = Enum.Material.Neon
	centerPad.Color = GameConfig.Visual.gold
	centerPad.Transparency = 0.18
	centerPad.Anchored = true
	centerPad.CanCollide = false
	centerPad.Parent = decor

	-- A winding stone path from spawn plaza toward the plots and the bridge
	for index, pos in ipairs({
		Vector3.new(0, topY + 0.6, 4),
		Vector3.new(0, topY + 0.6, 10),
		Vector3.new(0, topY + 0.6, 16),
		Vector3.new(0, topY + 0.6, 22),
		Vector3.new(0, topY + 0.6, 28),
	}) do
		local path = Instance.new("Part")
		path.Name = "PathStone" .. tostring(index)
		path.Size = Vector3.new(4, 0.4, 3)
		path.Position = pos + Vector3.new(math.random(-0.6, 0.6), 0, 0)
		path.Material = Enum.Material.SmoothPlastic
		path.Color = if index % 2 == 0 then GameConfig.Visual.stoneDark else GameConfig.Visual.stone
		path.Anchored = true
		path.CanCollide = true
		path.Parent = decor
	end

	-- Welcome arch at the spawn plaza (wooden gate with a sign)
	local archColor = GameConfig.Visual.wood
	for _, x in ipairs({ -4, 4 }) do
		buildDecorPart("WelcomePillar", Vector3.new(0.8, 6, 0.8),
			CFrame.new(x, topY + 3, 18), archColor,
			Enum.Material.SmoothPlastic, decor, nil, true)
	end
	buildDecorPart("WelcomeHeader", Vector3.new(10, 1, 1),
		CFrame.new(0, topY + 6.5, 18), GameConfig.Visual.woodDark,
		Enum.Material.SmoothPlastic, decor, nil, true)
	-- Welcome sign on the header
	local welcomeSign = buildDecorPart("WelcomeSign", Vector3.new(8, 2.2, 0.4),
		CFrame.new(0, topY + 6.5, 18.7), GameConfig.Visual.cream,
		Enum.Material.SmoothPlastic, decor, nil, false)
	local wsGui = Instance.new("SurfaceGui")
	wsGui.Face = Enum.NormalId.Front
	wsGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	wsGui.PixelsPerStud = 40
	wsGui.Parent = welcomeSign
	local wsText = Instance.new("TextLabel")
	wsText.Size = UDim2.fromScale(1, 1)
	wsText.BackgroundTransparency = 1
	wsText.Text = "🌿 CO-OP SKY GREENHOUSE 🌿"
	wsText.TextColor3 = GameConfig.Visual.wood
	wsText.Font = Enum.Font.GothamBold
	wsText.TextScaled = true
	wsText.Parent = wsGui

	-- A dirt underside layer beneath the grass for depth (revealed at edges).
	local dirt = Instance.new("Part")
	dirt.Name = "IslandDirt"
	dirt.Size = Vector3.new(GameConfig.World.islandSize + 2, 3, GameConfig.World.islandSize + 2)
	dirt.Position = Vector3.new(0, topY - 7.5, 0)
	dirt.Material = Enum.Material.SmoothPlastic
	dirt.Color = GameConfig.Visual.soilDark
	dirt.Anchored = true
	dirt.CanCollide = false
	dirt.Transparency = 0.15
	dirt.Parent = decor

	-- Decorative trees around the island edge (more, for a lush world)
	buildTree(decor, -55, -42, topY, 1.1)
	buildTree(decor, 55, -44, topY, 1.0)
	buildTree(decor, -50, 44, topY, 1.2)
	buildTree(decor, 52, 46, topY, 1.1)
	buildTree(decor, 0, -50, topY, 0.9)
	buildTree(decor, -58, 8, topY, 1.0)
	buildTree(decor, 58, 10, topY, 1.1)
	buildTree(decor, -18, -52, topY, 0.9)
	buildTree(decor, 20, -52, topY, 1.0)
	buildTree(decor, 0, 52, topY, 1.1)

	-- Bushes and flower patches for a lived-in garden feel (more variety)
	buildBush(decor, -30, -10, topY, 1.0)
	buildBush(decor, 32, 8, topY, 1.1)
	buildBush(decor, -40, 30, topY, 1.0)
	buildBush(decor, 40, -30, topY, 1.1)
	buildBush(decor, 10, 40, topY, 0.9)
	buildFlowerPatch(decor, -28, 20, topY)
	buildFlowerPatch(decor, 30, -18, topY)
	buildFlowerPatch(decor, -10, 35, topY)
	buildFlowerPatch(decor, 22, 28, topY)
	buildFlowerPatch(decor, -35, -28, topY)
	buildFlowerPatch(decor, 12, 14, topY)

	-- Cloud supports under the island (layered multi-puff clouds for depth)
	local cloudPositions = {
		Vector3.new(-50, topY - 12, -44),
		Vector3.new(52, topY - 14, -46),
		Vector3.new(-52, topY - 10, 46),
		Vector3.new(54, topY - 12, 44),
		Vector3.new(-38, topY - 16, 58),
		Vector3.new(40, topY - 15, 58),
		Vector3.new(0, topY - 18, -48),
	}
	for index, position in ipairs(cloudPositions) do
		-- Each cloud is a cluster of 3 puffs for a soft, voluminous look.
		local baseColor = if index % 2 == 0 then GameConfig.Visual.blush else GameConfig.Visual.cloud
		local puffs = {
			{ off = Vector3.new(0, 0, 0), size = Vector3.new(26, 12, 20) },
			{ off = Vector3.new(13, 1, 3), size = Vector3.new(20, 10, 16) },
			{ off = Vector3.new(-13, 1, -2), size = Vector3.new(20, 10, 16) },
		}
		for pi, puff in ipairs(puffs) do
			local cloud = Instance.new("Part")
			cloud.Name = "IslandCloud" .. tostring(index) .. "_" .. tostring(pi)
			cloud.Shape = Enum.PartType.Ball
			cloud.Size = puff.size
			cloud.Position = position + puff.off
			cloud.Material = Enum.Material.SmoothPlastic
			cloud.Color = baseColor
			cloud.Transparency = 0.08
			cloud.Anchored = true
			cloud.CanCollide = false
			cloud.Parent = decor
		end
	end

	local lighting = GameConfig.Visual.lighting
	Lighting.Brightness = lighting.brightness
	Lighting.Ambient = lighting.ambient
	Lighting.OutdoorAmbient = lighting.outdoorAmbient
	Lighting.ColorShift_Top = lighting.colorShiftTop
	Lighting.ColorShift_Bottom = lighting.colorShiftBottom
	Lighting.ClockTime = 10.5

	-- Color correction for a warm, premium, cinematic grade.
	local colorCorrection = Lighting:FindFirstChild("CozyColorCorrection")
	if not colorCorrection or not colorCorrection:IsA("ColorCorrection") then
		if colorCorrection then colorCorrection:Destroy() end
		colorCorrection = Instance.new("ColorCorrection")
		colorCorrection.Name = "CozyColorCorrection"
		colorCorrection.Parent = Lighting
	end
	local cc = colorCorrection :: ColorCorrection
	cc.Contrast = 1.12
	cc.Brightness = 1.05
	cc.Saturation = 1.15
	cc.Tint = Color3.fromRGB(255, 248, 238)

	local bloom = Lighting:FindFirstChild("CozyBloom")
	if not bloom or not bloom:IsA("BloomEffect") then
		if bloom then bloom:Destroy() end
		bloom = Instance.new("BloomEffect")
		bloom.Name = "CozyBloom"
		bloom.Parent = Lighting
	end
	local cozyBloom = bloom :: BloomEffect
	cozyBloom.Intensity = lighting.bloomIntensity
	cozyBloom.Threshold = 1.0

	local atmosphere = Lighting:FindFirstChild("CozyAtmosphere")
	if not atmosphere or not atmosphere:IsA("Atmosphere") then
		if atmosphere then atmosphere:Destroy() end
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "CozyAtmosphere"
		atmosphere.Parent = Lighting
	end
	local cozyAtmosphere = atmosphere :: Atmosphere
	cozyAtmosphere.Density = lighting.atmosphereDensity
	cozyAtmosphere.Color = lighting.atmosphereColor
	cozyAtmosphere.Decay = Color3.fromRGB(255, 232, 210)

	-- Warm directional "sun" light for realistic shadows and warmth.
	local sun = Lighting:FindFirstChild("CozySun")
	if not sun or not sun:IsA("DirectionalLight") then
		if sun then sun:Destroy() end
		sun = Instance.new("DirectionalLight")
		sun.Name = "CozySun"
		sun.Parent = Lighting
	end
	local cozySun = sun :: DirectionalLight
	cozySun.Brightness = lighting.sunBrightness
	cozySun.Color = lighting.sunColor
	cozySun.Shadows = true
	cozySun.ShadowSoftness = 0.4
	cozySun.LightDirection = Vector3.new(-0.4, -1, -0.6)

	-- Soft sky-blue hemisphere fill to lift shadows naturally.
	local hemi = Lighting:FindFirstChild("CozyHemisphere")
	if not hemi or not hemi:IsA("HemisphereLight") then
		if hemi then hemi:Destroy() end
		hemi = Instance.new("HemisphereLight")
		hemi.Name = "CozyHemisphere"
		hemi.Parent = Lighting
	end
	local cozyHemi = hemi :: HemisphereLight
	cozyHemi.Brightness = 0.7
	cozyHemi.Color = Color3.fromRGB(220, 235, 255)
	cozyHemi.GroundColor = Color3.fromRGB(90, 70, 50)

	-- Soft fill light to lift shadows further.
	local fill = Lighting:FindFirstChild("CozyFill")
	if not fill or not fill:IsA("PointLight") then
		if fill then fill:Destroy() end
		fill = Instance.new("PointLight")
		fill.Name = "CozyFill"
		fill.Parent = Lighting
	end
	local cozyFill = fill :: PointLight
	cozyFill.Brightness = lighting.fillBrightness
	cozyFill.Range = 140
	cozyFill.Color = Color3.fromRGB(200, 220, 255)

	-- Move or create the SpawnLocation on top of the island
	local spawn = Workspace:FindFirstChild("SpawnLocation")
	if spawn and spawn:IsA("SpawnLocation") then
		spawn.Position = Vector3.new(0, topY + 1, 0)
		spawn.Anchored = true
	else
		local s = Instance.new("SpawnLocation")
		s.Name      = "SpawnLocation"
		s.Size      = Vector3.new(6, 1, 6)
		s.Position  = Vector3.new(0, topY + 1, 0)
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
	local topY = GameConfig.World.islandTopY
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
			p.Color      = GameConfig.Visual.soilDark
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
		p2.Color = GameConfig.Visual.soilDark
		if not p2:FindFirstChild("PlanterFrame") then
			local frame = Instance.new("Model")
			frame.Name = "PlanterFrame"
			local plotCenter = p2.Position
			local railY = plotCenter.Y + p2.Size.Y / 2 - GameConfig.Plots.borderHeight / 2
			-- Sturdier wood border with a cap on top
			for _, rail in ipairs({
				{ "Front", Vector3.new(8, GameConfig.Plots.borderHeight, 0.8), Vector3.new(0, 0, -3.5) },
				{ "Back", Vector3.new(8, GameConfig.Plots.borderHeight, 0.8), Vector3.new(0, 0, 3.5) },
				{ "Left", Vector3.new(0.8, GameConfig.Plots.borderHeight, 6), Vector3.new(-3.5, 0, 0) },
				{ "Right", Vector3.new(0.8, GameConfig.Plots.borderHeight, 6), Vector3.new(3.5, 0, 0) },
			}) do
				local border = Instance.new("Part")
				border.Name = rail[1] :: string
				border.Size = rail[2] :: Vector3
				border.Position = plotCenter + Vector3.new(0, railY - plotCenter.Y, 0) + (rail[3] :: Vector3)
				border.Material = Enum.Material.SmoothPlastic
				border.Color = GameConfig.Visual.wood
				border.Anchored = true
				border.CanCollide = true
				border.Parent = frame
			end
			-- Top wood cap for a finished planter look
			local cap = Instance.new("Part")
			cap.Name = "Cap"
			cap.Size = Vector3.new(8.4, 0.3, 6.4)
			cap.Position = plotCenter + Vector3.new(0, p2.Size.Y / 2 + 0.15, 0)
			cap.Material = Enum.Material.SmoothPlastic
			cap.Color = GameConfig.Visual.woodDark
			cap.Anchored = true
			cap.CanCollide = true
			cap.Parent = frame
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

-- Build a greenhouse glass roof over the plot grid for a real sky-greenhouse look
local function ensureGreenhouseRoof()
	local old = Workspace:FindFirstChild("GreenhouseRoof")
	if old then old:Destroy() end
	local roof = Instance.new("Model")
	roof.Name = "GreenhouseRoof"
	local topY = GameConfig.World.islandTopY
	local plotGrid = GameConfig.Plots
	local gridCenter = plotGrid.center
	local gridSpanX = 8 * 2 + 6
	local gridSpanZ = 3 * 2 + 6

	-- Glass roof panels (transparent, with metal frames)
	local roofY = topY + 7
	for sideX in ipairs({ -1, 1 }) do
		for sideZ in ipairs({ -1, 1 }) do
			local panel = Instance.new("Part")
			panel.Name = "GlassPanel" .. tostring(sideX) .. tostring(sideZ)
			panel.Size = Vector3.new(gridSpanX / 2 + 0.4, 0.5, gridSpanZ / 2 + 0.4)
			panel.Position = gridCenter + Vector3.new(
				sideX * (gridSpanX / 4),
				roofY,
				sideZ * (gridSpanZ / 4)
			)
			panel.Material = Enum.Material.Glass
			panel.Color = GameConfig.Visual.glass
			panel.Transparency = 0.35
			panel.Anchored = true
			panel.CanCollide = false
			panel.Parent = roof
		end
	end

	-- Metal ridge beam across the top
	local ridge = Instance.new("Part")
	ridge.Name = "RidgeBeam"
	ridge.Size = Vector3.new(gridSpanX + 2, 1, 1.4)
	ridge.Position = gridCenter + Vector3.new(0, roofY + 0.5, 0)
	ridge.Material = Enum.Material.Metal
	ridge.Color = GameConfig.Visual.metal
	ridge.Anchored = true
	ridge.CanCollide = false
	ridge.Parent = roof

	-- Corner posts for the greenhouse
	for _, corner in ipairs({
		Vector3.new(-gridSpanX / 2, 0, -gridSpanZ / 2),
		Vector3.new(gridSpanX / 2, 0, -gridSpanZ / 2),
		Vector3.new(-gridSpanX / 2, 0, gridSpanZ / 2),
		Vector3.new(gridSpanX / 2, 0, gridSpanZ / 2),
	}) do
		local post = Instance.new("Part")
		post.Name = "Post"
		post.Size = Vector3.new(1, 7, 1)
		post.Position = gridCenter + corner + Vector3.new(0, 3.5, 0)
		post.Material = Enum.Material.Metal
		post.Color = GameConfig.Visual.metalDark
		post.Anchored = true
		post.CanCollide = true
		post.Parent = roof
	end

	-- Glass side walls (translucent, between corner posts) for a real greenhouse
	local wallY = roofY - 3.5
	for _, wall in ipairs({
		{ axis = "X", sign = -1 }, { axis = "X", sign = 1 },
		{ axis = "Z", sign = -1 }, { axis = "Z", sign = 1 },
	}) do
		local wallPart = Instance.new("Part")
		wallPart.Name = "GlassWall" .. tostring(#wall)
		if wall.axis == "X" then
			wallPart.Size = Vector3.new(0.4, 7, gridSpanZ + 2)
			wallPart.Position = gridCenter + Vector3.new(wall.sign * (gridSpanX / 2 + 0.2), wallY, 0)
		else
			wallPart.Size = Vector3.new(gridSpanX + 2, 7, 0.4)
			wallPart.Position = gridCenter + Vector3.new(0, wallY, wall.sign * (gridSpanZ / 2 + 0.2))
		end
		wallPart.Material = Enum.Material.Glass
		wallPart.Color = GameConfig.Visual.glass
		wallPart.Transparency = 0.45
		wallPart.Anchored = true
		wallPart.CanCollide = false
		wallPart.Parent = roof
	end

	-- Garden picket fence around the plot grid (low, decorative, real garden feel)
	local fenceY = topY + 0.6
	local halfX = gridSpanX / 2 + 1.5
	local halfZ = gridSpanZ / 2 + 1.5
	-- Fence along the X edges (front/back)
	for sideZ in ipairs({ -1, 1 }) do
		for i = -8, 8 do
			local picket = Instance.new("Part")
			picket.Name = "Picket"
			picket.Size = Vector3.new(0.5, 1.6, 0.5)
			picket.Position = gridCenter + Vector3.new(i * 2, fenceY, sideZ * halfZ)
			picket.Material = Enum.Material.SmoothPlastic
			picket.Color = if (i + 8) % 2 == 0 then GameConfig.Visual.wood else GameConfig.Visual.woodDark
			picket.Anchored = true
			picket.CanCollide = true
			picket.Parent = roof
		end
	end
	-- Fence along the Z edges (left/right)
	for sideX in ipairs({ -1, 1 }) do
		for i = -2, 2 do
			local picket = Instance.new("Part")
			picket.Name = "Picket"
			picket.Size = Vector3.new(0.5, 1.6, 0.5)
			picket.Position = gridCenter + Vector3.new(sideX * halfX, fenceY, i * 2)
			picket.Material = Enum.Material.SmoothPlastic
			picket.Color = if (i + 2) % 2 == 0 then GameConfig.Visual.wood else GameConfig.Visual.woodDark
			picket.Anchored = true
			picket.CanCollide = true
			picket.Parent = roof
		end
	end

	roof.Parent = Workspace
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
	part.Material     = Enum.Material.SmoothPlastic
	part.Color        = GameConfig.Visual.woodDark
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

	-- Wooden crate frame (visual, follows the physics part)
	local crateFrame = Instance.new("Part")
	crateFrame.Name = "CrateFrame"
	crateFrame.Size = Vector3.new(2, 2, 2)
	crateFrame.Material = Enum.Material.SmoothPlastic
	crateFrame.Color = GameConfig.Visual.wood
	crateFrame.CanCollide = false
	crateFrame.Anchored = true
	crateFrame.Massless = true
	crateFrame.Parent = part

	-- Colored fruit crate insert (the visible fruit)
	local crateInsert = Instance.new("Part")
	crateInsert.Name = "CrateInsert"
	crateInsert.Size = Vector3.new(1.6, 1.6, 1.6)
	crateInsert.Material = Enum.Material.SmoothPlastic
	crateInsert.Color = crop.color
	crateInsert.CanCollide = false
	crateInsert.Anchored = true
	crateInsert.Massless = true
	crateInsert.Parent = part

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
	local coinMult = getPlayerCoinMultiplier(player)

	-- Luck Boost: a chance to upgrade the crop's mutation before payout.
	if hasLuckBoost(player) and plot.mutation == "Normal" then
		if math.random() < 0.5 then
			plot.mutation = "Golden"
			mutMult = crop.mutation.golden
			syncPlot(plot, true)
		end
	end

	local reward  = math.floor(crop.sellValue * mutMult * combo * rebirth * coinMult)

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

-- ── Consumables (buy + instant-use) ────────────────────────────────────────
local function onUseConsumable(player: Player, key: string)
	local consumable = GameConfig.GetConsumable(key)
	if not consumable then
		notify(player, "That item is not available.", "Warning")
		return
	end
	local data = DataManager.GetData(player)
	if not data then return end

	-- Cooldown check.
	local cds = consumableCooldowns[player]
	if cds and (cds[key] or 0) > Workspace:GetServerTimeNow() then
		notify(player, "Wait a moment before using this again.", "Warning")
		return
	end
	-- Coin check.
	if data.coins < consumable.cost then
		notify(player, "Not enough coins for " .. consumable.label .. ".", "Warning")
		return
	end

	-- Deduct coins, set cooldown, apply the effect.
	data.coins -= consumable.cost
	local cds2 = consumableCooldowns[player]
	if not cds2 then
		cds2 = {}
		consumableCooldowns[player] = cds2
	end
	cds2[key] = Workspace:GetServerTimeNow() + (consumable.cooldownSeconds or 0)
	DataManager.NotifyChanged(player)
	DataManager.SavePlayer(player)

	local duration = consumable.duration or 0
	FarmManager.ApplyConsumableEffect(player, consumable.effect, duration)
	notify(player, consumable.label .. " used!", "Success")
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

-- ── Consumable effects ──────────────────────────────────────────────────────
-- Time-based per-player buffs (coin multipliers + luck) and world-wide instant
-- effects. Buffs are stored in memory only (session state), so there is no
-- persistence or data-loss risk. Expired buffs are cleaned up in the heartbeat.
local playerBuffs: { [Player]: { doublePayout: number?, luckBoost: number?, harvestFever: number? } } = {}
-- Per-player consumable cooldowns (memory only).
local consumableCooldowns: { [Player]: { [string]: number } } = {}

local function applyInstantGrow()
	for _, plot in pairs(plots) do
		if plot.crop and plot.growth < 1 and plot.part.Parent then
			plot.growth = 1
			syncPlot(plot, true)
		end
	end
	notify(nil, "Instant Grow! All planted crops are now mature.", "Success")
end

local function applySuperWater()
	for _, plot in pairs(plots) do
		if plot.crop and plot.growth < 1 and plot.part.Parent then
			plot.growth  = math.min(1, plot.growth + 0.8)
			plot.watered = true
			syncPlot(plot, true)
		end
	end
	notify(nil, "Super Water! All crops have been watered.", "Success")
end

local function applyPlayerBuff(player: Player, effect: string, duration: number)
	local b = playerBuffs[player]
	if not b then
		b = {}
		playerBuffs[player] = b
	end
	if effect == "doublePayout" then b.doublePayout = Workspace:GetServerTimeNow() + duration
	elseif effect == "luckBoost" then b.luckBoost = Workspace:GetServerTimeNow() + duration
	elseif effect == "harvestFever" then b.harvestFever = Workspace:GetServerTimeNow() + duration end
end

local function getPlayerCoinMultiplier(player: Player): number
	local b = playerBuffs[player]
	if not b then return 1 end
	local now = Workspace:GetServerTimeNow()
	local mult = 1
	if b.doublePayout and b.doublePayout > now then mult *= 2 end
	if b.harvestFever and b.harvestFever > now then mult *= 3 end
	return mult
end

local function hasLuckBoost(player: Player): boolean
	local b = playerBuffs[player]
	if not b or not b.luckBoost then return false end
	return b.luckBoost > Workspace:GetServerTimeNow()
end

local function clearExpiredBuffs()
	local now = Workspace:GetServerTimeNow()
	for player, b in pairs(playerBuffs) do
		if (b.doublePayout and b.doublePayout <= now)
			or (b.luckBoost and b.luckBoost <= now)
			or (b.harvestFever and b.harvestFever <= now) then
			playerBuffs[player] = nil
		end
	end
end

-- Public API used by the World Store's UseConsumable handler.
function FarmManager.ApplyConsumableEffect(player: Player, effect: string, duration: number): boolean
	if effect == "instantGrow" then applyInstantGrow(); return true
	elseif effect == "superWater" then applySuperWater(); return true
	elseif effect == "doublePayout" or effect == "luckBoost" or effect == "harvestFever" then
		applyPlayerBuff(player, effect, duration); return true
	end
	return false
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
		-- Rain-type weather auto-waters crops; star-type weather mutates.
		local waters = (wt == "BubbleRain" or wt == "DoubleRain" or wt == "CosmicStorm")
		local stars = (wt == "Starfall" or wt == "GoldenStarfall" or wt == "CosmicStorm")
		if waters then applyBubbleRain() end
		if stars then applyStarfall() end
		lastWeatherType = wt
	end
	clearExpiredBuffs()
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
	ensureGreenhouseRoof()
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
	bindEvent("UseConsumable", onUseConsumable)

	Players.PlayerAdded:Connect(function()
		ensurePlots() -- re-run if ExtraPlotSlot pass holder joins
	end)

	RunService.Heartbeat:Connect(onHeartbeat)
	print("[CoOp] FarmManager: boot complete")
end

local ok, err = pcall(FarmManager.Init)
if not ok then warn("[CoOp] FarmManager.Init threw: " .. tostring(err)) end
return FarmManager
