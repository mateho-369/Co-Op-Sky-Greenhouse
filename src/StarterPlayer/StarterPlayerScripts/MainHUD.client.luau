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
	weatherTickets: { [string]: number },
	pets: { [string]: boolean },
	activePet: string?,
}
local playerData: HUDData = {
	coins = 0, gems = 0, rebirths = 0,
	toolLevel = 1, basketLevel = 1,
	firstHarvestCompleted = false,
	weatherTickets = {},
	pets = {},
	activePet = nil,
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
-- Multiplayer room + trading state
local worldPlayers: { any } = {}
local worldLand: { string } = {} -- owned land slot ids (synced from server)
local tradeState: {
	partnerName: string?,
	partnerUserId: number?,
	myOffer: number,
	partnerOffer: number,
	hasRequest: boolean,
} = { partnerName = nil, partnerUserId = nil, myOffer = 0, partnerOffer = 0, hasRequest = false }

-- ── Helpers ──────────────────────────────────────────────────────────────────

-- Premium glassmorphic panel with soft shadow + light edge.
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
	-- Soft light inner stroke for a polished, defined look
	local s = Instance.new("UIStroke", f)
	s.Color = Color3.new(1, 1, 1)
	s.Thickness = 2
	s.Transparency = 0.3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	-- Drop shadow for depth off the screen
	local sh = Instance.new("UIDropShadow", f)
	sh.Color = Color3.new(0, 0, 0)
	sh.BlurSize = 12
	sh.Distance = 6
	sh.Offset = Vector2.new(0, 4)
	sh.Transparency = 0.4
	return f
end

-- Centered, bold label with an optional glow.
local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, fontSize: number, glow: boolean?): TextLabel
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
	if glow then
		local g = Instance.new("UITextStroke", l)
		g.Color = color
		g.Thickness = 2
		g.Transparency = 0.6
		g.Outline = true
	end
	return l
end

-- Premium button: rounded, layered stroke, lift + glow on hover.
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
	c.CornerRadius = UDim.new(0, 12)
	-- Light top edge + dark definition for depth
	local s = Instance.new("UIStroke", b)
	s.Color = Color3.new(0, 0, 0)
	s.Thickness = 2
	s.Transparency = 0.3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	local sh = Instance.new("UIDropShadow", b)
	sh.Color = Color3.new(0, 0, 0)
	sh.BlurSize = 8
	sh.Distance = 4
	sh.Offset = Vector2.new(0, 3)
	sh.Transparency = 0.45
	-- Lift + glow on hover
	b.MouseEnter:Connect(function()
		s.Transparency = 0.05
		sh.Transparency = 0.25
		b.Size = UDim2.new(b.Size.X.Scale, b.Size.X.Offset, b.Size.Y.Scale, b.Size.Y.Offset - 2)
	end)
	b.MouseLeave:Connect(function()
		s.Transparency = 0.3
		sh.Transparency = 0.45
		b.Size = UDim2.new(b.Size.X.Scale, b.Size.X.Offset, b.Size.Y.Scale, b.Size.Y.Offset + 2)
	end)
	return b
end

-- Premium dark glass card row used inside shop popups (light text on dark glass).
local function card(parent: Instance, size: UDim2, pos: UDim2, order: number?): Frame
	local r = frame(parent, size, pos, Color3.fromRGB(42, 36, 58), 0.08, 12)
	r.LayoutOrder = order or 0
	-- Subtle gold-tinted top edge to separate cards
	local edge = Instance.new("UIStroke", r)
	edge.Color = Color3.fromRGB(255, 210, 130)
	edge.Thickness = 1
	edge.Transparency = 0.35
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return r
end

-- Left-aligned label suited to card rows (light text).
local function cardLabel(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3, fontSize: number): TextLabel
	local l = label(parent, text, size, pos, color, fontSize)
	l.TextXAlignment = Enum.TextXAlignment.Left
	return l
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
	Color3.fromRGB(22, 18, 32), 0.32, 0)
-- Golden accent line along the bottom edge of the top bar
local topBarAccent = Instance.new("Frame")
topBarAccent.Name = "TopBarAccent"
topBarAccent.Size = UDim2.new(1, 0, 0, 3)
topBarAccent.Position = UDim2.new(0, 0, 0, 61)
topBarAccent.BackgroundColor3 = Color3.fromRGB(255, 200, 110)
topBarAccent.BackgroundTransparency = 0.6
topBarAccent.BorderSizePixel = 0
local accentCorner = Instance.new("UICorner", topBarAccent)
accentCorner.CornerRadius = UDim.new(0, 0)
topBarAccent.Parent = topBar

local coinsLbl   = label(topBar, "🪙 Coins: 0",    UDim2.new(0.16,0,1,0), UDim2.new(0.00,0,0,0), Color3.fromRGB(255,215,0),   20, true)
local gemsLbl    = label(topBar, "💎 Gems: 0",     UDim2.new(0.13,0,1,0), UDim2.new(0.16,0,0,0), Color3.fromRGB(120,200,255), 18, true)
local rebirthLbl = label(topBar, "🔁 Rebirths: 0", UDim2.new(0.17,0,1,0), UDim2.new(0.29,0,0,0), Color3.fromRGB(200,160,255), 18, true)
local comboBadge = label(topBar, "",               UDim2.new(0.14,0,1,0), UDim2.new(0.46,0,0,0), Color3.fromRGB(255,120,60),  18, true)
local weatherLbl = label(topBar, "",               UDim2.new(0.26,0,1,0), UDim2.new(0.60,0,0,0), Color3.new(1, 1, 1),      17, true)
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
	Color3.fromRGB(22, 18, 32), 0.32, 0)
-- Golden accent line along the top edge of the bottom bar
local botBarAccent = Instance.new("Frame")
botBarAccent.Name = "BotBarAccent"
botBarAccent.Size = UDim2.new(1, 0, 0, 3)
botBarAccent.Position = UDim2.new(0, 0, 0, 0)
botBarAccent.BackgroundColor3 = Color3.fromRGB(255, 200, 110)
botBarAccent.BackgroundTransparency = 0.6
botBarAccent.BorderSizePixel = 0
botBarAccent.Parent = botBar

local seedsBtn  = button(botBar, "🌱 Seeds",        UDim2.new(0.140,0,0,62), UDim2.new(0.00, 0, 0, 1), Color3.fromRGB(70,170,90))
local upgradeBtn= button(botBar, "⬆ Upgrades",      UDim2.new(0.140,0,0,62), UDim2.new(0.145,0, 0, 1), Color3.fromRGB(210,130,40))
local teamBtn   = button(botBar, "👥 Team",         UDim2.new(0.140,0,0,62), UDim2.new(0.29, 0, 0, 1), Color3.fromRGB(130,90,210))
local petBtn    = button(botBar, "🐉 Pet",         UDim2.new(0.140,0,0,62), UDim2.new(0.435,0,0, 1), Color3.fromRGB(170,80,170))
local worldBtn  = button(botBar, "🌍 Store",        UDim2.new(0.140,0,0,62), UDim2.new(0.58, 0, 0, 1), Color3.fromRGB(210,110,190))
local tradeBtn  = button(botBar, "🤝 Trade",        UDim2.new(0.140,0,0,62), UDim2.new(0.725,0,0, 1), Color3.fromRGB(90,190,210))
local inviteBtn = button(botBar, "✉ Invite",         UDim2.new(0.140,0,0,62), UDim2.new(0.87, 0, 0, 1), Color3.fromRGB(70,130,210))
for _, botBtn in ipairs({ seedsBtn, upgradeBtn, teamBtn, petBtn, worldBtn, tradeBtn, inviteBtn }) do
	botBtn.TextScaled = true
end

-- ── Modal overlay ────────────────────────────────────────────────────────────

local overlay = frame(gui, UDim2.fromScale(1,1), UDim2.fromScale(0,0), Color3.fromRGB(0,0,0), 0.6, 0)
overlay.Visible = false
overlay.ZIndex  = 10

local panel = frame(overlay, UDim2.new(0.9,0,0.75,0), UDim2.new(0.05,0,0.12,0), Color3.fromRGB(30, 26, 44), 0.05, 20)
panel.ZIndex = 11
-- Inner highlight stroke for a glass panel feel
local panelStroke = Instance.new("UIStroke", panel)
panelStroke.Color = Color3.fromRGB(255, 210, 130)
panelStroke.Thickness = 2
panelStroke.Transparency = 0.5
panelStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

local titleLbl  = label(panel, "",       UDim2.new(0.78,0,0,44), UDim2.new(0,8,0,4),    Color3.fromRGB(255,225,160),  22, true)
local closeBtn  = button(panel, "✕ Close", UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(200,70,70))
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
	Color3.fromRGB(30, 26, 44), 0.1, 16)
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
toastLbl.BackgroundColor3     = Color3.fromRGB(22, 18, 32)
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

-- Show a toast with a kind-based color (Success/Warning/Error/Info).
local function notify(msg: string, kind: string)
	local col = Color3.new(1, 1, 1)
	if kind == "Success" then col = Color3.fromRGB(120,255,150)
	elseif kind == "Warning" then col = Color3.fromRGB(255,160,60)
	elseif kind == "Error"   then col = Color3.fromRGB(255,90,90)
	elseif kind == "Info"    then col = Color3.fromRGB(200,220,255) end
	showToast(msg, col)
end

-- ── HUD update ───────────────────────────────────────────────────────────────

local function updateTopBar()
	coinsLbl.Text   = "🪙 " .. tostring(playerData.coins)
	gemsLbl.Text    = "💎 " .. tostring(playerData.gems)
	rebirthLbl.Text = "🔁 x" .. tostring(playerData.rebirths)
	comboBadge.Text = if comboMultiplier > 1 then "⚡ x"..tostring(comboMultiplier) else ""
	if weatherType == "SunnyBoost" then weatherLbl.Text = "☀ Sunny x2"
	elseif weatherType == "SuperSun" then weatherLbl.Text = "🔆 Super Sun x3"
	elseif weatherType == "RainbowRain" then weatherLbl.Text = "🌈 Rainbow x3"
	elseif weatherType == "GalaxyRain" then weatherLbl.Text = "🌌 Galaxy x3"
	elseif weatherType == "BubbleRain"  then weatherLbl.Text = "💧 Bubble Rain"
	elseif weatherType == "DoubleRain"  then weatherLbl.Text = "🌧 Double Rain"
	elseif weatherType == "Starfall"    then weatherLbl.Text = "✨ Starfall!"
	elseif weatherType == "GoldenStarfall" then weatherLbl.Text = "⭐ Golden Starfall!"
	elseif weatherType == "CosmicStorm" then weatherLbl.Text = "🌠 Cosmic Storm x4!"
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
		local row = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), index)
		local nameLbl = cardLabel(row, cropName,                       UDim2.new(0.38,0,1,0), UDim2.new(0,4,0,0),    Color3.fromRGB(240,235,215), 17)
		local infoLbl = cardLabel(row, "Cost ?  |  Stock: ?",          UDim2.new(0.38,0,1,0), UDim2.new(0.38,0,0,0), Color3.fromRGB(200,190,170), 14)
		local buyB    = button(row, "Buy",                          UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(70,170,90))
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
	local cntLbl = label(scrollFrame, "Restock in --s", UDim2.new(1,0,0,30), UDim2.new(0,0,0,0), Color3.fromRGB(200,190,170), 14)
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
			local row = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), i)
			cardLabel(row, tool.name .. " — " .. tier.name, UDim2.new(0.55,0,1,0), UDim2.new(0,4,0,0), Color3.fromRGB(240,235,215), 16)
			if i == cur then
				label(row, "✅ Equipped", UDim2.new(0.42,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(120,220,140), 15)
			elseif i == cur + 1 then
				label(row, tostring(tier.cost).."c", UDim2.new(0.20,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(255,215,150), 15)
				local upBtn = button(row, "Upgrade", UDim2.new(0.20,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(80,180,80))
				upBtn.MouseButton1Click:Connect(function()
					local remote = ClientRemotes.Get("BuyTool")
					if remote and remote:IsA("RemoteEvent") then
						(remote :: RemoteEvent):FireServer(toolName)
					end
				end)
			else
				label(row, "🔒 Locked", UDim2.new(0.42,0,1,0), UDim2.new(0.56,0,0,0), Color3.fromRGB(180,180,190), 15)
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
		local row = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), i)
		cardLabel(row, "• "..tip, UDim2.new(1,-16,1,0), UDim2.new(0,8,0,0), Color3.fromRGB(225,220,240), 15)
	end
end

-- ── World Store (items + weather shop) ───────────────────────────────────────

local function buildWorldStore(tab: string)
	clearModal()
	if tab == "weather" then
		buildWeatherShop()
		return
	end
	if tab == "consumables" then
		buildConsumables()
		return
	end
	if tab == "petshop" then
		buildPetShop()
		return
	end
	if tab == "land" then
		buildLand()
		return
	end
	-- Item tab: show seeds + a note to visit the in-world World Store.
	local intro = card(scrollFrame, UDim2.new(1,0,0,70), UDim2.new(0,0,0,0), 0)
	label(intro, "🌍 World Store", UDim2.new(1,-16,1,0), UDim2.new(0,10,0,0), Color3.fromRGB(255,215,170), 20, true)
	label(intro, "Buy seeds and weather tickets. Walk to the World Store in the lobby to buy weather!",
		UDim2.new(1,-16,1,0), UDim2.new(0,38,0,0), Color3.fromRGB(205,200,185), 15)

	for index, cropName in ipairs(GameConfig.CropList) do
		local crop = GameConfig.Crops[cropName]
		if not crop then continue end
		local row = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), index + 1)
		cardLabel(row, cropName, UDim2.new(0.55,0,1,0), UDim2.new(0,4,0,0), Color3.fromRGB(240,235,215), 17)
		cardLabel(row, "Seed cost: " .. tostring(crop.seedCost) .. "c", UDim2.new(0.55,0,1,0), UDim2.new(0.42,0,0,0), Color3.fromRGB(205,200,180), 14)
		local buyB = button(row, "Buy", UDim2.new(0.18,0,0,62), UDim2.new(0.79,0,0,1), Color3.fromRGB(80,180,80))
		buyB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("BuySeed")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(cropName)
			end
			ClientAudio.Play("purchase")
		end)
	end

	local weatherRow = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), #GameConfig.CropList + 2)
	label(weatherRow, "🌦 Weather Shop", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(180,210,255), 20, true)
	label(weatherRow, "Buy tickets and activate the weather you want — from the lobby.",
		UDim2.new(1,-16,1,0), UDim2.new(0,34,0,0), Color3.fromRGB(200,215,235), 15)
	local weatherBtn = button(weatherRow, "Open Weather Shop", UDim2.new(0.34,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(120,140,220))
	weatherBtn.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildWeatherShop()
	end)

	local consumablesRow = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), #GameConfig.CropList + 3)
	label(consumablesRow, "🎒 Consumables", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(255,220,170), 20, true)
	label(consumablesRow, "Buy and instantly use powerful boosts.",
		UDim2.new(1,-16,1,0), UDim2.new(0,34,0,0), Color3.fromRGB(215,200,180), 15)
	local consumablesBtn = button(consumablesRow, "Open Consumables", UDim2.new(0.34,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(220,160,60))
	consumablesBtn.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildConsumables()
	end)

	local petRow = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), #GameConfig.CropList + 4)
	label(petRow, "🐉 Pet Shop", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(235,195,245), 20, true)
	label(petRow, "Buy flying pets that soar with you across the whole world.",
		UDim2.new(1,-16,1,0), UDim2.new(0,34,0,0), Color3.fromRGB(215,200,225), 15)
	local petB = button(petRow, "Open Pet Shop", UDim2.new(0.34,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(180,90,180))
	petB.MouseButton1Click:Connect(function()
		openModal("🐉 Pet Shop", "petshop")
		buildPetShop()
	end)

	local landRow = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), #GameConfig.CropList + 5)
	label(landRow, "🗺 Buy Land", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(180,235,190), 20, true)
	label(landRow, "Buy land to expand the shared world for everyone.",
		UDim2.new(1,-16,1,0), UDim2.new(0,34,0,0), Color3.fromRGB(195,220,200), 15)
	local landB = button(landRow, "Open Land", UDim2.new(0.30,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(80,180,100))
	landB.MouseButton1Click:Connect(function()
		openModal("🗺 Buy Land", "land")
		buildLand()
	end)
end

local function buildPetShop()
	clearModal()
	local intro = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), 0)
	label(intro, "🐉 Pet Shop", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(235,195,245), 20, true)
	label(intro, "Buy a flying pet. It soars above you across the whole world — everyone sees it!",
		UDim2.new(1,-16,1,0), UDim2.new(0,32,0,0), Color3.fromRGB(215,200,225), 15)

	local activePet = playerData.activePet
	for index, petKey in ipairs(GameConfig.PetShop) do
		local petType = GameConfig.GetPetType(petKey)
		if not petType then continue end
		local owned = (playerData.pets and playerData.pets[petKey]) == true
		local isActive = activePet == petKey
		local row = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), index + 1)
		cardLabel(row, petType.name, UDim2.new(1,-16,0.5,0), UDim2.new(0,4,0,0), Color3.fromRGB(245,225,250), 17)
		cardLabel(row, "A flying companion that follows you anywhere." .. (isActive and "  ✅ Flying now" or ""),
			UDim2.new(1,-16,1,0), UDim2.new(0,26,0,0), Color3.fromRGB(210,195,225), 14)
		if owned then
			local summonB = button(row, if isActive then "Dismiss" else "Summon", UDim2.new(0.22,0,0,62), UDim2.new(0.7,0,0,1),
				isActive and Color3.fromRGB(200,90,90) or Color3.fromRGB(120,180,120))
			summonB.MouseButton1Click:Connect(function()
				local remote = ClientRemotes.Get("TogglePet")
				if remote and remote:IsA("RemoteEvent") then
					(remote :: RemoteEvent):FireServer()
				end
			end)
		else
			local buyB = button(row, "Buy (" .. tostring(petType.cost) .. "c)", UDim2.new(0.30,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(180,90,180))
			buyB.MouseButton1Click:Connect(function()
				local remote = ClientRemotes.Get("BuyPet")
				if remote and remote:IsA("RemoteEvent") then
					(remote :: RemoteEvent):FireServer(petKey)
				end
				ClientAudio.Play("purchase")
			end)
		end
	end

	local backRow = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), #GameConfig.PetShop + 2)
	label(backRow, "◀ Back to World Store", UDim2.new(1,-16,1,0), UDim2.new(0,14,0,0), Color3.fromRGB(235,220,200), 16)
	local backB = button(backRow, "Back", UDim2.new(0.18,0,0,62), UDim2.new(0.8,0,0,1), Color3.fromRGB(180,140,80))
	backB.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildWorldStore("store")
	end)
end

local function buildLand()
	clearModal()
	local intro = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), 0)
	intro.LayoutOrder = 0
	label(intro, "🗺 Buy Land", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(40,120,60), 20)
	label(intro, "Buy land to expand the shared world. Every purchase adds a new region for everyone.",
		UDim2.new(1,-16,1,0), UDim2.new(0,32,0,0), Color3.fromRGB(60,100,70), 15)

	local ownedLand = worldLand or {}
	for index, slot in ipairs(GameConfig.LandSlots) do
		local isOwned = false
		for _, id in ipairs(ownedLand) do
			if id == slot.id then
				isOwned = true
				break
			end
		end
		local row = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), index + 1)
		cardLabel(row, slot.label, UDim2.new(1,-16,0.5,0), UDim2.new(0,4,0,0), Color3.fromRGB(200,235,210), 17)
		cardLabel(row, slot.description .. (isOwned and "  ✅ Part of the world" or ""),
			UDim2.new(1,-16,1,0), UDim2.new(0,26,0,0), Color3.fromRGB(185,215,195), 14)
		if not isOwned then
			local buyB = button(row, "Buy (" .. tostring(slot.price) .. "c)", UDim2.new(0.30,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(80,180,100))
			buyB.MouseButton1Click:Connect(function()
				local remote = ClientRemotes.Get("BuyLand")
				if remote and remote:IsA("RemoteEvent") then
					(remote :: RemoteEvent):FireServer(slot.id)
				end
				ClientAudio.Play("purchase")
			end)
		end
	end

	local backRow = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), #GameConfig.LandSlots + 2)
	label(backRow, "◀ Back to World Store", UDim2.new(1,-16,1,0), UDim2.new(0,14,0,0), Color3.fromRGB(235,220,200), 16)
	local backB = button(backRow, "Back", UDim2.new(0.18,0,0,62), UDim2.new(0.8,0,0,1), Color3.fromRGB(180,140,80))
	backB.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildWorldStore("store")
	end)
end

local function buildConsumables()
	clearModal()
	local intro = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), 0)
	label(intro, "🎒 Consumables", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(255,225,180), 20, true)
	label(intro, "Buy and use instantly. Cooldowns apply after each use.",
		UDim2.new(1,-16,1,0), UDim2.new(0,32,0,0), Color3.fromRGB(215,200,180), 15)

	for index, item in ipairs(GameConfig.Consumables.items) do
		local row = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), index + 1)
		cardLabel(row, item.label, UDim2.new(1,-16,0.5,0), UDim2.new(0,4,0,0), Color3.fromRGB(255,230,195), 17)
		cardLabel(row, item.description .. " (cooldown: " .. tostring(item.cooldownSeconds or 0) .. "s)",
			UDim2.new(1,-16,1,0), UDim2.new(0,26,0,0), Color3.fromRGB(215,200,180), 14)
		local useB = button(row, "Buy & Use (" .. tostring(item.cost) .. "c)", UDim2.new(0.34,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(220,150,60))
		useB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("UseConsumable")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(item.key)
			end
			ClientAudio.Play("purchase")
		end)
	end

	local backRow = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), #GameConfig.Consumables.items + 2)
	label(backRow, "◀ Back to World Store", UDim2.new(1,-16,1,0), UDim2.new(0,14,0,0), Color3.fromRGB(235,220,200), 16)
	local backB = button(backRow, "Back", UDim2.new(0.18,0,0,62), UDim2.new(0.8,0,0,1), Color3.fromRGB(180,140,80))
	backB.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildWorldStore("store")
	end)
end

local function buildWeatherShop()
	clearModal()
	local intro = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), 0)
	label(intro, "🌦 Weather Shop", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(180,215,255), 20, true)
	label(intro, "Buy a ticket, then activate it here. You must be at the World Store to buy.",
		UDim2.new(1,-16,1,0), UDim2.new(0,32,0,0), Color3.fromRGB(200,215,235), 15)

	for index, item in ipairs(GameConfig.GetWeatherShopList()) do
		local row = card(scrollFrame, UDim2.new(1,0,0,86), UDim2.new(0,0,0,0), index + 1)
		cardLabel(row, item.label, UDim2.new(1,-16,0.5,0), UDim2.new(0,4,0,0), Color3.fromRGB(200,220,255), 17)
		cardLabel(row, item.description .. " (holds: " .. tostring(playerData.weatherTickets[item.key] or 0) .. ")",
			UDim2.new(1,-16,1,0), UDim2.new(0,26,0,0), Color3.fromRGB(190,205,235), 14)
		local buyB = button(row, "Buy (" .. tostring(item.cost) .. "c)", UDim2.new(0.30,0,0,62), UDim2.new(0.7,0,0,1), Color3.fromRGB(80,160,200))
		buyB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("BuyWeather")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(item.key)
			end
			ClientAudio.Play("purchase")
		end)
		local actB = button(row, "Activate", UDim2.new(0.20,0,0,62), UDim2.new(0.92,0,0,1), Color3.fromRGB(200,120,80))
		actB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("ActivateWeather")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(item.key)
			end
			ClientAudio.Play("cheer")
		end)
	end

	local backRow = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), #GameConfig.GetWeatherShopList() + 2)
	label(backRow, "◀ Back to World Store", UDim2.new(1,-16,1,0), UDim2.new(0,14,0,0), Color3.fromRGB(235,220,200), 16)
	local backB = button(backRow, "Back", UDim2.new(0.18,0,0,62), UDim2.new(0.8,0,0,1), Color3.fromRGB(180,140,80))
	backB.MouseButton1Click:Connect(function()
		openModal("🌍 World Store", "worldstore")
		buildWorldStore("store")
	end)
end

-- ── Trade ─────────────────────────────────────────────────────────────────────

local function buildTrade()
	clearModal()

	local intro = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), 0)
	label(intro, "🤝 Trade", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(180,225,235), 20, true)
	label(intro, "Walk to a Trade Post, then trade coins with a nearby player.",
		UDim2.new(1,-16,1,0), UDim2.new(0,30,0,0), Color3.fromRGB(195,215,225), 15)

	if tradeState.hasRequest then
		local reqRow = card(scrollFrame, UDim2.new(1,0,0,72), UDim2.new(0,0,0,0), 1)
		label(reqRow, "🤝 " .. tostring(tradeState.partnerName or "?") .. " wants to trade!",
			UDim2.new(1,-16,1,0), UDim2.new(0,8,0,0), Color3.fromRGB(255,225,190), 17, true)
		local acceptB = button(reqRow, "Accept", UDim2.new(0.24,0,0,62), UDim2.new(0.08,0,0,1), Color3.fromRGB(80,180,80))
		acceptB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("RespondTrade")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(true)
			end
		end)
		local declineB = button(reqRow, "Decline", UDim2.new(0.24,0,0,62), UDim2.new(0.36,0,0,1), Color3.fromRGB(200,80,80))
		declineB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("RespondTrade")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(false)
			end
		end)
	end

	if tradeState.partnerName then
		local activeRow = card(scrollFrame, UDim2.new(1,0,0,80), UDim2.new(0,0,0,0), if tradeState.hasRequest then 2 else 1)
		label(activeRow, "Trading with: " .. tradeState.partnerName, UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(190,235,200), 17, true)
		label(activeRow, "Your offer: " .. tostring(tradeState.myOffer) .. "c   |   Their offer: " .. tostring(tradeState.partnerOffer) .. "c",
			UDim2.new(1,-16,1,0), UDim2.new(0,28,0,0), Color3.fromRGB(180,210,190), 15)

		local offerRow = card(scrollFrame, UDim2.new(1,0,0,64), UDim2.new(0,0,0,0), activeRow.LayoutOrder + 1)
		local amtLbl = label(offerRow, "Set offer (0–" .. tostring(playerData.coins) .. "c):",
			UDim2.new(1,-16,0.6,0), UDim2.new(0,10,0,0), Color3.fromRGB(200,220,205), 15)
		local offerB = button(offerRow, "+100", UDim2.new(0.18,0,0,62), UDim2.new(0.08,0,0,1), Color3.fromRGB(80,180,80))
		offerB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("SetTradeOffer")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(tradeState.myOffer + 100)
			end
		end)
		local offerB2 = button(offerRow, "Set max", UDim2.new(0.18,0,0,62), UDim2.new(0.30,0,0,1), Color3.fromRGB(120,200,160))
		offerB2.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("SetTradeOffer")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(playerData.coins)
			end
		end)
		local offerB3 = button(offerRow, "0", UDim2.new(0.18,0,0,62), UDim2.new(0.52,0,0,1), Color3.fromRGB(180,140,100))
		offerB3.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("SetTradeOffer")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer(0)
			end
		end)
		amtLbl.TextXAlignment = Enum.TextXAlignment.Left

		local doneRow = card(scrollFrame, UDim2.new(1,0,0,60), UDim2.new(0,0,0,0), offerRow.LayoutOrder + 1)
		local completeB = button(doneRow, "✅ Complete Trade", UDim2.new(0.32,0,0,62), UDim2.new(0.06,0,0,1), Color3.fromRGB(80,180,80))
		completeB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("CompleteTrade")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer()
			end
		end)
		local cancelB = button(doneRow, "✕ Cancel", UDim2.new(0.26,0,0,62), UDim2.new(0.40,0,0,1), Color3.fromRGB(200,80,80))
		cancelB.MouseButton1Click:Connect(function()
			local remote = ClientRemotes.Get("CancelTrade")
			if remote and remote:IsA("RemoteEvent") then
				(remote :: RemoteEvent):FireServer()
			end
		end)
	end

	-- Find a nearby player to trade with (when no active trade).
	if not tradeState.partnerName then
		local nearbyRow = card(scrollFrame, UDim2.new(1,0,0,70), UDim2.new(0,0,0,0), if tradeState.hasRequest then 5 else 2)
		label(nearbyRow, "👥 Players near you", UDim2.new(1,-16,1,0), UDim2.new(0,6,0,0), Color3.fromRGB(215,220,245), 16, true)
		local foundAny = false
		local char = player.Character
		local myPos = char and char:FindFirstChild("HumanoidRootPart")
		local order = 0
		for _, p in ipairs(worldPlayers) do
			if p and p.name and p.name ~= player.Name and p.position and myPos and myPos:IsA("BasePart") then
				local d = (p.position - myPos.Position).Magnitude
				if d < GameConfig.Trade.maxDistance then
					foundAny = true
					local b = button(nearbyRow, p.name .. " (" .. tostring(math.floor(d)) .. " studs)",
						UDim2.new(1,-16,0,50), UDim2.new(0, 54 + order * 50, 0, 0), Color3.fromRGB(140,170,220))
					b.TextScaled = true
					b.TextXAlignment = Enum.TextXAlignment.Left
					order += 1
					b.MouseButton1Click:Connect(function()
						local remote = ClientRemotes.Get("RequestTrade")
						if remote and remote:IsA("RemoteEvent") then
							(remote :: RemoteEvent):FireServer(p.userId)
						end
					end)
				end
			end
		end
		if not foundAny then
			label(nearbyRow, "No players nearby — walk to a Trade Post and wait.",
				UDim2.new(1,-16,1,0), UDim2.new(0,30,0,0), Color3.fromRGB(190,190,210), 15)
		end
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
	if type(d.weatherTickets) == "table" then playerData.weatherTickets = d.weatherTickets end
	if type(d.pets) == "table" then playerData.pets = d.pets end
	if type(d.activePet) == "string" or d.activePet == nil then playerData.activePet = d.activePet end
	updateTopBar()
	if currentModal == "upgrades" then buildUpgrades() end
	if currentModal == "worldstore" then buildWorldStore("store") end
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
worldBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("🌍 World Store", "worldstore")
	buildWorldStore("store")
end)
tradeBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	openModal("🤝 Trade", "trade")
	buildTrade()
end)
petBtn.MouseButton1Click:Connect(function()
	sideMenu.Visible = false
	-- Quick toggle: summon/despawn the active pet, or open the Pet Shop
	-- if the player has no pets yet.
	if not playerData.pets or next(playerData.pets) == nil then
		openModal("🐉 Pet Shop", "petshop")
		buildPetShop()
		return
	end
	local remote = ClientRemotes.Get("TogglePet")
	if remote and remote:IsA("RemoteEvent") then
		(remote :: RemoteEvent):FireServer()
	end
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

-- World Store: "store" opens the item tab, "weather" opens the weather tab.
local openWorldStoreRemote = ClientRemotes.Get("OpenWorldStore")
if openWorldStoreRemote and openWorldStoreRemote:IsA("RemoteEvent") then
	(openWorldStoreRemote :: RemoteEvent).OnClientEvent:Connect(function(tab: any)
		sideMenu.Visible = false
		openModal("🌍 World Store", "worldstore")
		buildWorldStore(if tab == "weather" then "weather" else "store")
	end)
end

-- Trade Post proximity: open the trade window.
local openTradeRemote = ClientRemotes.Get("OpenTradeUI")
if openTradeRemote and openTradeRemote:IsA("RemoteEvent") then
	(openTradeRemote :: RemoteEvent).OnClientEvent:Connect(function()
		sideMenu.Visible = false
		openModal("🤝 Trade", "trade")
		buildTrade()
	end)
end

-- Trade state pushes from the server.
local tradeUpdatedRemote = ClientRemotes.Get("TradeUpdated")
if tradeUpdatedRemote and tradeUpdatedRemote:IsA("RemoteEvent") then
	(tradeUpdatedRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then return end
		local kind = payload.type
		if kind == "request" then
			-- Incoming trade request: ask the user to accept/decline.
			tradeState.hasRequest = true
			tradeState.partnerName = payload.fromName
			tradeState.partnerUserId = payload.fromUserId
			tradeState.myOffer = 0
			tradeState.partnerOffer = 0
			if currentModal == "trade" then buildTrade() end
			notify("🤝 " .. tostring(payload.fromName) .. " wants to trade with you!", "Info")
		elseif kind == "request_expired" then
			notify("The trade request timed out.", "Info")
			tradeState.hasRequest = false
			if currentModal == "trade" then buildTrade() end
		elseif kind == "active" then
			tradeState.hasRequest = false
			tradeState.partnerName = payload.partnerName
			tradeState.partnerUserId = payload.partnerUserId
			tradeState.myOffer = payload.myOffer or 0
			tradeState.partnerOffer = payload.partnerOffer or 0
			if currentModal == "trade" then buildTrade() end
		elseif kind == "offer" then
			tradeState.myOffer = payload.myOffer or 0
			tradeState.partnerOffer = payload.partnerOffer or 0
			if currentModal == "trade" then buildTrade() end
		elseif kind == "completed" then
			notify("Trade complete! Gave " .. tostring(payload.gave or 0)
				.. "c, received " .. tostring(payload.received or 0) .. "c.", "Success")
			tradeState.partnerName = nil
			tradeState.partnerUserId = nil
			tradeState.myOffer = 0
			tradeState.partnerOffer = 0
			tradeState.hasRequest = false
			if currentModal == "trade" then buildTrade() end
		elseif kind == "cancelled" then
			notify("Trade cancelled.", "Info")
			tradeState.partnerName = nil
			tradeState.partnerUserId = nil
			tradeState.myOffer = 0
			tradeState.partnerOffer = 0
			tradeState.hasRequest = false
			if currentModal == "trade" then buildTrade() end
		end
	end)
end

-- Live world player roster (Growtopia-style shared room).
local worldPlayersRemote = ClientRemotes.Get("WorldPlayers")
if worldPlayersRemote and worldPlayersRemote:IsA("RemoteEvent") then
	(worldPlayersRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
		if type(payload) == "table" and type(payload.players) == "table" then
			worldPlayers = payload.players
		end
	end)
end

-- Land ownership updates (when a player buys land, the world expands).
local landUpdatedRemote = ClientRemotes.Get("LandUpdated")
if landUpdatedRemote and landUpdatedRemote:IsA("RemoteEvent") then
	(landUpdatedRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
		if type(payload) == "table" and type(payload.land) == "table" then
			worldLand = payload.land
		end
	end)
end

-- Pet state updates (active pet summoned/dismissed/bought).
local petUpdatedRemote = ClientRemotes.Get("PetUpdated")
if petUpdatedRemote and petUpdatedRemote:IsA("RemoteEvent") then
	(petUpdatedRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then return end
		if type(payload.pets) == "table" then playerData.pets = payload.pets end
		if type(payload.activePet) == "string" or payload.activePet == nil then
			playerData.activePet = payload.activePet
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
			if type(d.weatherTickets) == "table" then
				playerData.weatherTickets = d.weatherTickets
			end
			if type(d.pets) == "table" then
				playerData.pets = d.pets
			end
			if type(d.activePet) == "string" or d.activePet == nil then
				playerData.activePet = d.activePet
			end
		end
	end
end

fetchData()
updateTopBar()
