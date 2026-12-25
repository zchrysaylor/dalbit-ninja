---Regenerate the compiled data and sprite sheets behind the docs site's labs from the real engine.
---Run from the repo root: `love . --scenario - < www/scripts/export-labs.lua`
---Writes `www/src/labs/data/*.ts` and the sheets in `www/public/images/`. Playtest screenshots are
---copied by hand from `dev/out/<scenario>/` after `./dev/playtest`.
local tileRules = require("src.tilemap.tileRules")

local DATA_DIR = "www/src/labs/data/"
local IMAGE_DIR = "www/public/images/"
local LINE_WIDTH = 160

local function writeFile(path, content)
    local file = assert(io.open(path, "wb"))
    assert(file:write(content))
    assert(file:close())
end

---Copy an image's pixels (or its top-left `width` x `height` region) to a PNG sheet.
local function writeSheet(name, image, width, height)
    local canvas = love.graphics.newCanvas(width or image:getWidth(), height or image:getHeight())
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas(canvas)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.draw(image)
    love.graphics.pop()
    writeFile(IMAGE_DIR .. name .. ".png", canvas:newImageData():encode("png"):getString())
end

local function encode(value)
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) == "table" then
        local items = {}
        for i, item in ipairs(value) do
            items[i] = encode(item)
        end
        return "[" .. table.concat(items, ",") .. "]"
    end
    return string.format("%.14g", value)
end

---Join encoded items with commas, wrapping long rows.
local function wrap(items, indent)
    local lines, line = {}, ""
    for _, item in ipairs(items) do
        if line ~= "" and #line + #item > LINE_WIDTH then
            lines[#lines + 1] = indent .. line
            line = ""
        end
        line = line .. (line == "" and "" or " ") .. item .. ","
    end
    lines[#lines + 1] = indent .. line
    return table.concat(lines, "\n")
end

local function encodeAll(list)
    local out = {}
    for i, item in ipairs(list) do
        out[i] = encode(item)
    end
    return out
end

local function tileRecords(tiles, withCluster)
    local out = {}
    for _, tile in ipairs(tiles) do
        out[#out + 1] = { tile.x, tile.y, tile.tileset, tile.tileId, withCluster and tile.clusterId or nil }
    end
    return out
end

local function canyonDef(hasBridge)
    -- Same room as dev/scenarios/navigation.lua.
    local husks = { { id = "pointWoodBridgeV", x = 192, y = 176, apex = 4 } }
    if hasBridge then
        table.insert(husks, 1, { id = "pointWoodBridgeH", x = 136, y = 112, apex = 4 })
    end
    return {
        version = 1,
        width = 24,
        height = 16,
        blocks = {
            { x = 3, y = 4, xSpan = 5, ySpan = 5, zSpan = 4, type = "sod" },
            { x = 6, y = 9, xSpan = 2, ySpan = 1, zSpan = 3, type = "clay" },
            { x = 6, y = 10, xSpan = 2, ySpan = 1, zSpan = 2, type = "clay" },
            { x = 6, y = 11, xSpan = 2, ySpan = 1, zSpan = 1, type = "clay" },
            { x = 11, y = 4, xSpan = 5, ySpan = 5, zSpan = 4, type = "sod" },
            { x = 18, y = 4, xSpan = 3, ySpan = 3, zSpan = 4, type = "stone" },
        },
        terrain = { { vx = 9, vy = 4, vxSpan = 2, vySpan = 9, type = "dirt" } },
        stickers = {
            { sprite = "flowers", x = 56, y = 84, apex = 4 },
            { sprite = "tuft2", x = 200, y = 76, apex = 4 },
        },
        spawns = { husks = husks },
    }
end

local function exportAtlas()
    local ids = {
        "cap.clay",
        "cap.sod",
        "cap.sodDark",
        "cap.stone",
        "sticker.detail",
        "terrain.dirt",
        "wall.clay",
        "wall.stone",
    }
    local out = {
        "import type { Atlas } from \"./types\";\n",
        "/** Pixel rectangle of every named quad in the tilesets the labs draw, from `TileAtlas`. */",
        "export const ATLAS: Atlas = {",
    }
    for _, id in ipairs(ids) do
        out[#out + 1] = string.format("  %q: {", id)
        local quads = TileAtlas.getTileset(id).quads
        local items = {}
        for _, name in ipairs(Util.sortedKeys(quads)) do
            items[#items + 1] = name .. ": " .. encode({ quads[name]:getViewport() })
        end
        out[#out + 1] = wrap(items, "    ")
        out[#out + 1] = "  },"
    end
    out[#out + 1] = "};\n"

    local capNames = {}
    for mask = 0, 15 do
        capNames[#capNames + 1] = tileRules.CAP_MASK_NAMES[mask]
    end
    out[#out + 1] = "/** Cap quad for each 4-bit cardinal neighbor mask (`tileRules.CAP_MASK_NAMES`). */"
    out[#out + 1] = "export const CAP_MASK_NAMES: readonly string[] = " .. encode(capNames) .. ";\n"
    out[#out + 1] = "/** Dirt quad for terrain masks 1 to 15, so mask `m` is at index `m - 1`. */"
    out[#out + 1] = "export const TERRAIN_QUADS: readonly string[] = " .. encode(tileRules.TERRAIN_MASK_NAMES) .. ";\n"
    writeFile(DATA_DIR .. "atlas.ts", table.concat(out, "\n"))
end

local function exportScene(realm)
    local groups = {}
    for _, cluster in ipairs(realm.compiledMap.clusters) do
        groups[#groups + 1] = { cluster.blockType, cluster.apex, cluster.cells }
    end
    writeFile(
        DATA_DIR .. "scene.ts",
        table.concat({
            "import type { TileRecord } from \"./types\";\n",
            "/** Compiled tiles and block footprints of the canyon in the navigation scenario. */",
            "export const SCENE: {",
            "  readonly flat: readonly TileRecord[];",
            "  readonly tiles: readonly TileRecord[];",
            "  readonly groups: readonly (readonly [type: string, apex: number, cells: readonly (readonly [number, number])[]])[];",
            "} = {",
            "  flat: [",
            wrap(encodeAll(tileRecords(realm.compiledMap.flatGroundTerrain)), "    "),
            "  ],",
            "  tiles: [",
            wrap(encodeAll(tileRecords(realm.tileRenderer.sorter.staticPool)), "    "),
            "  ],",
            "  groups: [",
            "    " .. table.concat(encodeAll(groups), ",\n    ") .. ",",
            "  ],",
            "};\n",
        }, "\n")
    )
end

local function exportPlateau(realm)
    local compiled, sorter = realm.compiledMap, realm.tileRenderer.sorter
    local groups, rects = {}, {}
    for _, cluster in ipairs(compiled.clusters) do
        groups[#groups + 1] = {
            cluster.blockType,
            cluster.base,
            cluster.apex,
            cluster.cells,
            compiled.clusterCapGroup[cluster.id],
            table.concat(Util.sortedKeys(cluster.supportClusterIds), ", "),
            sorter.clusterMax[cluster.id],
        }
    end
    for _, rect in ipairs(compiled.colliders) do
        rects[#rects + 1] = string.format(
            "{ clusterId: %d, x: %d, y: %d, width: %d, height: %d }",
            rect.clusterId,
            rect.x,
            rect.y,
            rect.width,
            rect.height
        )
    end
    writeFile(
        DATA_DIR .. "plateau.ts",
        table.concat({
            "import type { BlockCluster, ColliderRect, TileRecord } from \"./types\";\n",
            "/** Compiled output of `maps/test-plateau.lua`. */",
            "export const PLATEAU: {",
            "  readonly flat: readonly TileRecord[];",
            "  readonly tiles: readonly TileRecord[];",
            "  readonly groups: readonly BlockCluster[];",
            "  readonly rects: readonly ColliderRect[];",
            "} = {",
            "  flat: [",
            wrap(encodeAll(tileRecords(compiled.flatGroundStickers)), "    "),
            "  ],",
            "  tiles: [",
            wrap(encodeAll(tileRecords(sorter.staticPool, true)), "    "),
            "  ],",
            "  groups: [",
            "    " .. table.concat(encodeAll(groups), ",\n    ") .. ",",
            "  ],",
            "  rects: [",
            "    " .. table.concat(rects, ",\n    ") .. ",",
            "  ],",
            "};\n",
        }, "\n")
    )
end

local FIRST_X, LAST_X = 116, 120

local function exportCliff(s, realm, player)
    -- Same room as the adjacent-cliffs check in dev/scenarios/tilemap.lua.
    realm:replaceMapData(MapData.new({
        version = 1,
        width = 40,
        height = 18,
        blocks = {
            { type = "clay", x = 5, y = 3, xSpan = 4, ySpan = 8, zSpan = 1 },
            { type = "stone", x = 9, y = 3, xSpan = 4, ySpan = 8, zSpan = 4 },
        },
        stickers = { { sprite = "flowers", x = 120, y = 120, apex = 1 } },
    }))
    local tiles = tileRecords(realm.tileRenderer.sorter.staticPool)
    local frames = {}
    for x = FIRST_X, LAST_X do
        s.place(player, x, 120, 8)
        Lens.snapTo(player, realm.mapQuery)
        s.wait(3)
        assert(player.x == x and player.y == 120, "player drifted off the traced point")
        local rows = {}
        for i, entry in ipairs(realm.tileRenderer:getMergedEntries()) do
            local name
            if entry.vessel == player then
                name = entry.kind
            elseif entry.kind == "tile" then
                local isFloor = entry.x == 112 and entry.y == 104
                local isCliff = entry.x == 128 and entry.y == 96
                name = (isFloor or isCliff) and entry.tileId or nil
            end
            if name then
                rows[#rows + 1] =
                    { i, name, entry.effectiveSortY, entry.depthSortY, entry.vessel and entry.sortReason or "" }
            end
        end
        frames[#frames + 1] = rows
    end
    writeFile(
        DATA_DIR .. "cliff.ts",
        table.concat({
            "import type { SortEntry, TileRecord } from \"./types\";\n",
            "/** Sorted static tiles around the clay and stone border. */",
            "export const CLIFF_TILES: readonly TileRecord[] = [",
            wrap(encodeAll(tiles), "  "),
            "];\n",
            "/** Player X of the first entry in `SORT_FRAMES`. */",
            "export const FIRST_FRAME_X = " .. FIRST_X .. ";\n",
            string.format(
                "/** Selected depth-sorter entries for player x = %d to %d, one frame per pixel. */",
                FIRST_X,
                LAST_X
            ),
            "export const SORT_FRAMES: readonly (readonly SortEntry[])[] = [",
            "  " .. table.concat(encodeAll(frames), ",\n  ") .. ",",
            "];\n",
        }, "\n")
    )
end

local function traceRoutes(realm, out)
    local requests = {
        { { 88, 88, 32 }, { 184, 88, 32 } },
        { { 88, 200, 0 }, { 184, 88, 32 } },
        { { 136, 40, 0 }, { 136, 184, 0 } },
        { { 88, 88, 32 }, { 296, 88, 32 } },
    }
    for _, request in ipairs(requests) do
        local a, b = request[1], request[2]
        local path, cost = realm.navGraph:findPath(a[1], a[2], a[3], b[1], b[2], b[3])
        local points = {}
        for i, waypoint in ipairs(path or {}) do
            points[i] = { waypoint.x, waypoint.y, waypoint.elevation }
        end
        out[#out + 1] = string.format(
            "{ nodes: %d, start: %s, goal: %s, cost: %s, path: %s }",
            #realm.navGraph.nodes,
            encode(a),
            encode(b),
            encode(cost or -1),
            encode(points)
        )
    end
end

---@param s scenario
return function(s)
    local realm, player = s.realm(), s.player()

    writeSheet("field", GArt["tiles-field"])
    writeSheet("relief", GArt["tiles-relief"])
    writeSheet("floor-detail", GArt["tiles-floor-detail"])
    writeSheet("dirt", TileAtlas.getTileset("terrain.dirt").image)
    writeSheet("bridge-wood-h", GArt["bridge-wood-h"])
    writeSheet("bridge-wood-v", GArt["bridge-wood-v"])
    writeSheet("shadow-medium", GArt["shadow-medium"])
    writeSheet("player", GArt["sprite-player"], player.width, player.height)
    exportAtlas()

    realm:replaceMapData(MapData.load("test-plateau"))
    exportPlateau(realm)
    exportCliff(s, realm, player)

    local routes = {}
    realm:replaceMapData(MapData.new(canyonDef(true)))
    exportScene(realm)
    traceRoutes(realm, routes)
    realm:replaceMapData(MapData.new(canyonDef(false)))
    traceRoutes(realm, routes)
    writeFile(
        DATA_DIR .. "routes.ts",
        table.concat({
            "import type { RouteTrace } from \"./types\";\n",
            "/** Lua A* output: four routes with the horizontal bridge, then the same four without it. */",
            "export const ROUTES: readonly RouteTrace[] = [",
            "  " .. table.concat(routes, ",\n  ") .. ",",
            "];\n",
        }, "\n")
    )
    s.expect(true, "exported lab data")
end
