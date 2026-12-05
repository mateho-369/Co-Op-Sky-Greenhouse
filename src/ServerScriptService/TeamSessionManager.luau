--!strict
-- ServerScriptService/TeamSessionManager.luau
-- Shared team session: spawn, combo multiplier x1.5→x3.0.

local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace  = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig     = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager  = require(script.Parent:WaitForChild("RemoteManager"))

local TeamSessionManager = {}

local onlinePlayers: { [Player]: true } = {}
local comboHits          = 0
local lastBumpServerTime = 0
local currentMultiplier  = 1.0
local initialized        = false

local cfg        = GameConfig.Combo
local spawnPart: Part?

local function tierForHits(hits: number): number
	if hits <= 0 then return 1.0 end
	return cfg.tiers[math.min(math.floor(hits), #cfg.tiers)]
end

local function effectiveHits(now: number): number
	local idleSeconds = now - lastBumpServerTime
	if comboHits <= 0 or idleSeconds <= cfg.windowSeconds then
		return comboHits
	end
	local tiersLost = math.floor((idleSeconds - cfg.windowSeconds) / cfg.decayIntervalSeconds)
	return math.max(0, comboHits - tiersLost)
end

local function broadcast()
	local now = Workspace:GetServerTimeNow()
	local ev = RemoteManager.GetEvent("ComboUpdated")
	if ev then
		ev:FireAllClients({
			multiplier = currentMultiplier,
			hits       = effectiveHits(now),
			expiresIn  = math.max(0, cfg.windowSeconds - (now - lastBumpServerTime)),
		})
	end
end

local function ensureSpawn()
	-- Always destroy stale spawn from .rbxlx and recreate at the lobby
	-- (Growtopia-style: players gather in the shared World Lobby first).
	local existing = Workspace:FindFirstChild("TeamSpawn")
	if existing then existing:Destroy() end
	local spawnPos = GameConfig.World.lobbySpawn
	local p = Instance.new("Part")
	p.Name       = "TeamSpawn"
	p.Size       = Vector3.new(10, 1, 10)
	p.Position   = spawnPos
	p.Anchored   = true
	p.CanCollide = true
	p.Transparency = 0
	p.BrickColor = BrickColor.new("Bright yellow")
	p.Material   = Enum.Material.SmoothPlastic
	p.Parent     = Workspace

	local bb = Instance.new("BillboardGui")
	bb.Size                  = UDim2.fromOffset(220, 50)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	bb.AlwaysOnTop           = true
	bb.Parent                = p
	local lbl = Instance.new("TextLabel")
	lbl.Size                   = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text                   = "⬇  WORLD LOBBY  ⬇"
	lbl.TextColor3             = Color3.fromRGB(80, 220, 80)
	lbl.Font                   = Enum.Font.GothamBold
	lbl.TextScaled             = true
	lbl.Parent                 = bb

	spawnPart = p
end

-- Teleport a single character to the spawn pad safely
local function doTeleport(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") and spawnPart then
		root.CFrame = CFrame.new(spawnPart.Position + Vector3.new(0, 4, 0))
	end
end

local function teleportPlayer(player: Player)
	if not spawnPart then return end
	player.CharacterAdded:Connect(function(character: Model)
		task.delay(0.2, function()
			if character.Parent then
				doTeleport(character)
			end
		end)
	end)
	task.spawn(function()
		local character = player.Character
		if character then
			task.wait(0.2)
			if character.Parent then
				doTeleport(character)
			end
		end
	end)
end

function TeamSessionManager.Init()
	if initialized then return end
	initialized = true
	RemoteManager.Init()
	ensureSpawn()

	-- Teleport everyone already in the server (covers Studio solo-play start)
	for _, player in ipairs(Players:GetPlayers()) do
		onlinePlayers[player] = true
		teleportPlayer(player)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		onlinePlayers[player] = true
		teleportPlayer(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		onlinePlayers[player] = nil
	end)

	RunService.Heartbeat:Connect(function(_: number)
		if comboHits <= 0 then
			return
		end
		local now = Workspace:GetServerTimeNow()
		local mult = tierForHits(effectiveHits(now))
		if mult ~= currentMultiplier then
			currentMultiplier = mult
			broadcast()
		end
	end)
end

function TeamSessionManager.BumpCombo(_player: Player, _kind: string?)
	local now = Workspace:GetServerTimeNow()
	if now - lastBumpServerTime <= cfg.windowSeconds then
		comboHits = math.min(comboHits + 1, #cfg.tiers)
	else
		comboHits = 1
	end
	lastBumpServerTime  = now
	currentMultiplier   = tierForHits(comboHits)
	broadcast()
end

function TeamSessionManager.GetMultiplier(): number
	return currentMultiplier
end

function TeamSessionManager.GetOnlinePlayers(): { Player }
	local list: { Player } = {}
	for p in pairs(onlinePlayers) do table.insert(list, p) end
	return list
end

return TeamSessionManager
