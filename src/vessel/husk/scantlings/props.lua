---Declarative Husk scantlings for world props.
---All offsets are expressed relative to the ground-contact anchor `(obj.x, obj.y)` (see `huskFactory.lua`).
local huskFactory = require("src.vessel.husk.huskFactory")
local spriteCompose = require("src.engine.spriteCompose")

---@type table<string, HuskScantling>
local props = {}

---@class LittleChest : Husk
---@field opened? boolean

props.littleChest = huskFactory.define({
    spriteKey = "ninja-chest-little-blue-closed",
    tags = { "camp", "container" },
    colliderWidth = 14,
    colliderHeight = 10,
    zHeight = 12,
    bounceable = true,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    -- TODO: move into a reusable `behaviors/` module (e.g. `openable.lua`) once more props share open/close state.
    onInteract = function(husk)
        local chest = husk --[[@as LittleChest]]
        chest.opened = not chest.opened
        local spriteKey = chest.opened and "ninja-chest-little-blue-open" or "ninja-chest-little-blue-closed"
        chest.spriteSheet = assert(GArt[spriteKey], "Missing chest sprite in GArt: " .. spriteKey)
    end,
})

props.pottedPlant = huskFactory.define({
    spriteKey = "potted-plant",
    tags = { "foliage", "furniture" },
    colliderWidth = 12,
    colliderHeight = 8,
    zHeight = 16,
    bounceable = true,
    baseY = 24,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
})

props.tent = huskFactory.define({
    spriteKey = "ninja-tent",
    tags = { "camp", "structure" },
    colliderWidth = 48,
    colliderHeight = 20,
    colliderOffsetY = -20, -- back wall; front doorway posts below frame the walkable entrance gap
    extraColliders = {
        { offsetX = -16, offsetY = -12, width = 16, height = 16 }, -- left doorway post, flush with back wall
        { offsetX = 16, offsetY = -12, width = 16, height = 16 }, -- right doorway post, flush with back wall
    },
    sortOffsetY = -20, -- interior sorts at back wall so actors stepping inside draw over it
    zHeight = 44,
    bounceable = false,
    shadow = {
        spriteKey = "shadow-wide-xlarge",
        offsetY = -2,
    },
    overhang = {
        spriteKey = "ninja-tent-overhang",
        sortOffsetY = 0, -- flips at front edge so actors stepping inside duck under while side edges stay accurate
    },
})

props.boulderLarge = huskFactory.define({
    spriteKey = "ninja-boulder-large",
    tags = { "nature" },
    colliderWidth = 28,
    colliderHeight = 14,
    zHeight = 28,
    bounceable = true,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.roastingSpit = huskFactory.define({
    spriteKey = "ninja-roasting-spit",
    tags = { "camp" },
    colliderWidth = 28, -- slimmed to the wooden legs so a single jump clears it
    colliderHeight = 8,
    zHeight = 16,
    bounceable = false,
    shadow = {
        spriteKey = "shadow-wide-large",
        offsetY = -2,
    },
})

props.campfirePit = huskFactory.define({
    spriteKey = "ninja-campfire-pit",
    tags = { "camp", "ground" },
    groundEffect = true,
    zHeight = 4,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.mossyLog = huskFactory.define({
    spriteKey = "ninja-mossy-log",
    tags = { "nature" },
    zHeight = 8,
    baseY = 32,
    shadow = {
        spriteKey = "shadow-box-small",
        offsetY = -2,
    },
})

props.campLog = huskFactory.define({
    spriteKey = "ninja-camp-log",
    tags = { "camp" },
    zHeight = 8,
    shadow = {
        spriteKey = "shadow-box-small",
        offsetY = -2,
    },
})

props.notchedStump = huskFactory.define({
    spriteKey = "ninja-notched-stump",
    tags = { "nature" },
    zHeight = 8,
    shadow = {
        spriteKey = "shadow-medium",
        offsetY = -1,
    },
})

props.largeStump = huskFactory.define({
    spriteKey = "ninja-large-stump",
    tags = { "nature" },
    colliderWidth = 26,
    colliderHeight = 14,
    zHeight = 16,
    walkableTop = true,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.campTub = huskFactory.define({
    spriteKey = "ninja-camp-tub",
    tags = { "camp", "container" },
    colliderWidth = 14,
    colliderHeight = 10,
    zHeight = 14,
    bounceable = true,
    shadow = {
        spriteKey = "shadow-xlarge",
        offsetY = -3,
    },
})

props.logStool = huskFactory.define({
    spriteKey = "ninja-log-stool",
    tags = { "camp", "furniture" },
    zHeight = 8,
    shadow = {
        spriteKey = "shadow-medium",
        offsetY = -1,
    },
})

props.choppingStump = huskFactory.define({
    spriteKey = "ninja-chopping-stump",
    tags = { "camp" },
    colliderWidth = 12,
    colliderHeight = 10,
    zHeight = 12,
    walkableTop = true,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -2,
    },
})

props.supplySack = huskFactory.define({
    spriteKey = "ninja-supply-sack",
    tags = { "camp", "container" },
    colliderWidth = 14,
    colliderHeight = 10,
    zHeight = 14,
    bounceable = true,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -2,
    },
})

props.boots = huskFactory.define({
    spriteKey = "ninja-boots",
    tags = { "camp", "ground" },
    groundEffect = true,
    zHeight = 4,
    shadow = {
        spriteKey = "shadow-wide-small",
        offsetY = -2,
    },
})

props.woodBridgeH = huskFactory.define({
    spriteKey = "bridge-wood-h",
    tags = { "bridge", "structure" },
    colliderWidth = 48,
    colliderHeight = 32,
    baseY = 32,
    platform = {
        width = 48,
        height = 32,
        thickness = 4,
        surfaceOnly = true,
    },
})

props.woodBridgeV = huskFactory.define({
    spriteKey = "bridge-wood-v",
    tags = { "bridge", "structure" },
    colliderWidth = 32,
    colliderHeight = 48,
    baseY = 48,
    platform = {
        width = 32,
        height = 48,
        thickness = 4,
        surfaceOnly = true,
    },
})

---Compose reusable bridge prop sprites from `art/tiles/water.png` into `artTable` (`GArt`).
---@param artTable table<string, love.Image>
---@return nil
function props.loadArt(artTable)
    local waterData = love.image.newImageData("art/tiles/water.png")
    -- 48x32 horizontal bridge (3x2 tiles): open east/west ends connect seamlessly to adjacent plateaus.
    artTable["bridge-wood-h"] = spriteCompose.composeTiles(waterData, {
        { { 2, 13 }, { 2, 13 }, { 2, 13 } },
        { { 2, 15 }, { 2, 15 }, { 2, 15 } },
    })
    -- 32x48 vertical bridge (2x3 tiles): side rails on west/east, open north/south ends.
    artTable["bridge-wood-v"] = spriteCompose.composeTiles(waterData, {
        { { 1, 14 }, { 3, 14 } },
        { { 1, 14 }, { 3, 14 } },
        { { 1, 15 }, { 3, 15 } },
    })
    waterData:release()
end

return props
