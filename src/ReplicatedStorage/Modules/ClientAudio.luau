--!strict
-- ReplicatedStorage/Modules/ClientAudio.luau
-- Tiny SFX helper. SoundIds default to the invalid placeholder
-- "rbxassetid://0"; until real audio assets are configured, Play() is a
-- silent no-op so the game never errors.

local SoundService = game:GetService("SoundService")

local ClientAudio = {}

-- Fill these in with real audio asset IDs (or leave them to no-op).
local SOUND_IDS: { [string]: string } = {
	plant = "rbxassetid://0",
	water = "rbxassetid://0",
	harvest = "rbxassetid://0",
	coin = "rbxassetid://0",
	combo = "rbxassetid://0",
	purchase = "rbxassetid://0",
	cashout = "rbxassetid://0",
	error = "rbxassetid://0",
}

local sounds: { [string]: Sound } = {}
local muted = false

local function isValidSoundId(id: string): boolean
	return id ~= "" and id ~= "rbxassetid://0"
end

local function getSound(name: string): Sound
	local sound = sounds[name]
	if not sound then
		sound = Instance.new("Sound")
		sound.Name = "Sfx_" .. name
		sound.Parent = SoundService
		sounds[name] = sound
	end
	return sound
end

function ClientAudio.Play(name: string, volume: number?, playbackSpeed: number?)
	if muted then
		return
	end
	local id = SOUND_IDS[name]
	if not id or not isValidSoundId(id) then
		return
	end
	local sound = getSound(name)
	sound.SoundId = id
	if volume ~= nil then
		sound.Volume = volume
	end
	if playbackSpeed ~= nil then
		sound.PlaybackSpeed = playbackSpeed
	end
	sound:Play()
end

function ClientAudio.SetMuted(flag: boolean)
	muted = flag
end

function ClientAudio.IsMuted(): boolean
	return muted
end

return ClientAudio
