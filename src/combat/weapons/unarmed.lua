-- TODO: cycle through bodily strike animations (punch, kick, headbutt, ...) once art exists.
-- Every strike shares this data; only the animation should differ.
---Weaponless bodily strike.
---@class UnarmedWeapon : MeleeWeapon
local unarmed = {
    name = "unarmed",
    arc = {
        radius = 16,
        spread = math.pi * 2 / 3,
        backOffset = 2,
    },
    windupDuration = 0.075,
    lungeSpeed = 90,
    swingDuration = 0.1,
    recoveryDuration = 0.2,
    damageSource = {
        type = Damage.TYPES.PHYSICAL,
        amount = 1,
        knockbackSpeed = 150,
        stunDuration = 0.1,
        hitstopDuration = 0.05,
    },
}

return unarmed
