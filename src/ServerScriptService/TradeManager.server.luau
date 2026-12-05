--!strict
-- ServerScriptService/TradeManager.server.luau
-- Player-to-player trading (Growtopia-style). Two players meet at a Trade
-- Post, one requests a trade, the other accepts, they negotiate coin
-- offers, and complete the swap. All trades are distance-checked and
-- validated server-side so no coins are ever lost or duplicated.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("GameConfig"))
local RemoteManager = require(script.Parent:WaitForChild("RemoteManager"))
local DataManager = require(script.Parent:WaitForChild("DataManager"))

local TradeManager = {}

export type TradeState = {
	partner: Player,
	myOffer: number,
	partnerOffer: number,
	state: "negotiating",
}

local trades: { [Player]: TradeState } = {}
local tradeCooldown: { [Player]: number } = {}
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

-- Fire a TradeUpdated event to one or both traders.
local function pushTrade(player: Player, payload: any)
	local event = RemoteManager.GetEvent("TradeUpdated")
	if event then
		event:FireClient(player, payload)
	end
end

local function pushTradeBoth(a: Player, b: Player, payload: any)
	local event = RemoteManager.GetEvent("TradeUpdated")
	if event then
		event:FireClient(a, payload)
		event:FireClient(b, payload)
	end
end

local function clearTrade(player: Player)
	local t = trades[player]
	if t then
		local partner = t.partner
		trades[player] = nil
		if partner and trades[partner] and trades[partner].partner == player then
			trades[partner] = nil
		end
	end
end

local function distanceBetween(a: Player, b: Player): number
	local ra = a.Character and a.Character:FindFirstChild("HumanoidRootPart")
	local rb = b.Character and b.Character:FindFirstChild("HumanoidRootPart")
	if not ra or not rb or not ra:IsA("BasePart") or not rb:IsA("BasePart") then
		return math.huge
	end
	return (ra.Position - rb.Position).Magnitude
end

local function canTrade(player: Player): (boolean, string?)
	if trades[player] then
		return false, "You're already in a trade."
	end
	local now = Workspace:GetServerTimeNow()
	if (tradeCooldown[player] or 0) > now then
		return false, "Wait a moment before trading again."
	end
	return true, nil
end

-- Pending trade requests: who asked whom, awaiting the target's response.
-- Avoids leaving the requester stuck in a half-open trade if the target
-- never responds (the request just times out and is discarded).
local pendingRequests: { [Player]: { from: Player } } = {}
local requestTimeouts: { [Player]: number } = {}

-- ── Request a trade with a nearby player ─────────────────────────────────────
local function onRequestTrade(player: Player, targetUserId: number)
	local ok, reason = canTrade(player)
	if not ok then
		notify(player, reason or "Cannot trade.", "Warning")
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target then
		notify(player, "That player is not online.", "Warning")
		return
	end
	if target == player then
		notify(player, "You can't trade with yourself.", "Warning")
		return
	end
	local okT, reasonT = canTrade(target)
	if not okT then
		notify(player, reasonT or "That player can't trade right now.", "Warning")
		return
	end
	local dist = distanceBetween(player, target)
	if dist > GameConfig.Trade.maxDistance then
		notify(player, "Move closer to " .. target.Name .. " to trade.", "Warning")
		return
	end

	-- Clear any stale pending request from this player.
	if pendingRequests[player] then
		pendingRequests[player] = nil
	end
	-- Only one pending request may target a player at a time.
	if pendingRequests[target] then
		notify(player, target.Name .. " already has a pending trade request.", "Warning")
		return
	end

	pendingRequests[target] = { from = player }
	-- Auto-expire the request after 15s if unanswered.
	local now = Workspace:GetServerTimeNow()
	requestTimeouts[target] = task.delay(15, function()
		if pendingRequests[target] then
			pendingRequests[target] = nil
			pushTrade(target, { type = "request_expired" })
		end
	end)

	pushTrade(target, {
		type = "request",
		fromName = player.Name,
		fromUserId = player.UserId,
	})
end

-- ── Accept or decline an incoming trade request ───────────────────────────────
local function onRespondTrade(player: Player, accept: boolean)
	local req = pendingRequests[player]
	if not req then
		-- No pending request — maybe a stale accept. Ignore gracefully.
		return
	end
	local requester = req.from
	pendingRequests[player] = nil
	if requestTimeouts[player] then
		task.cancel(requestTimeouts[player])
		requestTimeouts[player] = nil
	end

	if accept then
		-- Both players are confirmed; create the active trade on both sides.
		local okA, reasonA = canTrade(requester)
		if not okA then
			notify(player, reasonA or "The requester can no longer trade.", "Warning")
			pushTrade(requester, { type = "cancelled" })
			return
		end
		trades[requester] = { partner = player, myOffer = 0, partnerOffer = 0, state = "negotiating" }
		trades[player]   = { partner = requester, myOffer = 0, partnerOffer = 0, state = "negotiating" }
		pushTrade(player, {
			type = "active",
			partnerName = requester.Name,
			partnerUserId = requester.UserId,
			myOffer = 0,
			partnerOffer = 0,
		})
		pushTrade(requester, {
			type = "active",
			partnerName = player.Name,
			partnerUserId = player.UserId,
			myOffer = 0,
			partnerOffer = 0,
		})
		notify(player, "Trade accepted. Set your offer and complete.", "Success")
	else
		pushTrade(player, { type = "cancelled" })
		pushTrade(requester, { type = "cancelled" })
		notify(player, "Trade declined.", "Info")
	end
end

-- ── Set this player's coin offer ──────────────────────────────────────────────
local function onSetOffer(player: Player, amount: number)
	local t = trades[player]
	if not t then
		return
	end
	local offer = math.floor(amount or 0)
	if offer < 0 then
		offer = 0
	end
	if offer > GameConfig.Trade.maxTradeAmount then
		notify(player, "Offer is too large (max " .. tostring(GameConfig.Trade.maxTradeAmount) .. "c).", "Warning")
		return
	end
	local data = DataManager.GetData(player)
	if not data then
		return
	end
	if offer > data.coins then
		notify(player, "You only have " .. tostring(data.coins) .. " coins.", "Warning")
		return
	end
	t.myOffer = offer
	pushTradeBoth(player, t.partner, {
		type = "offer",
		myOffer = t.myOffer,
		partnerOffer = t.partnerOffer,
	})
end

-- ── Complete the trade (swap coins) ──────────────────────────────────────────
local function onCompleteTrade(player: Player)
	local t = trades[player]
	if not t then
		return
	end
	local partner = t.partner
	local dist = distanceBetween(player, partner)
	if dist > GameConfig.Trade.maxDistance then
		notify(player, "Move closer to " .. partner.Name .. " to complete the trade.", "Warning")
		return
	end

	local dataA = DataManager.GetData(player)
	local dataB = DataManager.GetData(partner)
	if not dataA or not dataB then
		notify(player, "A player's data isn't ready. Try again.", "Error")
		return
	end

	-- Final validation: both must still have enough coins for their offers.
	if t.myOffer > dataA.coins then
		notify(player, "Your coins changed. Adjust your offer.", "Warning")
		return
	end
	if t.partnerOffer > dataB.coins then
		notify(player, "Your partner's coins changed. Wait for them to adjust.", "Warning")
		return
	end

	-- Execute the swap.
	dataA.coins -= t.myOffer
	dataA.coins += t.partnerOffer
	dataB.coins -= t.partnerOffer
	dataB.coins += t.myOffer

	DataManager.NotifyChanged(player)
	DataManager.NotifyChanged(partner)
	DataManager.SavePlayer(player)
	DataManager.SavePlayer(partner)

	tradeCooldown[player] = Workspace:GetServerTimeNow() + GameConfig.Trade.tradeCooldownSeconds
	tradeCooldown[partner] = Workspace:GetServerTimeNow() + GameConfig.Trade.tradeCooldownSeconds

	pushTrade(player, {
		type = "completed",
		gave = t.myOffer,
		received = t.partnerOffer,
	})
	pushTrade(partner, {
		type = "completed",
		gave = t.partnerOffer,
		received = t.myOffer,
	})
	clearTrade(player)
	notify(player, "Trade complete! You gave " .. tostring(t.myOffer) .. "c and received " .. tostring(t.partnerOffer) .. "c.", "Success")
end

-- ── Cancel an active trade ────────────────────────────────────────────────────
local function onCancelTrade(player: Player)
	local t = trades[player]
	if not t then
		return
	end
	local partner = t.partner
	clearTrade(player)
	pushTrade(player, { type = "cancelled" })
	if partner then
		pushTrade(partner, { type = "cancelled" })
	end
end

-- Clear any dangling trades/requests when a player leaves.
local function onPlayerRemoving(player: Player)
	local t = trades[player]
	if t then
		local partner = t.partner
		clearTrade(player)
		if partner then
			pushTrade(partner, { type = "cancelled" })
		end
	end
	if pendingRequests[player] then
		-- Player was the target of a request that will now never be answered.
		local requester = pendingRequests[player].from
		pendingRequests[player] = nil
		if requestTimeouts[player] then
			task.cancel(requestTimeouts[player])
			requestTimeouts[player] = nil
		end
		if requester and requester.Parent then
			pushTrade(requester, { type = "cancelled" })
		end
	end
end

function TradeManager.Init()
	if initialized then
		return
	end
	initialized = true
	RemoteManager.Init()
	DataManager.Init()

	local reqEvent = RemoteManager.GetEvent("RequestTrade")
	if reqEvent then
		reqEvent.OnServerEvent:Connect(onRequestTrade)
	end
	local respEvent = RemoteManager.GetEvent("RespondTrade")
	if respEvent then
		respEvent.OnServerEvent:Connect(onRespondTrade)
	end
	local offerEvent = RemoteManager.GetEvent("SetTradeOffer")
	if offerEvent then
		offerEvent.OnServerEvent:Connect(onSetOffer)
	end
	local completeEvent = RemoteManager.GetEvent("CompleteTrade")
	if completeEvent then
		completeEvent.OnServerEvent:Connect(onCompleteTrade)
	end
	local cancelEvent = RemoteManager.GetEvent("CancelTrade")
	if cancelEvent then
		cancelEvent.OnServerEvent:Connect(onCancelTrade)
	end

	Players.PlayerRemoving:Connect(onPlayerRemoving)

	print("[CoOp] TradeManager: player trading ready")
end

local ok, e = pcall(TradeManager.Init)
if not ok then
	warn("[CoOp] TradeManager.Init threw: " .. tostring(e))
end
return TradeManager
