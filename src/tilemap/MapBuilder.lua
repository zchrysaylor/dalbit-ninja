---Build an ordinary MapData definition from a painted backdrop or tile
---stamps. Moving the origin lets each section use its own local pixel anchors.
---@class MapBuilder
---@field map table
---@field area? table
---@field x number
---@field y number
---@field defaultSheet? string
---@field namePrefix string
---@field index? integer
local MapBuilder = {}
MapBuilder.__index = MapBuilder

---@class MapBuilderOpts
---@field background? string Tileset id to stamp across the whole map
---@field offset? integer Row offset into the background tileset (0-based)
---@field defaultSheet? string Default tileset id for `stamp()` when sheet is omitted
---@field areaKey? string Optional property key on `map.properties` for structured room/area data
---@field level? integer Optional level index stored on `area`
---@field namePrefix? string Optional prefix prepended by `build(name, x, y)`

---@param width integer Map width in tiles
---@param height integer Map height in tiles
---@param opts? MapBuilderOpts
---@return MapBuilder
function MapBuilder.new(width, height, opts)
    opts = opts or {}
    local area = opts.level and { level = opts.level, points = {}, stations = {}, effects = {}, arrivals = {} }
    local properties = {}
    if area and opts.areaKey then
        properties[opts.areaKey] = area
    end
    local map = {
        version = 1,
        width = width,
        height = height,
        groundBlock = "none",
        properties = properties,
        layers = { ground = {} },
        spawns = { husks = {}, barriers = {} },
    }
    local p = setmetatable({
        map = map,
        area = area,
        x = 0,
        y = 0,
        defaultSheet = opts.defaultSheet,
        namePrefix = opts.namePrefix or "",
    }, MapBuilder)
    if opts.background then
        p:stamp(0, 0, 1, 1 + (opts.offset or 0), width, height, opts.background)
    end
    return p
end

function MapBuilder:build(name, x, y)
    self.map.defaultSpawn = { x = x, y = y }
    return MapData.new(self.map, self.namePrefix .. name)
end

-- Stamp an atlas rectangle. Tile coordinates are zero based locally, with
-- one-based column/row addresses in the atlas and MapData.
function MapBuilder:stamp(x, y, col, row, w, h, sheet)
    local tiles = self.map.layers.ground
    local left, top = self.x / 16 + x + 1, self.y / 16 + y + 1
    sheet = assert(sheet or self.defaultSheet, "MapBuilder:stamp requires a tileset sheet")
    for j = 0, (h or 1) - 1 do
        for i = 0, (w or 1) - 1 do
            local tile = ("c%dr%d"):format(col + i, row + j)
            tiles[#tiles + 1] = { col = left + i, row = top + j, tileset = sheet, tile = tile }
        end
    end
end

function MapBuilder:wall(x, y, width, height)
    table.insert(self.map.spawns.barriers, { x = self.x + x, y = self.y + y, width = width, height = height })
end

-- Paired barriers leave a passage down the middle.
function MapBuilder:sides(y, width, height, inset)
    local x = inset or 0
    self:wall(x, y, width, height)
    self:wall(self.map.width * 16 - x - width, y, width, height)
end

function MapBuilder:frame(top, bottom, side)
    local w, h = self.map.width * 16, self.map.height * 16
    self:wall(0, 0, w, top)
    self:wall(0, h - bottom, w, bottom)
    self:sides(top, side, h - top - bottom)
end

function MapBuilder:point(x, y, action)
    local p = Util.shallowCopy(action)
    p.x, p.y = self.x + x, self.y + y
    table.insert(self.area.points, p)
    return p
end

function MapBuilder:arrival(name, x, y)
    self.area.arrivals[name] = { x = self.x + x, y = self.y + y }
end

function MapBuilder:station(x, y, kind, row)
    table.insert(self.area.stations, { kind = kind, row = row, x = self.x + x, y = self.y + y })
end

function MapBuilder:effect(kind, x, y, w, h)
    table.insert(self.area.effects, { kind = kind, x = self.x + x, y = self.y + y, w = w, h = h })
end

function MapBuilder:link(x, y, label, level, room, via, walk)
    return self:point(x, y, { kind = "link", label = label, level = level, room = room, via = via, walk = walk })
end

-- Scenery placements can carry either an interaction or an altitude.
MapBuilder.props = {}
for id in pairs(HuskRegistry) do
    MapBuilder.props[id:gsub("^prop", "")] = function(x, y, action, apex)
        return { id, x, y, action, apex }
    end
end

function MapBuilder:place(...)
    for _, prop in ipairs({ ... }) do
        local id, x, y, action, apex = unpack(prop, 1, 5)
        table.insert(self.map.spawns.husks, { id = id, x = self.x + x, y = self.y + y, apex = apex })
        -- The decorative lintel is walkable. Only its two posts are solid.
        if id == "propTorii" then
            self:wall(x - 13, y - 5, 5, 5)
            self:wall(x + 8, y - 5, 5, 5)
        end
        if action and action.north then
            self:point(x, y - 16, action.north)
            self:point(x, y + 4, action.south).marker = true
        elseif action then
            local pt = self:point(x, y - 6, action)
            pt.rx, pt.ry, pt.marker = 29, 24, true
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

return MapBuilder
