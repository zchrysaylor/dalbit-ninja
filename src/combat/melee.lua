--- Shared melee swing rules used by every melee weapon.
---@class melee
local melee = {}

---Create the active slash-arc hitbox for one melee swing in front of the attacker.
---The wielder destroys it when the swing ends; each target is hit at most once per swing,
---and static non-sensor geometry between wielder and target blocks the hit.
---@param attacker Soul Entity performing the swing.
---@param weapon MeleeWeapon Swung melee weapon.
---@param dirX number Swing direction X component (normalized).
---@param dirY number Swing direction Y component (normalized).
---@return Hitbox
function melee.createSwingHitbox(attacker, weapon, dirX, dirY)
    return Hitbox.new(attacker, {
        arc = {
            dirX = dirX,
            dirY = dirY,
            radius = weapon.arc.radius,
            spread = weapon.arc.spread,
            backOffset = weapon.arc.backOffset,
        },
        damageSource = weapon.damageSource,
        hitOnce = true,
        requiresLineOfSight = true,
    })
end

return melee
