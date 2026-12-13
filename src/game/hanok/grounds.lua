---Two of the landscape simulations share a hidden pass. This uses the
---normal height engine so both indoor summits can actually be climbed.
local Plan = require("src.game.hanok.plan")
local p = Plan.props
return function(_, from)
    local m = Plan.new(32, 22, 8, "tiles.hanokGrounds")
    m.area.grounds, m.area.room = true, from
    m:wall(0, 0, 512, 78)
    m:sides(78, 13, 252)
    m:wall(0, 330, 512, 22)
    m:wall(29, 78, 87, 42)
    m:wall(44, 119, 60, 84)
    m:wall(30, 139, 87, 49)
    m:wall(169, 228, 50, 62)
    m:wall(158, 240, 73, 39)

    m:place(p.Ruins(168, 103), p.Torii(167, 153))
    m:place(p.Lamp(131, 148), p.Lamp(210, 148), p.StoneBench(124, 262), p.Tanuki(48, 297))
    m:place(p.RootTree(29, 114), p.RootTree(29, 209), p.RootTree(58, 236), p.RootTree(27, 262), p.RootTree(41, 323))
    m:place(p.RootTree(131, 317), p.RootTree(226, 99), p.RootTree(248, 171))
    m:place(p.Bamboo(119, 108), p.Bamboo(243, 123), p.Bamboo(209, 173), p.Bamboo(137, 303), p.Bamboo(245, 276))
    m:place(p.Bamboo(31, 304))
    m:place(p.Roses(115, 186), p.Roses(62, 219), p.Roses(152, 214), p.Roses(208, 307))
    m:place(p.SnowPine(275, 95), p.SnowPine(350, 95), p.SnowPine(474, 100), p.SnowPine(492, 157))
    m:place(p.SnowPine(477, 223), p.SnowPine(278, 298), p.SnowPine(328, 320), p.SnowPine(470, 303))
    m:place(p.SnowTree(484, 263), p.BareTree(257, 311), p.SnowCrates(358, 314), p.ShrineSign(372, 240))
    -- Each digit is the height of a crag, rising from the south.
    local blocks = {}
    m.map.blocks = blocks
    local ridges = {
        "00011100000100",
        "01233210012210",
        "01344320134431",
        "12455421256642",
        "13455520156653",
        "02344320245542",
        "01233210134431",
        "00122100123320",
        "00111000012210",
        "00000000001100",
    }
    for j, row in ipairs(ridges) do
        for i = 1, #row do
            local h = tonumber(row:sub(i, i))
            if h > 0 then
                blocks[#blocks + 1] = { type = i < 4 and h <= 2 and "sod" or "stone", x = 16 + i, y = 5 + j, zSpan = h }
            end
        end
    end
    m:place(p.SacredStone(310, 154, nil, 5), p.Monument(404, 141, nil, 5), p.SnowPine(285, 157, nil, 3))
    m:place(p.SnowTree(455, 159, nil, 5), p.SnowPine(363, 190, nil, 1), p.pointBoulderLarge(465, 212))
    for i, x in ipairs({ 88, 408 }) do
        m:place(p.Lamp(x - 27, 322), p.Lamp(x + 27, 322))
        m:link(x, 320, "Back to gardens", 8, i, "trail", "down")
    end
    m:effect("rain", 14, 74, 226, 239)
    m:effect("snow", 254, 38, 254, 282)
    m:effect("ripples", 42, 142, 62, 45)
    m:effect("ripples", 164, 236, 60, 45)
    m:effect("butterflies", 89, 185, 111, 122)
    return m:build("grounds", m.area.points[from].x, 304)
end
