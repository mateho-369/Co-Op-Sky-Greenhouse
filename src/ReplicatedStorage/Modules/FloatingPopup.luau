--!strict
-- ReplicatedStorage/Modules/FloatingPopup.luau
-- World-space floating text popups ("+Coins!", "Splash!", ...) built from
-- BillboardGuis, tweened upward and faded out, then destroyed.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FloatingPopup = {}

local POPUP_DURATION = 1.2

local function spawnPopup(worldPosition: Vector3, text: string, color: Color3, scale: number)
	local player = Players.LocalPlayer
	local character = player.Character
	if not character then
		return
	end

	-- Anchor the billboard to a temporary Attachment placed exactly at the
	-- world position so it tracks that spot (not the player). StudsOffsetWorldSpace
	-- is an offset from the Adornee, not an absolute position.
	local adornee = Instance.new("Attachment")
	adornee.CFrame = CFrame.new(worldPosition)
	adornee.Parent = Workspace

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "FloatingPopup"
	billboard.MaxDistance = 70
	billboard.Size = UDim2.fromScale(scale, scale * 0.5)
	billboard.AlwaysOnTop = true
	billboard.Adornee = adornee
	billboard.StudsOffsetWorldSpace = Vector3.zero
	billboard.Parent = Workspace

	-- Background frame for readability against any backdrop
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(20, 16, 10)
	frame.BackgroundTransparency = 0.25
	frame.BorderSizePixel = 0
	frame.Parent = billboard
	local corner = Instance.new("UICorner", frame)
	corner.CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke", frame)
	stroke.Color = color
	stroke.Thickness = 2
	stroke.Transparency = 0.6
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

	local label = Instance.new("TextLabel")
	label.Text = text
	label.TextScaled = true
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = color
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.BackgroundTransparency = 1
	label.Parent = frame

	local riseTween = TweenService:Create(
		billboard,
		TweenInfo.new(POPUP_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0) }
	)
	local fadeBackgroundTween = TweenService:Create(
		frame,
		TweenInfo.new(POPUP_DURATION * 0.5, Enum.EasingStyle.Quad),
		{ BackgroundTransparency = 0.7 }
	)
	local fadeTextTween = TweenService:Create(
		label,
		TweenInfo.new(POPUP_DURATION * 0.5, Enum.EasingStyle.Quad),
		{ TextTransparency = 1 }
	)
	local fadeStrokeTween = TweenService:Create(
		stroke,
		TweenInfo.new(POPUP_DURATION * 0.5, Enum.EasingStyle.Quad),
		{ Transparency = 1 }
	)
	riseTween:Play()
	fadeBackgroundTween:Play()
	fadeTextTween:Play()
	fadeStrokeTween:Play()
	task.delay(POPUP_DURATION + 0.1, function()
		riseTween:Cancel()
		fadeBackgroundTween:Cancel()
		fadeTextTween:Cancel()
		fadeStrokeTween:Cancel()
		adornee:Destroy()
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
