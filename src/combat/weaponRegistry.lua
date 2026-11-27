---@class WeaponSpawnContext
---@field physics physics Physics instance used to create weapon colliders.

---@class WeaponSpawnOpts
---@field x number Spawn X position.
---@field y number Spawn Y position.
---@field dirX number Launch direction X component.
---@field dirY number Launch direction Y component.
---@field owner? any Entity that used the weapon.

---Weapon that fires a Projectile.
---@class RangedWeapon
---@field name string Stable registry/inventory name for this weapon.
---@field spawnOffset number Distance from owner center to spawn fired projectiles.
---@field spawn fun(ctx: WeaponSpawnContext, opts: WeaponSpawnOpts): Projectile

---Weapon swung in front of the wielder; each swing is an active hitbox (see `Melee.createSwingHitbox`).
---@class MeleeWeapon
---@field name string Stable registry/inventory name for this weapon.
---@field radius number Swing hitbox radius in pixels.
---@field offset number Distance from wielder center to the swing hitbox center.
---@field cooldown number Seconds before another swing is allowed.
---@field swingDuration number Seconds the swing hitbox and visual stay active.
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
