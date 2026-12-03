---@alias HuskMapObject {name: string, x: number, y: number}

---@class HuskSpawnContext
---@field physics physics Physics instance used to create Husk colliders.

---Preset pattern for a Husk spawned from a Tiled object (Early Modern English "scantling": a pattern or sample).
---@class HuskScantling
---@field spawn fun(ctx: HuskSpawnContext, obj: HuskMapObject): Husk

---Tiled object name -> Husk scantling.
---@type table<string, HuskScantling>
return {
    pointChest = require("src.vessel.husk.scantlings.littleChest"),
    pointPottedPlant = require("src.vessel.husk.scantlings.pottedPlant"),
}
