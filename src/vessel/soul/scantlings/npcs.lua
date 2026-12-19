---Declarative Soul scantlings for NPCs and enemies.
---All offsets are expressed relative to the ground-contact anchor `(obj.x, obj.y)` (see `soulFactory.lua`).
local soulFactory = require("src.vessel.soul.soulFactory")

-- vertical shift from ground-contact feet up to torso/cap center on 16x16 characters
local TORSO_OFFSET_Y = -7

---@type table<string, SoulScantling>
local npcs = {}

npcs.camoRed = soulFactory.define({
    spriteKey = "sprite-camo-red",
    colliderWidth = 10,
    colliderHeight = 8,
    speed = 50,
    linearDamping = 2,
    -- TODO: temporary effectively-invincible health for combat testing; remove when done
    health = math.huge,
    team = Damage.TEAMS.ENEMY,
    ai = {
        type = "chase",
        wanderRadius = 24,
        detectionRadius = 40,
        -- Wider leash once aggroed so detouring around cliffs/stairs doesn't drop chase mid-route.
        chaseRadius = 80,
        maxChasePathLength = 140,
        idleDurationMin = 0.5,
        idleDurationMax = 2.5,
        chaseForce = 80,
    },
    hurtbox = {
        radius = 7,
        offsetY = TORSO_OFFSET_Y,
    },
    hitbox = {
        radius = 7,
        offsetY = TORSO_OFFSET_Y,
        damageSource = {
            type = Damage.TYPES.PHYSICAL,
            amount = 1,
            knockbackSpeed = 200,
        },
    },
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    tags = { "hostile" },
})

npcs.ninjaMageBlack = soulFactory.define({
    spriteKey = "sprite-ninja-mage-black",
    colliderWidth = 10,
    colliderHeight = 8,
    speed = 40,
    linearDamping = 8,
    ai = {
        type = "wander",
        wanderRadius = 24,
        idleDurationMin = 1.0,
        idleDurationMax = 3.0,
        wanderDurationMin = 0.4,
        wanderDurationMax = 1.2,
    },
    hurtbox = {
        radius = 7,
        offsetY = TORSO_OFFSET_Y,
        damageable = false,
        knockbackScale = 0.6,
    },
    shadow = {
        spriteKey = "shadow-large",
        offsetY = -1,
    },
    onInteract = function(npc, interactor)
        if interactor then
            npc:facePosition(interactor:getPosition())
        end
        npc:changeState(NpcIdleState.STATE_NAME)
    end,
    tags = { "friendly" },
    colliderTags = { "pushable" },
})

return npcs
