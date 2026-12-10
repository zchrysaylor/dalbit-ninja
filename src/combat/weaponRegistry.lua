---@class WeaponSpawnContext
---@field physics physics Physics instance used to create weapon colliders.

---@class WeaponSpawnOpts
---@field x number Spawn X position.
---@field y number Spawn Y position.
---@field elevation? number Supporting surface height in pixels.
---@field z? number Launch height in pixels above `elevation`.
---@field launchWorldZ? number Absolute launch height in pixels.
---@field dropCoeff? number Parabolic downhill drop coefficient (`0` for flat flight).
---@field dropStartDist? number Horizontal travel distance before downhill descent begins.
---@field dirX number Launch direction X component.
---@field dirY number Launch direction Y component.
---@field owner? any Entity that used the weapon.

---Weapon that fires a Projectile.
---@class RangedWeapon
---@field name string Stable registry/inventory name for this weapon.
---@field spawnOffset number Distance from owner center to spawn fired projectiles.
---@field hitRadius? number Projectile hit and rim-clearance radius in pixels (defaults to 0 when omitted).
---@field aimSprite? string `GArt` key drawn in the wielder's hand while holding to aim.
---@field aimScale? number Scale of the aim sprite. Defaults to 1.
---@field aimOffset? number Distance from owner center to the aim sprite. Defaults to 0.
---@field recoilSpeed number Speed the wielder is pushed opposite the throw, in pixels/sec.
---@field recoveryDuration number Seconds after a throw before the wielder can act again.
---@field spawn fun(ctx: WeaponSpawnContext, opts: WeaponSpawnOpts): Projectile

---Weapon swung in front of the wielder; each swing is an active hitbox (see `Melee.createSwingHitbox`).
---A swing runs windup (lunge) -> strike (hitbox for swingDuration) -> recovery.
---@class MeleeWeapon
---@field name string Stable registry/inventory name for this weapon.
---@field arc ArcShape Slash arc hit shape; it opens toward the swing direction.
---@field windupDuration number Seconds of forward lunge before the strike.
---@field lungeSpeed number Forward speed during the windup, in pixels/sec.
---@field swingDuration number Seconds the swing hitbox and visual stay active after the strike.
---@field recoveryDuration number Seconds after the strike before the wielder can act again.
---@field damageSource DamageSourceConfig Damage dealt by each swing. Team comes from the wielder.

---@class WeaponRegistry
---@field ranged table<string, RangedWeapon>
---@field melee table<string, MeleeWeapon>

local shuriken = require("src.combat.weapons.shuriken")
local unarmed = require("src.combat.weapons.unarmed")

---@type WeaponRegistry
return {
    ranged = {
        [shuriken.name] = shuriken,
    },
    melee = {
        [unarmed.name] = unarmed,
    },
}
