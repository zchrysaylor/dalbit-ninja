---Vessel combat hooks used by `Combat` when resolving a HurtBox's owner.
---@class Vessel
---@field hurt fun(self: Vessel, hit: DamageHit): nil
---@field nudge fun(self: Vessel, hit: DamageHit): nil

---@class HurtBoxConfig
---@field radius? number Hurt radius in pixels. Defaults to 5.
---@field offsetX? number Horizontal offset from the owner's body center.
---@field offsetY? number Vertical offset from the owner's body center.
---@field damageTypes? string[] Accepted damage types; omit to accept every type.
---@field damageable? boolean Whether hits deal damage and trigger hit effects. Defaults to true; false nudges only.
---@field knockbackScale? number Multiplier on incoming knockback speed. Defaults to 1.

---Damage-receiving circle sensor attached to its owner's physics body.
---Allegiance comes from the owner's team, so a team change applies immediately.
---@class HurtBox
---@field owner Vessel Owning vessel that receives damage through this hurtbox.
---@field fixture love.Fixture Sensor fixture on the owner's body.
---@field damageTypes? table<string, boolean> Accepted damage types; nil accepts every type.
---@field damageable boolean Whether hits deal damage and trigger hit effects.
---@field knockbackScale number Multiplier on incoming knockback speed.
local HurtBox = {}
HurtBox.__index = HurtBox

---Return the team this hurtbox belongs to.
---@return string?
function HurtBox:getTeam()
    return self.owner.team
end

---Return whether this hurtbox accepts the given damage type.
---@param damageType string
---@return boolean
function HurtBox:acceptsType(damageType)
    return self.damageTypes == nil or self.damageTypes[damageType] == true
end

---Create a new hurtbox on the owner's body.
---@param owner Vessel
---@param opts HurtBoxConfig
---@return HurtBox
function HurtBox.new(owner, opts)
    local self = setmetatable({}, HurtBox)
    assert(owner, "HurtBox must have an owner.")
    self.owner = owner
    self.damageable = opts.damageable ~= false
    self.knockbackScale = opts.knockbackScale or 1

    if opts.damageTypes then
        self.damageTypes = {}
        for _, damageType in ipairs(opts.damageTypes) do
            Damage.assertValidType(damageType)
            self.damageTypes[damageType] = true
        end
    end

    self.fixture = owner.collider:addCircleSensor({
        radius = opts.radius or 5,
        offsetX = opts.offsetX,
        offsetY = opts.offsetY,
        category = COLLISION_CATEGORY_HURTBOX,
        mask = COLLISION_CATEGORY_HITBOX,
        userData = self,
    })

    return self
end

return HurtBox
