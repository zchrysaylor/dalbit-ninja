---@alias SoulMapObject {name: string, x: number, y: number}

---@class SoulSpawnContext
---@field physics physics Physics instance used to create Soul colliders.
---@field player Player Player target available to hostile Soul scantlings.

---Preset pattern for a Soul spawned from a Tiled object (Early Modern English "scantling": a pattern or sample).
---@class SoulScantling
---@field spawn fun(ctx: SoulSpawnContext, obj: SoulMapObject): Soul

---Tiled object name -> Soul scantling.
---@type table<string, SoulScantling>
return {
    pointCamoRed = require("src.vessel.soul.scantlings.camoRed"),
}
