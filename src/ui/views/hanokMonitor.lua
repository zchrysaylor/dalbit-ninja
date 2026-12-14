---The internal scanner uses the same floor plans and inert vessel previews
---as the rest of the game. It never replaces the pilot's map or physics.
local fittings = require("src.game.hanok.fittings")
local floorPlan = require("src.game.hanok.floorPlan")
local interior = require("src.game.hanok.interior")
local overlays = require("src.game.hanok.overlays")

---@class HanokMonitor
local monitor = {}

---Capture an inert preview feed for watch-mirror channel `id`.
---@param id integer
---@return table feed
function monitor.capture(id)
    local level, index = unpack(interior.powerRooms[id])
    local map
    local name
    if index then
        map, name = floorPlan.preview(level, index)
    else
        map = interior.build(0)
        name = "Main console"
    end
    local area = map.properties.hanok
    local props = {}
    for _, prop in ipairs(map.spawns.husks) do
        table.insert(props, HuskSpawner.spawnInert(prop))
    end
    local stations = fittings.install({ inert = true }, area, props)
    table.sort(props, function(a, b)
        return a:getSortY() < b:getSortY()
    end)
    return {
        id = id,
        name = name,
        tiles = map.layers.ground,
        props = props,
        stations = stations,
        points = area.points,
        cx = map.width * 8,
        cy = map.height * 8,
    }
end

---Draw a captured watch-mirror `feed` inside the instrument viewport.
---@param feed table
---@param hanok Hanok
---@return nil
function monitor.draw(feed, hanok)
    fittings.sync(feed.stations, hanok.flight, hanok.clock)
    Util.safeDraw(function()
        love.graphics.translate(104, 63)
        love.graphics.scale(0.5)
        love.graphics.translate(-feed.cx, -feed.cy)
        love.graphics.setColor(1, 1, 1, 1)
        for _, tile in ipairs(feed.tiles) do
            local quad, image = TileAtlas.getQuad(tile.tileset, tile.tile)
            love.graphics.draw(image, quad, (tile.col - 1) * 16, (tile.row - 1) * 16)
        end
        for _, husk in ipairs(feed.props) do
            husk:drawShadow()
            love.graphics.setColor(1, 1, 1, 1)
            husk:draw()
        end
        if hanok.flight:inTransit() then
            love.graphics.setColor(1, 1, 1, 1)
            for _, point in ipairs(feed.points) do
                if point.kind == "exit" then
                    overlays.drawSeal(hanok, point)
                end
            end
        end
    end)
end

return monitor
