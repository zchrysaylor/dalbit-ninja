local terrainFields = require("src.tilemap.terrainFields")

---@param shapes TerrainFieldShape[]
---@param x number
---@param y number
---@return TerrainFieldQueryResult
local function queryShapes(shapes, x, y)
    local store = terrainFields.newStore()
    for i = 1, #shapes do
        local shape = Util.shallowCopy(shapes[i])
        shape.id = shape.id or "water"
        shape.elevation = shape.elevation or 0
        store:addShape(shape)
    end
    return store:atPosition(x, y, { elevation = 0 })
end

---@param t TestHarness
return function(t)
    t.test("shapesForMask covers all 15 corner masks with receded triangles", function()
        local profile = { id = "water", recede = 4, triangleCorners = true }
        local expectedCounts = {
            [1] = 1,
            [2] = 1,
            [3] = 1,
            [4] = 1,
            [5] = 2,
            [6] = 1,
            [7] = 1,
            [8] = 1,
            [9] = 1,
            [10] = 2,
            [11] = 1,
            [12] = 1,
            [13] = 1,
            [14] = 1,
            [15] = 1,
        }
        local samples = {
            [1] = { { 14, 14, true }, { 5, 5, false } },
            [2] = { { 2, 14, true }, { 14, 2, false } },
            [3] = { { 8, 15, true }, { 8, 2, false } },
            [4] = { { 2, 2, true }, { 14, 14, false } },
            [5] = { { 14, 14, true }, { 2, 2, true }, { 8, 8, false } },
            [6] = { { 2, 8, true }, { 14, 8, false } },
            [7] = { { 14, 7, true }, { 14, 14, true }, { 15, 1, false } },
            [8] = { { 14, 2, true }, { 2, 14, false } },
            [9] = { { 14, 8, true }, { 2, 8, false } },
            [10] = { { 2, 14, true }, { 14, 2, true }, { 8, 8, false } },
            [11] = { { 5, 5, true }, { 8, 8, true }, { 1, 1, false } },
            [12] = { { 8, 2, true }, { 8, 14, false } },
            [13] = { { 7, 14, true }, { 8, 8, true }, { 1, 15, false } },
            [14] = { { 11, 11, true }, { 8, 8, true }, { 15, 15, false } },
            [15] = { { 1, 1, true }, { 15, 15, true }, { 16, 8, false } },
        }

        for mask = 1, 15 do
            local shapes = terrainFields.shapesForMask(mask, 0, 0, 16, 16, profile)
            t.eq(#shapes, expectedCounts[mask], "shape count for mask " .. mask)
            for _, sample in ipairs(samples[mask]) do
                local result = queryShapes(shapes, sample[1], sample[2])
                t.eq(result.kind == "water", sample[3], string.format("mask %d at (%g,%g)", mask, sample[1], sample[2]))
            end
        end

        local full = terrainFields.shapesForMask(15, 5, 7, 16, 16, profile)[1]
        t.eq(full.shape, "rectangle")
        t.eq(full.width, 16)
        t.eq(full.height, 16)

        local north = terrainFields.shapesForMask(12, 0, 0, 16, 16, profile)[1]
        t.eq(north.y, 0)
        t.eq(north.height, 12)
        local south = terrainFields.shapesForMask(3, 0, 0, 16, 16, profile)[1]
        t.eq(south.y, 4)
        t.eq(south.height, 12)

        local cornerRect = terrainFields.shapesForMask(1, 0, 0, 16, 16, { id = "water", recede = 4 })[1]
        t.eq(cornerRect.shape, "rectangle")
        t.eq(cornerRect.x, 4)
        t.eq(cornerRect.y, 4)
        t.eq(cornerRect.width, 12)
        t.eq(cornerRect.height, 12)
        local cornerTri = terrainFields.shapesForMask(1, 0, 0, 16, 16, profile)[1]
        t.eq(cornerTri.shape, "polygon")
        t.eq(#cornerTri.poly, 3)

        -- Point-in-polygon must be independent of CW vs CCW winding order.
        local cw = {
            shape = "polygon",
            id = "water",
            elevation = 0,
            x = 0,
            y = 0,
            poly = { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 0, y = 10 } },
        }
        local ccw = {
            shape = "polygon",
            id = "water",
            elevation = 0,
            x = 0,
            y = 0,
            poly = { { x = 0, y = 0 }, { x = 0, y = 10 }, { x = 10, y = 0 } },
        }
        t.eq(queryShapes({ cw }, 2, 2).kind, "water", "CW polygon contains interior point")
        t.eq(queryShapes({ ccw }, 2, 2).kind, "water", "CCW polygon contains interior point")
        t.eq(queryShapes({ ccw }, 8, 8).kind, "ground", "CCW polygon excludes exterior point")
    end)

    t.test("mergeShapes greedily merges same-(id, elevation) rectangles and keeps polygons", function()
        local shapes = {
            { shape = "rectangle", id = "water", elevation = 0, x = 0, y = 0, width = 8, height = 8 },
            { shape = "rectangle", id = "water", elevation = 0, x = 8, y = 0, width = 8, height = 8 },
            { shape = "rectangle", id = "water", elevation = 0, x = 0, y = 8, width = 16, height = 8 },
            { shape = "rectangle", id = "water", elevation = 8, x = 0, y = 0, width = 8, height = 8 },
            {
                shape = "polygon",
                id = "water",
                elevation = 0,
                x = 0,
                y = 0,
                poly = { { x = 0, y = 0 }, { x = 4, y = 0 }, { x = 0, y = 4 } },
            },
        }
        local merged = terrainFields.mergeShapes(shapes)
        t.eq(#merged, 3, "three merged shapes remain")
        local groundRect, raisedRect, polygon
        for _, shape in ipairs(merged) do
            if shape.shape == "polygon" then
                polygon = shape
            elseif shape.elevation == 0 then
                groundRect = shape
            else
                raisedRect = shape
            end
        end
        t.ok(
            groundRect and groundRect.width == 16 and groundRect.height == 16,
            "ground pool collapses to one 16x16 rect"
        )
        t.ok(raisedRect and raisedRect.width == 8 and raisedRect.height == 8, "different elevation stays separate")
        t.eq(#polygon.poly, 3, "convex polygon preserved")
    end)

    t.test("TerrainFieldStore spatial hash, revision counter, and cover replacement", function()
        local store = terrainFields.newStore()
        t.eq(store.cellSize, 64)
        t.eq(store.revision, 0)

        store:addShape({
            shape = "rectangle",
            id = "water",
            elevation = 0,
            x = 10,
            y = 10,
            width = 10,
            height = 10,
        })
        t.eq(store.revision, 1)
        local hit = store:atPosition(15, 15, { elevation = 0 })
        t.eq(hit.kind, "water")
        t.eq(hit.flags.water, true)
        t.eq(store:atPosition(30, 15, { elevation = 0 }).kind, "ground")
        t.eq(store:atPosition(15, 15, { elevation = 8 }).kind, "ground")

        local before = store.revision
        store:setCoverShapes({
            {
                shape = "rectangle",
                coversTerrain = true,
                elevation = 0,
                surfaceOnly = true,
                x = 10,
                y = 10,
                width = 10,
                height = 10,
            },
        })
        t.ok(store.revision > before, "setCoverShapes bumps revision")
        t.eq(store:atPosition(15, 15, { elevation = 0 }).kind, "ground", "cover suppresses same-elevation water")
        t.eq(#store.shapes, 1, "setCoverShapes preserves static shapes")

        local beforeClear = store.revision
        store:clear()
        t.ok(store.revision > beforeClear, "clear bumps revision")
        t.eq(#store.shapes, 0)
        t.eq(#store.coverShapes, 0)
        t.eq(store:atPosition(15, 15, { elevation = 0 }).kind, "ground")
    end)

    t.test("compile-time isCoveredAbove suppresses field shapes under solid blocks", function()
        local map = MapData.new({
            version = 1,
            width = 4,
            height = 2,
            groundBlock = "sod",
            blocks = {
                { type = "clay", x = 2, y = 1, zSpan = 2 },
            },
            terrain = {
                { vx = 1, vy = 1, vxSpan = 5, vySpan = 3, type = "water" },
            },
        }, "terrain-field-covered")
        local compiled = MapCompiler.compile(map)
        local store = assert(compiled.terrainFields)
        t.ok(#store.shapes > 0, "water fields compiled on uncovered cells")
        local covered = store:atPosition(24, 8, { elevation = 0 })
        t.eq(covered.kind, "ground", "cell covered by solid block has no field")
        local open = store:atPosition(40, 8, { elevation = 0 })
        t.eq(open.kind, "water", "uncovered neighbor keeps water field")
    end)

    t.test("runtime coversTerrain bridge suppresses water underneath at bridge elevation", function()
        local map = MapData.new({
            version = 1,
            width = 6,
            height = 3,
            groundBlock = "sod",
            terrain = {
                { vx = 1, vy = 1, vxSpan = 7, vySpan = 4, type = "water" },
            },
        }, "terrain-field-bridge")
        local compiled = MapCompiler.compile(map)
        local deck = {
            left = 32,
            right = 80,
            top = 0,
            bottom = 48,
            elevation = 32,
            underside = 28,
            thickness = 4,
            surfaceOnly = true,
        }
        local query = MapQuery.new(map, compiled, { deck })
        local revision = query:getTerrainFieldsRevision()

        t.eq(query:terrainFieldAt(48, 24, 0).kind, "water", "water underneath bridge at ground elevation")
        t.eq(query:terrainFieldAt(48, 24, 32).kind, "ground", "standing on bridge at bridge elevation")
        t.eq(
            query:terrainFieldAt(48, 24, 0, { maxSupportHeight = 32 }).kind,
            "ground",
            "cover elev suppresses lower water when in support reach"
        )
        t.eq(query:terrainFieldAt(88, 24, 0).kind, "water", "water outside bridge footprint remains")

        local solidDeck = {
            left = 32,
            right = 80,
            top = 0,
            bottom = 48,
            elevation = 16,
            underside = 0,
            thickness = 16,
            surfaceOnly = false,
            owner = nil,
        }
        query:setPlatforms({ solidDeck })
        t.eq(
            query:terrainFieldAt(48, 24, 0).kind,
            "ground",
            "non-surfaceOnly solid cover suppresses lower water without elevated maxSupportHeight"
        )

        query:setPlatforms({})
        t.ok(query:getTerrainFieldsRevision() > revision, "setPlatforms bumps terrain fields revision")
        t.eq(query:terrainFieldAt(48, 24, 0, { maxSupportHeight = 32 }).kind, "water", "removed bridge stops covering")
    end)

    t.test("SurfaceTracker caches by fingerprint and updates immersion, bob, and zHeight", function()
        local tracker = SurfaceProfile.newTracker()
        local calls = 0
        local revision = 1
        local mapQuery = {
            terrainFieldAt = function(_, _, _, _, _)
                calls = calls + 1
                return { kind = "water", flags = { water = true } }
            end,
            getTerrainFieldsRevision = function()
                return revision
            end,
        }
        local vessel = { x = 8, y = 8, elevation = 0, isAirborne = false, zHeight = 14, baseZHeight = 14 }

        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(calls, 1, "first update queries")
        t.eq(tracker.kind, "water")
        t.eq(tracker.profile, SurfaceProfile.PROFILES.water)
        t.eq(tracker.immersionDepth, 3)
        t.near(tracker.bobOffsetY, -0.3, 1e-4, "bob starts at negative amplitude")
        t.eq(vessel.surfaceKind, "water")
        t.eq(vessel.immersionDepth, 3)
        t.eq(vessel.zHeight, 11)
        t.eq(vessel.shadowAlphaFactor, 1)

        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(calls, 1, "same fingerprint reuses cached surface")
        t.ok(tracker.bobOffsetY ~= -0.3, "bob advances with dt while cached")

        vessel.x = 9
        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(calls, 2, "moving invalidates fingerprint")

        revision = 2
        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(calls, 3, "revision change invalidates fingerprint")

        vessel.isAirborne = true
        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(tracker.kind, "air")
        t.eq(tracker.immersionDepth, 0)
        t.eq(vessel.zHeight, 14, "jumping restores zHeight")
        t.eq(vessel.immersionBobY, 0)
        t.eq(calls, 3, "airborne surface needs no terrain query")

        -- Swapping to a new MapQuery with the same revision must still invalidate the cache.
        vessel.isAirborne = false
        tracker:update(vessel, mapQuery, 1 / 60)
        t.eq(calls, 4, "landing re-queries")
        local otherCalls = 0
        local otherMapQuery = {
            terrainFieldAt = function()
                otherCalls = otherCalls + 1
                return { kind = "ice", flags = { ice = true } }
            end,
            getTerrainFieldsRevision = function()
                return revision
            end,
        }
        tracker:update(vessel, otherMapQuery, 1 / 60)
        t.eq(otherCalls, 1, "mapQuery swap invalidates fingerprint even at same revision")
        t.eq(tracker.kind, "ice")
    end)

    t.test("deepWater shrinks zHeight, dims shadow, and restores on exit", function()
        local map = MapData.new({
            version = 1,
            width = 4,
            height = 2,
            groundBlock = "sod",
            terrain = {
                { vx = 1, vy = 1, vxSpan = 2, vySpan = 2, type = "deepWater" },
            },
        }, "terrain-field-deep")
        local query = MapQuery.new(map, MapCompiler.compile(map))
        local tracker = SurfaceProfile.newTracker()
        local vessel = { x = 8, y = 8, elevation = 0, isAirborne = false, zHeight = 14, baseZHeight = 14 }

        tracker:update(vessel, query, 1 / 60)
        t.eq(tracker.kind, "deepWater")
        t.eq(tracker.profile, SurfaceProfile.PROFILES.deepWater)
        t.eq(tracker.immersionDepth, 6)
        t.eq(vessel.zHeight, 8)
        t.eq(vessel.shadowAlphaFactor, 0.5)

        vessel.x = 40
        tracker:update(vessel, query, 1 / 60)
        t.eq(tracker.kind, "ground")
        t.eq(tracker.immersionDepth, 0)
        t.eq(vessel.zHeight, 14, "leaving deep water restores base zHeight")
        t.eq(vessel.shadowAlphaFactor, 1)

        vessel.x = 8
        tracker:update(vessel, query, 1 / 60)
        t.eq(vessel.zHeight, 8)
        vessel.isAirborne = true
        tracker:update(vessel, query, 1 / 60)
        t.eq(vessel.zHeight, 14, "jumping restores base zHeight from deep water")
        t.near(
            tracker:getSpeedScale(),
            SurfaceProfile.PROFILES.deepWater.speedScale,
            1e-4,
            "airborne speedScale preserves deepWater takeoff penalty"
        )

        -- Higher paint layer with full cell cover (e.g. dirt on accent) suppresses lower water field.
        local layeredMap = MapData.new({
            version = 1,
            width = 4,
            height = 4,
            tileWidth = 16,
            tileHeight = 16,
            terrain = {
                { vx = 1, vy = 1, vxSpan = 4, vySpan = 4, type = "water", layer = "floor" },
                { vx = 2, vy = 2, vxSpan = 2, vySpan = 2, type = "dirt", layer = "accent" },
            },
        }, "layered-water")
        local layeredCompiled = MapCompiler.compile(layeredMap)
        local layeredQuery = MapQuery.new(layeredMap, layeredCompiled, {})
        t.eq(layeredQuery:terrainFieldAt(24, 24, 0).kind, "ground", "higher-layer full dirt suppresses lower water")
        t.eq(layeredQuery:terrainFieldAt(8, 8, 0).kind, "water", "adjacent uncovered water cell stays water")
    end)

    t.test("TileAtlas registers water, deepWater, ice terrain bands and field profiles", function()
        for _, band in ipairs({ "water", "deepWater", "ice" }) do
            local tileset = TileAtlas.getTerrainTileset(band)
            t.eq(tileset, "terrain." .. band)
            local set = TileAtlas.getTileset(tileset)
            t.eq(set.tileWidth, 16)
            t.ok(TileAtlas.getTerrainFieldProfile(band) ~= nil, band .. " has field profile")
        end
        t.eq(TileAtlas.getTerrainFieldProfile("dirt"), nil, "plain visual material has no field profile")
        t.eq(TileAtlas.getTerrainFieldProfile("sand"), nil, "plain visual material has no field profile")
        local deepProfile = TileAtlas.getTerrainFieldProfile("deepWater")
        local waterProfile = TileAtlas.getTerrainFieldProfile("water")
        t.eq(deepProfile and deepProfile.recede, 6)
        t.eq(waterProfile and waterProfile.triangleCorners, true)

        -- Verify deepWater's colorRemap shifts water.png pixels into apollo-joseon-64 deeper sky blue (#6cc0cd).
        local deepSet = TileAtlas.getTileset("terrain.deepWater")
        local quad = TileAtlas.getQuad("terrain.deepWater", "groundX")
        local canvas = love.graphics.newCanvas(16, 16)
        t.defer(function()
            canvas:release()
        end)
        love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(deepSet.image, quad, 0, 0)
        love.graphics.setCanvas()
        local data = canvas:newImageData()
        t.defer(function()
            data:release()
        end)
        local r, g, b, a = data:getPixel(8, 8)
        t.near(r, 108 / 255, 1 / 255, "deepWater groundX R matches #6cc0cd")
        t.near(g, 192 / 255, 1 / 255, "deepWater groundX G matches #6cc0cd")
        t.near(b, 205 / 255, 1 / 255, "deepWater groundX B matches #6cc0cd")
        t.near(a, 1, 1 / 255, "deepWater groundX is opaque")
    end)

    t.test("Vessel:drawSprite immersion shader clips consistently at 1x and 2x DPI scales", function()
        local spriteData = love.image.newImageData(8, 16)
        spriteData:mapPixel(function()
            return 0.2, 0.4, 0.8, 1
        end)
        local spriteImg = love.graphics.newImage(spriteData)
        spriteData:release()
        t.defer(function()
            spriteImg:release()
        end)

        local dummy = {
            x = 20,
            y = 20,
            width = 8,
            height = 16,
            drawOffsetX = 0,
            drawOffsetY = 0,
            sortOffsetY = 8,
            elevation = 0,
            z = 0,
            rotation = 0,
            scale = 1,
            spriteSheet = spriteImg,
            immersionDepth = 4,
            immersionBobY = 0,
            isRemoved = function()
                return false
            end,
            getDrawPosition = Vessel.getDrawPosition,
            drawSprite = Vessel.drawSprite,
        }

        for _, dpi in ipairs({ 1, 2 }) do
            for _, whiteout in ipairs({ false, true }) do
                local canvas = love.graphics.newCanvas(64, 64, { dpiscale = dpi })
                love.graphics.setCanvas(canvas)
                love.graphics.clear(0, 0, 0, 0)
                love.graphics.push()
                love.graphics.scale(2, 2)
                love.graphics.setColor(1, 1, 1, 1)
                dummy:drawSprite(whiteout)
                love.graphics.pop()
                love.graphics.setCanvas()

                local out = canvas:newImageData()
                -- Waterline is world y = 20 + 8 = 28 -> physical y = 28 * 2 * dpi = 56 * dpi.
                -- Sprite top after sinking 4px is world y = 20 - 8 + 4 = 16 -> physical y = 32 * dpi.
                -- Sprite bottom before clipping is world y = 32 -> physical y = 64 * dpi.
                local px = 20 * 2 * dpi
                local rAbove, gAbove, bAbove, aAbove = out:getPixel(px, 40 * dpi)
                local _, _, _, aBelow = out:getPixel(px, 58 * dpi)
                out:release()
                canvas:release()

                t.near(
                    aAbove,
                    1,
                    1 / 255,
                    string.format("dpi=%d whiteout=%s visible above waterline", dpi, tostring(whiteout))
                )
                t.near(
                    aBelow,
                    0,
                    1 / 255,
                    string.format("dpi=%d whiteout=%s clipped below waterline", dpi, tostring(whiteout))
                )
                if whiteout then
                    t.near(rAbove, 1, 1 / 255, "whiteout paints solid white R")
                    t.near(gAbove, 1, 1 / 255, "whiteout paints solid white G")
                    t.near(bAbove, 1, 1 / 255, "whiteout paints solid white B")
                end
            end
        end
    end)
end
