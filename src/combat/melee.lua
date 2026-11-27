--- Shared melee swing rules used by every melee weapon.
---@class melee
local melee = {}

---Create the active hitbox for one melee swing in front of the attacker.
---The wielder destroys it when the swing ends; each target is hit at most once per swing,
---and static non-sensor geometry between wielder and target blocks the hit.
---@param attacker Soul Entity performing the swing.
---@param weapon MeleeWeapon Equipped melee weapon.
---@param dirX number Facing direction X component.
---@param dirY number Facing direction Y component.
---@return Hitbox
function melee.createSwingHitbox(attacker, weapon, dirX, dirY)
    return Hitbox.new(attacker, {
        radius = weapon.radius,
        offsetX = dirX * weapon.offset,
        offsetY = dirY * weapon.offset,
        damageSource = weapon.damageSource,
        hitOnce = true,
        requiresLineOfSight = true,
    })
end

return melee
