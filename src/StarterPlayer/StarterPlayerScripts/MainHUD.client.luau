--!strict
-- StarterPlayer/StarterPlayerScripts/MainHUD.client.luau
-- Procedurally built, kid-friendly HUD: top bar (coins, gems, rebirths, team
-- combo badge, weather banner, cart badge), bottom bar (Seeds, Upgrades,
-- Team Boosts, Invite Friends), a responsive seed shop modal with a live
-- restock countdown, an upgrade purchase modal, a team tips modal, a side
-- menu with the Private Island (Roblox Plus) prompt, and a first-time
-- onboarding beam pointing at the nearest empty plot until the first harvest.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local SocialService = game:GetService("SocialService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local ClientRemotes = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientRemotes"))
local ClientAudio = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientAudio"))

-- Responsive scaling across phones, tablets and PC.
local uiScale = Instance.new("UIScale")
uiScale.Scale = 0.85
uiScale.Parent = playerGui

type HUDData = {
	coins: number,
	gems: number,
	rebirths: number,
	toolLevel: number,
	basketLevel: number,
	firstHarvestCompleted: boolean,
}

local playerData: HUDData = {
	coins = 0,
	gems = 0,
	rebirths = 0,
	toolLevel = 1,
	basketLevel = 1,
	firstHarvestCompleted = false,
}

local shopStock: { [string]: number } = {}
local nextRestockAt = 0
local cartCrates = 0
local weatherType = "None"
local weatherExpiresAt = 0
local comboMultiplier = 1
local currentModal: string? = nil
local connections: { RBXScriptConnection } = {}
local toastTween: Tween? = nil

-- ---------------------------------------------------------------- helpers

local function makeFrame(
	parent: Instance,
	size: UDim2,
	background: Color3,
	cornerRadius: number,
	withStroke: boolean
): Frame
	local frame = Instance.new("Frame")
	frame.Size = size
	frame.BackgroundColor3 = background
	frame.BorderSizePixel = 0
	frame.Parent = parent
	local corner = Instance.new("UICorner", frame)
	corner.CornerRadius = UDim.new(0, cornerRadius)
	if withStroke then
		local stroke = Instance.new("UIStroke", frame)
		stroke.Thickness = 3
		stroke.Color = Color3.fromRGB(120, 80, 40)
		stroke.Transparency = 0.45
	end
	return frame
end

local function makeLabel(
	parent: Instance,
	text: string,
	font: Enum.Font,
	textColor: Color3,
	textScaled: boolean
): TextLabel
	local label = Instance.new("TextLabel")
	label.Text = text
	label.Font = font
	label.TextColor3 = textColor
	label.TextScaled = textScaled
	label.BackgroundTransparency = 1
	label.Parent = parent
	return label
end

local function makeButton(parent: Instance, text: string, background: Color3): (Button, TextLabel)
	local button = Instance.new("TextButton")
	button.Size = UDim2.fromScale(1, 1)
	button.BackgroundColor3 = background
	button.Text = ""
	button.TextScaled = false
	button.Parent = parent
	local corner = Instance.new("UICorner", button)
	corner.CornerRadius = UDim.new(0, 10)
	local stroke = Instance.new("UIStroke", button)
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(140, 80, 20)

	local label = Instance.new("TextLabel")
	label.Text = text
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.white
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Parent = button
	return button, label
end

local function clearContent(container: Frame)
	for _, child in ipairs(container:GetChildren()) do
		child:Destroy()
	end
end

-- ---------------------------------------------------------------- shell

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CoOpSkyHUD"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

-- top bar ---------------------------------------------------------------
local topBar = makeFrame(screenGui, UDim2.fromScale(0.9, 0.075), Color3.fromRGB(255, 248, 225), 16, true)
topBar.AnchorPoint = Vector2.new(0.5, 0)
topBar.Position = UDim2.fromScale(0.5, 0.015)

local topContent = makeFrame(topBar, UDim2.fromScale(1, 1), Color3.new(), 0, false)
topContent.BackgroundTransparency = 1
local topLayout = Instance.new("UIListLayout")
topLayout.SortOrder = Enum.SortOrder.LayoutOrder
topLayout.Padding = UDim.new(0, 8)
topLayout.VerticalAlignment = Enum.VerticalAlignment.Center
topLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
topLayout.FillDirection = Enum.FillDirection.Horizontal
topLayout.Parent = topContent

local coinsLabel = makeLabel(topContent, "Coins: 0", Enum.Font.GothamBold, Color3.fromRGB(255, 200, 40), true)
coinsLabel.Size = UDim2.fromScale(0.16, 1)
local gemsLabel = makeLabel(topContent, "Gems: 0", Enum.Font.Gotham, Color3.fromRGB(120, 200, 255), true)
gemsLabel.Size = UDim2.fromScale(0.12, 1)
local rebirthsLabel = makeLabel(topContent, "Rebirths: 0", Enum.Font.Gotham, Color3.fromRGB(200, 160, 255), true)
rebirthsLabel.Size = UDim2.fromScale(0.14, 1)
local comboBadge = makeLabel(topContent, "", Enum.Font.GothamBold, Color3.fromRGB(255, 120, 60), true)
comboBadge.Size = UDim2.fromScale(0.16, 1)
local weatherBanner = makeLabel(topContent, "", Enum.Font.GothamBold, Color3.white, true)
weatherBanner.Size = UDim2.fromScale(0.24, 1)
local cartBadge = makeLabel(topContent, "", Enum.Font.GothamBold, Color3.fromRGB(120, 255, 150), true)
cartBadge.Size = UDim2.fromScale(0.12, 1)
local menuButton, _ = makeButton(topContent, "Menu", Color3.fromRGB(255, 170, 80))
menuButton.Size = UDim2.fromScale(0.08, 1)

-- bottom bar --------------------------------------------------------------
local bottomBar = makeFrame(screenGui, UDim2.fromScale(0.9, 0.1), Color3.fromRGB(255, 248, 225), 16, true)
bottomBar.AnchorPoint = Vector2.new(0.5, 1)
bottomBar.Position = UDim2.fromScale(0.5, 0.885)

local bottomContent = makeFrame(bottomBar, UDim2.fromScale(1, 1), Color3.new(), 0, false)
bottomContent.BackgroundTransparency = 1
local bottomLayout = Instance.new("UIListLayout")
bottomLayout.SortOrder = Enum.SortOrder.LayoutOrder
bottomLayout.Padding = UDim.new(0, 8)
bottomLayout.VerticalAlignment = Enum.VerticalAlignment.Center
bottomLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
bottomLayout.FillDirection = Enum.FillDirection.Horizontal
bottomLayout.Parent = bottomContent

local seedsButton, _ = makeButton(bottomContent, "Seeds", Color3.fromRGB(130, 220, 130))
seedsButton.Size = UDim2.fromScale(0.23, 1)
local upgradesButton, _ = makeButton(bottomContent, "Upgrades", Color3.fromRGB(255, 180, 90))
upgradesButton.Size = UDim2.fromScale(0.23, 1)
local teamBoostsButton, _ = makeButton(bottomContent, "Team Boosts", Color3.fromRGB(170, 140, 255))
teamBoostsButton.Size = UDim2.fromScale(0.23, 1)
local inviteButton, _ = makeButton(bottomContent, "Invite Friends", Color3.fromRGB(120, 180, 255))
inviteButton.Size = UDim2.fromScale(0.23, 1)

-- side menu ---------------------------------------------------------------
local sideMenu = makeFrame(screenGui, UDim2.fromScale(0.28, 0.3), Color3.fromRGB(255, 250, 230), 16, true)
sideMenu.AnchorPoint = Vector2.new(1, 0)
sideMenu.Position = UDim2.fromScale(0.72, 0.08)
sideMenu.Visible = false
local sideLayout = Instance.new("UIListLayout")
sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
sideLayout.Padding = UDim.new(0, 8)
sideLayout.FillDirection = Enum.FillDirection.Vertical
sideLayout.HorizontalAlignment = Enum.HorizontalAlignment.Stretch
sideLayout.VerticalAlignment = Enum.VerticalAlignment.Top
sideLayout.Parent = sideMenu

local privateButton, privateLabel = makeButton(sideMenu, "Private Island", Color3.fromRGB(255, 200, 100))
privateButton.Size = UDim2.fromScale(1, 0.18)
local muteButton, muteLabel = makeButton(sideMenu, "Sound: On", Color3.fromRGB(200, 200, 220))
muteButton.Size = UDim2.fromScale(1, 0.18)
local backButton, _ = makeButton(sideMenu, "Close", Color3.fromRGB(255, 140, 140))
backButton.Size = UDim2.fromScale(1, 0.18)

-- modals -------------------------------------------------------------------
local modalRoot = makeFrame(screenGui, UDim2.fromScale(1, 1), Color3.new(0.2, 0.15, 0.3), 0, false)
modalRoot.BackgroundTransparency = 0.55
modalRoot.Visible = false

local modalPanel = makeFrame(modalRoot, UDim2.fromScale(0.86, 0.75), Color3.fromRGB(255, 252, 240), 20, true)
modalPanel.AnchorPoint = Vector2.new(0.5, 0.5)
modalPanel.Position = UDim2.fromScale(0.5, 0.5)

local titleRow = makeFrame(modalPanel, UDim2.fromScale(1, 0.1), Color3.new(), 0, false)
titleRow.BackgroundTransparency = 1
local modalTitle = makeLabel(titleRow, "", Enum.Font.GothamBold, Color3.fromRGB(120, 70, 20), true)
modalTitle.Size = UDim2.fromScale(0.8, 1)
local closeButton, _ = makeButton(titleRow, "Close", Color3.fromRGB(255, 140, 140))
closeButton.Size = UDim2.fromScale(0.2, 1)

local modalContent = makeFrame(modalPanel, UDim2.fromScale(1, 0.9), Color3.new(), 0, false)
modalContent.BackgroundTransparency = 1
modalContent.Position = UDim2.fromScale(0, 0.1)
local modalLayout = Instance.new("UIListLayout")
modalLayout.SortOrder = Enum.SortOrder.LayoutOrder
modalLayout.Padding = UDim.new(0, 10)
modalLayout.FillDirection = Enum.FillDirection.Vertical
modalLayout.HorizontalAlignment = Enum.HorizontalAlignment.Stretch
modalLayout.VerticalAlignment = Enum.VerticalAlignment.Top
modalLayout.Parent = modalContent

local function openModal(title: string, kind: string)
	modalTitle.Text = title
	currentModal = kind
	modalRoot.Visible = true
end

local function closeModal()
	modalRoot.Visible = false
	currentModal = nil
end

closeButton.MouseButton1Click:Connect(closeModal)

-- ---------------------------------------------------------------- shop

local shopRows: {
	[string]: {
		frame: Frame?,
		stock: TextLabel?,
		button: Button?,
	},
} = {}
local shopCountdownLabel: TextLabel? = nil

local function refreshShopStock()
	for cropName, row in pairs(shopRows) do
		local crop = GameConfig.Crops[cropName]
		if crop and row.stock then
			local remaining = shopStock[cropName] or 0
			row.stock.Text = "Cost: " .. tostring(crop.seedCost) .. "c  |  Stock: " .. tostring(remaining)
		end
		if row.button then
			local soldOut = (shopStock[cropName] or 0) <= 0
			row.button.BackgroundTransparency = soldOut and 0.55 or 0
		end
	end
end

local function buildShop()
	clearContent(modalContent)
	shopRows = {}
	shopCountdownLabel = nil
	for _, cropName in ipairs(GameConfig.CropList) do
		local crop = GameConfig.Crops[cropName]
		if not crop then
			continue
		end
		local rowFrame = makeFrame(modalContent, UDim2.fromScale(1, 0.1), Color3.fromRGB(255, 240, 200), 10, true)
		local nameLabel = makeLabel(rowFrame, cropName, Enum.Font.GothamBold, Color3.fromRGB(90, 60, 20), true)
		nameLabel.Size = UDim2.fromScale(0.3, 1)
		local infoLabel = makeLabel(rowFrame, "", Enum.Font.Gotham, Color3.fromRGB(120, 90, 60), true)
		infoLabel.Size = UDim2.fromScale(0.34, 1)
		local buyButton, _ = makeButton(rowFrame, "Buy", Color3.fromRGB(130, 220, 130))
		buyButton.Size = UDim2.fromScale(0.22, 1)
		shopRows[cropName] = { frame = rowFrame, stock = infoLabel, button = buyButton }
		buyButton.MouseButton1Click:Connect(function()
			if (shopStock[cropName] or 0) <= 0 then
				ClientAudio.Play("error")
				return
			end
			ClientAudio.Play("purchase")
			local remote = ClientRemotes.Get("BuySeed")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(cropName)
			end
		end)
	end
	shopCountdownLabel = makeLabel(modalContent, "Restock in --s", Enum.Font.GothamBold, Color3.fromRGB(120, 90, 60), true)
	shopCountdownLabel.Size = UDim2.fromScale(1, 0.08)
	refreshShopStock()
end

-- ---------------------------------------------------------------- upgrades

local function appendToolRow(container: Frame, toolName: string, currentLevel: number)
	local tool = GameConfig.Tools[toolName]
	if not tool then
		return
	end
	for tierIndex, tier in ipairs(tool.tiers) do
		local rowFrame = makeFrame(container, UDim2.fromScale(1, 0.09), Color3.fromRGB(255, 245, 225), 10, true)
		local nameLabel = makeLabel(
			rowFrame,
			tool.name .. " — " .. tier.name,
			Enum.Font.GothamBold,
			Color3.fromRGB(90, 60, 20),
			true
		)
		nameLabel.Size = UDim2.fromScale(0.52, 1)
		local stateLabel = makeLabel(rowFrame, "", Enum.Font.Gotham, Color3.fromRGB(120, 90, 60), true)
		stateLabel.Size = UDim2.fromScale(0.28, 1)
		if tierIndex == currentLevel then
			stateLabel.Text = "Equipped"
		elseif tierIndex == currentLevel + 1 then
			stateLabel.Text = tostring(tier.cost) .. " coins"
			local buyButton, _ = makeButton(rowFrame, "Upgrade", Color3.fromRGB(130, 220, 130))
			buyButton.Size = UDim2.fromScale(0.2, 1)
			buyButton.MouseButton1Click:Connect(function()
				ClientAudio.Play("purchase")
				local remote = ClientRemotes.Get("BuyTool")
				if remote and remote:IsA("RemoteEvent") then
					(remote :: RemoteEvent):FireServer(toolName)
				end
			end)
		else
			stateLabel.Text = "Locked"
		end
	end
end

local function buildUpgrades()
	clearContent(modalContent)
	appendToolRow(modalContent, "wateringCan", playerData.toolLevel)
	appendToolRow(modalContent, "harvestBasket", playerData.basketLevel)
end

-- ---------------------------------------------------------------- team boosts

local function buildTeamBoosts()
	clearContent(modalContent)
	local tips = {
		"Teamwork Combo: water, harvest, or load together within 10 seconds to fill the combo bar (up to x3.0).",
		"Weather events fire every 10 minutes: Sunny Boost, Bubble Rain, and Starfall.",
		"Deliver crates to the Cloud Market for a combo-multiplied team payout.",
		"All eggs and pets are earned through gameplay — no paid mystery items, ever.",
	}
	for _, tip in ipairs(tips) do
		local rowFrame = makeFrame(modalContent, UDim2.fromScale(1, 0.1), Color3.fromRGB(245, 235, 255), 10, true)
		local label = makeLabel(rowFrame, "• " .. tip, Enum.Font.Gotham, Color3.fromRGB(90, 60, 30), true)
		label.Size = UDim2.fromScale(1, 1)
		label.TextWrapped = true
	end
	local comboTip = makeLabel(
		modalContent,
		"Current combo: x" .. tostring(comboMultiplier),
		Enum.Font.GothamBold,
		Color3.fromRGB(255, 120, 60),
		true
	)
	comboTip.Size = UDim2.fromScale(1, 0.08)
end

-- ---------------------------------------------------------------- toast

local toast = makeLabel(screenGui, "", Enum.Font.GothamBold, Color3.white, true)
toast.Size = UDim2.fromScale(0.4, 0.06)
toast.Position = UDim2.fromScale(0.3, 0.18)
toast.BackgroundColor3 = Color3.fromRGB(40, 25, 15)
toast.BackgroundTransparency = 0.25
local toastCorner = Instance.new("UICorner", toast)
toastCorner.CornerRadius = UDim.new(0, 10)

local function showToast(message: string, color: Color3)
	toast.Text = message
	toast.TextColor3 = color
	toast.Visible = true
	toast.BackgroundTransparency = 0.25
	if toastTween then
		toastTween:Cancel()
	end
	toastTween = TweenService:Create(
		toast,
		TweenInfo.new(3, Enum.EasingStyle.Quad),
		{ BackgroundTransparency = 1, TextTransparency = 1 }
	)
	toastTween:Play()
	task.delay(3.1, function()
		toast.Visible = false
	end)
end

local function onNotify(message: any, kind: any)
	if type(message) ~= "string" then
		return
	end
	local color = Color3.fromRGB(255, 255, 255)
	if kind == "Success" then
		color = Color3.fromRGB(120, 255, 150)
	elseif kind == "Warning" then
		color = Color3.fromRGB(255, 160, 60)
	elseif kind == "Error" then
		color = Color3.fromRGB(255, 90, 90)
	end
	showToast(message, color)
end

-- ---------------------------------------------------------------- onboarding beam

local beam = Instance.new("Beam")
beam.Name = "OnboardingBeam"
-- Beam.Color is a ColorSequence, not a Color3.
beam.Color = ColorSequence.new(Color3.fromRGB(255, 215, 0))
beam.Thickness = 0.4
-- A Beam must be a descendant of the Workspace (with both attachments also in
-- the Workspace) or it will never render.
beam.Parent = Workspace
local torsoAttachment = Instance.new("Attachment")
torsoAttachment.Name = "BeamAttachment"
local targetAttachment = Instance.new("Attachment")
targetAttachment.Name = "BeamTargetAttachment"
local beamActive = false

local function nearestEmptyPlot(): Part?
	local folder = Workspace:FindFirstChild("GardenPlots")
	if not folder then
		return nil
	end
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local best: Part? = nil
	local bestDistance = math.huge
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Part") and child:GetAttribute("Crop") == nil then
			local distance = (child.Position - root.Position).Magnitude
			if distance < bestDistance then
				bestDistance = distance
				best = child
			end
		end
	end
	return best
end

local function stopBeam()
	if beamActive then
		beam.Visible = false
		targetAttachment.Parent = nil
		beam.Attachment1 = nil
		torsoAttachment.Parent = nil
		beam.Attachment0 = nil
		beamActive = false
	end
end

local function updateBeamTarget()
	if playerData.firstHarvestCompleted then
		stopBeam()
		return
	end
	local character = player.Character
	if not character then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	if not beamActive then
		torsoAttachment.Parent = root
		beam.Attachment0 = torsoAttachment
		beam.Attachment1 = targetAttachment
		beam.Visible = true
		beamActive = true
	end
	local target = nearestEmptyPlot()
	if target then
		targetAttachment.Parent = target
		beam.Attachment1 = targetAttachment
		beam.Visible = true
	else
		targetAttachment.Parent = nil
		beam.Attachment1 = nil
		beam.Visible = false
	end
end

-- ---------------------------------------------------------------- state updates

local function weatherBannerText(type: string): string
	if type == "SunnyBoost" then
		return "☀ Sunny Boost x2"
	elseif type == "RainbowRain" then
		return "🌈 Rainbow Rain x3"
	elseif type == "BubbleRain" then
		return "💧 Bubble Rain"
	elseif type == "Starfall" then
		return "✨ Starfall!"
	end
	return ""
end

local function updateTopBar()
	coinsLabel.Text = "Coins: " .. tostring(playerData.coins)
	gemsLabel.Text = "Gems: " .. tostring(playerData.gems)
	rebirthsLabel.Text = "Rebirths: " .. tostring(playerData.rebirths)
	if comboMultiplier > 1 then
		comboBadge.Text = "TEAM x" .. tostring(comboMultiplier)
	else
		comboBadge.Text = ""
	end
	if cartCrates > 0 then
		cartBadge.Text = "Cart: " .. tostring(cartCrates)
	else
		cartBadge.Text = ""
	end
	local banner = weatherBannerText(weatherType)
	weatherBanner.Text = banner
	weatherBanner.Visible = banner ~= ""
end

local function bindRemote(name: string, callback: (any) -> ())
	local remote = ClientRemotes.Get(name)
	if remote and remote:IsA("RemoteEvent") then
		local connection = (remote :: RemoteEvent).OnClientEvent:Connect(callback)
		table.insert(connections, connection)
	end
end

bindRemote("PlayerDataUpdated", function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local data = payload.data
	if type(data) ~= "table" then
		return
	end
	if type(data.coins) == "number" then
		playerData.coins = data.coins
	end
	if type(data.gems) == "number" then
		playerData.gems = data.gems
	end
	if type(data.rebirths) == "number" then
		playerData.rebirths = data.rebirths
	end
	if type(data.toolLevel) == "number" then
		playerData.toolLevel = data.toolLevel
	end
	if type(data.basketLevel) == "number" then
		playerData.basketLevel = data.basketLevel
	end
	if type(data.firstHarvestCompleted) == "boolean" then
		playerData.firstHarvestCompleted = data.firstHarvestCompleted
	end
	updateTopBar()
	if currentModal == "upgrades" then
		buildUpgrades()
	end
end)

bindRemote("ComboUpdated", function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.multiplier) == "number" then
		comboMultiplier = payload.multiplier
	end
	updateTopBar()
	if comboMultiplier > 1 then
		ClientAudio.Play("combo")
	end
end)

bindRemote("WeatherUpdated", function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.type) == "string" then
		weatherType = payload.type
	end
	if type(payload.expiresAt) == "number" then
		weatherExpiresAt = payload.expiresAt
	end
	updateTopBar()
end)

bindRemote("ShopRestocked", function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.stock) == "table" then
		shopStock = payload.stock
	end
	if type(payload.nextRestockAt) == "number" then
		nextRestockAt = payload.nextRestockAt
	end
	refreshShopStock()
end)

bindRemote("CartUpdated", function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.crates) == "number" then
		cartCrates = payload.crates
	end
	if payload.celebrate == true then
		local total = payload.total
		if type(total) == "number" then
			showToast("Cloud Market payout: +" .. tostring(total) .. " team coins!", Color3.fromRGB(255, 215, 0))
		else
			showToast("Cloud Market payout! Team combo cashed out!", Color3.fromRGB(255, 215, 0))
		end
		ClientAudio.Play("cashout")
	end
	updateTopBar()
end)

bindRemote("PlotUpdated", function()
	if not playerData.firstHarvestCompleted then
		updateBeamTarget()
	end
end)

bindRemote("Notify", onNotify)

-- ---------------------------------------------------------------- button wiring

seedsButton.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("Seed Shop", "shop")
	buildShop()
end)

upgradesButton.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("Upgrades", "upgrades")
	buildUpgrades()
end)

teamBoostsButton.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("Team Boosts", "team")
	buildTeamBoosts()
end)

inviteButton.MouseButton1Click:Connect(function()
	ClientAudio.Play("purchase")
	local ok = pcall(function()
		SocialService:PromptGameInvite(player)
	end)
	if not ok then
		showToast("Could not open the invite dialog.", Color3.fromRGB(255, 160, 60))
	end
end)

menuButton.MouseButton1Click:Connect(function()
	sideMenu.Visible = not sideMenu.Visible
	if sideMenu.Visible then
		closeModal()
	end
end)

backButton.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
end)

local muted = false
muteButton.MouseButton1Click:Connect(function()
	muted = not muted
	ClientAudio.SetMuted(muted)
	muteLabel.Text = muted and "Sound: Off" or "Sound: On"
end)

privateButton.MouseButton1Click:Connect(function()
	ClientAudio.Play("purchase")
	local remote = ClientRemotes.Get("PromptPrivateServer")
	if remote and remote:IsA("RemoteEvent") then
		(remote :: RemoteEvent):FireServer()
	end
end)

-- ---------------------------------------------------------------- init

local function fetchInitialData()
	local remote = ClientRemotes.Get("GetPlayerData")
	if remote and remote:IsA("RemoteFunction") then
		local ok, data = pcall(function()
			return (remote :: RemoteFunction):InvokeServer()
		end)
		if ok and type(data) == "table" then
			if type(data.coins) == "number" then
				playerData.coins = data.coins
			end
			if type(data.gems) == "number" then
				playerData.gems = data.gems
			end
			if type(data.rebirths) == "number" then
				playerData.rebirths = data.rebirths
			end
			if type(data.toolLevel) == "number" then
				playerData.toolLevel = data.toolLevel
			end
			if type(data.basketLevel) == "number" then
				playerData.basketLevel = data.basketLevel
			end
			if type(data.firstHarvestCompleted) == "boolean" then
				playerData.firstHarvestCompleted = data.firstHarvestCompleted
			end
		end
	end
end

local countdownAccumulator = 0
RunService.Heartbeat:Connect(function(dt: number)
	countdownAccumulator += dt
	if countdownAccumulator >= 1 then
		countdownAccumulator = 0
		if currentModal == "shop" and shopCountdownLabel then
			local remaining = math.max(0, nextRestockAt - RunService.ServerTimeNow)
			shopCountdownLabel.Text = "Restock in " .. tostring(math.ceil(remaining)) .. "s"
		end
		if weatherType ~= "None" and RunService.ServerTimeNow >= weatherExpiresAt then
			weatherType = "None"
			updateTopBar()
		end
		if not playerData.firstHarvestCompleted then
			updateBeamTarget()
		end
	end
end)

fetchInitialData()
updateTopBar()
