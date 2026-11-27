-- TODO: cycle through bodily strike animations (punch, kick, headbutt, ...) once art exists.
-- Every strike shares this data; only the animation should differ.
---Weaponless bodily strike.
---@class UnarmedWeapon : MeleeWeapon
local unarmed = {
    name = "unarmed",
    radius = 8,
    offset = 6,
    cooldown = 0.3,
    swingDuration = 0.15,
    damageSource = {
        type = Damage.TYPES.PHYSICAL,
        amount = 1,
        knockbackSpeed = 150,
    },
}

return unarmed
