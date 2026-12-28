-- Milestone 2 custom tilemap test map:
-- Main grassy plateau, stacked upper terrace, floating stone block, 8px half-step stairs,
-- 1-wide clay pillar, ground + elevated stickers, and elevated + ground husks.
return {
    version = 1,
    width = 24,
    height = 16,
    tileWidth = 16,
    tileHeight = 16,
    defaultSpawn = { x = 128, y = 152, apex = 0 },
    groundBlock = "sod",
    blocks = {
        -- Main grassy plateau: cols 6..11 (x=80..176), rows 5..8 (y=64..128), height 4 steps (32px)
        { x = 6, y = 5, xSpan = 6, ySpan = 4, zSpan = 4, type = "sod" },
        -- Stacked dark-grass terrace on top of main plateau: cols 8..9, rows 5..6, height 4..6 (48px)
        { x = 8, y = 5, xSpan = 2, ySpan = 2, z = 4, zSpan = 2, type = "sod", variant = 2 },
        -- Connected 8px half-step clay stairs ascending north onto main plateau: cols 10..11, rows 11..9
        { x = 10, y = 9, xSpan = 2, ySpan = 1, zSpan = 3, type = "clay" },
        { x = 10, y = 10, xSpan = 2, ySpan = 1, zSpan = 2, type = "clay" },
        { x = 10, y = 11, xSpan = 2, ySpan = 1, zSpan = 1, type = "clay" },
        -- Floating stone platform (air underneath): cols 15..18, rows 5..6, height 3..4 (24..32px)
        { x = 15, y = 5, xSpan = 4, ySpan = 2, z = 3, zSpan = 1, type = "stone" },
        -- 8px half-step clay stairs ascending west-to-east: cols 15..18, rows 10..11
        { x = 15, y = 10, ySpan = 2, zSpan = 1, type = "clay" },
        { x = 16, y = 10, ySpan = 2, zSpan = 2, type = "clay" },
        { x = 17, y = 10, ySpan = 2, zSpan = 3, type = "clay" },
        { x = 18, y = 10, ySpan = 2, zSpan = 4, type = "clay" },
        -- 1-wide clay pillar (tests 1-wide cap/wall strips & odd 24px drop): col 3, rows 8..9
        { x = 3, y = 8, ySpan = 2, zSpan = 3, type = "clay" },
        -- 1-row-tall grassy ledge (tests 1-row top outline): cols 6..9, row 13, height 2 (16px)
        { x = 6, y = 13, xSpan = 4, ySpan = 1, zSpan = 2, type = "sod" },
        -- Overhanging stone cap (3 rows tall) sitting flush on a shorter 2-row clay base:
        -- clay base occupies cols 20..22, rows 4..5, z=0..3; stone overhangs south to row 6, z=3..5
        { x = 20, y = 4, xSpan = 3, ySpan = 2, zSpan = 3, type = "clay" },
        { x = 20, y = 4, xSpan = 3, ySpan = 3, z = 3, zSpan = 2, type = "stone" },
    },
    layers = {
        ground = {},
        overhead = {},
    },
    stickers = {
        -- Ground-level transparent decals
        { uid = "test-plateau_sticker_1", sprite = "flowers", x = 60, y = 148, apex = 0 },
        { uid = "test-plateau_sticker_2", sprite = "pebbles", x = 116, y = 148, apex = 0 },
        { uid = "test-plateau_sticker_3", sprite = "tuft1", x = 196, y = 156, apex = 0 },
        { uid = "test-plateau_sticker_4", sprite = "clover", x = 216, y = 112, apex = 0 },
        { uid = "test-plateau_sticker_5", sprite = "twigs", x = 256, y = 108, apex = 0 },
        -- Elevated stickers on top of the main plateau (apex 4)
        { uid = "test-plateau_sticker_6", sprite = "flowers", x = 96, y = 84, apex = 4 },
        { uid = "test-plateau_sticker_7", sprite = "tuft3", x = 158, y = 114, apex = 4 },
    },
    spawns = {
        husks = {
            { id = "pointChest", uid = "test-plateau_husk_1", x = 104, y = 112, apex = 4 },
            { id = "pointPottedPlant", uid = "test-plateau_husk_2", x = 64, y = 128, apex = 0 },
        },
        souls = {},
        warps = {},
        barriers = {},
    },
    uidCounters = { husk = 2, sticker = 7 },
}
