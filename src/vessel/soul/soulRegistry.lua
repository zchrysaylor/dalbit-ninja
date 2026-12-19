local npcs = require("src.vessel.soul.scantlings.npcs")

---Map spawn ID -> Soul scantling (see `soulFactory.lua` for type definitions and anchor conventions).
---@class SoulRegistry : TagRegistry
---@field [string] SoulScantling
local registry = {
    pointCamoRed = npcs.camoRed,
    pointNinjaMageBlack = npcs.ninjaMageBlack,
}

return Tag.attach(registry)
