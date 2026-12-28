---Dev-only record of the art files the game opens while it starts, kept in `art/loaded.txt`.
---The hosted sprite gallery reads that file from GitHub to show which art is in the game.
local loadedArt = {}

local MANIFEST = "art/loaded.txt"

---@type table<string, boolean>
local seen = {}

---Wrap LÖVE's image loaders. Call before `src.deps`, which loads all the game's art.
---@return nil
function loadedArt.record()
    for module, name in pairs({ [love.graphics] = "newImage", [love.image] = "newImageData" }) do
        local load = module[name]
        module[name] = function(source, ...)
            if type(source) == "string" and source:match("^art/") then
                seen[source] = true
            end
            return load(source, ...)
        end
    end
end

---Return the recorded paths, sorted, one per line.
---@return string
function loadedArt.list()
    local paths = {}
    for path in pairs(seen) do
        paths[#paths + 1] = path
    end
    table.sort(paths)
    return table.concat(paths, "\n") .. "\n"
end

---Return whether `art/loaded.txt` matches the recorded paths without writing to disk.
---@return boolean current Whether the file is already up to date.
function loadedArt.isCurrent()
    return love.filesystem.read(MANIFEST) == loadedArt.list()
end

---Rewrite `art/loaded.txt` when it differs from the recorded paths.
---@return boolean current Whether the file was already up to date.
function loadedArt.sync()
    local list = loadedArt.list()
    if love.filesystem.read(MANIFEST) == list then
        return true
    end
    local file = assert(io.open(love.filesystem.getSource() .. "/" .. MANIFEST, "w"))
    file:write(list)
    file:close()
    return false
end

return loadedArt
