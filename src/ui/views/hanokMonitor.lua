---The internal scanner uses the same floor plans and inert vessel previews
---as the rest of the game. It never replaces the pilot's map or physics.
local fittings = require("src.vessel.husk.scantlings.hanok")
local interior = require("src.game.hanok.interior")
local overlays = require("src.game.hanok.overlays")
local monitor = {}

local plan = require("src.game.hanok.floorPlan")
function monitor.capture(id)
    local level, index = unpack(interior.powerRooms[id])
    local map, name
    if index then
        map, name = plan.preview(level, index)
    else
        map, name = interior.build(0), "Main console"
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
    local feed =
        { id = id, name = name, tiles = map.layers.ground, props = props, stations = stations, points = area.points }
    feed.cx, feed.cy = map.width * 8, map.height * 8
    return feed
end

function monitor.draw(feed, hanok)
    fittings.sync(feed.stations, hanok.flight, hanok.clock)
    local g = love.graphics
    g.push()
    g.translate(104, 63)
    g.scale(0.5)
    g.translate(-feed.cx, -feed.cy)
    g.setColor(1, 1, 1, 1)
    for _, tile in ipairs(feed.tiles) do
        local quad, image = TileAtlas.getQuad(tile.tileset, tile.tile)
        g.draw(image, quad, (tile.col - 1) * 16, (tile.row - 1) * 16)
    end
    for _, husk in ipairs(feed.props) do
        husk:drawShadow()
        g.setColor(1, 1, 1, 1)
        husk:draw()
    end
    if hanok.flight:inTransit() then
        g.setColor(1, 1, 1, 1)
        for _, point in ipairs(feed.points) do
            if point.kind == "exit" then
                overlays.drawSeal(hanok, point)
            end
        end
    end
    g.pop()
end

return monitor
