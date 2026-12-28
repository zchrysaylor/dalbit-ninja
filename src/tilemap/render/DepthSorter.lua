---Build the static tile stream once and merge it with visible actors each frame.
local occlusion = require("src.tilemap.render.occlusion")
local drawLayers = require("src.tilemap.drawLayers")
local shadowProjection = require("src.tilemap.render.shadowProjection")

---@class RenderEntry
---@field kind "tile"|"vessel"|"shadow"|"proxyShadow"|"overhang"
---@field drawId integer Stable deterministic tie-breaker ID.
---@field sortY number Ground-plane baseline anchor Y.
---@field effectiveSortY number Final primary sort key (after support bump & cliff rules).
---@field depthSortY number Secondary sort key (preserves ordering among entries sharing a bumped surface).
---@field typePriority number Tie-break priority within equal sort Y.
---@field tilesetOrder integer Numeric tileset order for batch-friendly tie-breaks (0 for dynamic entries).
---@field tileset? string Tileset ID (for `kind == "tile"`).
---@field tileId? string Semantic tile name (for `kind == "tile"`).
---@field batchSlot? integer 1-based slot inside the tileset's sorted `SpriteBatch`.
---@field x? number Projected draw X (for `kind == "tile"`).
---@field y? number Projected draw Y (for `kind == "tile"`).
---@field width? integer Drawn width in pixels (for `kind == "tile"`).
---@field height? integer Drawn height in pixels (for `kind == "tile"`).
---@field clusterId? integer Supporting or owning cluster ID.
---@field columnRun? ColumnRun Owning column run (for tiles) or occluding cliff run (for dynamic entries).
---@field maskRole? "cap"|"wall" Surface-mask rasterization role (`nil` for decals/terrain/seams).
---@field maskElevation? number Surface height in pixels written into the surface mask.
---@field maskGroupId? integer Cap-group / cluster ID written into the surface mask.
---@field vessel? Vessel Owning Vessel (for `vessel`/`shadow`/`proxyShadow`/`overhang`).
---@field overhang? VesselOverhang Owning VesselOverhang (for `overhang`).
---@field ownerEntry? RenderEntry Owning body entry (for primary `shadow` clamping).
---@field isPlatform? boolean True for platform deck Husks (bridges and `walkableTop` props).
---@field isSolidTop? boolean True for ground-resting `walkableTop` props whose top is a deck.
---@field groundEffect? boolean True for flat floor props drawn just above the ground they rest on.
---@field platformTopZ? number Absolute height of the deck surface riders stand on.
---@field spriteLeft? number Projected screen left X (dynamic entries).
---@field spriteRight? number Projected screen right X (dynamic entries).
---@field spriteTop? number Projected screen top Y (dynamic entries).
---@field spriteBottom? number Projected screen bottom Y (dynamic entries).
---@field worldZ? number Absolute height of a dynamic entry.
---@field floorTile? RenderEntry Last overlapping tile on the supporting surface.
---@field coverTile? RenderEntry First tile that must cover the sprite.
---@field sortReason? string Last rule that changed the sort order.
---@field shadowTargetElev? number Lower target surface elevation in px (for `proxyShadow`).
---@field shadowTargetCluster? integer Lower target cap-group ID (for `proxyShadow`).
---@field shadowProjectionDrop? number Drop distance `casterElev - lowerElev` in px (for `proxyShadow`).
---@field shadowCasterHeight? number Caster surface elevation in px (for `proxyShadow`).
---@field previewAlpha? number Optional opacity override for translucent editor ghosts.

---@class DepthSorter
---@field compiled CompiledMap? Last compiled map data.
---@field clusterMax table<integer, number> Propagated max sortY per cluster ID.
---@field columns table<integer, RenderEntry[][]> Sorted tiles grouped by column and run.
---@field staticPool RenderEntry[] Sorted once per `buildStatic()`.
---@field dynamicPool RenderEntry[] Reused per-frame pool for live Vessels/shadows/overhangs.
---@field dynamicCount integer
---@field mergedPool RenderEntry[] O(S + D) linear merge output.
local DepthSorter = {}
DepthSorter.__index = DepthSorter

local PRIORITY = drawLayers.PRIORITY
local SUPPORT_BUMP_EPS = drawLayers.SUPPORT_BUMP_EPS

---Compute each cluster's maximum sort Y, propagated upward from all supporting clusters.
local function computeClusterMax(compiled)
    local maxima, resolved = {}, {}
    for _, tile in ipairs(compiled.elevatedTiles) do
        local id = tile.clusterId
        if id then
            maxima[id] = math.max(maxima[id] or 0, tile.sortY)
        end
    end

    -- A stacked surface must finish after all its supports.
    local function resolve(id)
        if not resolved[id] then
            local y = maxima[id] or 0
            for support in pairs(compiled.clusters[id].supportClusterIds) do
                y = math.max(y, resolve(support) + SUPPORT_BUMP_EPS)
            end
            maxima[id], resolved[id] = y, true
        end
        return maxima[id]
    end
    for _, cluster in ipairs(compiled.clusters) do
        resolve(cluster.id)
    end
    return maxima
end

---Build and sort the static elevated tile stream and index cliff columns once per map compile.
---@param compiled CompiledMap
---@return RenderEntry[] staticPool
---@return integer count
function DepthSorter:buildStatic(compiled)
    self.compiled = compiled
    self.clusterMax = computeClusterMax(compiled)
    local pool = {}
    local function add(tile)
        local depth = tile.sortY
        if tile.layer == "sticker" and tile.clusterId then
            -- Decals follow the last floor row they touch. Sorting at the end
            -- of a long plateau would paint them over actors beside cliffs.
            local lastRow = compiled.clusters[tile.clusterId].bounds.maxR
            local bottom = tile.y + tile.height + tile.elevation
            depth = math.min(lastRow, math.ceil(bottom / compiled.tileHeight)) * compiled.tileHeight
        end
        local y = depth
        if tile.supportClusterIds then
            for id in pairs(tile.supportClusterIds) do
                y = math.max(y, self.clusterMax[id] + SUPPORT_BUMP_EPS)
            end
        end
        local entry = {
            kind = "tile",
            drawId = -#pool - 1,
            sortY = tile.sortY,
            effectiveSortY = y,
            depthSortY = depth,
            typePriority = tile.typePriority,
            tilesetOrder = TileAtlas.getTileset(tile.tileset).order,
            tileset = tile.tileset,
            tileId = tile.tileId,
            x = tile.x,
            y = tile.y,
            width = tile.width,
            height = tile.height,
            clusterId = tile.clusterId,
            columnRun = tile.columnRun,
        }
        if tile.layer == "top" or tile.layer == "capBacking" then
            entry.maskRole = "cap"
            entry.maskElevation = tile.elevation
            entry.maskGroupId = tile.receiverCapGroupId
                or tile.receiverClusterId
                or tile.capGroupId
                or tile.clusterId
                or 0
        elseif tile.layer == "side" then
            entry.maskRole = "wall"
        end
        pool[#pool + 1] = entry
    end
    for _, tiles in ipairs({ compiled.elevatedTiles, compiled.elevatedTerrain, compiled.elevatedStickers }) do
        for _, tile in ipairs(tiles) do
            add(tile)
        end
    end
    table.sort(pool, occlusion.before)
    self.staticPool = pool
    self.columns = occlusion.index(pool)
    return pool, #pool
end

---Reset the dynamic entry counter at the start of a frame.
---@return nil
function DepthSorter:beginDynamicFrame()
    self.dynamicCount = 0
end

---Reuse or allocate a reset dynamic `RenderEntry` slot from `self.dynamicPool`.
local function acquire(self, kind, source, vessel, priority, worldZ)
    self.dynamicCount = self.dynamicCount + 1
    local entry = self.dynamicPool[self.dynamicCount] or {}
    self.dynamicPool[self.dynamicCount] = entry
    entry.kind = kind
    entry.vessel = vessel
    entry.drawId = source.drawId
    entry.typePriority = priority
    entry.tilesetOrder = 0
    local sortY = source:getSortY()
    entry.sortY = sortY
    entry.effectiveSortY = sortY
    entry.depthSortY = sortY
    entry.worldZ = worldZ
    entry.clusterId = vessel.supportId
    entry.columnRun = nil
    entry.floorTile = nil
    entry.coverTile = nil
    entry.sortReason = nil
    entry.overhang = nil
    entry.ownerEntry = nil
    entry.isPlatform = false
    entry.isSolidTop = false
    entry.groundEffect = false
    entry.platformTopZ = nil
    entry.previewAlpha = nil
    entry.shadowTargetElev = nil
    entry.shadowTargetCluster = nil
    entry.shadowProjectionDrop = nil
    entry.shadowCasterHeight = nil
    return entry
end

---Emit a vessel or overhang entry with projected screen bounds and cliff occlusion placement.
local function addSprite(self, vessel, priority, alpha, overhang)
    local source = overhang or vessel
    local entry = acquire(self, overhang and "overhang" or "vessel", source, vessel, priority, Height.getWorldZ(vessel))
    local w, h = vessel.width, vessel.height
    if overhang then
        w, h = overhang.sprite:getDimensions()
    end
    local x, y = vessel:getDrawPosition()
    entry.spriteLeft = x - (vessel.originX or w / 2) * vessel.scale
    entry.spriteRight = entry.spriteLeft + w * vessel.scale
    entry.spriteTop = y - (vessel.originY or h / 2) * vessel.scale
    entry.spriteBottom = entry.spriteTop + h * vessel.scale
    -- Blank margins can otherwise pick a covering cliff tile above the visible sprite.
    local insets = not overhang and vessel.occlusionInsets
    if insets then
        entry.spriteLeft = entry.spriteLeft + insets.left * vessel.scale
        entry.spriteRight = entry.spriteRight - insets.right * vessel.scale
        entry.spriteTop = entry.spriteTop + insets.top * vessel.scale
        entry.spriteBottom = entry.spriteBottom - insets.bottom * vessel.scale
    end
    entry.overhang, entry.previewAlpha = overhang, alpha
    entry.groundEffect = not overhang and not alpha and vessel.groundEffect == true
    occlusion.place(self, entry)
    return entry
end

---Emit the clamped primary shadow and any projected overhang drop shadows for `body`.
local function addShadows(self, body, mapQuery)
    local vessel = body.vessel
    local shadow = vessel.shadow
    local hw = shadow.sprite:getWidth() * shadow.scale / 2
    local hh = shadow.sprite:getHeight() * shadow.scale / 2
    local x, y = vessel.x + shadow.offsetX, vessel.y + shadow.offsetY
    local function add(kind, priority, z)
        local entry = acquire(self, kind, vessel, vessel, priority, z)
        entry.spriteLeft, entry.spriteRight = x - hw, x + hw
        entry.spriteTop, entry.spriteBottom = y - z - hh, y - z + hh
        return entry
    end
    local primary = add("shadow", PRIORITY.SHADOW, vessel.elevation)
    primary.ownerEntry = body
    occlusion.place(self, primary)
    if not mapQuery or vessel.elevation <= 0 then
        return
    end
    local targets, count =
        shadowProjection.collectOverhangTargets(mapQuery, self.compiled.clusterCapGroup, x, y, hw, hh, vessel.elevation)
    for i = 1, count do
        local target = targets[i]
        local proxy = add("proxyShadow", PRIORITY.PROXY_SHADOW, target.elevation)
        proxy.clusterId = target.clusterId
        if target.clusterId then
            proxy.effectiveSortY = self.clusterMax[target.clusterId] + SUPPORT_BUMP_EPS
        end
        proxy.shadowTargetElev, proxy.shadowTargetCluster = target.elevation, target.capGroupId
        proxy.shadowProjectionDrop, proxy.shadowCasterHeight = target.drop, vessel.elevation
    end
end

---Add a live `Vessel` (plus its shadow, projected overhang shadows, and foreground overhang) to the dynamic pool.
---@param vessel Vessel
---@param priority number
---@param alpha? number
---@param mapQuery? MapQuery
---@return nil
function DepthSorter:addVessel(vessel, priority, alpha, mapQuery)
    local isGroundEffect = vessel.groundEffect == true and not alpha
    local isSolidTop = vessel.walkableTop == true and not alpha
    local platform = (vessel.platform ~= nil or isSolidTop) and not alpha
    local bodyPriority = isGroundEffect and PRIORITY.GROUND_EFFECT
        or (platform and not isSolidTop and PRIORITY.PLATFORM or priority)
    local body = addSprite(self, vessel, bodyPriority, alpha)
    local worldZ = Height.getWorldZ(vessel)
    body.isPlatform = platform
    body.isSolidTop = isSolidTop
    body.groundEffect = isGroundEffect
    body.platformTopZ = isSolidTop and (worldZ + (vessel.zHeight or 0)) or worldZ
    if vessel.shadow and not alpha then
        addShadows(self, body, mapQuery)
    end
    if vessel.overhang then
        addSprite(self, vessel, alpha and PRIORITY.PREVIEW or PRIORITY.OVERHANG, alpha, vessel.overhang)
    end
end

---Resolve actor occlusion constraints and linearly merge static tiles with dynamic entries.
---@return RenderEntry[] mergedPool
function DepthSorter:mergePools()
    local tiles = self.staticPool
    local actors = self.dynamicPool
    local merged = self.mergedPool
    for i = #actors, self.dynamicCount + 1, -1 do
        actors[i] = nil
    end
    occlusion.resolve(actors)
    table.sort(actors, occlusion.before)

    local tileIdx = 1
    local actorIdx = 1
    local count = #tiles + #actors
    for i = 1, count do
        if not actors[actorIdx] or (tiles[tileIdx] and occlusion.before(tiles[tileIdx], actors[actorIdx])) then
            merged[i] = tiles[tileIdx]
            tileIdx = tileIdx + 1
        else
            merged[i] = actors[actorIdx]
            actorIdx = actorIdx + 1
        end
    end
    for i = count + 1, #merged do
        merged[i] = nil
    end
    return merged
end

---Return the merged entries from the most recent frame.
---@return RenderEntry[] entries
---@return integer count
function DepthSorter:getMergedEntries()
    return self.mergedPool, #self.mergedPool
end

---Reset all static, dynamic, and merged pools.
---@return nil
function DepthSorter:clear()
    self.compiled = nil
    self.columns = {}
    self.clusterMax = {}
    self.staticPool = {}
    self.dynamicPool = {}
    self.mergedPool = {}
    self.dynamicCount = 0
end

---Create a new `DepthSorter`.
---@return DepthSorter
function DepthSorter.new()
    local self = setmetatable({}, DepthSorter)
    self:clear()
    return self
end

return DepthSorter
