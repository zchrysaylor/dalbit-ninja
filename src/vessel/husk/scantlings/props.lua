---Declarative Husk scantlings for world props.
---All offsets are expressed relative to the ground-contact anchor `(obj.x, obj.y)` (see `huskFactory.lua`).
local huskFactory = require("src.vessel.husk.huskFactory")

---@type table<string, HuskScantling>
local props = {}

---@class LittleChest : Husk
---@field opened? boolean

props.littleChest = huskFactory.define({
    spriteKey = "chest-little-blue",
    width = 16,
    height = 16,
    colliderWidth = 14,
    colliderHeight = 10,
    animOpts = { frames = "1-2", row = 1, interval = 0.1, paused = true },
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    -- TODO: move into a reusable `behaviors/` module (e.g. `openable.lua`) once more props share open/close state.
    onInteract = function(husk)
        local chest = husk --[[@as LittleChest]]
        chest.opened = not chest.opened
        if chest.animations and chest.animations.current then
            chest.animations.current:gotoFrame(chest.opened and 2 or 1)
        end
    end,
})

props.pottedPlant = huskFactory.define({
    spriteKey = "potted-plant",
    colliderWidth = 12,
    colliderHeight = 8,
    baseY = 24,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
})

props.tent = huskFactory.define({
    spriteKey = "ninja-tent",
    colliderWidth = 48,
    colliderHeight = 20,
    colliderOffsetY = -20, -- back wall; front doorway posts below frame the walkable entrance gap
    extraColliders = {
        { offsetX = -16, offsetY = -12, width = 16, height = 16 }, -- left doorway post, flush with back wall
        { offsetX = 16, offsetY = -12, width = 16, height = 16 }, -- right doorway post, flush with back wall
    },
    sortOffsetY = -20, -- interior sorts at back wall so actors stepping inside draw over it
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
    colliderWidth = 28,
    colliderHeight = 14,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.roastingSpit = huskFactory.define({
    spriteKey = "ninja-roasting-spit",
    colliderWidth = 28,
    colliderHeight = 10,
    shadow = {
        spriteKey = "shadow-wide-large",
        offsetY = -2,
    },
})

props.campfirePit = huskFactory.define({
    spriteKey = "ninja-campfire-pit",
    colliderWidth = 28,
    colliderHeight = 26,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.mossyLog = huskFactory.define({
    spriteKey = "ninja-mossy-log",
    colliderWidth = 14,
    colliderHeight = 24,
    baseY = 32,
    shadow = {
        spriteKey = "shadow-box-small",
        offsetY = -2,
    },
})

props.campLog = huskFactory.define({
    spriteKey = "ninja-camp-log",
    colliderWidth = 10,
    colliderHeight = 22,
    shadow = {
        spriteKey = "shadow-box-small",
        offsetY = -2,
    },
})

props.notchedStump = huskFactory.define({
    spriteKey = "ninja-notched-stump",
    colliderWidth = 10,
    colliderHeight = 8,
    shadow = {
        spriteKey = "shadow-medium",
        offsetY = -1,
    },
})

props.largeStump = huskFactory.define({
    spriteKey = "ninja-large-stump",
    colliderWidth = 26,
    colliderHeight = 14,
    shadow = {
        spriteKey = "shadow-box-large",
        offsetY = -4,
    },
})

props.campTub = huskFactory.define({
    spriteKey = "ninja-camp-tub",
    colliderWidth = 14,
    colliderHeight = 10,
    shadow = {
        spriteKey = "shadow-xlarge",
        offsetY = -3,
    },
})

props.logStool = huskFactory.define({
    spriteKey = "ninja-log-stool",
    colliderWidth = 10,
    colliderHeight = 8,
    shadow = {
        spriteKey = "shadow-medium",
        offsetY = -1,
    },
})

props.choppingStump = huskFactory.define({
    spriteKey = "ninja-chopping-stump",
    colliderWidth = 12,
    colliderHeight = 10,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -2,
    },
})

props.supplySack = huskFactory.define({
    spriteKey = "ninja-supply-sack",
    colliderWidth = 14,
    colliderHeight = 10,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -2,
    },
})

props.boots = huskFactory.define({
    spriteKey = "ninja-boots",
    colliderWidth = 12,
    colliderHeight = 8,
    shadow = {
        spriteKey = "shadow-wide-small",
        offsetY = -2,
    },
})

return props
