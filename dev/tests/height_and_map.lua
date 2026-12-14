---@param t TestHarness
return function(t)
    t.test("A jump clears two steps at every frame rate, never three", function()
        for _, hz in ipairs({ 15, 20, 30, 60, 120 }) do
            local actor = {
                z = 0,
                elevation = 0,
                isRemoved = function()
                    return false
                end,
            }
            Height.jump(actor)
            local peak = 0
            for _ = 1, hz do
                Height.updateVertical(actor, 1 / hz)
                peak = math.max(peak, actor.z)
            end
            t.near(peak, 21.6, 0.3, "jump peak at " .. hz .. " Hz")
            t.eq(actor.z, 0, "landed")
        end
    end)

    t.test("Height.boostJump adds two steps whether rising or falling and ignores grounded actors", function()
        local function makeActor()
            return {
                z = 0,
                elevation = 0,
                isRemoved = function()
                    return false
                end,
            }
        end

        t.eq(Height.boostJump(makeActor(), 2 * TILE_Z), false, "grounded actor cannot boost")

        for _, hz in ipairs({ 15, 30, 60, 120 }) do
            local dt, flightFrames = 1 / hz, 0.6 * hz
            for _, pressFrame in ipairs({ 1, flightFrames - 1 }) do
                local actor = makeActor()
                Height.jump(actor)
                for _ = 1, pressFrame do
                    Height.updateVertical(actor, dt)
                end
                local z = actor.z
                t.ok(Height.boostJump(actor, 2 * TILE_Z), "boost succeeds while airborne")
                t.eq(actor.z, z, "boost changes velocity without snapping z")
                t.ok(actor.vz > 0, "boost redirects upward")

                local peak = actor.z
                for _ = 1, hz do
                    Height.updateVertical(actor, dt)
                    peak = math.max(peak, actor.z)
                end
                t.near(peak, 21.6 + 2 * TILE_Z, 0.3, "boosted peak at " .. hz .. " Hz")
                t.eq(actor.isAirborne, false, "landed")
            end
        end
    end)

    t.test("Map properties round trip through compact and multiline Lua records", function()
        for _, value in ipairs({ "camp", string.rep("camp", 30) }) do
            local map = MapData.new({
                version = 1,
                width = 2,
                height = 1,
                properties = {
                    ["music-id"] = value,
                    ["end"] = true,
                },
            })
            local raw = assert(loadstring(map:serialize()))()
            t.eq(raw.properties["music-id"], value)
            t.eq(raw.properties["end"], true)
        end
    end)

    local function navigation(map, decks)
        local nav = NavGraph.new()
        local query = MapQuery.new(map, MapCompiler.compile(map), decks)
        nav:bind(query, {})
        return nav, query
    end

    t.test("A plateau leads onto the bridge, never through it", function()
        local map = MapData.new({
            version = 1,
            width = 4,
            height = 2,
            blocks = { { type = "clay", x = 1, y = 1, ySpan = 2, zSpan = 4 } },
        })
        local deck = {
            left = 16,
            right = 64,
            top = 0,
            bottom = 32,
            elevation = 32,
            underside = 28,
            thickness = 4,
            surfaceOnly = true,
        }
        local nav = navigation(map, { deck })
        t.ok(nav:findPath(8, 8, 32, 24, 8, 32) ~= nil, "can walk onto deck")
        t.eq(nav:findPath(8, 8, 32, 24, 8, 0), nil, "cannot drop through deck")
        t.ok(nav:isWalkableLine(24, 8, 0, 56, 8, 0), "can still walk underneath")
    end)

    t.test("A* accepts a step within its actual cost budget", function()
        local nav = navigation(
            MapData.new({ version = 1, width = 2, height = 1, blocks = { { type = "clay", x = 2, y = 1, zSpan = 1 } } })
        )
        local path, cost = nav:findPath(8, 8, 0, 24, 8, 8, { maxCost = 19 })
        t.ok(path and cost <= 19, "18.4px step fits")
        t.eq(nav:findPath(8, 8, 0, 24, 8, 8, { maxCost = 18 }), nil, "18.4px step exceeds budget")
    end)

    t.test("Explicit tent floor tiles support paths while empty cells stay void", function()
        local nav, query = navigation(MapData.load("map-tent"))
        t.eq(query:surfaceAtPoint(8, 8, 0), nil)
        t.eq(query:surfaceAtPoint(120, 168, 0), 0)
        t.ok(nav:isWalkableLine(120, 168, 0, 136, 168, 0), "tent floor is connected")
    end)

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

    t.test("MapQuery:pickSurfaceAt picks bridge platform decks above lower ground", function()
        local map = MapData.new({
            version = 1,
            width = 10,
            height = 10,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {},
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-bridge-pick")

        local compiled = MapCompiler.compile(map)
        local bridge = {
            left = 48,
            right = 96,
            top = 64,
            bottom = 96,
            elevation = 32,
            underside = 28,
            thickness = 4,
            surfaceOnly = true,
            owner = nil,
        }
        local query = MapQuery.new(map, compiled, { bridge })

        -- Ground (72, 80) at elevation 32 projects to visual (72, 48)
        local hitBridge = query:pickSurfaceAt(72, 48)
        t.ok(hitBridge ~= nil, "bridge surface pick succeeds")
        t.eq(hitBridge.apex, 4, "picked bridge has apex 4 (32px)")
        t.eq(hitBridge.platform, bridge, "picked hit identifies bridge platform")

        -- Below the bridge deck at visual (72, 92) -> ground (72, 92) at apex 0
        local hitGround = query:pickSurfaceAt(72, 92)
        t.ok(hitGround ~= nil, "ground surface pick succeeds")
        t.eq(hitGround.apex, 0, "ground outside projected bridge returns apex 0")
        t.eq(hitGround.platform, nil, "ground hit has no platform")
    end)
end
