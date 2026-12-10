-- TODO: add animation so that if lifetime over or collides with wall, looks halfway stuck
-- in wall or ground
-- TODO: sprite doesn't appear when player is against a wall, offset too large
---Thrown shuriken that spawns a spinning Projectile.
---@class ShurikenWeapon : RangedWeapon
local shuriken = {
    name = "shuriken",
    spawnOffset = 12,
    hitRadius = 3,
    aimSprite = "shuriken",
    aimScale = 0.5,
    aimOffset = 7,
    recoilSpeed = 120,
    recoveryDuration = 0.25,
}

---Create a shuriken projectile from generic Projectile behavior.
---@param ctx WeaponSpawnContext
---@param opts WeaponSpawnOpts
---@return Projectile
function shuriken.spawn(ctx, opts)
    return Projectile.new({
        name = shuriken.name,
        x = opts.x,
        y = opts.y,
        elevation = opts.elevation,
        z = opts.z,
        launchWorldZ = opts.launchWorldZ,
        dropCoeff = opts.dropCoeff,
        dropStartDist = opts.dropStartDist,
        zHeight = 6,
        width = 4,
        height = 4,
        spriteSheet = GArt["shuriken"],
        physics = ctx.physics,
        owner = opts.owner,
        dirX = opts.dirX,
        dirY = opts.dirY,
        speed = 250,
        lifetime = 2.0,
        rotationSpeed = 20,
        scale = 0.5,
        hitRadius = shuriken.hitRadius,
        linearDamping = 0.5,
        shadow = {
            sprite = GArt["shadow-small"],
            offsetY = 2,
        },
        damageSource = {
            type = Damage.TYPES.PHYSICAL,
            amount = 1,
            knockbackSpeed = 150,
            stunDuration = 0.1,
            hitstopDuration = 0.05,
        },
    })
end

return shuriken
