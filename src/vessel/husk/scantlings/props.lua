---Declarative Husk scantlings for world props.
---All offsets are expressed relative to the ground-contact anchor `(obj.x, obj.y)` (see `huskFactory.lua`).
local huskFactory = require("src.vessel.husk.huskFactory")
local spriteCompose = require("src.engine.spriteCompose")

local props = {}

---@class LittleChest : Husk

props.littleChest = huskFactory.define({
    spriteKey = "ninja-chest-little-blue-closed",
    tags = { "camp", "container" },
    colliderWidth = 14,
    colliderHeight = 10,
    zHeight = 12,
    bounceable = true,
    interactPrompt = "Open",
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    behaviors = {
        container = {
            openSpriteKey = "ninja-chest-little-blue-open",
        },
    },
})

props.clayPot = huskFactory.define({
    spriteKey = "ninja-clay-pot",
    tags = { "prop", "breakable" },
    colliderWidth = 10,
    colliderHeight = 8,
    zHeight = 12,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    behaviors = {
        damageable = {
            hp = 2,
        },
    },
})

props.amberOrb = huskFactory.define({
    spriteKey = "ninja-amber-orb",
    tags = { "prop", "collectible" },
    colliderWidth = 8,
    colliderHeight = 8,
    sensor = true,
    colliderTags = { "effect" },
    zHeight = 8,
    shadow = {
        spriteKey = "shadow-small",
        offsetY = 0,
    },
    behaviors = {
        collectible = {
            itemId = "amberOrb",
        },
    },
})

props.woodenSign = huskFactory.define({
    spriteKey = "ninja-wooden-sign",
    tags = { "prop", "sign" },
    colliderWidth = 12,
    colliderHeight = 6,
    zHeight = 10,
    interactPrompt = "Read",
    shadow = {
        spriteKey = "shadow-small",
        offsetY = -1,
    },
    onInteract = function(husk)
        local dialogue = husk.instanceProps and husk.instanceProps.dialogue
        local ctx = husk.behaviorCtx
        if dialogue ~= nil and ctx and ctx.openDialogue then
            ctx.openDialogue({
                pages = dialogue,
                speaker = husk.instanceProps.speaker,
                source = husk,
            })
        end
    end,
})

props.lever = huskFactory.define({
    spriteKey = "ninja-trapdoor-wood",
    tags = { "prop", "lever" },
    colliderWidth = 12,
    colliderHeight = 8,
    zHeight = 10,
    interactPrompt = "Pull",
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    behaviors = {
        switch = {
            mode = "toggle",
        },
    },
})

props.shrine = huskFactory.define({
    spriteKey = "ninja-brazier",
    tags = { "prop", "shrine" },
    colliderWidth = 12,
    colliderHeight = 8,
    zHeight = 16,
    bounceable = false,
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    behaviors = {
        checkpoint = {
            saveRadius = 24,
            saveResetRadius = 36,
        },
    },
})

props.floorSpike = huskFactory.define({
    spriteKey = "ninja-trapdoor-wood",
    tags = { "prop", "hazard" },
    colliderWidth = 14,
    colliderHeight = 10,
    sensor = true,
    colliderTags = { "effect" },
    zHeight = 6,
    behaviors = {
        hazard = {
            radius = 8,
            activeDuration = 1.0,
            idleDuration = 1.5,
            damageSource = {
                type = Damage.TYPES.ENVIRONMENT,
                amount = 1,
                knockbackSpeed = 120,
                hitstopDuration = 0.05,
            },
        },
    },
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
    tags = { "camp" },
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
    tags = { "camp" },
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

-- Extracted object sprites referenced by behavior prop scantlings.
local BEHAVIOR_PROP_ART = {
    { "ninja-clay-pot", "art/sprites/objects/ninja-clay-pot.png" },
    { "ninja-amber-orb", "art/sprites/objects/ninja-amber-orb.png" },
    { "ninja-wooden-sign", "art/sprites/objects/ninja-wooden-sign.png" },
    { "ninja-brazier", "art/sprites/objects/ninja-brazier.png" },
    { "ninja-trapdoor-wood", "art/sprites/objects/ninja-trapdoor-wood.png" },
}

---Compose reusable bridge prop sprites from `art/tiles/water.png` into `artTable` (`GArt`).
---@param artTable table<string, love.Image>
---@return nil
function props.loadArt(artTable)
    for i = 1, #BEHAVIOR_PROP_ART do
        local entry = BEHAVIOR_PROP_ART[i]
        local key, path = entry[1], entry[2]
        if artTable[key] == nil then
            artTable[key] = love.graphics.newImage(path)
        end
    end

    local waterData = love.image.newImageData("art/tiles/water.png")
    -- 48x32 horizontal bridge (3x2 tiles): open east/west ends connect seamlessly to adjacent plateaus.
    artTable["bridge-wood-h"] = spriteCompose.composeTiles(waterData, {
        { { 2, 13 }, { 2, 13 }, { 2, 13 } },
        { { 2, 15 }, { 2, 15 }, { 2, 15 } },
    })
    -- 32x48 vertical bridge (2x3 tiles): open north/south ends.
    artTable["bridge-wood-v"] = spriteCompose.composeTiles(waterData, {
        { { 1, 14 }, { 3, 14 } },
        { { 1, 14 }, { 3, 14 } },
        { { 1, 15 }, { 3, 15 } },
    })
    waterData:release()
end

return props
