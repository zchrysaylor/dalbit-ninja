local BELL = "audio/hanok/bell.flac"
local CLICK = "audio/hanok/click.flac"
local ROTOR = "audio/hanok/rotor.flac"
local BUSES = { "master", "sfx", "music", "ambience", "ui" }

local newSource = love.audio.newSource
local realPrint = print

local function reset()
    love.audio.newSource = newSource
    _G.print = realPrint
    Audio.stopAll()
    for _, bus in ipairs(BUSES) do
        Audio.setVolume(bus, 1)
    end
end

---Record every streamed source the engine opens, in order.
---@return love.Source[]
local function captureStreams()
    local streams = {}
    local function spy(path, kind)
        local source = newSource(path, kind)
        if kind == "stream" then
            table.insert(streams, source)
        end
        return source
    end
    love.audio.newSource = spy
    return streams
end

---@return string[]
local function capturePrints()
    local lines = {}
    _G.print = function(line)
        table.insert(lines, line)
    end
    return lines
end

---@param t TestHarness
return function(t)
    ---Run a muted test and always restore the audio state, even when it fails.
    local function audioTest(name, fn)
        t.test(name, function()
            reset()
            Audio.setVolume("master", 0)
            fn()
        end)
        reset()
    end

    audioTest("bank forwards options and returns the voice", function()
        local voice = assert(Audio.bank("audio/hanok/")("bell", { bus = "ui", volume = 0.5, pitch = 1.5 }))
        t.eq(voice.bus, "ui")
        t.eq(voice.source:isPlaying(), true)
        t.near(voice.source:getVolume(), 0.5)
        t.near(voice.source:getPitch(), 1.5)
    end)

    audioTest("the default pool steals the oldest voice on the ninth play", function()
        local voices = {}
        for i = 1, 9 do
            voices[i] = assert(Audio.play(BELL))
        end
        t.eq(voices[1].source, nil, "oldest voice is detached")
        for i = 2, 9 do
            t.eq(voices[i].source:isPlaying(), true, "voice " .. i)
        end
    end)

    audioTest("stealing skips loops and stale handles do nothing", function()
        local opts = { maxVoices = 3 }
        -- a fresh path, so voices pooled by other tests do not matter
        local loop = assert(Audio.play(ROTOR, { loop = true, maxVoices = 3 }))
        local stale = assert(Audio.play(ROTOR, opts))
        local kept = assert(Audio.play(ROTOR, opts))
        local stolenSource = assert(stale.source)

        local thief = assert(Audio.play(ROTOR, opts))
        t.eq(stale.source, nil)
        t.eq(thief.source, stolenSource, "the stolen source is reused")
        t.ok(loop.source and kept.source, "loop and newer voice keep their sources")

        Audio.stop(stale)
        t.eq(thief.source:isPlaying(), true, "stale stop leaves the new voice playing")
        Audio.stop(thief)
        t.eq(thief.source, nil)
        t.eq(stolenSource:isPlaying(), false)
        Audio.stop(thief)
        Audio.stop(nil)
    end)

    audioTest("a smaller maxVoices steals even when the pool has idle slots", function()
        local voices = {}
        for i = 1, 4 do
            voices[i] = assert(Audio.play(BELL))
        end
        Audio.stop(voices[1])
        Audio.stop(voices[2])

        assert(Audio.play(BELL, { maxVoices = 2 }))
        t.eq(voices[3].source, nil, "oldest playing voice is stolen")
        t.eq(voices[4].source:isPlaying(), true, "newer voice keeps playing")
    end)

    audioTest("a stopped voice is reused before any is stolen", function()
        local first = assert(Audio.play(BELL))
        local second = assert(Audio.play(BELL))
        local source = assert(second.source)
        Audio.stop(second)
        for _ = 1, 7 do
            Audio.play(BELL)
        end
        t.ok(first.source, "oldest voice survives")
        t.eq(source:isPlaying(), true, "idle source plays again")
    end)

    audioTest("a pool full of loops refuses new voices", function()
        local loops = {}
        for i = 1, 8 do
            loops[i] = assert(Audio.play(CLICK, { loop = true }))
        end
        t.eq(Audio.play(CLICK), nil)
        t.eq(Audio.play(CLICK, { loop = true }), nil)
        for i, voice in ipairs(loops) do
            t.eq(voice.source:isPlaying(), true, "loop " .. i)
        end
    end)

    audioTest("setVolume clamps and refreshes active voices on that bus only", function()
        local sfx = assert(Audio.play(BELL, { volume = 0.5, loop = true }))
        local ui = assert(Audio.play(BELL, { bus = "ui", loop = true }))

        Audio.setVolume("sfx", 0.5)
        t.near(sfx.source:getVolume(), 0.25)
        t.near(ui.source:getVolume(), 1)
        t.near(assert(Audio.play(BELL)).source:getVolume(), 0.5, nil, "new voices use the bus volume")

        Audio.setVolume("sfx", 4)
        t.near(sfx.source:getVolume(), 0.5)
        Audio.setVolume("sfx", -1)
        t.near(sfx.source:getVolume(), 0)

        Audio.setVolume("master", 0.25)
        t.near(love.audio.getVolume(), 0.25)
        t.near(ui.source:getVolume(), 1, nil, "master is applied globally, not per source")
        Audio.setVolume("master", 0)
    end)

    audioTest("stopAll limits itself to the requested bus", function()
        local streams = captureStreams()
        local sfx = assert(Audio.play(BELL, { loop = true }))
        local ui = assert(Audio.play(BELL, { bus = "ui", loop = true }))
        Audio.playMusic(ROTOR, { fade = 0 })

        Audio.stopAll("sfx")
        t.eq(sfx.source, nil)
        t.eq(ui.source:isPlaying(), true)
        t.eq(streams[1]:isPlaying(), true)

        Audio.stopAll("music")
        t.eq(streams[1]:isPlaying(), false)
        t.eq(ui.source:isPlaying(), true)

        Audio.stopAll()
        t.eq(ui.source, nil)
    end)

    audioTest("pitch variance stays positive and leaves the global RNGs alone", function()
        local loveState = love.math.getRandomState()
        math.randomseed(42)
        local expected = math.random()
        math.randomseed(42)

        local low, high = math.huge, -math.huge
        for _ = 1, 40 do
            local pitch = assert(Audio.play(BELL, { pitchVariance = 3 })).source:getPitch()
            low, high = math.min(low, pitch), math.max(high, pitch)
        end
        t.ok(low >= 0.01 - 1e-6 and high <= 4, "pitch stays in range")
        t.ok(high > low, "pitch varies")
        t.near(assert(Audio.play(BELL, { pitch = -1 })).source:getPitch(), 0.01)

        t.eq(math.random(), expected, "math.random")
        t.eq(love.math.getRandomState(), loveState, "love.math.random")
    end)

    audioTest("missing files warn once and leave music playing", function()
        local streams = captureStreams()
        Audio.playMusic(BELL, { fade = 0 })
        local lines = capturePrints()
        t.eq(Audio.play("audio/missing-cue.flac"), nil)
        t.eq(Audio.play("audio/missing-cue.flac"), nil)
        t.eq(#lines, 1)
        t.ok(lines[1]:find("audio/missing-cue.flac", 1, true), "warning names the path")

        Audio.playMusic("audio/missing-track.flac")
        Audio.playMusic("audio/missing-track.flac")
        t.eq(#lines, 2)
        t.eq(streams[1]:isPlaying(), true)
    end)

    audioTest("music fades in, ignores repeat requests and follows its bus", function()
        local streams = captureStreams()
        Audio.playMusic(BELL, { fade = 1, volume = 0.8 })
        local track = streams[1]
        t.eq(track:isPlaying(), true)
        t.eq(track:isLooping(), true)
        t.eq(track:getType(), "stream")
        t.near(track:getVolume(), 0)

        Audio.update(0.5)
        t.near(track:getVolume(), 0.4)
        Audio.playMusic(BELL)
        t.eq(#streams, 1, "same track is not reopened")
        t.near(track:getVolume(), 0.4)

        Audio.update(5)
        t.near(track:getVolume(), 0.8)
        Audio.setVolume("music", 0.5)
        t.near(track:getVolume(), 0.4)
        Audio.playMusic(BELL, { volume = 1 })
        t.near(track:getVolume(), 0.5, nil, "explicit volume updates the current track")
    end)

    audioTest("swapping tracks mid-fade crossfades from the current level", function()
        local streams = captureStreams()
        Audio.playMusic(BELL, { fade = 1 })
        Audio.update(0.5)
        Audio.playMusic(ROTOR, { fade = 1 })
        local old, new = streams[1], streams[2]
        t.near(old:getVolume(), 0.5, nil, "no jump on swap")
        t.near(new:getVolume(), 0)

        Audio.update(0.5)
        t.near(old:getVolume(), 0.25)
        t.near(new:getVolume(), 0.5)
        Audio.setVolume("music", 0.5)
        t.near(old:getVolume(), 0.125, nil, "bus changes reach the outgoing track")
        t.near(new:getVolume(), 0.25)

        Audio.playMusic(CLICK, { fade = 1 })
        t.eq(old:isPlaying(), false, "a third track cuts the oldest")
        t.eq(new:isPlaying(), true)

        Audio.update(1)
        t.eq(new:isPlaying(), false)
        t.eq(streams[3]:isPlaying(), true)
        t.near(streams[3]:getVolume(), 0.5)
    end)

    audioTest("playMusic(nil) fades out, or cuts when fade is zero", function()
        local streams = captureStreams()
        Audio.playMusic(BELL, { fade = 0 })
        t.near(streams[1]:getVolume(), 1)
        Audio.playMusic(nil, { fade = 0.2 })
        Audio.update(0.1)
        t.eq(streams[1]:isPlaying(), true)
        t.near(streams[1]:getVolume(), 0.5)
        Audio.playMusic(nil)
        t.near(streams[1]:getVolume(), 0.5, nil, "repeat request keeps the running fade")
        Audio.update(0.15)
        t.eq(streams[1]:isPlaying(), false)

        Audio.playMusic(BELL, { fade = 0 })
        Audio.playMusic(nil, { fade = 0 })
        t.eq(streams[2]:isPlaying(), false)
    end)
end
