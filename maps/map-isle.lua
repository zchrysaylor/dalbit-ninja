local MapBuilder = require("src.tilemap.MapBuilder")
local p = MapBuilder.props
local m = MapBuilder.new(20, 16, { background = "tiles.landings", offset = 16 })
m.map.properties.weather = "petals"
m.map.defaultSpawn = { x = 168, y = 160 }
m:place(p.TeaHouse(213, 88), p.Torii(224, 129), p.Cart(248, 151), p.Lantern(197, 115), p.Lantern(250, 115))
m:place(p.Table(132, 89), p.pointLogStool(132, 103), p.Well(100, 181), p.pointChest(59, 159), p.Tanuki(61, 128))
m:place(p.Cherry(65, 77), p.Cherry(97, 69), p.Cherry(181, 67), p.Cherry(41, 102), p.Bamboo(148, 64))
m:place(p.Bamboo(271, 106), p.Cherry(254, 77), p.Cherry(282, 133), p.Cherry(39, 176), p.Cherry(53, 201))
m:place(p.Cherry(86, 212), p.Cherry(142, 202), p.Cherry(169, 214), p.Cherry(249, 205), p.Cherry(274, 186))
m:wall(0, 0, 320, 41)
for _, edge in ipairs({ { 41, 28, 177 }, { 41, 57, 27 }, { 183, 49, 35 }, { 203, 67, 15 } }) do
    m:sides(unpack(edge))
end
m:wall(0, 218, 188, 38)
m:wall(228, 218, 92, 38)
m:wall(188, 246, 40, 10)
m:wall(72, 84, 36, 36)
return m.map
