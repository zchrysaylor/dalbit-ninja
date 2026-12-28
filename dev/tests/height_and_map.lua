local DepthSorter = require("src.tilemap.render.DepthSorter")
local drawLayers = require("src.tilemap.drawLayers")
local tileRules = require("src.tilemap.tileRules")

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
            t.near(peak, Height.JUMP_PEAK, 0.3, "jump peak at " .. hz .. " Hz")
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

    t.test("Runtime Husks block and free nav nodes without rebuilding the graph", function()
        local realm = Realm.new()
        realm:replaceMapData(MapData.new({ version = 1, width = 6, height = 1, groundBlock = "sod" }, "nav-runtime"))
        local nav = realm.navGraph
        local function reachable(goalX)
            local path = nav:findPath(8, 8, 0, goalX, 8, 0)
            t.eq(nav:isWalkableLine(8, 8, 0, goalX, 8, 0), path ~= nil, "line and path agree")
            return path ~= nil
        end
        t.ok(reachable(88), "open corridor")
        local builds = nav.buildCount

        local crate = assert(HuskSpawner.spawn(realm.physics, { id = "pointChest", x = 40, y = 13 }))
        realm:addHusk(crate)
        t.eq(reachable(88), false, "spawned crate closes the corridor")
        t.eq(reachable(56), false, "crate covers its own cell")

        crate:setPosition(56, 8)
        t.ok(reachable(40) and not reachable(88), "crate moved one cell over")

        crate.collider:ignore()
        t.ok(reachable(88), "toggled off")
        crate.collider:unignore()
        t.eq(reachable(88), false, "toggled on")

        local body = crate.collider.body
        body:setType("dynamic")
        t.eq(reachable(88), false, "resting dynamic crate blocks")
        body:setLinearVelocity(30, 0)
        t.ok(reachable(88), "sliding crate does not")
        body:setLinearVelocity(0, 0)

        t.eq(nav:isWalkableLine(8, 8, 0, 88, 8, 0, { obstacleToken = 1 }), false, "refreshed for token 1")
        crate:markForRemoval()
        realm:flushRemovedHusks()
        t.ok(nav:isWalkableLine(8, 8, 0, 88, 8, 0, { obstacleToken = 1 }), "removal frees nodes within the same tick")
        t.ok(reachable(88), "broken crate reopens the corridor")
        t.eq(#realm.husks, 0, "broken crate is dropped")
        t.eq(crate.destroyed, true, "broken crate body is destroyed")
        t.eq(nav.buildCount, builds, "graph was never rebuilt")
        realm:destroy()
    end)

    t.test("Every solid fixture of a Husk blocks, and the gap between them stays open", function()
        local realm = Realm.new()
        realm:replaceMapData(MapData.new({ version = 1, width = 7, height = 5, groundBlock = "sod" }, "nav-tent"))
        realm:addHusk(assert(HuskSpawner.spawn(realm.physics, { id = "pointTent", x = 56, y = 64 })))
        local nav = realm.navGraph
        nav:syncObstacles()
        local function blocked(col, row)
            return nav.blocked[nav.nodesByCell[row][col][0]] == true
        end
        t.ok(blocked(3, 3) and blocked(4, 3) and blocked(5, 3), "back wall")
        t.ok(blocked(3, 4) and blocked(5, 4), "doorway posts")
        t.eq(blocked(4, 4), false, "doorway")
        realm:destroy()
    end)

    t.test("Realm refreshes decks and navigation when a bridge appears or breaks", function()
        local realm = Realm.new()
        realm:replaceMapData(MapData.new({
            version = 1,
            width = 5,
            height = 2,
            groundBlock = "sod",
            blocks = {
                { type = "clay", x = 1, y = 1, ySpan = 2, zSpan = 4 },
                { type = "clay", x = 5, y = 1, ySpan = 2, zSpan = 4 },
            },
        }, "nav-bridge"))
        local nav = realm.navGraph
        t.eq(nav:findPath(8, 8, 32, 72, 8, 32), nil, "gap without a bridge")

        local bridge = assert(HuskSpawner.spawn(realm.physics, { id = "pointWoodBridgeH", x = 40, y = 32, apex = 4 }))
        realm:addHusk(bridge)
        t.eq(#realm.mapQuery:getPlatforms(), 1, "deck is registered")
        t.ok(nav:findPath(8, 8, 32, 72, 8, 32) ~= nil, "bridge spans the gap")

        bridge:markForRemoval()
        realm:flushRemovedHusks()
        t.eq(#realm.mapQuery:getPlatforms(), 0, "deck is gone")
        t.eq(nav:findPath(8, 8, 32, 72, 8, 32), nil, "gap reopened")
        realm:destroy()
    end)

    t.test("isWalkableLine climbs one stair but not a jump-only top", function()
        local stairs = navigation(
            MapData.new({ version = 1, width = 3, height = 1, blocks = { { type = "clay", x = 3, y = 1, zSpan = 1 } } })
        )
        t.ok(stairs:isWalkableLine(8, 8, 0, 40, 8, 8, { radius = 4 }), "up")
        t.ok(stairs:isWalkableLine(40, 8, 8, 8, 8, 0, { radius = 4 }), "down")
        t.eq(
            stairs:isWalkableLine(8, 8, 0, 40, 8, 8, { radius = 4, maxStep = 0 }),
            false,
            "maxStep 0 keeps the line flat"
        )

        local top = { left = 32, right = 48, top = 0, bottom = 16, elevation = 8, underside = 0, thickness = 8 }
        top.noStepUp, top.isSolidTop = true, true
        local ledge = navigation(MapData.new({ version = 1, width = 3, height = 1 }), { top })
        t.eq(ledge:isWalkableLine(8, 8, 0, 40, 8, 8), false, "must be jumped onto")
    end)

    -- 5x5 floor with a cliff on the middle cell.
    local function pillarMap()
        return navigation(MapData.new({
            version = 1,
            width = 5,
            height = 5,
            blocks = { { type = "clay", x = 3, y = 3, zSpan = 4 } },
        }))
    end

    t.test("isWalkableLine keeps an actor's full width off corners", function()
        local nav = pillarMap()
        -- The center ray passes 2px above the pillar's top edge (y = 32).
        t.ok(nav:isWalkableLine(8, 30, 0, 72, 30, 0), "center ray clears the pillar")
        t.eq(nav:isWalkableLine(8, 30, 0, 72, 30, 0, { radius = 5 }), false, "side ray hits the pillar")
        t.ok(nav:isWalkableLine(8, 24, 0, 72, 24, 0, { radius = 5 }), "clear with room to spare")
    end)

    t.test("findPath pulls same-height waypoints tight but keeps stairs", function()
        local open = navigation(MapData.new({ version = 1, width = 8, height = 8 }))
        local path = assert(open:findPath(8, 8, 0, 120, 56, 0, { radius = 5 }))
        t.eq(#path, 1, "open floor needs no intermediate waypoints")
        t.ok(path[1].x == 120 and path[1].y == 56, "ends on the exact goal")

        local detour = assert(pillarMap():findPath(8, 40, 0, 72, 40, 0, { radius = 5 }))
        t.ok(#detour >= 2 and #detour < 4, "detour keeps only its corners")

        local stairs = navigation(MapData.new({
            version = 1,
            width = 3,
            height = 1,
            blocks = { { type = "clay", x = 2, y = 1, zSpan = 1 }, { type = "clay", x = 3, y = 1, zSpan = 2 } },
        }))
        t.eq(#assert(stairs:findPath(8, 8, 0, 40, 8, 16)), 2, "each step keeps its waypoint")
    end)

    t.test("allowPartial leads to the closest reachable node", function()
        local nav = pillarMap()
        t.eq(nav:findPath(8, 40, 0, 40, 40, 32), nil, "ledge is unreachable by default")

        local path, _, isPartial = nav:findPath(8, 40, 0, 40, 40, 32, { allowPartial = true })
        t.eq(isPartial, true)
        local last = assert(path)[#path]
        t.near(math.abs(last.x - 40) + math.abs(last.y - 40), 16, 0.01, "stops beside the ledge")

        local waiting = nav:findPath(last.x, last.y, 0, 40, 40, 32, { allowPartial = true })
        t.eq(#assert(waiting), 0, "nothing left to walk once there")

        local _, _, reached = nav:findPath(8, 40, 0, 72, 40, 0, { allowPartial = true })
        t.eq(reached, false, "reachable goals are never partial")
    end)

    t.test("blockedNodes reroutes around stuck nodes but never the start or goal", function()
        local nav = navigation(MapData.new({ version = 1, width = 3, height = 3 }))
        nav:ensureBuilt()
        local function id(col, row)
            return nav.nodesByCell[row][col][0].id
        end
        local blocked = { [id(1, 2)] = true, [id(2, 2)] = true, [id(3, 2)] = true }
        t.eq(nav:isWalkableLine(8, 24, 0, 40, 24, 0, { blockedNodes = blocked }), false, "line crosses the stuck node")
        local path = assert(nav:findPath(8, 24, 0, 40, 24, 0, { blockedNodes = blocked }))
        t.ok(#path >= 2, "detours")
        for i = 1, #path - 1 do
            t.ok(path[i].row ~= 2, "stays off the stuck row")
        end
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

    t.test("Cliff caps compose all 47 shapes from the base tiles and corner cuts", function()
        for _, material in ipairs(TileAtlas.listMaterials()) do
            local set = TileAtlas.getTileset(TileAtlas.getMaterial(material.type, material.variant).capTileset)
            local slots = {}
            -- Eight surrounding cells give 256 layouts. Diagonals only matter
            -- between connected sides, leaving 47 distinct silhouettes.
            for mask = 0, 255 do
                local function filled(i)
                    return math.floor(mask / 2 ^ i) % 2 == 1
                end
                local cells = {
                    { filled(0), filled(1), filled(2) },
                    { filled(3), true, filled(4) },
                    { filled(5), filled(6), filled(7) },
                }
                local id, cuts = tileRules.classifyCapTile(cells, set, 2, 2)
                local x, y = set.quads[id]:getViewport()
                local key = x .. "," .. y
                for _, corner in ipairs(cuts) do
                    local cx, cy = set.quads[corner.id]:getViewport()
                    key = key .. "/" .. cx .. "," .. cy
                end
                slots[key] = true
            end
            t.eq(#Util.sortedKeys(slots), 47, set.id)
        end
    end)

    t.test("Cliff faces back inset steps but leave flush ends and diagonals open", function()
        local map = MapData.new({
            version = 1,
            width = 8,
            height = 3,
            blocks = {
                { type = "stone", x = 2, y = 1, xSpan = 6, zSpan = 4 },
                { type = "stone", x = 1, y = 2, zSpan = 2 }, -- diagonal only
                { type = "clay", x = 4, y = 2, zSpan = 2 }, -- inset at both ends
                { type = "sod", x = 7, y = 2, ySpan = 2, zSpan = 3 }, -- flush on the east
            },
        })
        local seams = {}
        for _, tile in ipairs(MapCompiler.compile(map).elevatedTiles) do
            if tile.tileId == "wallInset" then
                t.eq(tile.tileset, "wall.stone", "the higher wall supplies the backing")
                seams[tile.x] = (seams[tile.x] or 0) + 1
            end
        end
        t.eq(#Util.sortedKeys(seams), 3)
        t.eq(seams[48], 1, "west clay corner")
        t.eq(seams[56], 1, "east clay corner")
        t.eq(seams[96], 1, "west grass corner backed while flush east edge stays open")
    end)

    t.test("joinWalls keeps continuous cliff sides next to inset steps", function()
        local map = MapData.new({
            version = 1,
            width = 5,
            height = 2,
            blocks = {
                { type = "stone", x = 1, y = 1, xSpan = 5, zSpan = 4 },
                { type = "sod", x = 2, y = 2, xSpan = 3, zSpan = 2 },
            },
        })
        local byCol = {}
        for _, tile in ipairs(MapCompiler.compile(map).elevatedTiles) do
            if tile.layer == "side" and tile.tileset == "wall.stone" and tile.y == 0 then
                byCol[tile.x / 16 + 1] = tile.tileId
            end
        end
        t.eq(byCol[1], "wallBW", "west stone face continues cleanly into the occluded wall")
        t.eq(byCol[5], "wallBE", "east stone face continues cleanly into the occluded wall")
    end)

    t.test("Grass tucks 4px behind its front fringe at both full and half step heights", function()
        for z = 1, 4 do
            for _, span in ipairs({ 1, 3 }) do
                local map = MapData.new({
                    version = 1,
                    width = span,
                    height = 1,
                    blocks = { { type = "sod", x = 1, y = 1, xSpan = span, zSpan = z } },
                })
                local topByCol = {}
                for _, tile in ipairs(MapCompiler.compile(map).elevatedTiles) do
                    if tile.layer == "side" then
                        local quad = TileAtlas.getQuad(tile.tileset, tile.tileId)
                        local _, _, _, h = quad:getViewport()
                        t.eq(h, tile.height)
                        local col = tile.x / 16 + 1
                        topByCol[col] = math.min(topByCol[col] or 16, tile.y)
                    end
                end
                for col = 1, span do
                    t.eq(topByCol[col], 12 - z * TILE_Z, "wall starts 4px above the bottom of the grass cap")
                end
            end
        end
    end)

    t.test("Grass inset steps back their interior top margin and U-shapes emit 8x8 topSeam corners", function()
        local stepMap = MapData.new({
            version = 1,
            width = 5,
            height = 2,
            blocks = {
                { type = "stone", x = 1, y = 1, xSpan = 5, zSpan = 4 },
                { type = "sod", x = 2, y = 2, xSpan = 3, zSpan = 2 },
            },
        })
        local midInsets = {}
        for _, tile in ipairs(MapCompiler.compile(stepMap).elevatedTiles) do
            if tile.tileId == "wallInset" and tile.x >= 32 and tile.x < 48 then
                t.eq(tile.tileset, "wall.stone")
                t.eq(tile.width, 8)
                t.eq(tile.height, 8)
                midInsets[tile.x] = tile.y
            end
        end
        t.eq(midInsets[32], 0, "middle grass step backs west top half")
        t.eq(midInsets[40], 0, "middle grass step backs east top half")

        local uMap = MapData.new({
            version = 1,
            width = 4,
            height = 3,
            blocks = {
                { type = "sod", x = 1, y = 1, xSpan = 1, ySpan = 3, zSpan = 2 },
                { type = "sod", x = 2, y = 3, xSpan = 2, ySpan = 1, zSpan = 2 },
                { type = "sod", x = 4, y = 1, xSpan = 1, ySpan = 3, zSpan = 2 },
            },
        })
        local turns = {}
        for _, tile in ipairs(MapCompiler.compile(uMap).elevatedTiles) do
            if tile.layer == "topSeam" then
                t.eq(tile.width, 8)
                t.eq(tile.height, 8)
                turns[tile.tileId] = { x = tile.x, y = tile.y }
            end
        end
        t.ok(turns.turnNE ~= nil, "U-shape left corner emits turnNE")
        t.eq(turns.turnNE.x, 8)
        t.eq(turns.turnNE.y, 16)
        t.ok(turns.turnNW ~= nil, "U-shape right corner emits turnNW")
        t.eq(turns.turnNW.x, 48)
        t.eq(turns.turnNW.y, 16)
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

    t.test("Height.jump(vessel, true) relaunches from the current height and timeToLand matches the arc", function()
        local DT = 1 / 60
        local actor = {
            z = 0,
            elevation = 0,
            isRemoved = function()
                return false
            end,
        }
        t.eq(Height.timeToLand(actor), 0, "grounded")
        t.ok(Height.jump(actor), "grounded jump")
        for _ = 1, 25 do
            Height.updateVertical(actor, DT)
        end
        t.near(Height.timeToLand(actor), 0.6 - 25 * DT, 1e-6, "after 25 frames")

        local z, vz = actor.z, actor.vz
        t.ok(not Height.jump(actor) and actor.vz == vz, "airborne jump is refused by default")
        t.ok(Height.jump(actor, true), "jump from air")
        t.ok(actor.z == z and actor.vz == Height.JUMP_VELOCITY and actor.isAirborne, "launched in place")

        local expected, elapsed = Height.timeToLand(actor), 0
        while actor.isAirborne do
            Height.updateVertical(actor, DT)
            elapsed = elapsed + DT
        end
        t.ok(elapsed >= expected - 1e-6 and elapsed - expected < DT, "lands when predicted")
    end)

    t.test("Npc:syncNavRevision clears cached path and navBlocked on invalidate and blocked nodes expire", function()
        local realm = Realm.new()
        t.defer(function()
            realm:destroy()
        end)
        realm:replaceMapData(MapData.new({ version = 1, width = 4, height = 4, groundBlock = "sod" }, "nav-npc"))
        local npc = assert(SoulSpawner.spawn(realm:getSoulSpawnContext(), { id = "pointCamoRed", x = 24, y = 24 }))
        ---@cast npc Npc
        realm.souls = { npc }
        npc.navGraph = realm.navGraph
        npc.ai.navRevision = realm.navGraph.revision
        npc.ai.navPath = { { x = 40, y = 24, elevation = 0, apex = 0, col = 3, row = 2 } }
        npc.ai.navBlocked = { [1] = 2.0 }
        npc.ai.navClock = 1.0

        t.ok(npc:getBlockedNavNodes() ~= nil, "unexpired blocked node is active")
        npc.ai.navClock = 2.0
        t.eq(npc:getBlockedNavNodes(), nil, "blocked node expires at TTL")
        t.eq(npc.ai.navBlocked, nil, "expired blocked table is cleared")

        npc.ai.navPath = { { x = 40, y = 24, elevation = 0, apex = 0, col = 3, row = 2 } }
        npc.ai.navBlocked = { [2] = 10.0 }
        realm.navGraph:invalidate()
        npc:syncNavRevision()
        t.eq(npc.ai.navPath, nil, "invalidate clears cached navPath")
        t.eq(npc.ai.navBlocked, nil, "invalidate clears ai.navBlocked")
        t.eq(npc.ai.navRevision, realm.navGraph.revision, "sync updates navRevision")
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

    t.test("walkableTop platforms require jumping (no auto-climb) and cast no underside ceiling", function()
        local map = MapData.new({
            version = 1,
            width = 6,
            height = 6,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {},
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-walkable-top")

        local compiled = MapCompiler.compile(map)
        local lowBox = {
            left = 32,
            right = 58,
            top = 32,
            bottom = 46,
            elevation = STEP_UP, -- even at STEP_UP height, noStepUp must NOT auto-climb
            underside = 0,
            thickness = STEP_UP,
            surfaceOnly = true,
            noStepUp = true,
            isSolidTop = true,
            owner = nil,
        }
        local query = MapQuery.new(map, compiled, { lowBox })

        -- Grounded actor (curZ = 0, maxZ = STEP_UP) must NOT auto-climb onto lowBox.
        local groundElev, _, groundPlat = query:surfaceAtPoint(45, 39, STEP_UP, 0)
        t.eq(groundElev, 0, "grounded actor does not auto-climb onto walkableTop prop")
        t.eq(groundPlat, nil, "no walkableTop platform returned while below top")

        -- Airborne actor at or above elevation lands on lowBox.
        local airElev, _, airPlat = query:surfaceAtPoint(45, 39, STEP_UP + STEP_UP, STEP_UP)
        t.eq(airElev, STEP_UP, "actor at/above top height stands on walkableTop prop")
        t.eq(airPlat, lowBox, "walkableTop platform record is returned")

        -- Solid-top props do not act as overhead ceilings.
        local ceiling, inside = query:ceilingAt(45, 39, 0)
        t.eq(ceiling, math.huge, "isSolidTop prop casts no overhead ceiling")
        t.eq(inside, false, "isSolidTop prop does not flag inside-ceiling")
    end)

    t.test("Height.hasLineOfSight clears low static Husks and blocks at matching height", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local chest = HuskRegistry.pointChest.spawn({ physics = physics }, { id = "pointChest", x = 80, y = 80 })

        t.eq(
            Height.hasLineOfSight(world, 40, chest.y, 120, chest.y, { sightZ = 6 }),
            false,
            "sight ray at z=6 is blocked by 12px chest"
        )
        t.eq(
            Height.hasLineOfSight(world, 40, chest.y, 120, chest.y, { sightZ = 16 }),
            true,
            "sight ray at z=16 clears 12px chest"
        )

        chest:destroy()
        world:destroy()
    end)

    t.test("soul-ignored static colliders never obstruct line of sight or projectiles", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local wall = physics:collider(80, 80, { width = 8, height = 40, bodyType = "static" })
        t.eq(Height.hasLineOfSight(world, 40, 80, 120, 80), false, "untagged static wall blocks sight")
        t.eq(Height.staticColliderBlocksAtZ(wall, 0), true, "untagged static wall blocks projectiles")

        for _, tag in ipairs({ "effect", "ignore", "ghost", "warp" }) do
            wall:addTags(tag)
            t.eq(Height.hasLineOfSight(world, 40, 80, 120, 80), true, tag .. " wall clears sight")
            t.eq(Height.staticColliderBlocksAtZ(wall, 0), false, tag .. " wall clears projectiles")
            wall:removeTags(tag)
        end
        world:destroy()
    end)

    t.test("Top-bounce rebounds airborne actors off bounceable props and ignores non-bounceable props", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local ctx = { physics = physics }

        local chest = HuskRegistry.pointChest.spawn(ctx, { id = "pointChest", x = 100, y = 100 })
        local bounced = 0
        local actor = Husk.new({
            x = 100,
            y = 100 - chest.colliderHeight / 2,
            width = 12,
            height = 12,
            colliderWidth = 10,
            colliderHeight = 8,
            bodyType = "dynamic",
            bounceable = false,
            spriteSheet = chest.spriteSheet,
            physics = physics,
            zHeight = 14,
        })
        actor.onPropBounce = function()
            bounced = bounced + 1
        end

        -- Descend across chest top (zHeight = 12): prevWorldZ = 13 -> curWorldZ = 11.
        actor.elevation = 0
        actor.z = 13
        actor.vz = -120
        actor.isAirborne = true
        Height.updateVertical(actor, 1 / 60)
        physics:update(1 / 60)

        t.eq(bounced, 1, "descending onto bounceable chest triggers onPropBounce once")
        t.ok(actor.vz > 100, "top-bounce sets upward rebound velocity")
        t.eq(actor.isAirborne, true, "rebounded actor remains airborne")
        t.eq(
            physics:isPairIgnored(actor.collider, chest.collider),
            true,
            "actor/prop pair is temporarily ignored after bounce"
        )

        -- Advance timers past ignore duration so collision re-enables cleanly.
        physics:update(0.3)
        t.eq(physics:isPairIgnored(actor.collider, chest.collider), false, "temporary ignore expires after duration")

        -- Non-bounceable prop (roastingSpit, zHeight = 16) must not bounce.
        local spit = HuskRegistry.pointRoastingSpit.spawn(ctx, { id = "pointRoastingSpit", x = 200, y = 100 })
        actor.collider.body:setPosition(200, 100 - spit.colliderHeight / 2)
        actor:syncPosition()
        actor.elevation = 0
        actor.z = 17
        actor.vz = -120
        actor.isAirborne = true
        Height.updateVertical(actor, 1 / 60)
        physics:update(1 / 60)

        t.eq(bounced, 1, "non-bounceable roastingSpit does not trigger top-bounce")

        physics:clearTemporaryIgnores()
        actor:destroy()
        chest:destroy()
        spit:destroy()
        world:destroy()
    end)

    t.test("DepthSorter keeps groundEffect decals under actors and over own shadows", function()
        local p = drawLayers.PRIORITY
        local map = MapData.new({
            version = 1,
            width = 6,
            height = 6,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {
                { x = 2, y = 2, xSpan = 3, ySpan = 3, zSpan = 2, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-ground-effect-sort")
        local compiled = MapCompiler.compile(map)
        local sorter = DepthSorter.new()
        sorter:buildStatic(compiled)

        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local ctx = { physics = physics }

        local function indexOf(merged, vessel, kind)
            for i = 1, #merged do
                if merged[i].vessel == vessel and merged[i].kind == kind then
                    return i
                end
            end
            return nil
        end

        -- 1. Flat ground: decal draws after its own clamped shadow and before an actor standing north of it.
        local pit = HuskRegistry.pointCampfirePit.spawn(ctx, { id = "pointCampfirePit", x = 24, y = 84 })
        local actor = HuskRegistry.pointPottedPlant.spawn(ctx, { id = "pointPottedPlant", x = 24, y = 78 })
        sorter:beginDynamicFrame()
        sorter:addVessel(pit, p.HUSK)
        sorter:addVessel(actor, p.VESSEL)
        local flatMerged = sorter:mergePools()
        t.ok(
            indexOf(flatMerged, pit, "shadow") < indexOf(flatMerged, pit, "vessel"),
            "flat groundEffect own shadow draws before decal"
        )
        t.ok(
            indexOf(flatMerged, pit, "vessel") < indexOf(flatMerged, actor, "shadow"),
            "flat groundEffect decal draws before actor shadow"
        )
        t.ok(
            indexOf(flatMerged, pit, "vessel") < indexOf(flatMerged, actor, "vessel"),
            "flat groundEffect decal draws before actor north of it"
        )

        -- 2. Raised plateau: decal draws after plateau cap & own shadow, and before an actor on the same cluster.
        local clusterId = compiled.clusters[1].id
        pit.x, pit.y, pit.elevation, pit.supportId = 48, 48, 16, clusterId
        actor.x, actor.y, actor.elevation, actor.supportId = 48, 44, 16, clusterId
        sorter:beginDynamicFrame()
        sorter:addVessel(pit, p.HUSK)
        sorter:addVessel(actor, p.VESSEL)
        local raisedMerged = sorter:mergePools()
        t.ok(
            indexOf(raisedMerged, pit, "shadow") < indexOf(raisedMerged, pit, "vessel"),
            "raised groundEffect own shadow draws before decal"
        )
        t.ok(
            indexOf(raisedMerged, pit, "vessel") < indexOf(raisedMerged, actor, "shadow"),
            "raised groundEffect decal draws before actor shadow on same plateau"
        )
        t.ok(
            indexOf(raisedMerged, pit, "vessel") < indexOf(raisedMerged, actor, "vessel"),
            "raised groundEffect decal draws before actor north of it on same plateau"
        )

        pit:destroy()
        actor:destroy()
        world:destroy()
    end)
end
