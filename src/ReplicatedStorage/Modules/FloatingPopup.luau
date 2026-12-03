--!strict
-- ReplicatedStorage/Modules/FloatingPopup.luau
-- World-space floating text popups ("+Coins!", "Splash!", ...) built from
-- BillboardGuis, tweened upward and faded out, then destroyed.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local FloatingPopup = {}

local POPUP_DURATION = 1.2

local function spawnPopup(worldPosition: Vector3, text: string, color: Color3, scale: number)
	local player = Players.LocalPlayer
	local character = player.Character
	if not character then
		return
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "FloatingPopup"
	billboard.MaxDistance = 70
	billboard.Size = UDim2.fromScale(scale, scale * 0.5)
	billboard.StudsOffsetWorldSpace = worldPosition

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = billboard

	local label = Instance.new("TextLabel")
	label.Text = text
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = color
	label.BackgroundTransparency = 1
	label.Parent = frame

	billboard.Parent = character

	local riseTween = TweenService:Create(
		billboard,
		TweenInfo.new(POPUP_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ StudsOffsetWorldSpace = worldPosition + Vector3.new(0, 3.5, 0) }
	)
	local fadeTween = TweenService:Create(
		label,
		TweenInfo.new(POPUP_DURATION * 0.5, Enum.EasingStyle.Quad),
		{ TextTransparency = 1 }
	)
	riseTween:Play()
	fadeTween:Play()
	task.delay(POPUP_DURATION + 0.1, function()
		riseTween:Cancel()
		fadeTween:Cancel()
		billboard:Destroy()
	end)
end

function FloatingPopup.SpawnText(worldPosition: Vector3, text: string, color: Color3, scale: number?)
	spawnPopup(worldPosition, text, color, scale or 0.28)
end

function FloatingPopup.SpawnCoins(worldPosition: Vector3, amount: number?)
	local text = if amount then "+" .. tostring(amount) .. " Coins!" else "+Coins!"
	spawnPopup(worldPosition, text, Color3.fromRGB(255, 215, 0), 0.3)
end

return FloatingPopup
