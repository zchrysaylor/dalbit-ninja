---@class DamageSourceConfig
---@field type string Damage type this source deals.
---@field amount? number Damage amount dealt. Defaults to 1.
---@field knockbackSpeed? number Knockback speed applied by this damage source. Defaults to 200.
---@field stunDuration? number Seconds the target's AI is suspended so knockback plays out. Defaults to 0.1.
---@field hitstopDuration? number Seconds the realm freezes when this lands. Defaults to 0 (no freeze).

---@class DamageSource
---@field type string Damage type this source deals.
---@field amount number Damage amount dealt.
---@field knockbackSpeed number Knockback speed applied by this damage source.
---@field stunDuration number Seconds the target's AI is suspended so knockback plays out.
---@field hitstopDuration number Seconds the realm freezes when this lands.

---@class damage
local damage = {}

---Damage types describe what kind of damage is dealt. Hurtboxes may optionally filter by type.
---Who may damage whom is decided by teams, not types.
---@type table<string, string>
damage.TYPES = {
    PHYSICAL = "physical",
    MELEE = "melee",
    ENVIRONMENT = "environment",
}

---Teams decide allegiance: a hitbox never damages a hurtbox on its own team.
---A hitbox with no team (e.g. environmental hazards) damages every team.
---@type table<string, string>
damage.TEAMS = {
    PLAYER = "player",
    ENEMY = "enemy",
}

---Build a lookup set from a constant table's values.
---@param constants table<string, string>
---@return table<string, boolean>
local function toSet(constants)
    local set = {}
    for _, value in pairs(constants) do
        set[value] = true
    end
    return set
end

local VALID_TYPES = toSet(damage.TYPES)
local VALID_TEAMS = toSet(damage.TEAMS)

---Assert that a damage type is registered; invalid types are data/setup errors.
---@param damageType string
---@return nil
function damage.assertValidType(damageType)
    assert(VALID_TYPES[damageType], "Invalid damage type: " .. tostring(damageType))
end

---Assert that a team is registered; invalid teams are data/setup errors.
---@param team string
---@return nil
function damage.assertValidTeam(team)
    assert(VALID_TEAMS[team], "Invalid team: " .. tostring(team))
end

---Normalize an optional damage source config, asserting when a provided source is malformed.
---@param damageSource DamageSourceConfig?
---@return DamageSource?
function damage.normalizeSource(damageSource)
    if not damageSource then
        return nil
    end

    assert(damageSource.type, "DamageSource must have at least a type")
    damage.assertValidType(damageSource.type)

    return {
        type = damageSource.type,
        amount = damageSource.amount or 1,
        knockbackSpeed = damageSource.knockbackSpeed or 200,
        stunDuration = damageSource.stunDuration or 0.1,
        hitstopDuration = damageSource.hitstopDuration or 0,
    }
end

return damage
