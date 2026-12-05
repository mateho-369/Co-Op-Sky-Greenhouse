--!strict
-- ReplicatedStorage/Modules/ClientAudio.luau
-- Tiny SFX + ambient music helper. SoundIds default to the invalid
-- placeholder "rbxassetid://0"; until real audio assets are configured,
-- Play() is a silent no-op so the game never errors.
--
-- To enable sound, replace the SOUND_IDS / MUSIC_IDS placeholders with real
-- Roblox audio asset IDs (upload audio in the Creator Dashboard, then paste
-- the rbxassetid://... URL here).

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

-- Ambient background music. Leave "rbxassetid://0" to stay silent.
local MUSIC_IDS: { [string]: string } = {
	menu = "rbxassetid://0",
	world = "rbxassetid://0",
}

local sounds: { [string]: Sound } = {}
local music: { [string]: Sound } = {}
local muted = false
local currentMusic: string? = nil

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

-- Play ambient background music. Stops any currently playing music.
function ClientAudio.PlayMusic(name: string, loop: boolean?)
	local id = MUSIC_IDS[name]
	if not id or not isValidSoundId(id) then
		return
	end
	if currentMusic == name then
		return
	end
	if currentMusic then
		local old = music[currentMusic]
		if old then
			old:Stop()
		end
	end
	local track = music[name]
	if not track then
		track = Instance.new("Sound")
		track.Name = "Music_" .. name
		track.Parent = SoundService
		music[name] = track
	end
	track.SoundId = id
	track.Looped = loop ~= false
	track.Volume = 0.5
	track:Play()
	currentMusic = name
end

function ClientAudio.StopMusic()
	if currentMusic then
		local track = music[currentMusic]
		if track then
			track:Stop()
		end
		currentMusic = nil
	end
end

function ClientAudio.SetMuted(flag: boolean)
	muted = flag
	if flag then
		ClientAudio.StopMusic()
	end
end

function ClientAudio.IsMuted(): boolean
	return muted
end

return ClientAudio
