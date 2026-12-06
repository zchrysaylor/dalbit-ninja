local npcs = require("src.vessel.soul.scantlings.npcs")

---Tiled object name -> Soul scantling (see `soulFactory.lua` for type definitions and anchor conventions).
---@type table<string, SoulScantling>
return {
    pointCamoRed = npcs.camoRed,
    pointNinjaMageBlack = npcs.ninjaMageBlack,
}
