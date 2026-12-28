---@alias WarpDestination {mapName: string, spawnId?: string, destX?: number, destY?: number, destApex?: integer, facing?: SpawnFacing}

---Map transition lookup: trigger name -> map to load with named spawn or pixel fallback
---@type table<string, WarpDestination>
local mapTransitions = {
    ["warpToTent"] = { mapName = "map-tent", spawnId = "from_start", destX = 128, destY = 192 },
    ["warpToMapStart"] = { mapName = "map-start", spawnId = "from_tent", destX = 88, destY = 82 },
}

return mapTransitions
