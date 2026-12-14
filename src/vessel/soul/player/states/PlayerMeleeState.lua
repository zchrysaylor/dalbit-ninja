local BaseState = require("src.state.BaseState")

---@class PlayerAttackStateOpts
---@field weaponName string Weapon registry name.
---@field dirX number Attack direction X component (normalized).
---@field dirY number Attack direction Y component (normalized).

---Committed melee swing: the player lunges forward during the windup, strikes with a hitbox that
---stays active for the weapon's swingDuration, then recovers. Movement input steers at reduced
---speed throughout (see `Player:steerDuringAction`).
---@class PlayerMeleeState : BaseState
---@field player Player
---@field weapon MeleeWeapon
---@field dirX number Swing direction X component.
---@field dirY number Swing direction Y component.
---@field elapsed number Seconds since the swing started.
---@field hasStruck boolean Whether the windup finished and the strike happened.
---@field hitbox? Hitbox Swing hitbox; exists only during the strike window.
---@field sweepSign number 1 or -1; alternates each swing so combos sweep back and forth.
local PlayerMeleeState = {}
PlayerMeleeState.__index = PlayerMeleeState
setmetatable(PlayerMeleeState, { __index = BaseState })

PlayerMeleeState.STATE_NAME = "melee"

---Start the swing toward the given direction.
---@param opts PlayerAttackStateOpts
---@return nil
function PlayerMeleeState:enterState(opts)
    local weapon = WeaponRegistry.melee[opts.weaponName]
    assert(weapon, "PlayerMeleeState requires a registered melee weapon")

    self.weapon = weapon
    self.dirX = opts.dirX
    self.dirY = opts.dirY
    self.elapsed = 0
    self.hasStruck = false

    self.player.comboCount = self.player.comboCount + 1
    self.sweepSign = self.player.comboCount % 2 == 0 and 1 or -1

    self.player:beginAction(self.dirX, self.dirY, "windup")
end

---Remove the swing hitbox, including when the swing is interrupted (e.g. by getting hurt).
---@return nil
function PlayerMeleeState:exitState()
    self:endStrike()
end

---Create the swing hitbox and stop the lunge dead, like a planted strike.
---@return nil
function PlayerMeleeState:strike()
    self.hasStruck = true
    self.player:playPose(self.sweepSign == 1 and "backswing" or "swing")
    self.player:setImpulse(0, 0)
    self.hitbox = Melee.createSwingHitbox(self.player, self.weapon, self.dirX, self.dirY, Player.CHEST_OFFSET_Y)
end

---Destroy the active melee swing hitbox, if present.
---@return nil
function PlayerMeleeState:endStrike()
    if self.hitbox then
        self.hitbox:destroy()
        self.hitbox = nil
    end
end

---Advance windup -> strike -> recovery, then hand control back to movement.
---@param dt number Delta time in seconds
---@return nil
function PlayerMeleeState:update(dt)
    local weapon = self.weapon
    self.elapsed = self.elapsed + dt

    if not self.hasStruck then
        if self.elapsed >= weapon.windupDuration then
            self:strike()
        else
            self.player:setImpulse(self.dirX * weapon.lungeSpeed, self.dirY * weapon.lungeSpeed)
        end
    end

    local strikeElapsed = self.elapsed - weapon.windupDuration
    if self.hitbox and strikeElapsed >= weapon.swingDuration then
        self:endStrike()
        self.player:playPose("recover")
    end

    if strikeElapsed >= weapon.recoveryDuration then
        self.player:returnToMovement()
        return
    end

    self.player:steerDuringAction(dt)
end

---Draw the swing as an arc band sweeping across the weapon's reach while the hitbox is active.
---@return nil
function PlayerMeleeState:draw()
    if not self.hitbox then
        return
    end

    local progress = (self.elapsed - self.weapon.windupDuration) / self.weapon.swingDuration
    local reach, spread = self.weapon.arc.radius, self.weapon.arc.spread
    local centerAngle = math.atan2(self.dirY, self.dirX)
    local sweepAngle = centerAngle + self.sweepSign * (progress - 0.5) * spread
    local halfWidth = spread / 4
    local px, py = self.player:getWeaponDrawPosition()

    Util.safeDraw(function()
        local color = GTheme.colors.meleeSwing
        love.graphics.setColor(color[1], color[2], color[3], color[4] * (1 - progress))
        love.graphics.setLineWidth(2)
        love.graphics.arc("line", "open", px, py, reach, sweepAngle - halfWidth, sweepAngle + halfWidth)
    end)
end

---Create a new PlayerMeleeState
---@param player Player
---@return PlayerMeleeState
function PlayerMeleeState.new(player)
    local self = BaseState.new(PlayerMeleeState)
    self.stateName = PlayerMeleeState.STATE_NAME
    self.player = player
    return self
end

return PlayerMeleeState
