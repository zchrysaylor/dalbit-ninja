---@alias HuskMapObject {name: string, x: number, y: number}

---@class HuskSpawnContext
---@field physics physics Physics instance used to create Husk colliders.

---Preset pattern for a Husk spawned from a Tiled object (Early Modern English "scantling": a pattern or sample).
---Coordinate convention: new scenery scantlings treat `(obj.x, obj.y)` as the ground-contact anchor
---(`y = obj.y - colliderHeight / 2`, so `getSortY() == obj.y`). Legacy `littleChest` still treats
---`(obj.x, obj.y)` as body center until migrated.
---@class HuskScantling
---@field spawn fun(ctx: HuskSpawnContext, obj: HuskMapObject): Husk

---Tiled object name -> Husk scantling.
---@type table<string, HuskScantling>
return {
    pointChest = require("src.vessel.husk.scantlings.littleChest"),
    pointPottedPlant = require("src.vessel.husk.scantlings.pottedPlant"),
}
