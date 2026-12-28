---Deck coordinates are shared by the floor plan, room labels and wayfinding.
local plan = require("src.game.hanok.floorPlan")
local rooms = require("src.game.hanok.rooms")
local bridge = require("src.game.hanok.bridge")
local grounds = require("src.game.hanok.grounds")
local library = require("src.game.hanok.library")
local loft = require("src.game.hanok.loft")
local tower = require("src.game.hanok.tower")

---@class HanokInterior
local interior = {
    ANNEX_LEVEL = 13,
    SHAFT_LEVEL = 14,
    LOFT_LEVEL = 15,
    annexes = rooms.annexes,
    decks = rooms.decks,
    powerRooms = rooms.mirrors,
    center = plan.center,
}

local builders = {
    [interior.ANNEX_LEVEL] = plan.annex,
    [interior.SHAFT_LEVEL] = tower.build,
    [interior.LOFT_LEVEL] = loft.build,
}

---Build the generated Hanok `MapData` for `level` (bridge, deck, annex, tower, loft, or grounds).
---@param level integer|"grounds"
---@param room? integer
---@param address? integer
---@param entrance? integer[]|string
---@return MapData
function interior.build(level, room, address, entrance)
    if level == "grounds" then
        return grounds.build(room or 1)
    end
    if type(level) ~= "number" then
        error("Expected integer Hanok level, got " .. tostring(level))
    end
    if level == 0 then
        return bridge.build()
    end
    local build = builders[level]
    if build then
        return build(level, address or room or 1, entrance)
    end
    return plan.deck(level, address or room)
end

---Resolve a passage destination into its target `MapData` and optional arrival coordinates.
---A passage leads to the corresponding fitting, while an unpaired pod entrance leads to the room's
---ordinary doorway. Keeps the original route home across annex address changes.
---@param from HanokArea
---@param destination HanokDestination
---@return MapData map
---@return number? destX
---@return number? destY
function interior.arrive(from, destination)
    if destination.kind == "shaft" then
        return tower.build(interior.SHAFT_LEVEL, from.level, destination.ladder)
    elseif destination.kind == "trail" then
        return grounds.build(from.room)
    elseif destination.kind == "loft" then
        return loft.build(interior.LOFT_LEVEL, from.level)
    end
    local origin = destination.address and (from.origin or { from.level, from.room })
    local map = interior.build(destination.level, destination.room, destination.address, origin)
    local via = destination.via
    if via then
        local landing = assert(map.properties.hanok.arrivals[via], map.name .. " has no arrival for " .. via)
        return map, landing.x, landing.y
    end
    return map
end

local function focusX(x, offset)
    local limit = math.max(0, View.getWidth() / (2 * View.getScale()) - 22)
    return x + math.max(-limit, math.min(limit, offset))
end

local function roomAt(x, y)
    if (y >= 160 and y <= 224) or (x >= 384 and x < 512) then
        return nil
    end
    -- The central shaft adds a 128px gap between the second and third pairs.
    local pair = math.floor((x >= 512 and x - 128 or x) / 192)
    return pair * 2 + (y > 224 and 2 or 1)
end

---Format the HUD title for the current Hanok interior `area`.
---@param area HanokArea
---@return string
function interior.location(area)
    if area.loft then
        return area.title
    elseif area.grounds then
        return area.room == 1 and "Temple falls" or "Twin peaks"
    elseif area.shaft then
        return ("Sky pagoda   %02d"):format(area.landing)
    elseif area.address then
        return area.address .. "  " .. area.title
    end
    local deck = interior.decks[area.level]
    if area.room then
        return ("%02d%s  %s"):format(area.room, string.char(64 + area.level), deck.rooms[area.room].name)
    end
    return ("%02d  %s"):format(area.level, deck.name)
end

---Return the north and south bay names when standing by a gallery doorway.
---@param area HanokArea
---@param player Player
---@return string? north
---@return string? south
function interior.door(area, player)
    if area.room or area.level == 0 or area.address or area.shaft or area.loft then
        return
    end
    local top = roomAt(player.x, 100)
    if not top or math.abs(player.x - plan.center(top)) > 32 then
        return
    end
    local rooms = interior.decks[area.level].rooms
    local north = rooms[top]
    return north.secret and "Uncharted" or north.name, rooms[top + 1].name
end

---Ease the camera towards the center of a bay once through its doorway.
---Only shifts the target, so the lens retains its normal follow and clamping.
---@param area? HanokArea
---@param player Player
---@return number? focusX
---@return number? focusY
function interior.focus(area, player)
    if not area or area.level == 0 or area.shaft or area.grounds or area.library then
        return
    end
    local x, y = player.x, player.y
    if area.loft then
        -- Frame the window and both alcoves. A narrow view still follows
        -- the pilot far enough to keep them in sight at either end.
        return focusX(x, (120 - x) * 0.9), 80 + (y - 100) * 0.25
    end
    if area.address then
        return 96, 88 + (y - 88) * 0.46
    end
    local room = roomAt(x, y)
    if not room then
        return
    end
    local weight = math.min(1, (math.abs(y - 192) - 32) / 36)
    local cy = room % 2 == 1 and 78 or 306
    local offset = (plan.center(room) - x) * 0.85 * weight
    return focusX(x, offset), y + (cy - y) * 0.79 * weight
end

---Return the visual vertical float offset in pixels for floating shrines or bath pools.
---@param area? HanokArea
---@param player Player
---@param time number
---@return number
function interior.float(area, player, time)
    if not area or not area.room then
        return 0
    end
    local room = interior.decks[area.level].rooms[area.room]
    if room.secret then
        return -math.floor((6 + math.sin(time * 2.5) * 2) * math.min(1, (160 - player.y) / 40))
    end
    if room.pool and math.abs(player.x - plan.center(area.room)) < 64 and math.abs(player.y - 312) < 24 then
        return -math.floor(2 + math.sin(time * 5))
    end
    return 0
end

-- The library stacks and ring galleries wrap at either end.
local function wrap(realm, width)
    local p = realm.player
    if p.x < 9 or p.x > width - 9 then
        p:setPosition(p.x < 9 and width - 12 or 12, p.y)
        p:syncPosition()
        Lens.snapTo(p, realm.mapQuery)
    end
end

---Update room tracking, gallery wrapping, and waypoint completion for the active interior.
---@param hanok Hanok
---@param realm Realm
---@return nil
function interior.update(hanok, realm)
    local area = hanok.area
    local player = realm.player
    local waypoint = hanok.waypoint
    local reached
    if area.level == 0 then
        reached = waypoint and waypoint.level == 0
    elseif area.loft then
        reached = waypoint and waypoint.loft and waypoint.level == area.home
    elseif area.grounds then
        area.room = player.x < 250 and 1 or 2
    elseif area.shaft then
        area.landing = tower.floor(player.y)
    elseif area.library then
        wrap(realm, 768)
    elseif not area.address then
        if player.y >= 160 and player.y <= 224 then
            wrap(realm, 896)
        end
        area.room = roomAt(player.x, player.y)
        reached = waypoint and not waypoint.loft and waypoint.level == area.level and waypoint.room == area.room
    end
    if reached then
        hanok.waypoint = nil
    end
end

---Compute the next physical doorway or ladder step toward `hanok.waypoint`.
---@param hanok Hanok
---@param player Player
---@return string label
---@return number x
---@return number y
function interior.route(hanok, player)
    local wp, a = hanok.waypoint, hanok.area
    assert(wp and a, "interior.route requires an active waypoint and area")
    if a.loft then
        return "Down the spiral stair", a.stair.x, a.stair.y
    elseif a.shaft then
        return tower.route(wp, player)
    elseif a.grounds then
        local door = wp.level == 8 and wp.room <= 2 and wp.room or a.room
        return "South to moon gate", a.points[door].x, 320
    elseif a.library then
        return library.route(player)
    elseif a.address then
        return "South to return gate", 96, 143
    elseif wp.loft and wp.level == a.level and wp.room == a.room then
        return "Up the spiral stair", a.stair.x, a.stair.y
    end

    if a.room or a.level == 0 then
        for _, p in ipairs(a.points) do
            local match = p.kind == "link" and p.level == wp.level and (not p.room or p.room == wp.room)
            if match and (a.level == 0 or roomAt(p.x, p.y) == a.room) then
                return p.label, p.x, p.y
            end
        end
        if a.level == 0 then
            return "Lift at the top right", 184, 32
        end
        local north = a.room % 2 == 1
        return north and "South to the gallery" or "North to the gallery", plan.center(a.room), north and 165 or 219
    end

    -- Room portals are 24 px wide. Leave half the pilot's width clear.
    local same = wp.level == a.level
    local x = same and plan.center(wp.room) or 448
    if math.abs(player.x - x) > (same and 6 or 12) then
        return player.x < x and "East along gallery" or "West along gallery", x, 192
    elseif wp.level == 0 then
        return "South to main console", 448, 220
    elseif not same then
        return ("North to lift  %02d"):format(wp.level), 448, 164
    elseif wp.room % 2 == 1 then
        return "North through the gate", x, 141
    end
    return "South through the gate", x, 243
end

---Return wayfinding guidance unless the pilot is already standing at the target fitting.
---@param hanok Hanok
---@param player Player
---@param point? HanokPoint
---@return string? label
---@return number? x
---@return number? y
function interior.guidance(hanok, player, point)
    local label, x, y = interior.route(hanok, player)
    if point and point.x == x and point.y == y then
        return
    end
    return label, x, y
end

return interior
