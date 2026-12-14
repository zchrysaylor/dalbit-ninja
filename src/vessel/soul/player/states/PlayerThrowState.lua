local BaseState = require("src.state.BaseState")

---@class PlayerThrowStateOpts : PlayerAttackStateOpts
---@field targetWorldZ? number Optional lower target height in pixels for downhill ranged throws.
---@field targetDist? number Optional ground-plane distance from player to ranged target in pixels.
---@field isDownhill? boolean True when a ranged throw targets a lower surface or entity.

---Throw recovery: fires the ranged weapon on entry and pushes the player back opposite the throw.
---The recoil decays over the recovery while movement input steers at reduced speed
---(see `Player:steerDuringAction`).
---@class PlayerThrowState : BaseState
---@field player Player
---@field weapon RangedWeapon
---@field elapsed number Seconds since the throw.
local PlayerThrowState = {}
PlayerThrowState.__index = PlayerThrowState
setmetatable(PlayerThrowState, { __index = BaseState })

PlayerThrowState.STATE_NAME = "throw"

---Fire the weapon toward the given direction and apply recoil.
---@param opts PlayerThrowStateOpts
---@return nil
function PlayerThrowState:enterState(opts)
    local weapon = WeaponRegistry.ranged[opts.weaponName]
    assert(weapon, "PlayerThrowState requires a registered ranged weapon")

    self.weapon = weapon
    self.elapsed = 0

    self.player:beginAction(opts.dirX, opts.dirY, "throw")
    self.player:fireRangedWeapon(
        opts.weaponName,
        opts.dirX,
        opts.dirY,
        opts.targetWorldZ,
        opts.targetDist,
        opts.isDownhill
    )
    self.player:setImpulse(-opts.dirX * weapon.recoilSpeed, -opts.dirY * weapon.recoilSpeed)
end

---Steer through the recoil, then hand control back to movement.
---@param dt number Delta time in seconds
---@return nil
function PlayerThrowState:update(dt)
    self.elapsed = self.elapsed + dt
    if self.elapsed >= self.weapon.recoveryDuration then
        self.player:returnToMovement()
        return
    end

    self.player:steerDuringAction(dt)
end

---Create a new PlayerThrowState
---@param player Player
---@return PlayerThrowState
function PlayerThrowState.new(player)
    local self = BaseState.new(PlayerThrowState)
    self.stateName = PlayerThrowState.STATE_NAME
    self.player = player
    return self
end

return PlayerThrowState
