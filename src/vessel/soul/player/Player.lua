local Soul = require("src.vessel.soul.Soul")

---@class PlayerAnimations : table<string, any>
---@field down any Down-facing animation.
---@field downLeft any Down-left animation.
---@field left any Left-facing animation.
---@field upLeft any Up-left animation.
---@field up any Up-facing animation.
---@field upRight any Up-right animation.
---@field right any Right-facing animation.
---@field downRight any Down-right animation.
---@field current any Active animation.

---@alias PlayerDirection "up"|"down"|"left"|"right"|"upLeft"|"upRight"|"downLeft"|"downRight"

---@class PlayerDef : SoulDef
---@field dirX? number Initial X move direction.
---@field dirY? number Initial Y move direction.

---@class PlayerInventory
---@field equippedRangedWeapon? string Registry name for the equipped ranged weapon.
---@field equippedMeleeWeapon? string Registry name for the equipped melee weapon.

---@class Player : Soul
---@field dirX number Current X move direction.
---@field dirY number Current Y move direction.
---@field direction? PlayerDirection Persisted facing direction.
---@field animations PlayerAnimations Player animation set.
---@field damagedTimer number Invincibility time left.
---@field damagedFlashTimer number Flash interval time left.
---@field damagedFlashVisible boolean Whether flash is visible.
---@field stunTimer number Stun time left.
---@field inventory PlayerInventory Equipped items and weapons.
-- TODO: these need to be in some kind of shared config (so for ex player stats can be modified)
-- And state can be saved via json configs
---@field meleeCooldown number Time until another melee attack is allowed.
---@field meleeSwingTimer number Remaining swing animation time.
---@field meleeSwingAngle number Facing angle captured when the swing starts.
---@field meleeHitbox? Hitbox Active swing hitbox; exists only while meleeSwingTimer > 0.
local Player = {}
Player.__index = Player
setmetatable(Player, { __index = Soul })

local ANIMATION_SPEED = 0.1
local INTERACT_RADIUS = 8
local INTERACT_OFFSET = 6
local DIAGONAL_UNIT = 1 / math.sqrt(2)
local FACING_OFFSETS = {
    up = { x = 0, y = -1 },
    down = { x = 0, y = 1 },
    left = { x = -1, y = 0 },
    right = { x = 1, y = 0 },
    upLeft = { x = -DIAGONAL_UNIT, y = -DIAGONAL_UNIT },
    upRight = { x = DIAGONAL_UNIT, y = -DIAGONAL_UNIT },
    downLeft = { x = -DIAGONAL_UNIT, y = DIAGONAL_UNIT },
    downRight = { x = DIAGONAL_UNIT, y = DIAGONAL_UNIT },
}
local INVINCIBLE_DURATION = 2.0
local FLASH_INTERVAL = 0.05
local STUN_DURATION = 0.1
local PLAYER_LINEAR_DAMPING = 7

---Build the 8-directional animation set from the player sprite sheet.
---Overrides Soul:createAnimations() to add diagonal directions.
---@return nil
function Player:createAnimations()
    self.grid = Anim8.newGrid(self.width, self.height, self.spriteSheet:getWidth(), self.spriteSheet:getHeight())
    self.animations.down = Anim8.newAnimation(self.grid("1-4", 1), ANIMATION_SPEED)
    self.animations.downLeft = Anim8.newAnimation(self.grid("1-4", 2), ANIMATION_SPEED)
    self.animations.left = Anim8.newAnimation(self.grid("1-4", 3), ANIMATION_SPEED)
    self.animations.upLeft = Anim8.newAnimation(self.grid("1-4", 4), ANIMATION_SPEED)
    self.animations.up = Anim8.newAnimation(self.grid("1-4", 5), ANIMATION_SPEED)
    self.animations.upRight = Anim8.newAnimation(self.grid("1-4", 6), ANIMATION_SPEED)
    self.animations.right = Anim8.newAnimation(self.grid("1-4", 7), ANIMATION_SPEED)
    self.animations.downRight = Anim8.newAnimation(self.grid("1-4", 8), ANIMATION_SPEED)
    self.animations.current = self.animations.down
end

---Build the state machine.
---Overrides Vessel:createStateMachine() to wire player-specific states.
---@return nil
function Player:createStateMachine()
    self.stateMachine = StateMachine.new({
        [PlayerIdleState.STATE_NAME] = function()
            return PlayerIdleState.new(self)
        end,
        [PlayerWalkState.STATE_NAME] = function()
            return PlayerWalkState.new(self)
        end,
        [PlayerHurtState.STATE_NAME] = function()
            return PlayerHurtState.new(self)
        end,
    })
end

---Switch the active animation to match the player's current move vector.
---Falls back to persisted facing when the player is idle.
---@return nil
function Player:syncDirectionalAnimation()
    local dirX = self.dirX or 0
    local dirY = self.dirY or 0

    if dirX ~= 0 and dirY ~= 0 then
        if dirY < 0 then
            self.animations.current = dirX < 0 and self.animations.upLeft or self.animations.upRight
        else
            self.animations.current = dirX < 0 and self.animations.downLeft or self.animations.downRight
        end
        return
    end

    if dirY ~= 0 then
        self.animations.current = dirY < 0 and self.animations.up or self.animations.down
        return
    end

    if dirX ~= 0 then
        self.animations.current = dirX < 0 and self.animations.left or self.animations.right
        return
    end

    Soul.syncDirectionalAnimation(self)
end

---Update the player's persisted facing direction from an 8-direction movement vector.
---@param dirX number
---@param dirY number
---@return nil
function Player:setFacingFromVector(dirX, dirY)
    if dirX == 0 and dirY == 0 then
        return
    end

    if dirX ~= 0 and dirY ~= 0 then
        if dirY < 0 then
            self.direction = dirX < 0 and "upLeft" or "upRight"
        else
            self.direction = dirX < 0 and "downLeft" or "downRight"
        end
        return
    end

    Soul.setFacingFromVector(self, dirX, dirY)
end

---Apply current directional input to movement fields and persisted facing.
---@return boolean True when directional input is active.
function Player:applyInputDirection()
    local dirX, dirY, isMoving = Input.getDirection()
    if not isMoving then
        return false
    end

    self.dirX = dirX
    self.dirY = dirY
    self:setFacingFromVector(dirX, dirY)
    return true
end

---Query nearby interactables in front of the player's persisted facing direction.
---@return nil
function Player:interact()
    local world = self.collider.body:getWorld()
    local px, py = self.collider:getPosition()

    -- offset the query circle in the direction the player faces
    local facing = FACING_OFFSETS[self.direction or "down"] or FACING_OFFSETS.down
    local offX = facing.x * INTERACT_OFFSET
    local offY = facing.y * INTERACT_OFFSET

    local x = px + offX
    local y = py + offY
    local interactables = Collision.queryCircleArea(world, x, y, INTERACT_RADIUS, function(collider)
        return collider:hasTag("interactable")
    end)

    for _, c in ipairs(interactables) do
        if c.owner and c.owner.interact then
            c.owner:interact()
        end
    end
end

---Return the equipped melee weapon definition, if any.
---@return MeleeWeapon?
function Player:getEquippedMeleeWeapon()
    local weaponName = self.inventory.equippedMeleeWeapon
    if not weaponName then
        return nil
    end

    return WeaponRegistry.melee[weaponName]
end

---Remove the active melee swing hitbox, if any.
---@return nil
function Player:endMeleeSwing()
    if self.meleeHitbox then
        self.meleeHitbox:destroy()
        self.meleeHitbox = nil
    end
end

---Swing the equipped melee weapon in the facing direction, respecting cooldown.
---The swing hitbox stays active for the weapon's swingDuration and hits each target once.
---@return nil
function Player:meleeAttack()
    if self.meleeCooldown > 0 or self.stunTimer > 0 or self:isDead() or self:isRemoved() then
        return
    end

    local weapon = self:getEquippedMeleeWeapon()
    if not weapon then
        return
    end

    local facing = FACING_OFFSETS[self.direction or "down"] or FACING_OFFSETS.down

    self.meleeCooldown = weapon.cooldown
    self.meleeSwingTimer = weapon.swingDuration
    self.meleeSwingAngle = math.atan2(facing.y, facing.x)

    self:endMeleeSwing()
    self.meleeHitbox = Melee.createSwingHitbox(self, weapon, facing.x, facing.y)
end

---Request firing the currently equipped ranged weapon in the facing direction.
---@return nil
function Player:fireProjectile()
    local weaponName = self.inventory.equippedRangedWeapon
    if not weaponName then
        return
    end

    local weapon = WeaponRegistry.ranged[weaponName]
    if not weapon then
        return
    end

    local px, py = self:getPosition()
    local facing = FACING_OFFSETS[self.direction or "down"] or FACING_OFFSETS.down

    ---@type ProjectileSpawnDef
    local projectileDef = {
        weaponName = weaponName,
        x = px,
        y = py,
        dirX = facing.x,
        dirY = facing.y,
        offset = weapon.spawnOffset,
        owner = self,
    }

    Herald.decree(Events.REALM_FIRE_PROJECTILE, projectileDef)
end

---Return whether the player can currently take damage.
---@return boolean
function Player:canTakeDamage()
    -- TODO: investigate if timers can be better managed (i.e. in src/engine, use knife or hump timer as inspo)
    return self.damagedTimer <= 0
end

---Apply damage, knock the player away from the hit source, and enter the hurt state.
---@param hit DamageHit
---@return nil
function Player:hurt(hit)
    if self.damagedTimer > 0 then
        return
    end

    Lens.shake()
    self:applyKnockback(hit.x, hit.y, hit.knockbackSpeed)

    self.stunTimer = STUN_DURATION
    self.damagedTimer = INVINCIBLE_DURATION
    self.health = self.health - hit.damage
    self:changeState(PlayerHurtState.STATE_NAME)
end

---Advance the player's invincibility flash and stun timers.
---@param dt number Delta time in seconds
---@return nil
function Player:updateDamageTimers(dt)
    if self.damagedTimer > 0 then
        self.damagedTimer = self.damagedTimer - dt
        self.damagedFlashTimer = self.damagedFlashTimer - dt
        if self.damagedFlashTimer <= 0 then
            self.damagedFlashTimer = FLASH_INTERVAL
            self.damagedFlashVisible = not self.damagedFlashVisible
        end
        if self.damagedTimer <= 0 then
            self.damagedTimer = 0
            self.damagedFlashVisible = true
        end
    end

    if self.stunTimer > 0 then
        self.stunTimer = self.stunTimer - dt
        if self.stunTimer <= 0 then
            self.stunTimer = 0
        end
    end
end

---Advance melee timers alongside the active player state.
---@param dt number Delta time in seconds.
---@return nil
function Player:update(dt)
    self.meleeCooldown = math.max(0, self.meleeCooldown - dt)
    self.meleeSwingTimer = math.max(0, self.meleeSwingTimer - dt)
    if self.meleeSwingTimer == 0 then
        self:endMeleeSwing()
    end
    Soul.update(self, dt)
end

---Draw the player, flashing while invincible after taking damage.
---@return nil
function Player:draw()
    if self.damagedTimer > 0 then
        local alpha = self.damagedFlashVisible and 0.8 or 0.5
        Util.safeDraw(function()
            love.graphics.setColor(1, 1, 1, alpha)
            Soul.draw(self)
        end)
    else
        Soul.draw(self)
    end

    local meleeWeapon = self:getEquippedMeleeWeapon()
    if self.meleeSwingTimer > 0 and meleeWeapon then
        Util.safeDraw(function()
            local progress = 1 - self.meleeSwingTimer / meleeWeapon.swingDuration
            local angle = self.meleeSwingAngle + (progress - 0.5) * math.pi
            local px, py = self:getPosition()
            local color = GTheme.colors.meleeSwing
            love.graphics.setColor(color[1], color[2], color[3], color[4] * (1 - progress))
            love.graphics.setLineWidth(2)
            love.graphics.arc(
                "line",
                "open",
                px,
                py,
                meleeWeapon.offset + meleeWeapon.radius,
                angle - math.pi / 4,
                angle + math.pi / 4
            )
        end)
    end
end

---Create a new Player.
---@param def PlayerDef
---@return Player
function Player.new(def)
    local soulDef = Util.shallowCopy(def)
    soulDef.linearDamping = PLAYER_LINEAR_DAMPING
    soulDef.team = def.team or Damage.TEAMS.PLAYER
    local self = Soul.new(soulDef, Player)
    self:changeState(PlayerIdleState.STATE_NAME)

    self.health = def.health or 4
    self.damagedTimer = 0
    self.damagedFlashTimer = 0
    self.damagedFlashVisible = true
    self.stunTimer = 0
    self.meleeCooldown = 0
    self.meleeSwingTimer = 0
    self.meleeSwingAngle = 0

    -- TODO: refactor into more robust weapon management system
    -- And we shouldn't hardcode weapons here, we should pass in the def
    self.inventory = {
        equippedRangedWeapon = WeaponRegistry.ranged.shuriken.name,
        equippedMeleeWeapon = WeaponRegistry.melee.unarmed.name,
    }

    self.dirX = def.dirX or 0
    self.dirY = def.dirY or 1
    self:setFacingFromVector(self.dirX, self.dirY)
    self:syncDirectionalAnimation()

    return self
end

return Player
