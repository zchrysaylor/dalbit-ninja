---@alias AudioBus "master"|"sfx"|"music"|"ambience"|"ui"

---@class AudioPlayOpts
---@field bus? AudioBus Defaults to "sfx".
---@field volume? number Voice volume before bus scaling (defaults to 1).
---@field pitch? number Defaults to 1.
---@field pitchVariance? number Largest random offset added to or taken from `pitch` (defaults to 0).
---@field loop? boolean Defaults to false.
---@field maxVoices? integer Most simultaneous voices for this path (defaults to 8).

---@class AudioMusicOpts
---@field fade? number Crossfade length in seconds (defaults to 0.5).
---@field volume? number Track volume before bus scaling (defaults to 1).

---Handle for one `audio.play` call. `source` is nil once the voice is stopped or reused.
---@class AudioVoice
---@field source? love.Source
---@field bus AudioBus
---@field baseVolume number
---@field loop boolean
---@field sequence integer Monotonic play order, used to find the oldest voice.

---@class AudioSlot
---@field source love.Source
---@field voice? AudioVoice Handle that most recently claimed this slot.

---@class AudioPool
---@field template love.Source Never played, only cloned.
---@field slots AudioSlot[]

---@class MusicSlot
---@field path string
---@field source love.Source
---@field baseVolume number
---@field fade number Current fade level in [0, 1].
---@field fadeDuration number
---@field fadeStart number
---@field fadeTarget number

---Sound engine: pooled static voices, volume buses, and crossfading streamed music.
---@class audio
local audio = {}

local DEFAULT_MAX_VOICES = 8
local DEFAULT_MUSIC_FADE = 0.5
local MIN_PITCH = 0.01

---@type table<AudioBus, number>
local volumes = { master = 1, sfx = 1, music = 1, ambience = 1, ui = 1 }
---@type table<string, AudioPool>
local pools = {}
---@type table<string, boolean>
local warned = {}
local sequence = 0
-- private generator: sound must never advance the gameplay RNG
local rng = love.math.newRandomGenerator(1337)

---@type MusicSlot?
local current
---@type MusicSlot?
local outgoing

---Return whether `path` is a file, printing a warning the first time it is missing.
local function fileExists(path)
    if love.filesystem.getInfo(path, "file") then
        return true
    end
    if not warned[path] then
        warned[path] = true
        print("audio: missing file " .. path)
    end
    return false
end

---@param path string
---@return AudioPool?
local function getPool(path)
    if not pools[path] and fileExists(path) then
        pools[path] = { template = love.audio.newSource(path, "static"), slots = {} }
    end
    return pools[path]
end

---Pick an idle or new slot, or the oldest one-shot once `maxVoices` are playing.
---Nil when only loops are playing at the limit.
---@param pool AudioPool
---@param maxVoices integer
---@return AudioSlot?
local function claimSlot(pool, maxVoices)
    local idle, oldest
    local playing = 0
    for _, slot in ipairs(pool.slots) do
        if not slot.source:isPlaying() then
            idle = slot
        else
            playing = playing + 1
            if not slot.voice.loop and (not oldest or slot.voice.sequence < oldest.voice.sequence) then
                oldest = slot
            end
        end
    end
    if playing >= maxVoices then
        return oldest
    end
    if not idle then
        idle = { source = pool.template:clone() }
        table.insert(pool.slots, idle)
    end
    return idle
end

---Play a static sound on its own voice, reusing or stealing one when the path is at its voice limit.
---@param path string
---@param opts? AudioPlayOpts
---@return AudioVoice? voice Nil when the file is missing or no voice is free.
function audio.play(path, opts)
    opts = opts or {}
    local pool = getPool(path)
    local slot = pool and claimSlot(pool, opts.maxVoices or DEFAULT_MAX_VOICES)
    if not slot then
        return nil
    end

    audio.stop(slot.voice)
    sequence = sequence + 1
    local source = slot.source
    ---@type AudioVoice
    local voice = {
        source = source,
        bus = opts.bus or "sfx",
        baseVolume = opts.volume or 1,
        loop = opts.loop or false,
        sequence = sequence,
    }
    slot.voice = voice

    local pitch = opts.pitch or 1
    local variance = opts.pitchVariance or 0
    if variance > 0 then
        pitch = pitch + (rng:random() * 2 - 1) * variance
    end
    source:setPitch(math.max(MIN_PITCH, pitch))
    source:setLooping(voice.loop)
    source:setVolume(volumes[voice.bus] * voice.baseVolume)
    if not source:play() then
        voice.source = nil
        return nil
    end
    return voice
end

---Create a bound cue player for a directory prefix and extension.
---@param prefix string Directory prefix including trailing slash (e.g. "audio/hanok/")
---@param ext? string File extension including dot (defaults to ".flac")
---@return fun(name: string, opts?: AudioPlayOpts): AudioVoice?
function audio.bank(prefix, ext)
    local suffix = ext or ".flac"
    return function(name, opts)
        return audio.play(prefix .. name .. suffix, opts)
    end
end

---Stop a voice. Does nothing when `voice` is nil or its source has moved on to a newer voice.
---@param voice? AudioVoice
---@return nil
function audio.stop(voice)
    if voice and voice.source then
        voice.source:stop()
        voice.source = nil
    end
end

---@param slot MusicSlot
local function applyMusicVolume(slot)
    slot.source:setVolume(volumes.music * slot.baseVolume * slot.fade)
end

---@param slot MusicSlot
---@param target number
---@param duration number Applies `target` immediately when 0 or less.
local function startFade(slot, target, duration)
    slot.fadeStart = slot.fade
    slot.fadeTarget = target
    slot.fadeDuration = duration
    if duration <= 0 then
        slot.fade = target
    end
    applyMusicVolume(slot)
end

---@param slot? MusicSlot
---@param dt number
local function advanceFade(slot, dt)
    if not slot or slot.fade == slot.fadeTarget then
        return
    end
    local fade = slot.fade + (slot.fadeTarget - slot.fadeStart) * dt / slot.fadeDuration
    local low = math.min(slot.fadeStart, slot.fadeTarget)
    local high = math.max(slot.fadeStart, slot.fadeTarget)
    slot.fade = math.max(low, math.min(high, fade))
    applyMusicVolume(slot)
end

local function stopOutgoing()
    if outgoing then
        outgoing.source:stop()
        outgoing = nil
    end
end

---Replace the outgoing track with the current one and fade it out.
---@param fade number
local function retireCurrent(fade)
    stopOutgoing()
    outgoing, current = current, nil
    if outgoing then
        startFade(outgoing, 0, fade)
        if fade <= 0 then
            stopOutgoing()
        end
    end
end

---Stop every voice on `bus`, or on all buses when omitted. Covers music tracks too.
---@param bus? AudioBus
---@return nil
function audio.stopAll(bus)
    for _, pool in pairs(pools) do
        for _, slot in ipairs(pool.slots) do
            if slot.voice and (not bus or slot.voice.bus == bus) then
                audio.stop(slot.voice)
            end
        end
    end
    if not bus or bus == "music" then
        retireCurrent(0)
    end
end

---Set the volume of a bus and apply it to everything already playing there.
---@param bus AudioBus
---@param volume number Clamped to [0, 1].
---@return nil
function audio.setVolume(bus, volume)
    volume = math.max(0, math.min(1, volume))
    volumes[bus] = volume
    if bus == "master" then
        love.audio.setVolume(volume)
        return
    end
    for _, pool in pairs(pools) do
        for _, slot in ipairs(pool.slots) do
            local voice = slot.voice
            if voice and voice.source and voice.bus == bus then
                voice.source:setVolume(volume * voice.baseVolume)
            end
        end
    end
    if bus == "music" then
        if current then
            applyMusicVolume(current)
        end
        if outgoing then
            applyMusicVolume(outgoing)
        end
    end
end

---Crossfade to a streamed music track, or fade the music out when `path` is nil.
---When `path` is nil and no track is current, an earlier fade-out continues unless `opts.fade <= 0`.
---Requesting the current track keeps it playing and only applies `opts.volume`.
---@param path? string
---@param opts? AudioMusicOpts
---@return nil
function audio.playMusic(path, opts)
    opts = opts or {}
    local fade = opts.fade or DEFAULT_MUSIC_FADE
    if not path then
        if current or fade <= 0 then
            retireCurrent(fade)
        end
        return
    end
    if current and current.path == path and current.source:isPlaying() then
        current.baseVolume = opts.volume or current.baseVolume
        applyMusicVolume(current)
        return
    end
    if not fileExists(path) then
        return
    end

    retireCurrent(fade)
    local source = love.audio.newSource(path, "stream")
    source:setLooping(true)
    current = {
        path = path,
        source = source,
        baseVolume = opts.volume or 1,
        fade = 0,
        fadeDuration = fade,
        fadeStart = 0,
        fadeTarget = 1,
    }
    startFade(current, 1, fade)
    source:play()
end

---Advance music fades and stop the outgoing track once it is silent.
---@param dt number Unclamped frame time in seconds.
---@return nil
function audio.update(dt)
    advanceFade(current, dt)
    advanceFade(outgoing, dt)
    if outgoing and outgoing.fade <= 0 then
        stopOutgoing()
    end
end

return audio
