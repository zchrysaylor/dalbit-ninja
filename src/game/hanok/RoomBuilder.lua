---Build generated Hanok interior `MapData` definitions from tile stamps, barriers, and props.
---Moving `(self.x, self.y)` lets each room bay use local pixel anchors.
---@class RoomBuilder
---@field map table Raw `MapData` table under construction.
---@field area HanokArea Structured Hanok area metadata attached under `map.properties.hanok`.
---@field x number Local origin X offset in pixels.
---@field y number Local origin Y offset in pixels.
---@field index? integer Current bay index while composing multi-bay decks.
local RoomBuilder = {}
RoomBuilder.__index = RoomBuilder

local TILE_SIZE = 16
local DEFAULT_SHEET = "tiles.hanok"

---Create a Hanok interior builder preconfigured with `tiles.hanok` and `map.properties.hanok`.
---@param width integer Map width in tiles.
---@param height integer Map height in tiles.
---@param level integer Hanok level index.
---@param background? string Optional backdrop tileset ID stamped across the entire map.
---@param offset? integer Optional 0-based row offset into `background`.
---@return RoomBuilder
function RoomBuilder.new(width, height, level, background, offset)
    local area = {
        level = level,
        points = {},
        stations = {},
        effects = {},
        arrivals = {},
    }
    local map = {
        version = 1,
        width = width,
        height = height,
        tileWidth = TILE_SIZE,
        tileHeight = TILE_SIZE,
        groundBlock = "none",
        properties = { hanok = area },
        layers = { ground = {} },
        spawns = { husks = {}, barriers = {} },
    }
    local builder = setmetatable({
        map = map,
        area = area,
        x = 0,
        y = 0,
    }, RoomBuilder)
    if background then
        builder:stamp(0, 0, 1, 1 + (offset or 0), width, height, background)
    end
    return builder
end

---Finalize the room into a compiled-ready `MapData` with default spawn `(x, y)`.
---@param name string Suffix appended to `"hanok-"`.
---@param x number Default spawn X in pixels.
---@param y number Default spawn Y in pixels.
---@return MapData
function RoomBuilder:build(name, x, y)
    self.map.defaultSpawn = { x = x, y = y }
    return MapData.new(self.map, "hanok-" .. name)
end

---Stamp an atlas rectangle onto `layers.ground`.
---Tile coordinates `(x, y)` are 0-based locally; `(col, row)` are 1-based atlas coordinates.
---@param x integer
---@param y integer
---@param col integer
---@param row integer
---@param w? integer
---@param h? integer
---@param sheet? string
---@return nil
function RoomBuilder:stamp(x, y, col, row, w, h, sheet)
    local tiles = self.map.layers.ground
    local left = self.x / TILE_SIZE + x + 1
    local top = self.y / TILE_SIZE + y + 1
    local tileset = sheet or DEFAULT_SHEET
    for j = 0, (h or 1) - 1 do
        for i = 0, (w or 1) - 1 do
            local tile = ("c%dr%d"):format(col + i, row + j)
            tiles[#tiles + 1] = { col = left + i, row = top + j, tileset = tileset, tile = tile }
        end
    end
end

---Add a solid static barrier rectangle relative to `(self.x, self.y)`.
---@param x number
---@param y number
---@param width number
---@param height number
---@return nil
function RoomBuilder:wall(x, y, width, height)
    table.insert(self.map.spawns.barriers, { x = self.x + x, y = self.y + y, width = width, height = height })
end

---Add symmetric left/right barriers leaving a central passage.
---@param y number
---@param width number
---@param height number
---@param inset? number
---@return nil
function RoomBuilder:sides(y, width, height, inset)
    local x = inset or 0
    self:wall(x, y, width, height)
    self:wall(self.map.width * TILE_SIZE - x - width, y, width, height)
end

---Enclose the room perimeter with solid walls.
---@param top number
---@param bottom number
---@param side number
---@return nil
function RoomBuilder:frame(top, bottom, side)
    local w = self.map.width * TILE_SIZE
    local h = self.map.height * TILE_SIZE
    self:wall(0, 0, w, top)
    self:wall(0, h - bottom, w, bottom)
    self:sides(top, side, h - top - bottom)
end

---Register an interactive point in `self.area.points` relative to `(self.x, self.y)`.
---@param x number
---@param y number
---@param action HanokPoint
---@return HanokPoint
function RoomBuilder:point(x, y, action)
    local pt = Util.shallowCopy(action)
    pt.x = self.x + x
    pt.y = self.y + y
    table.insert(self.area.points, pt)
    return pt
end

---Register a named arrival anchor in `self.area.arrivals`.
---@param name string
---@param x number
---@param y number
---@return nil
function RoomBuilder:arrival(name, x, y)
    self.area.arrivals[name] = { x = self.x + x, y = self.y + y }
end

---Register a live Hanok instrument station (console or scanner) in `self.area.stations`.
---@param x number
---@param y number
---@param kind string
---@param row? integer
---@return nil
function RoomBuilder:station(x, y, kind, row)
    table.insert(self.area.stations, { kind = kind, row = row, x = self.x + x, y = self.y + y })
end

---Register an ambient indoor weather patch in `self.area.effects`.
---@param kind string
---@param x number
---@param y number
---@param w number
---@param h number
---@return nil
function RoomBuilder:effect(kind, x, y, w, h)
    table.insert(self.area.effects, { kind = kind, x = self.x + x, y = self.y + y, w = w, h = h })
end

---Register a doorway or passage link point in `self.area.points`.
---@param x number
---@param y number
---@param label string
---@param level integer
---@param room? integer
---@param via? string
---@param walk? string
---@return HanokPoint
function RoomBuilder:link(x, y, label, level, room, via, walk)
    return self:point(x, y, { kind = "link", label = label, level = level, room = room, via = via, walk = walk })
end

---Prop placement helpers keyed by short scenery name (stripping the `prop` registry prefix).
RoomBuilder.props = {}
for id in pairs(HuskRegistry) do
    RoomBuilder.props[id:gsub("^prop", "")] = function(x, y, action, apex)
        return { id, x, y, action, apex }
    end
end

---Place one or more props built via `RoomBuilder.props`, attaching any action points and arrivals.
---@param ... table
---@return nil
function RoomBuilder:place(...)
    for _, prop in ipairs({ ... }) do
        local id, x, y, action, apex = unpack(prop, 1, 5)
        table.insert(self.map.spawns.husks, { id = id, x = self.x + x, y = self.y + y, apex = apex })
        if action and action.north then
            self:point(x, y - 16, action.north)
            self:point(x, y + 4, action.south).marker = true
        elseif action then
            local pt = self:point(x, y - 6, action)
            pt.rx = 29
            pt.ry = 24
            pt.marker = true
            if pt.kind == "loft" then
                self.area.stair = pt
            end
            -- Only the destination bay owns the arrival, even when both
            -- ends of a passage are on the same deck.
            if pt.via and self.index == self.area.room and not self.area.arrivals[pt.via] then
                self:arrival(pt.via, x + (pt.dx or 0), y + (pt.dy or 12))
            end
        end
    end
end

return RoomBuilder
