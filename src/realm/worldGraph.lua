---World graph helpers for resolving named warp destinations and validating authored maps.
---@class worldGraph
local worldGraph = {}

local VALID_FACINGS = { up = true, down = true, left = true, right = true }

---Return true when `value` is a non-negative integer.
---@param value any
---@return boolean
local function isNonNegativeInteger(value)
    return Util.isFiniteNumber(value) and value >= 0 and value == math.floor(value)
end

---Resolve a `WarpDestination` to concrete player spawn coordinates on its target map.
---Prefers a named spawn marker, then legacy pixel coordinates, then `defaultSpawn`.
---@param warp WarpDestination
---@param targetMap? MapData Preloaded target map; loads `warp.mapName` when omitted.
---@return { id?: string, x: number, y: number, apex?: integer, facing?: SpawnFacing }
function worldGraph.resolveDestination(warp, targetMap)
    local map = targetMap or MapData.load(warp.mapName)

    if warp.spawnId then
        local spawn = map:getSpawnPoint(warp.spawnId)
        if spawn and map:inPixelBounds(spawn.x, spawn.y) then
            return spawn
        end
        local reason = spawn and "outside map bounds" or "missing"
        print(
            string.format(
                "worldGraph: spawn point '%s' %s on map '%s'; falling back to defaultSpawn",
                tostring(warp.spawnId),
                reason,
                tostring(warp.mapName or map.name)
            )
        )
        return map.defaultSpawn
    end

    if warp.destX ~= nil and warp.destY ~= nil then
        if map:inPixelBounds(warp.destX, warp.destY) then
            return {
                x = warp.destX,
                y = warp.destY,
                apex = warp.destApex or 0,
                facing = warp.facing,
            }
        end
        print(
            string.format(
                "worldGraph: destination (%s, %s) outside map '%s'; falling back to defaultSpawn",
                tostring(warp.destX),
                tostring(warp.destY),
                tostring(warp.mapName or map.name)
            )
        )
    end

    return map.defaultSpawn
end

---List authored map stems under `maps/` in sorted order.
---@return string[]
function worldGraph.listMapNames()
    local names = {}
    for _, filename in ipairs(love.filesystem.getDirectoryItems("maps")) do
        local stem = filename:match("^(.+)%.lua$")
        if stem then
            names[#names + 1] = stem
        end
    end
    table.sort(names)
    return names
end

---Validate every authored map's named spawn points and warp destinations.
---Pass `mapsOverride` in tests to validate an in-memory map set without scanning `maps/`.
---@param mapsOverride? table<string, MapData>
---@return boolean ok
---@return string[] errors
function worldGraph.validateAllMaps(mapsOverride)
    local names = {}
    local maps = {}
    local errors = {}

    ---@param fmt string
    ---@param ... any
    local function addError(fmt, ...)
        errors[#errors + 1] = string.format(fmt, ...)
    end

    if mapsOverride then
        for name, map in pairs(mapsOverride) do
            names[#names + 1] = name
            maps[name] = map
        end
        table.sort(names)
    else
        names = worldGraph.listMapNames()
        for _, name in ipairs(names) do
            maps[name] = MapData.load(name)
        end
    end

    ---@param context string
    ---@param destMapName string?
    ---@param destSpawnId string?
    ---@param destX number?
    ---@param destY number?
    ---@param destApex integer?
    ---@param facing string?
    local function validateDestination(context, destMapName, destSpawnId, destX, destY, destApex, facing)
        if destApex ~= nil and not isNonNegativeInteger(destApex) then
            addError("%s has an invalid destApex '%s'", context, tostring(destApex))
        end
        if facing ~= nil and not VALID_FACINGS[facing] then
            addError("%s has an invalid facing '%s'", context, tostring(facing))
        end
        if not destMapName or destMapName == "" then
            addError("%s is missing a destination map", context)
            return
        end
        local target = maps[destMapName]
        if not target then
            addError("%s targets missing map '%s'", context, tostring(destMapName))
            return
        end
        if destSpawnId then
            local spawn = target:getSpawnPoint(destSpawnId)
            if not spawn then
                addError("%s targets missing spawn '%s' on map '%s'", context, tostring(destSpawnId), destMapName)
            elseif not target:inPixelBounds(spawn.x, spawn.y) then
                addError("%s targets out-of-bounds spawn '%s' on map '%s'", context, tostring(destSpawnId), destMapName)
            end
        elseif destX ~= nil or destY ~= nil then
            if destX == nil or destY == nil or not target:inPixelBounds(destX, destY) then
                addError(
                    "%s destination (%s, %s) is outside map '%s'",
                    context,
                    tostring(destX),
                    tostring(destY),
                    destMapName
                )
            end
        end
    end

    for _, name in ipairs(names) do
        local map = maps[name]
        for i, warp in ipairs(map.spawns.warps) do
            local context = string.format("%s warp#%d (%s)", name, i, tostring(warp.uid or warp.id or warp.destMap))
            if warp.destMap then
                validateDestination(
                    context,
                    warp.destMap,
                    warp.destSpawnId,
                    warp.destX,
                    warp.destY,
                    warp.destApex,
                    warp.facing
                )
            elseif warp.id and MapTransitions[warp.id] then
                local dest = MapTransitions[warp.id]
                validateDestination(
                    context,
                    dest.mapName,
                    dest.spawnId,
                    dest.destX,
                    dest.destY,
                    dest.destApex,
                    dest.facing
                )
            else
                addError(
                    "%s has no valid destination (id=%s, destMap=%s)",
                    context,
                    tostring(warp.id),
                    tostring(warp.destMap)
                )
            end
        end
    end

    if not mapsOverride then
        local transitionIds = {}
        for id in pairs(MapTransitions) do
            transitionIds[#transitionIds + 1] = id
        end
        table.sort(transitionIds)
        for _, id in ipairs(transitionIds) do
            local dest = MapTransitions[id]
            validateDestination(
                string.format("MapTransitions['%s']", id),
                dest.mapName,
                dest.spawnId,
                dest.destX,
                dest.destY,
                dest.destApex,
                dest.facing
            )
        end
    end

    return #errors == 0, errors
end

return worldGraph
