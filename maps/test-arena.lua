-- Empty flat test arena for dev scenarios (`love . --scenario <name>`):
-- height-0 grass fill, no blocks, walls, warps, souls, or husks.
return {
    version = 1,
    width = 20,
    height = 14,
    tileWidth = 16,
    tileHeight = 16,
    defaultSpawn = { x = 160, y = 112, apex = 0 },
    groundBlock = "sod",
    blocks = {},
    terrain = {},
    layers = {
        ground = {},
        overhead = {},
    },
    stickers = {},
    spawns = {
        husks = {},
        souls = {},
        warps = {},
        barriers = {},
    },
}
