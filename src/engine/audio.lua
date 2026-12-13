---Generic sound cue player. Each path reuses one static voice and restarts on replay.
---@class audio
local audio = {}

local voices = {}

---Play a static sound cue by asset path, restarting it if already playing.
---@param path string
---@return nil
function audio.play(path)
    local source = voices[path] or love.audio.newSource(path, "static")
    voices[path] = source
    source:stop()
    source:play()
end

---Create a bound cue player for a directory prefix and extension.
---@param prefix string Directory prefix including trailing slash (e.g. "audio/hanok/")
---@param ext? string File extension including dot (defaults to ".flac")
---@return fun(name: string)
function audio.bank(prefix, ext)
    local suffix = ext or ".flac"
    return function(name)
        audio.play(prefix .. name .. suffix)
    end
end

return audio
