local MapBuilder = require("src.tilemap.MapBuilder")
local p = MapBuilder.props
local m = MapBuilder.new(20, 16, { background = "tiles.landings", offset = 0 })
m.map.properties.weather = "snow"
m.map.defaultSpawn = { x = 120, y = 160 }
m:place(p.Shrine(169, 80), p.Torii(161, 111), p.Lantern(122, 88), p.Lantern(201, 88), p.Tanuki(136, 111))
m:place(p.Tanuki(185, 111), p.ShrineSign(209, 144), p.StoneBench(190, 179), p.StoneBench(209, 179))
m:place(p.SnowCrates(55, 126), p.pointChest(263, 118), p.SnowTree(87, 81), p.SnowPine(112, 74), p.SnowPine(57, 88))
m:place(p.SnowPine(32, 109), p.SnowPine(30, 161), p.SnowPine(236, 85), p.SnowTree(264, 78), p.SnowPine(284, 96))
m:place(p.SnowPine(285, 145), p.SnowPine(256, 164), p.SnowTree(278, 184), p.SnowPine(76, 151), p.BareTree(39, 199))
m:place(p.SnowPine(75, 210), p.SnowTree(139, 219), p.SnowPine(166, 215), p.SnowPine(239, 209), p.SnowTree(265, 216))
m:frame(61, 45, 24)
return m.map
