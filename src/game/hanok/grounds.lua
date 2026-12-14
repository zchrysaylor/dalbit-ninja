---Shared landscape pass connecting the indoor gardens and climbable summits.
local RoomBuilder = require("src.game.hanok.RoomBuilder")
local p = RoomBuilder.props

---@class HanokGrounds
local grounds = {}

local RIDGES = {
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

---Build the indoor grounds `MapData`, spawning at portal `from` (1 = Temple falls, 2 = Twin peaks).
---@param from integer
---@return MapData
function grounds.build(from)
    local map = RoomBuilder.new(32, 22, 8, "tiles.hanokGrounds")
    map.area.grounds = true
    map.area.room = from
    map:wall(0, 0, 512, 78)
    map:sides(78, 13, 252)
    map:wall(0, 330, 512, 22)
    map:wall(29, 78, 87, 42)
    map:wall(44, 119, 60, 84)
    map:wall(30, 139, 87, 49)
    map:wall(169, 228, 50, 62)
    map:wall(158, 240, 73, 39)

    map:place(p.Ruins(168, 103), p.GiwaGate(167, 153))
    map:place(p.Lamp(131, 148), p.Lamp(210, 148), p.StoneBench(124, 262), p.Onggi(48, 297))
    map:place(p.RootTree(29, 114), p.RootTree(29, 209), p.RootTree(58, 236), p.RootTree(27, 262), p.RootTree(41, 323))
    map:place(p.RootTree(131, 317), p.RootTree(226, 99), p.RootTree(248, 171))
    map:place(p.Bamboo(119, 108), p.Bamboo(243, 123), p.Bamboo(209, 173), p.Bamboo(137, 303), p.Bamboo(245, 276))
    map:place(p.Bamboo(31, 304))
    map:place(p.Roses(115, 186), p.Roses(62, 219), p.Roses(152, 214), p.Roses(208, 307))
    map:place(p.SnowPine(275, 95), p.SnowPine(350, 95), p.SnowPine(474, 100), p.SnowPine(492, 157))
    map:place(p.SnowPine(477, 223), p.SnowPine(278, 298), p.SnowPine(328, 320), p.SnowPine(470, 303))
    map:place(p.SnowTree(484, 263), p.BareTree(257, 311), p.SnowCrates(358, 314), p.ShrineSign(372, 240))
    -- Each digit is the height of a crag, rising from the south.
    local blocks = {}
    map.map.blocks = blocks
    for j, row in ipairs(RIDGES) do
        for i = 1, #row do
            local h = tonumber(row:sub(i, i))
            if h > 0 then
                blocks[#blocks + 1] = { type = i < 4 and h <= 2 and "sod" or "stone", x = 16 + i, y = 5 + j, zSpan = h }
            end
        end
    end
    map:place(p.SacredStone(310, 154, nil, 5), p.Monument(404, 141, nil, 5), p.SnowPine(285, 157, nil, 3))
    map:place(p.SnowTree(455, 159, nil, 5), p.SnowPine(363, 190, nil, 1), p.pointBoulderLarge(465, 212))
    for i, x in ipairs({ 88, 408 }) do
        map:place(p.Lamp(x - 27, 322), p.Lamp(x + 27, 322))
        map:link(x, 320, "Back to gardens", 8, i, "trail", "down")
    end
    map:effect("rain", 14, 74, 226, 239)
    map:effect("snow", 254, 38, 254, 282)
    map:effect("ripples", 42, 142, 62, 45)
    map:effect("ripples", 164, 236, 60, 45)
    map:effect("butterflies", 89, 185, 111, 122)
    return map:build("grounds", map.area.points[from].x, 304)
end

return grounds
