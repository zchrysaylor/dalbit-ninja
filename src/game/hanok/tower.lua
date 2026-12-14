---One continuous climb through the Sky pagoda. Each balcony has a moon
---gate to its gallery and a concentric gate straight into a nearby pod.
local decks = require("src.game.hanok.rooms").decks
local RoomBuilder = require("src.game.hanok.RoomBuilder")

---@class HanokTower
local tower = {}
local pods = { 1, 3, 1, 1, 5, 1, 2, 1, 1, 3, 1, 5 }
local FIRST = 144
local STEP = 160

local function balcony(i)
    return FIRST + (i - 1) * STEP
end

---Return the nearest deck landing index for vertical shaft coordinate `y`.
---@param y number
---@return integer
function tower.floor(y)
    return math.max(1, math.min(#decks, math.floor((y - FIRST) / STEP + 1.5)))
end

---Return the next wayfinding step inside the central shaft toward waypoint `wp`.
---@param wp table
---@param player Player
---@return string label
---@return number x
---@return number y
function tower.route(wp, player)
    local y = wp.level == 0 and 41 or balcony(wp.level)
    if math.abs(player.y - y) > 11 then
        if math.abs(player.x - 128) > 6 then
            return "Return to the ladder", 128, player.y
        end
        return player.y > y and "Climb up" or "Climb down", 128, y
    end
    if wp.level == 0 then
        return "Main console", 128, y
    end
    if wp.room == pods[wp.level] then
        return "East to room", 226, y
    end
    return "West to gallery", 30, y
end

---Build the vertical Sky pagoda shaft `MapData` starting at deck `from`.
---@param level integer
---@param from integer
---@param ladder? string
---@return MapData
function tower.build(level, from, ladder)
    local map = RoomBuilder.new(16, 128, level, "tiles.hanokTower")
    map.area.shaft = true
    map.area.landing = from
    local function gate(x, y, name, target, room, walk, via)
        local link = map:link(x, y, name, target, room, via, walk)
        link.rx = 22
        link.ry = 17
    end
    map:frame(32, 32, 12)
    gate(128, 37, "Main console", 0, nil, "up", "gallery")
    gate(128, 2011, decks[12].rooms[5].name, 12, 5, "down")
    local last = 32
    for i, deck in ipairs(decks) do
        local y = balcony(i)
        map:sides(last, 104, y - 16 - last, 12)
        gate(28, y, deck.name, i, nil, nil, ladder or "west")
        gate(228, y, deck.rooms[pods[i]].name, i, pods[i])
        last = y + 16
        map:effect("stars", 0, y - 118, 256, 76)
    end
    map:sides(last, 104, 2016 - last, 12)
    return map:build("tower", 128, balcony(from))
end

return tower
