--!strict
-- ServerScriptService/TeamSessionManager.luau
-- Shared team session state: who is on the island and the Teamwork combo
-- multiplier (x1.5 -> x3.0). Bumps from multiple players interacting within
-- the 10-second window stack; the multiplier decays back to 1.0 when the
-- team goes idle. Broadcasts via ReplicatedStorage.Remotes.ComboUpdated.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))

local TeamSessionManager = {}

local onlinePlayers: { [Player]: true } = {}
local comboHits = 0
local lastBumpServerTime = 0
local currentMultiplier = 1.0
local initialized = false

local cfg = GameConfig.Combo
local spawnPart: Part?

local function tierForHits(hits: number): number
	if hits <= 0 then
		return 1.0
	end
	return cfg.tiers[math.min(math.floor(hits), #cfg.tiers)]
end

local function expiresIn(): number
	if comboHits <= 0 then
		return 0
	end
	return math.max(0, cfg.windowSeconds - (RunService.ServerTimeNow - lastBumpServerTime))
end

local function broadcast()
	local event = RemoteManager.GetEvent("ComboUpdated")
	if event then
		event:FireAllClients({
			multiplier = currentMultiplier,
			hits = comboHits,
			expiresIn = expiresIn(),
		})
	end
end

local function ensureSpawn()
	local existing = Workspace:FindFirstChild("TeamSpawn")
	if existing and existing:IsA("Part") then
		spawnPart = existing
		return
	end
	local part = Instance.new("Part")
	part.Name = "TeamSpawn"
	part.Size = Vector3.new(2, 1, 2)
	part.Position = Vector3.new(0, 12, 28)
	part.Anchored = true
	part.CanCollide = false
	part.Transparency = 1
	part.Parent = Workspace
	spawnPart = part
end

local function teleportToSpawn(player: Player)
	if not spawnPart then
		return
	end
	task.spawn(function()
		local character = player.Character or player.CharacterAdded:Wait()
		if character then
			local root = character:FindFirstChild("HumanoidRootPart")
			if root then
				root.CFrame = CFrame.new(spawnPart.Position + Vector3.new(0, 2, 0))
			end
		end
	end)
end

function TeamSessionManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	ensureSpawn()

	Players.PlayerAdded:Connect(function(player: Player)
		onlinePlayers[player] = true
		teleportToSpawn(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		onlinePlayers[player] = nil
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if comboHits <= 0 then
			return
		end
		if RunService.ServerTimeNow - lastBumpServerTime > cfg.windowSeconds then
			comboHits = math.max(0, comboHits - dt / cfg.decayIntervalSeconds)
			local mult = tierForHits(comboHits)
			if mult ~= currentMultiplier then
				currentMultiplier = mult
				broadcast()
			end
		end
	end)
end

-- Called whenever any player waters, harvests, or loads the cart.
function TeamSessionManager.BumpCombo(_: Player, _: string?)
	local now = RunService.ServerTimeNow
	if now - lastBumpServerTime <= cfg.windowSeconds then
		comboHits = math.min(comboHits + 1, #cfg.tiers)
	else
		comboHits = 1
	end
	lastBumpServerTime = now
	currentMultiplier = tierForHits(comboHits)
	broadcast()
end

function TeamSessionManager.GetMultiplier(): number
	return currentMultiplier
end

function TeamSessionManager.GetOnlinePlayers(): { Player }
	local list: { Player } = {}
	for player in pairs(onlinePlayers) do
		table.insert(list, player)
	end
	return list
end

return TeamSessionManager
