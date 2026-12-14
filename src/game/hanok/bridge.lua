---Main console bridge room builder.
local RoomBuilder = require("src.game.hanok.RoomBuilder")

---@class HanokBridge
local bridge = {}

---Build the Hanok bridge `MapData`.
---@return MapData
function bridge.build()
    local map = RoomBuilder.new(14, 9, 0, "tiles.hanokBridge")
    map:wall(0, 0, 224, 32)
    map:sides(32, 14, 100)
    for i = 0, 3 do
        map:sides(103 + i * 7, 18 + i * 6, 7)
    end
    map:sides(129, 96, 15)
    map:wall(96, 141, 32, 3)
    map:place(RoomBuilder.props.MoonJar(24, 82), RoomBuilder.props.Bookcase(200, 89))

    map:arrival("gallery", 40, 48)
    map:arrival("lift", 184, 48)
    map:arrival("hatch", 40, 102)
    map.area.stations = {
        { kind = "console", x = 112, y = 94, row = 1, ry = 40, primary = true },
        { kind = "scanner", x = 112, y = 25 },
    }
    map:link(40, 32, "Service gallery", 1, nil, "stairs", "up")
    map:point(112, 32, { kind = "window", label = "Spyglass", rx = 24 })
    map:point(184, 32, { kind = "lift", label = "Lift" })
    map:link(40, 98, "Hatch", 2, 1, "hatch")
    map:point(112, 140, { kind = "exit", label = "Main doors", walk = "down" })
    return map:build("bridge", 112, 115)
end

return bridge
