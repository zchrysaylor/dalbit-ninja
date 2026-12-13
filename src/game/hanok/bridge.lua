local Plan = require("src.game.hanok.plan")
return function()
    local m = Plan.new(14, 9, 0, "tiles.hanokBridge")
    m:wall(0, 0, 224, 32)
    m:sides(32, 14, 100)
    for i = 0, 3 do
        m:sides(103 + i * 7, 18 + i * 6, 7)
    end
    m:sides(129, 96, 15)
    m:wall(96, 141, 32, 3)

    m:arrival("gallery", 40, 48)
    m:arrival("lift", 184, 48)
    m:arrival("hatch", 40, 102)
    m.area.stations = {
        { kind = "console", x = 112, y = 94, row = 1, ry = 40, primary = true },
        { kind = "scanner", x = 112, y = 25 },
    }
    m:link(40, 32, "Service gallery", 1, nil, "stairs", "up")
    m:point(112, 32, { kind = "window", label = "Spyglass", rx = 24 })
    m:point(184, 32, { kind = "lift", label = "Lift" })
    m:link(40, 98, "Hatch", 2, 1, "hatch")
    m:point(112, 140, { kind = "exit", label = "Main doors", walk = "down" })
    return m:build("bridge", 112, 115)
end
