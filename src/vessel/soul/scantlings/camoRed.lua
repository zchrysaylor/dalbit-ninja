---Scantling for the red camo chase Npc.
---@class CamoRedScantling : SoulScantling
local camoRed = {}

-- vertical shift from the foot-centered collider up to torso/cap center
local TORSO_OFFSET_Y = -3

---Spawn a red camo chase Npc from a Tiled object.
---@param ctx SoulSpawnContext Shared spawn dependencies.
---@param obj SoulMapObject Tiled map object.
---@return Npc npc The spawned Npc.
function camoRed.spawn(ctx, obj)
    local npc = Npc.new({
        x = obj.x,
        y = obj.y,
        width = 16,
        height = 16,
        colliderWidth = 10,
        colliderHeight = 8,
        originX = 8,
        originY = 12,
        speed = 50,
        spriteSheet = GArt["sprite-camo-red"],
        physics = ctx.physics,
        group = COLLISION_GROUP_PASS_THROUGH,
        ai = {
            homeX = obj.x,
            homeY = obj.y,
            type = "chase", -- TODO: set chase automaticallly if tag "hostile" is present?
            wanderRadius = 24,
            detectionRadius = 40,
            idleDurationMin = 0.5,
            idleDurationMax = 2.5,
            chaseForce = 80,
        },
        linearDamping = 2,
        -- TODO: temporary effectively-invincible health for combat testing; remove when done
        health = math.huge,
        team = Damage.TEAMS.ENEMY,
        -- Hurtbox and contact hitbox stay centered on the torso/cap above the foot collider.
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
            sprite = GArt["shadow-large"],
            offsetY = 3,
        },
        tags = { "soul", "hostile" },
    })
    npc:setChaseTarget(ctx.player)
    return npc
end

return camoRed
