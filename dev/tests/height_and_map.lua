---@param t TestHarness
return function(t)
    t.test("Height.blockCollidesVessel enforces z-range separation and STEP_UP clearance", function()
        local block = { base = 0, top = 16 }
        local lowStepBlock = { base = 0, top = STEP_UP }
        local groundVessel = { elevation = 0, z = 0, zHeight = 16 }
        local highVessel = { elevation = 16, z = 0, zHeight = 16 }
        local jumpingClear = { elevation = 0, z = 16, zHeight = 16 }
        local airborneLow = { elevation = 0, z = 1, zHeight = 16 }

        t.eq(Height.blockCollidesVessel(block, groundVessel), true, "ground vessel collides with 0..16 block")
        t.eq(Height.blockCollidesVessel(block, highVessel), false, "vessel standing at elevation=16 clears 0..16 block")
        t.eq(Height.blockCollidesVessel(block, jumpingClear), false, "vessel jumping at z=16 clears 0..16 block")
        t.eq(
            Height.blockCollidesVessel(lowStepBlock, groundVessel),
            false,
            "grounded vessel auto-climbs block of height STEP_UP"
        )
        t.eq(
            Height.blockCollidesVessel(lowStepBlock, airborneLow),
            true,
            "airborne vessel at z=1 gets no grounded STEP_UP bonus against STEP_UP block"
        )
    end)

    t.test("MapCompiler + MapQuery compute elevated block surfaces accurately", function()
        local map = MapData.new({
            version = 1,
            width = 8,
            height = 8,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- cols 3..4 (world x=32..64), rows 3..4 (world y=32..64), height 2 steps (16px)
                { x = 3, y = 3, xSpan = 2, ySpan = 2, zSpan = 2, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-synthetic")

        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)

        local elevInside = query:surfaceAtPoint(48, 48, 16)
        t.eq(elevInside, 16, "surface inside 2-step block is 16px")

        local elevOutside = query:surfaceAtPoint(16, 16, 0)
        t.eq(elevOutside, 0, "surface outside block is 0px")
    end)

    t.test("NavGraph finds a path around an impassable cliff block", function()
        local map = MapData.new({
            version = 1,
            width = 8,
            height = 8,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- Tall cliff wall across row 4 (cols 1..5), leaving cols 6..8 open
                { x = 1, y = 4, xSpan = 5, ySpan = 1, zSpan = 4, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-nav")

        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)
        local nav = NavGraph.new()
        nav:bind(query, {})

        local path = nav:findPath(40, 24, 0, 40, 104, 0)
        t.ok(path and #path >= 2, "NavGraph routes around cliff wall")
    end)
end
