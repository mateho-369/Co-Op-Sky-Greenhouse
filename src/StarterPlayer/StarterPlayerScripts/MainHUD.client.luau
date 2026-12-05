--!strict
-- StarterPlayer/StarterPlayerScripts/MainHUD.client.luau

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local Workspace        = game:GetService("Workspace")
local SocialService    = game:GetService("SocialService")
local TweenService     = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player    = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local GameConfig    = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local ClientRemotes = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientRemotes"))
local ClientAudio   = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("ClientAudio"))

-- ── State ────────────────────────────────────────────────────────────────────

type HUDData = {
	coins: number, gems: number, rebirths: number,
	toolLevel: number, basketLevel: number,
	firstHarvestCompleted: boolean,
}
local playerData: HUDData = {
	coins = 0, gems = 0, rebirths = 0,
	toolLevel = 1, basketLevel = 1,
	firstHarvestCompleted = false,
}
local shopStock: { [string]: number } = {}
local nextRestockAt    = 0
local cartCrates       = 0
local weatherType      = "None"
local weatherExpiresAt = 0
local comboMultiplier  = 1
local currentModal: string? = nil
local connections: { RBXScriptConnection } = {}
local toastTween: Tween? = nil
local toastGeneration = 0

-- ── Helpers ──────────────────────────────────────────────────────────────────

local function frame(parent: Instance, size: UDim2, pos: UDim2, bg: Color3, alpha: number, radius: number): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = bg
	f.BackgroundTransparency = alpha
	f.BorderSizePixel = 0
	f.Parent = parent
	if radius > 0 then
		local c = Instance.new("UICorner", f)
		c.CornerRadius = UDim.new(0, radius)
	end
	-- Soft inner stroke for a polished, defined look
	local s = Instance.new("UIStroke", f)
	s.Color = Color3.new(1, 1, 1)
	s.Thickness = 2
	s.Transparency = 0.25
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return f
end

local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, fontSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Size = size
	l.Position = pos
	l.Text = text
	l.TextColor3 = color
	l.Font = Enum.Font.GothamBold
	l.TextSize = fontSize
	l.BackgroundTransparency = 1
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2, bg: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = bg
	b.Text = text
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 18
	b.BorderSizePixel = 0
	b.Parent = parent
	local c = Instance.new("UICorner", b)
	c.CornerRadius = UDim.new(0, 10)
	-- Definition stroke + subtle shadow for depth
	local s = Instance.new("UIStroke", b)
	s.Color = Color3.new(0, 0, 0)
	s.Thickness = 2
	s.Transparency = 0.25
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	-- Highlight on hover
	b.MouseEnter:Connect(function()
		s.Transparency = 0.1
	end)
	b.MouseLeave:Connect(function()
		s.Transparency = 0.25
	end)
	return b
end

-- ── ScreenGui ────────────────────────────────────────────────────────────────

local gui = Instance.new("ScreenGui")
gui.Name           = "CoOpSkyHUD"
gui.ResetOnSpawn   = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent         = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Name = "ResponsiveScale"
uiScale.Parent = gui
local viewportConnection: RBXScriptConnection? = nil
local function updateUIScale()
	local camera = Workspace.CurrentCamera
	if not camera then return end
	local viewport = camera.ViewportSize
	uiScale.Scale = math.clamp(math.min(viewport.X / 1000, viewport.Y / 640), 0.72, 1.08)
end
local function bindViewportCamera()
	if viewportConnection then viewportConnection:Disconnect() end
	updateUIScale()
	local camera = Workspace.CurrentCamera
	if camera then
		viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateUIScale)
	end
end
bindViewportCamera()
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportCamera)

-- ── Top bar ──────────────────────────────────────────────────────────────────

local topBar = frame(gui,
	UDim2.new(1, 0, 0, 64),
	UDim2.new(0, 0, 0, 0),
	Color3.fromRGB(30, 20, 10), 0.25, 0)

local coinsLbl   = label(topBar, "🪙 Coins: 0",    UDim2.new(0.16,0,1,0), UDim2.new(0.00,0,0,0), Color3.fromRGB(255,215,0),   20)
local gemsLbl    = label(topBar, "💎 Gems: 0",     UDim2.new(0.13,0,1,0), UDim2.new(0.16,0,0,0), Color3.fromRGB(120,200,255), 18)
local rebirthLbl = label(topBar, "🔁 Rebirths: 0", UDim2.new(0.17,0,1,0), UDim2.new(0.29,0,0,0), Color3.fromRGB(200,160,255), 18)
local comboBadge = label(topBar, "",               UDim2.new(0.14,0,1,0), UDim2.new(0.46,0,0,0), Color3.fromRGB(255,120,60),  18)
local weatherLbl = label(topBar, "",               UDim2.new(0.26,0,1,0), UDim2.new(0.60,0,0,0), Color3.new(1, 1, 1),      17)
local menuBtn    = button(topBar, "☰ Menu",         UDim2.new(0.14,0,0,62), UDim2.new(0.86,0,0,1), Color3.fromRGB(255,170,80))
for _, topBarLabel in ipairs({ coinsLbl, gemsLbl, rebirthLbl, comboBadge, weatherLbl }) do
	topBarLabel.TextScaled = true
	topBarLabel.TextWrapped = false
end
menuBtn.TextScaled = true

-- ── Bottom bar ───────────────────────────────────────────────────────────────

local botBar = frame(gui,
	UDim2.new(1, 0, 0, 64),
	UDim2.new(0, 0, 1, -64),   -- anchored to very bottom of screen
	Color3.fromRGB(30, 20, 10), 0.25, 0)

local seedsBtn  = button(botBar, "🌱 Seeds",        UDim2.new(0.24,0,0,62), UDim2.new(0.01, 0, 0, 1), Color3.fromRGB(80,180,80))
local upgradeBtn= button(botBar, "⬆ Upgrades",      UDim2.new(0.24,0,0,62), UDim2.new(0.26, 0, 0, 1), Color3.fromRGB(220,140,40))
local teamBtn   = button(botBar, "👥 Team Boosts",   UDim2.new(0.24,0,0,62), UDim2.new(0.51, 0, 0, 1), Color3.fromRGB(140,100,220))
local inviteBtn = button(botBar, "✉ Invite",         UDim2.new(0.24,0,0,62), UDim2.new(0.76, 0, 0, 1), Color3.fromRGB(80,140,220))

-- ── Modal overlay ────────────────────────────────────────────────────────────

local overlay = frame(gui, UDim2.fromScale(1,1), UDim2.fromScale(0,0), Color3.fromRGB(0,0,0), 0.5, 0)
overlay.Visible = false
overlay.ZIndex  = 10

local panel = frame(overlay, UDim2.new(0.9,0,0.75,0), UDim2.new(0.05,0,0.12,0), Color3.fromRGB(255,252,235), 0, 20)
panel.ZIndex = 11

local titleLbl  = label(panel, "",       UDim2.new(0.78,0,0,44), UDim2.new(0,8,0,4),    Color3.fromRGB(80,50,10),  22)
local closeBtn  = button(panel, "✕ Close", UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(220,80,80))
closeBtn.ZIndex = 12

local scrollFrame = Instance.new("ScrollingFrame")
scrollFrame.Size            = UDim2.new(1,0,1,-68)
scrollFrame.Position        = UDim2.new(0,0,0,68)
scrollFrame.BackgroundTransparency = 1
scrollFrame.ScrollBarThickness = 6
scrollFrame.CanvasSize      = UDim2.new(0,0,0,0)
scrollFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollFrame.Parent          = panel
scrollFrame.ZIndex          = 11

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder  = Enum.SortOrder.LayoutOrder
listLayout.Padding    = UDim.new(0, 6)
listLayout.Parent     = scrollFrame

local padding = Instance.new("UIPadding")
padding.PaddingLeft   = UDim.new(0, 8)
padding.PaddingRight  = UDim.new(0, 8)
padding.PaddingTop    = UDim.new(0, 6)
padding.Parent        = scrollFrame

local function openModal(title: string, kind: string)
	titleLbl.Text  = title
	currentModal   = kind
	overlay.Visible = true
end
local function closeModal()
	overlay.Visible = false
	currentModal    = nil
end
closeBtn.MouseButton1Click:Connect(closeModal)

local function clearModal()
	for _, c in ipairs(scrollFrame:GetChildren()) do
		if c:IsA("GuiObject") then c:Destroy() end
	end
end

-- ── Side menu ────────────────────────────────────────────────────────────────

local sideMenu = frame(gui,
	UDim2.new(0,180,0,160),
	UDim2.new(1,-188,0,60),
	Color3.fromRGB(255,250,230), 0, 16)
sideMenu.Visible = false
sideMenu.ZIndex  = 20

local privatBtn  = button(sideMenu, "🏝 Private Island", UDim2.new(1,-12,0,62), UDim2.new(0,6,0,1),  Color3.fromRGB(220,160,60))
local muteBtn    = button(sideMenu, "🔊 Sound: On",       UDim2.new(1,-12,0,62), UDim2.new(0,6,0,49), Color3.fromRGB(160,160,180))
local closeMenuBtn = button(sideMenu, "✕ Close",           UDim2.new(1,-12,0,62), UDim2.new(0,6,0,97), Color3.fromRGB(220,80,80))
privatBtn.ZIndex   = 21
muteBtn.ZIndex     = 21
closeMenuBtn.ZIndex = 21

-- ── Toast ────────────────────────────────────────────────────────────────────

local toastLbl = label(gui, "", UDim2.new(0.5,0,0,48), UDim2.new(0.25,0,0,70), Color3.new(1, 1, 1), 20)
toastLbl.BackgroundColor3     = Color3.fromRGB(30,20,10)
toastLbl.BackgroundTransparency = 0.2
local tc = Instance.new("UICorner", toastLbl)
tc.CornerRadius = UDim.new(0,10)
local toastStroke = Instance.new("UIStroke", toastLbl)
toastStroke.Color = Color3.fromRGB(255, 215, 110)
toastStroke.Thickness = 2
toastStroke.Transparency = 0.4
toastStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
toastLbl.Visible  = false
toastLbl.ZIndex   = 30

local function showToast(msg: string, color: Color3)
	toastGeneration += 1
	local generation = toastGeneration
	toastLbl.Text      = msg
	toastLbl.TextColor3 = color
	toastLbl.TextTransparency = 0
	toastLbl.BackgroundTransparency = 0.2
	toastLbl.Visible   = true
	if toastTween then toastTween:Cancel() end
	toastTween = TweenService:Create(toastLbl,
		TweenInfo.new(3, Enum.EasingStyle.Quad),
		{ BackgroundTransparency = 1, TextTransparency = 1 })
	toastTween:Play()
	task.delay(3.2, function()
		if toastGeneration == generation then
			toastLbl.Visible = false
		end
	end)
end

-- ── HUD update ───────────────────────────────────────────────────────────────

local function updateTopBar()
	coinsLbl.Text   = "🪙 " .. tostring(playerData.coins)
	gemsLbl.Text    = "💎 " .. tostring(playerData.gems)
	rebirthLbl.Text = "🔁 x" .. tostring(playerData.rebirths)
	comboBadge.Text = if comboMultiplier > 1 then "⚡ x"..tostring(comboMultiplier) else ""
	if weatherType == "SunnyBoost" then weatherLbl.Text = "☀ Sunny x2"
	elseif weatherType == "RainbowRain" then weatherLbl.Text = "🌈 Rainbow x3"
	elseif weatherType == "BubbleRain"  then weatherLbl.Text = "💧 Bubble Rain"
	elseif weatherType == "Starfall"    then weatherLbl.Text = "✨ Starfall!"
	else weatherLbl.Text = "" end
end

-- ── Shop ─────────────────────────────────────────────────────────────────────

local shopRowRefs: { [string]: { stock: TextLabel, btn: TextButton } } = {}
local shopCountLbl: TextLabel? = nil

local function refreshShop()
	for cropName, row in pairs(shopRowRefs) do
		local crop = GameConfig.Crops[cropName]
		if crop then
			local n = shopStock[cropName] or 0
			row.stock.Text = "Cost " .. tostring(crop.seedCost) .. "c  |  Stock: " .. tostring(n)
			row.btn.BackgroundTransparency = if n <= 0 then 0.6 else 0
		end
	end
end

local function buildShop()
	clearModal()
	shopRowRefs  = {}
	shopCountLbl = nil
	for index, cropName in ipairs(GameConfig.CropList) do
		local crop = GameConfig.Crops[cropName]
		if not crop then continue end
		local row = frame(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), Color3.fromRGB(255,240,200), 0, 10)
		row.LayoutOrder = index
		local nameLbl = label(row, cropName,                       UDim2.new(0.38,0,1,0), UDim2.new(0,4,0,0),    Color3.fromRGB(80,50,10),  17)
		local infoLbl = label(row, "Cost ?  |  Stock: ?",          UDim2.new(0.38,0,1,0), UDim2.new(0.38,0,0,0), Color3.fromRGB(100,70,30), 15)
		local buyB    = button(row, "Buy",                          UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(80,180,80))
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		infoLbl.TextXAlignment = Enum.TextXAlignment.Left
		shopRowRefs[cropName] = { stock = infoLbl, btn = buyB }
		buyB.MouseButton1Click:Connect(function()
			if (shopStock[cropName] or 0) <= 0 then return end
			local remote = ClientRemotes.Get("BuySeed")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(cropName)
			end
			ClientAudio.Play("purchase")
		end)
	end
	local cntLbl = label(scrollFrame, "Restock in --s", UDim2.new(1,0,0,30), UDim2.new(0,0,0,0), Color3.fromRGB(100,70,30), 15)
	cntLbl.LayoutOrder = #GameConfig.CropList + 1
	shopCountLbl = cntLbl
	refreshShop()
end

-- ── Upgrades ─────────────────────────────────────────────────────────────────

local function buildUpgrades()
	clearModal()
	for _, toolName in ipairs({"wateringCan","harvestBasket"}) do
		local tool = GameConfig.Tools[toolName]
		if not tool then continue end
		local cur = if toolName == "wateringCan" then playerData.toolLevel else playerData.basketLevel
		for i, tier in ipairs(tool.tiers) do
			local bg = if i == cur then Color3.fromRGB(200,255,200)
				elseif i == cur+1 then Color3.fromRGB(255,245,220)
				else Color3.fromRGB(230,230,230)
			local row = frame(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), bg, 0, 10)
			row.LayoutOrder = i
			label(row, tool.name .. " — " .. tier.name, UDim2.new(0.55,0,1,0), UDim2.new(0,4,0,0), Color3.fromRGB(60,40,10), 16)
			if i == cur then
				label(row, "✅ Equipped", UDim2.new(0.42,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(0,140,0), 15)
			elseif i == cur + 1 then
				label(row, tostring(tier.cost).."c", UDim2.new(0.20,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(100,70,10), 15)
				local upBtn = button(row, "Upgrade", UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(80,180,80))
				upBtn.MouseButton1Click:Connect(function()
					local remote = ClientRemotes.Get("BuyTool")
					if remote and remote:IsA("RemoteEvent") then
						(remote :: RemoteEvent):FireServer(toolName)
					end
				end)
			else
				label(row, "🔒 Locked", UDim2.new(0.42,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(150,150,150), 15)
			end
		end
	end
end

-- ── Team tips ────────────────────────────────────────────────────────────────

local function buildTeam()
	clearModal()
	local tips = {
		"Water, harvest, or load within 10s together → combo bar fills to x3.0!",
		"Weather every 10 min: Sunny Boost x2, Bubble Rain auto-waters, Starfall mutates crops.",
		"Deliver crates to the Cloud Market arch for combo-multiplied team payout.",
		"Current combo: x" .. tostring(comboMultiplier),
	}
	for i, tip in ipairs(tips) do
		local row = frame(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), Color3.fromRGB(240,235,255), 0, 10)
		row.LayoutOrder = i
		label(row, "• "..tip, UDim2.new(1,-16,1,0), UDim2.new(0,8,0,0), Color3.fromRGB(60,40,80), 15)
	end
end

-- ── Onboarding beam ──────────────────────────────────────────────────────────

local beam = Instance.new("Beam")
beam.Color     = ColorSequence.new(Color3.fromRGB(255,215,0))
beam.Width0    = 0.5
beam.Width1    = 0.5
beam.Parent    = Workspace
local beamA0   = Instance.new("Attachment")
local beamA1   = Instance.new("Attachment")
local beamOn   = false

local function stopBeam()
	if beamOn then
		beam.Enabled = false
		beamA0.Parent = nil
		beamA1.Parent = nil
		beamOn = false
	end
end

local function updateBeam()
	if playerData.firstHarvestCompleted then stopBeam() return end
	local char = player.Character
	if not char then return end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local folder = Workspace:FindFirstChild("GardenPlots")
	if not folder then return end
	local best: BasePart? = nil
	local bestD = math.huge
	for _, c in ipairs(folder:GetChildren()) do
		if c:IsA("BasePart") and c:GetAttribute("Crop") == nil then
			local d = (c.Position - (root :: BasePart).Position).Magnitude
			if d < bestD then bestD = d; best = c end
		end
	end
	if best then
		beamA0.Parent = root
		beamA1.Parent = best
		beam.Attachment0 = beamA0
		beam.Attachment1 = beamA1
		beam.Enabled = true
		beamOn = true
	else
		stopBeam()
	end
end

-- ── Remote bindings ──────────────────────────────────────────────────────────

local function bind(name: string, fn: (any) -> ())
	local r = ClientRemotes.Get(name)
	if r and r:IsA("RemoteEvent") then
		table.insert(connections, (r :: RemoteEvent).OnClientEvent:Connect(fn))
	end
end

bind("PlayerDataUpdated", function(payload: any)
	if type(payload) ~= "table" then return end
	local d = payload.data
	if type(d) ~= "table" then return end
	if type(d.coins)                == "number"  then playerData.coins                = d.coins end
	if type(d.gems)                 == "number"  then playerData.gems                 = d.gems end
	if type(d.rebirths)             == "number"  then playerData.rebirths             = d.rebirths end
	if type(d.toolLevel)            == "number"  then playerData.toolLevel            = d.toolLevel end
	if type(d.basketLevel)          == "number"  then playerData.basketLevel          = d.basketLevel end
	if type(d.firstHarvestCompleted)== "boolean" then playerData.firstHarvestCompleted= d.firstHarvestCompleted end
	updateTopBar()
	if currentModal == "upgrades" then buildUpgrades() end
end)

bind("ComboUpdated", function(payload: any)
	if type(payload) ~= "table" then return end
	if type(payload.multiplier) == "number" then comboMultiplier = payload.multiplier end
	updateTopBar()
end)

bind("WeatherUpdated", function(payload: any)
	if type(payload) ~= "table" then return end
	if type(payload.type)      == "string" then weatherType      = payload.type end
	if type(payload.expiresAt) == "number" then weatherExpiresAt = payload.expiresAt end
	updateTopBar()
end)

bind("ShopRestocked", function(payload: any)
	if type(payload) ~= "table" then return end
	if type(payload.stock)         == "table"  then shopStock     = payload.stock end
	if type(payload.nextRestockAt) == "number" then nextRestockAt = payload.nextRestockAt end
	if currentModal == "shop" then refreshShop() end
end)

bind("CartUpdated", function(payload: any)
	if type(payload) ~= "table" then return end
	if type(payload.crates) == "number" then cartCrates = payload.crates end
	if payload.celebrate == true then
		local tot = payload.total
		showToast("☁ Payout: +" .. tostring(if type(tot)=="number" then tot else "?") .. " coins!", Color3.fromRGB(255,215,0))
	end
	updateTopBar()
end)

bind("PlotUpdated", function(_: any) updateBeam() end)

bind("Notify", function(msg: any, kind: any)
	if type(msg) ~= "string" then return end
	local col = Color3.new(1, 1, 1)
	if kind == "Success" then col = Color3.fromRGB(120,255,150)
	elseif kind == "Warning" then col = Color3.fromRGB(255,160,60)
	elseif kind == "Error"   then col = Color3.fromRGB(255,90,90) end
	showToast(msg, col)
end)

-- ── Button wiring ────────────────────────────────────────────────────────────

seedsBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("🌻 Seed Shop", "shop")
	buildShop()
end)
upgradeBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("⬆ Upgrades", "upgrades")
	buildUpgrades()
end)
teamBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("👥 Team Boosts", "team")
	buildTeam()
end)
inviteBtn.MouseButton1Click:Connect(function()
	pcall(function() SocialService:PromptGameInvite(player) end)
end)
menuBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = not sideMenu.Visible
	if sideMenu.Visible then closeModal() end
end)
closeMenuBtn.MouseButton1Click:Connect(function() sideMenu.Visible = false end)

local openShopRemote = ClientRemotes.Get("OpenShop")
if openShopRemote and openShopRemote:IsA("RemoteEvent") then
	(openShopRemote :: RemoteEvent).OnClientEvent:Connect(function(shopKind: any)
		sideMenu.Visible = false
		if shopKind == "Seeds" then
			openModal("🌻 Seed Shop", "shop")
			buildShop()
		elseif shopKind == "Upgrades" then
			openModal("⬆ Upgrades", "upgrades")
			buildUpgrades()
		end
	end)
end

local muted = false
muteBtn.MouseButton1Click:Connect(function()
	muted = not muted
	ClientAudio.SetMuted(muted)
	muteBtn.Text = if muted then "🔇 Sound: Off" else "🔊 Sound: On"
end)
privatBtn.MouseButton1Click:Connect(function()
	local r = ClientRemotes.Get("PromptPrivateServer")
	if r and r:IsA("RemoteEvent") then (r :: RemoteEvent):FireServer() end
end)

-- ── Heartbeat ────────────────────────────────────────────────────────────────

local acc = 0
RunService.Heartbeat:Connect(function(dt: number)
	acc += dt
	if acc < 1 then return end
	acc = 0
	if currentModal == "shop" and shopCountLbl then
		local rem = math.max(0, nextRestockAt - Workspace:GetServerTimeNow())
		local remaining = math.ceil(rem)
		shopCountLbl.Text = string.format("⏱ Restock in %02d:%02d", math.floor(remaining / 60), remaining % 60)
	end
	if weatherType ~= "None" and Workspace:GetServerTimeNow() >= weatherExpiresAt then
		weatherType = "None"
		updateTopBar()
	end
	if not playerData.firstHarvestCompleted then updateBeam() end
end)

-- ── Init ─────────────────────────────────────────────────────────────────────

local function fetchData()
	local r = ClientRemotes.Get("GetPlayerData")
	if r and r:IsA("RemoteFunction") then
		local ok, d = pcall(function() return (r :: RemoteFunction):InvokeServer() end)
		if ok and type(d) == "table" then
			if type(d.coins)   == "number"  then playerData.coins   = d.coins end
			if type(d.gems)    == "number"  then playerData.gems    = d.gems end
			if type(d.rebirths)== "number"  then playerData.rebirths= d.rebirths end
			if type(d.toolLevel)   == "number"  then playerData.toolLevel   = d.toolLevel end
			if type(d.basketLevel) == "number"  then playerData.basketLevel = d.basketLevel end
			if type(d.firstHarvestCompleted) == "boolean" then
				playerData.firstHarvestCompleted = d.firstHarvestCompleted
			end
		end
	end
end

fetchData()
updateTopBar()
