---Scantling for the red camo chase Npc.
---@class CamoRedScantling : SoulScantling
local camoRed = {}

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
        -- Hurtbox and contact hitbox both roughly cover the 14x16 body.
        hurtbox = {
            radius = 7,
        },
        hitbox = {
            radius = 7,
            damageSource = {
                type = Damage.TYPES.PHYSICAL,
                amount = 1,
                knockbackSpeed = 200,
            },
        },
        tags = { "soul", "hostile" },
    })
    npc:setChaseTarget(ctx.player)
    return npc
end

return camoRed
