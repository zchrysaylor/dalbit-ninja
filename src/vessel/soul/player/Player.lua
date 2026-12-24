local Soul = require("src.vessel.soul.Soul")
local Vessel = require("src.vessel.Vessel")
local playerAnimations = require("src.vessel.soul.player.playerAnimations")

---@alias PlayerDirection "up"|"down"|"left"|"right"|"upLeft"|"upRight"|"downLeft"|"downRight"

---@alias RangedAimResolver fun(shooter: Vessel, mouseX: number, mouseY: number, launchOffsetZ: number, fallbackDirX: number, fallbackDirY: number): RangedAimTarget

---@class PlayerDef : SoulDef
---@field dirX? number Initial X move direction.
---@field dirY? number Initial Y move direction.
---@field aimResolver? RangedAimResolver Optional callback resolving visible lower targets/surfaces for ranged aim.

---@class PlayerInventory
---@field slots table<InputAction, string> Weapon registry name equipped to each attack input.

---Ranged weapon slot currently held down; fires on release.
---@class PlayerAim
---@field slot InputAction Attack input holding the aim.
---@field weaponName string Ranged weapon registry name.
---@field heldTime number Seconds the slot has been held.

---Attack requested while the player was busy, replayed once they can act.
---@class PlayerBufferedAction
---@field stateName string Attack state to enter.
---@field weaponName string Weapon registry name.
---@field timeLeft number Seconds until the request expires.

---@class Player : Soul
---@field dirX number Current X move direction.
---@field dirY number Current Y move direction.
---@field direction? PlayerDirection Persisted facing direction.
---@field animations PlayerAnimations Player animation set.
---@field flipTimeLeft number Seconds left to turn a ground jump into one flip.
---@field wasAirborne boolean Whether the player was airborne on the previous physics step.
---@field damagedTimer number Invincibility time left.
---@field damagedFlashTimer number Flash interval time left.
---@field damagedFlashVisible boolean Whether flash is visible.
---@field stunTimer number Stun time left.
---@field inventory PlayerInventory Equipped items and weapons.
---@field aim? PlayerAim Ranged slot currently held down, if any.
---@field bufferedAction? PlayerBufferedAction Latest attack requested while busy.
---@field comboCount integer Melee swings performed; parity alternates the sweep direction.
---@field impulseX number Action-driven velocity X (lunge/recoil), layered on top of steering.
---@field impulseY number Action-driven velocity Y (lunge/recoil), layered on top of steering.
---@field aimResolver? RangedAimResolver Optional callback resolving visible lower targets/surfaces for ranged aim.
-- TODO: move player stats/config into a shared config so they can be modified and saved via JSON
local Player = {}
Player.__index = Player
setmetatable(Player, { __index = Soul })

Player.INITIAL_STATE = PlayerIdleState.STATE_NAME
Player.SPRITE = playerAnimations.SPRITE
-- vertical shift from the foot-centered physics body up to chest height (shared by hurtbox,
-- aimed weapons, melee slash arcs, and projectile launch z)
Player.CHEST_OFFSET_Y = -3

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
local PLAYER_LINEAR_DAMPING = 7
-- Velocity response times in seconds. Releasing at full speed coasts speed * STOP_RESPONSE (~3px).
local WALK_RESPONSE = 1 / 30
local STOP_RESPONSE = 0.06
local STOP_SPEED = 1
local FLIP_WINDOW = 0.6
local FLIP_EXTRA_HEIGHT = 2 * TILE_Z
-- much heavier than default dynamic NPCs (density 1) so the player can smoothly push them
-- aside while wandering NPCs stop cleanly against a stationary player instead of shoving them
local PLAYER_DENSITY = 50
-- holding a ranged slot longer than this shows the aim; releasing sooner is a quick throw
local AIM_HOLD_THRESHOLD = 0.15
-- attacks requested while busy are replayed if the player becomes free within this window
local ACTION_BUFFER_DURATION = 0.25
-- fraction of walk speed available for steering during attacks and recoil
local ACTION_MOVE_SPEED_FACTOR = 0.5
-- Box2D-style linear damping applied to lunge/recoil impulses (distance ~ speed / damping)
local IMPULSE_DAMPING = 12
-- clockwise from +X (screen Y points down), indexed by octant of the facing angle
local OCTANT_DIRECTIONS = { "right", "downRight", "down", "downLeft", "left", "upLeft", "up", "upRight" }

---Build both views of the player. The eight gameplay directions are independent of these views.
---@return nil
function Player:createAnimations()
    self.grid, self.animations = playerAnimations.create(self.spriteSheet, self.width, self.height)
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
        [PlayerMeleeState.STATE_NAME] = function()
            return PlayerMeleeState.new(self)
        end,
        [PlayerThrowState.STATE_NAME] = function()
            return PlayerThrowState.new(self)
        end,
    })
end

---Only upward directions show the back. Straight up and down keep the last horizontal mirror.
---A new pose starts at frame one. Turning preserves the exact time within a step or held frame.
---@param pose PlayerPose
---@return nil
function Player:playPose(pose)
    local animations = self.animations
    local facing = FACING_OFFSETS[self.direction or "down"]
    if facing.x ~= 0 then
        animations.left = facing.x < 0
    end
    local view = facing.y < 0 and animations.back or animations.front
    local animation = view[pose]
    if animation ~= animations.current then
        local elapsed = pose == animations.pose and animations.current.timer or 0
        animations.pose = pose
        animations.current = animation
        if #animation.frames > 1 then
            animation:gotoFrame(1)
            animation:resume()
            animation:update(elapsed)
        else
            animation:pauseAtStart()
        end
    end
    if animation.flippedH ~= animations.left then
        animation:flipH()
    end
end

---Turn the current pose toward the persisted movement or aim direction.
---@return nil
function Player:syncDirectionalAnimation()
    self:playPose(self.animations.pose)
end

---Keep inherited `Soul:refreshAnimation` callers safe for one-shot (`pauseAtEnd`) poses.
---@return nil
function Player:refreshAnimation()
    self:syncDirectionalAnimation()
end

---Select the airborne, landing, or ground pose for a movement state (`idle` or `walk`).
---@param walking boolean True when called from `PlayerWalkState`.
---@return nil
function Player:refreshMovementPose(walking)
    local pose = self.animations.pose
    if self.isAirborne then
        if pose == "flip" and self.animations.current.status == "playing" then
            self:syncDirectionalAnimation()
        else
            -- Open the arms straight out of the spin, even if the apex is still a few frames away.
            self:playPose(self.vz > 0 and self.flipTimeLeft > 0 and "jump" or "fall")
        end
    elseif self.wasAirborne then
        self:playPose(walking and "landStep" or "stop")
    elseif pose == "landStep" and self.animations.current.status == "playing" then
        self:syncDirectionalAnimation()
    elseif walking then
        self:playPose("walk")
    elseif pose == "walk" then
        self:playPose("stop")
        -- Skip the landing bend and start on the standing frame.
        self.animations.current:gotoFrame(2)
    elseif pose ~= "stop" or self.animations.current.status == "paused" then
        self:playPose("idle")
    else
        self:syncDirectionalAnimation()
    end
end

---Update airborne timers and let the active state react to resolved ground height.
---@param dt number
---@return nil
function Player:postPhysicsUpdate(dt)
    if self:isRemoved() then
        return
    end

    self.flipTimeLeft = self.isAirborne and math.max(0, self.flipTimeLeft - dt) or 0
    Soul.postPhysicsUpdate(self, dt)
    self.wasAirborne = self.isAirborne
end

---Reset position, height, velocity, pose, and transient input/combat state when entering a map.
---@param x number
---@param y number
---@param elevation number Supporting surface height in pixels.
---@return nil
function Player:resetForMap(x, y, elevation)
    self:setPosition(x, y)
    self:syncPosition()
    self.elevation = elevation
    self.z = 0
    self.vz = 0
    self.isAirborne = false
    self.wasAirborne = false
    self.flipTimeLeft = 0
    self.supportId = nil
    self.supportPlatform = nil
    self.drawOffsetY = 0
    self:setLinearVelocity(0, 0)
    self:setImpulse(0, 0)
    self.bufferedAction = nil
    self.aim = nil
    self.comboCount = 0
    self.stunTimer = 0
    self.damagedTimer = 0
    self.damagedFlashTimer = 0
    self.damagedFlashVisible = true
    self:playPose("idle")
    self:changeState(PlayerIdleState.STATE_NAME)
end

---Update the player's persisted facing direction to the nearest of 8 directions.
---Accepts both movement input (-1/0/1 components) and arbitrary aim vectors.
---@param dirX number
---@param dirY number
---@return nil
function Player:setFacingFromVector(dirX, dirY)
    if dirX == 0 and dirY == 0 then
        return
    end

    local octant = math.floor(math.atan2(dirY, dirX) / (math.pi / 4) + 0.5) % 8
    self.direction = OCTANT_DIRECTIONS[octant + 1]
end

---Apply current directional input to movement fields and persisted facing.
---Facing is left alone while aiming so the player keeps looking at the cursor.
---@return boolean True when directional input is active.
function Player:applyInputDirection()
    local dirX, dirY = Input.getDirection()
    self.dirX = dirX
    self.dirY = dirY
    if dirX == 0 and dirY == 0 then
        return false
    end

    if not self:isAiming() then
        self:setFacingFromVector(dirX, dirY)
    end
    return true
end

---Keep diagonal movement at the same speed as cardinal movement.
---@param speed number
---@param dirX number
---@param dirY number
---@return number vx
---@return number vy
local function moveVelocity(speed, dirX, dirY)
    if dirX ~= 0 and dirY ~= 0 then
        speed = speed * DIAGONAL_UNIT
    end

    return dirX * speed, dirY * speed
end

---Ease from the actual post-collision velocity, including on the first frame of a press or release.
---@param dt number
---@return boolean moving Whether input is steering the player.
function Player:steerMovement(dt)
    local moving = self:applyInputDirection()
    local vx, vy = self:getLinearVelocity()
    if not moving and vx * vx + vy * vy < STOP_SPEED * STOP_SPEED then
        self:setLinearVelocity(0, 0)
        return false
    end

    local targetX, targetY = moveVelocity(self.speed, self.dirX, self.dirY)
    local response = moving and WALK_RESPONSE or STOP_RESPONSE
    local blend = dt / (response + dt)
    -- Cancel Box2D's upcoming drag for steering only. Knockback and action impulses keep their damping.
    local scale = 1 + PLAYER_LINEAR_DAMPING * dt
    self:setLinearVelocity((vx + (targetX - vx) * blend) * scale, (vy + (targetY - vy) * blend) * scale)
    return moving
end

---Enter walk when directional input is held, otherwise idle. Used when an action state ends.
---@return nil
function Player:returnToMovement()
    if self:applyInputDirection() then
        self:changeState(PlayerWalkState.STATE_NAME)
        return
    end

    self:changeState(PlayerIdleState.STATE_NAME)
end

---Face the action direction, start its pose and clear impulses.
---Movement direction is cleared so the animation follows the action's facing, not input.
---@param dirX number Action direction X component.
---@param dirY number Action direction Y component.
---@param pose PlayerPose
---@return nil
function Player:beginAction(dirX, dirY, pose)
    self.dirX = 0
    self.dirY = 0
    self:setImpulse(0, 0)
    self:setFacingFromVector(dirX, dirY)
    self:playPose(pose)
end

---Set the action-driven velocity (lunge or recoil) layered on top of steering.
---@param vx number
---@param vy number
---@return nil
function Player:setImpulse(vx, vy)
    self.impulseX = vx
    self.impulseY = vy
end

---Move during an action: the impulse plus reduced-speed steering from directional input.
---The impulse decays after it is applied, so a fresh impulse takes full effect for one frame.
---@param dt number Delta time in seconds.
---@return nil
function Player:steerDuringAction(dt)
    local steerX, steerY = moveVelocity(self.speed * ACTION_MOVE_SPEED_FACTOR, Input.getDirection())
    self:setLinearVelocity(self.impulseX + steerX, self.impulseY + steerY)

    local decay = 1 / (1 + dt * IMPULSE_DAMPING)
    self.impulseX = self.impulseX * decay
    self.impulseY = self.impulseY * decay
end

---Return the normalized screen-space vector from the player's visual chest to the mouse cursor
---(equivalently, the ground-plane vector unprojected onto the player's own height plane).
---Used for melee swings, hold-to-aim facing, and held aim-sprite orientation.
---Falls back to the persisted facing when the cursor sits exactly on the player.
---@return number dirX
---@return number dirY
function Player:getAimVector()
    local mouseX, mouseY = Lens.getMouseWorldPosition()
    local px, py = self:getPosition()
    -- Unproject cursor onto the player's current height plane.
    local aimY = mouseY + Height.getWorldZ(self)
    local dx, dy = mouseX - px, aimY - (py + Player.CHEST_OFFSET_Y)
    local length = math.sqrt(dx * dx + dy * dy)
    if length == 0 then
        local facing = FACING_OFFSETS[self.direction or "down"] or FACING_OFFSETS.down
        return facing.x, facing.y
    end

    return dx / length, dy / length
end

---Resolve the ranged aim target from the cursor, supporting downhill aiming onto lower visible
---enemies and surfaces when an `aimResolver` is bound (falls back to flat aiming otherwise).
---@return RangedAimTarget
function Player:getRangedAim()
    local mouseX, mouseY = Lens.getMouseWorldPosition()
    local facing = FACING_OFFSETS[self.direction or "down"] or FACING_OFFSETS.down
    local launchOffsetZ = -Player.CHEST_OFFSET_Y
    if self.aimResolver then
        return self.aimResolver(self, mouseX, mouseY, launchOffsetZ, facing.x, facing.y)
    end
    return RangedAim.resolve(self, mouseX, mouseY, nil, nil, launchOffsetZ, facing.x, facing.y)
end

---Turn the player toward an aim vector and refresh the animation to match.
---@param dirX number
---@param dirY number
---@return nil
function Player:faceAim(dirX, dirY)
    self:setFacingFromVector(dirX, dirY)
    self:syncDirectionalAnimation()
end

---Return whether the player can start an attack right now rather than buffering it.
---Only states flagged `ACCEPTS_ACTIONS` (idle, walk) can; hurt and attack states cannot.
---@return boolean
function Player:canAct()
    return self.stateMachine.currentState.ACCEPTS_ACTIONS == true and not self:isDead()
end

---Enter an attack state aimed at the cursor now if possible, otherwise buffer it
---(replacing any older buffered attack).
---@param stateName string Attack state to enter.
---@param weaponName string Weapon registry name.
---@return nil
function Player:requestAction(stateName, weaponName)
    if not self:canAct() then
        self.bufferedAction = {
            stateName = stateName,
            weaponName = weaponName,
            timeLeft = ACTION_BUFFER_DURATION,
        }
        return
    end

    ---@type PlayerAttackStateOpts|PlayerThrowStateOpts
    local opts
    if stateName == PlayerThrowState.STATE_NAME then
        local aim = self:getRangedAim()
        opts = {
            weaponName = weaponName,
            dirX = aim.dirX,
            dirY = aim.dirY,
            targetWorldZ = aim.targetWorldZ,
            targetDist = aim.targetDist,
            isDownhill = aim.isDownhill,
        }
    else
        local dirX, dirY = self:getAimVector()
        opts = { weaponName = weaponName, dirX = dirX, dirY = dirY }
    end
    self:changeState(stateName, opts)
end

---Perform the buffered attack if one is pending and the player can act.
---Call from states that accept actions; return right after when it reports true.
---@return boolean performed True when an attack state was entered.
function Player:performBufferedAction()
    local action = self.bufferedAction
    if not action or not self:canAct() then
        return false
    end

    self.bufferedAction = nil
    self:requestAction(action.stateName, action.weaponName)
    return true
end

---Expire the buffered attack once its window passes.
---@param dt number Delta time in seconds.
---@return nil
function Player:updateActionBuffer(dt)
    local action = self.bufferedAction
    if not action then
        return
    end

    action.timeLeft = action.timeLeft - dt
    if action.timeLeft <= 0 then
        self.bufferedAction = nil
    end
end

---Return whether a ranged slot has been held long enough to show the aim.
---@return boolean
function Player:isAiming()
    return self.aim ~= nil and self.aim.heldTime >= AIM_HOLD_THRESHOLD
end

---Only an intentional jump opens the flip window. A ledge drop never grants one.
---@return boolean jumped
function Player:jump()
    if not self:canAct() then
        return false
    end

    if not self.isAirborne then
        if not Height.jump(self) then
            return false
        end
        self.flipTimeLeft = FLIP_WINDOW
        self:playPose("jump")
        return true
    end

    -- Guard against floating-point remainder after subtracting dt across the 0.6s flip window.
    if self.flipTimeLeft <= 1e-9 or not Height.boostJump(self, FLIP_EXTRA_HEIGHT) then
        return false
    end

    self.flipTimeLeft = 0
    self:playPose("flip")
    return true
end

---Rebounding off a prop's top acts like a fresh jump: it reopens the flip window.
---@return nil
function Player:onPropBounce()
    self.flipTimeLeft = FLIP_WINDOW
    self:playPose("jump")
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
        if not collider:hasTag("interactable") then
            return false
        end
        return not collider.owner or Height.vesselsOverlapZ(self, collider.owner)
    end)

    for _, c in ipairs(interactables) do
        if c.owner and c.owner.interact then
            c.owner:interact(self)
        end
    end
end

---Handle an attack input being pressed. Melee weapons swing (or buffer) immediately; ranged
---weapons start a hold that fires on release (a quick tap throws, a longer hold shows the aim).
---Holding to aim works in any state; only the release is buffered while busy.
---@param slot InputAction Attack input whose equipped weapon is used.
---@return nil
function Player:pressWeaponSlot(slot)
    local weaponName = self.inventory.slots[slot]
    if not weaponName then
        return
    end

    if WeaponRegistry.melee[weaponName] then
        self:requestAction(PlayerMeleeState.STATE_NAME, weaponName)
        return
    end

    if WeaponRegistry.ranged[weaponName] then
        self.aim = { slot = slot, weaponName = weaponName, heldTime = 0 }
    end
end

---Handle an attack input being released, firing the held ranged weapon toward the cursor.
---@param slot InputAction
---@return nil
function Player:releaseWeaponSlot(slot)
    local aim = self.aim
    if not aim or aim.slot ~= slot then
        return
    end

    self:cancelAim()
    self:requestAction(PlayerThrowState.STATE_NAME, aim.weaponName)
end

---Drop the held ranged slot without firing.
---@return nil
function Player:cancelAim()
    if not self.aim then
        return
    end

    self.aim = nil
    self:syncDirectionalAnimation()
end

---Advance the held ranged slot and keep facing the cursor while aiming.
---Cancels when the input is no longer held, e.g. the release was routed to a stacked menu.
---@param dt number Delta time in seconds.
---@return nil
function Player:updateAim(dt)
    local aim = self.aim
    if not aim then
        return
    end

    if not Input.isActionDown(aim.slot) then
        self:cancelAim()
        return
    end

    aim.heldTime = aim.heldTime + dt
    if self:isAiming() then
        self:faceAim(self:getAimVector())
    end
end

---Request firing a ranged weapon along a direction. `PlayerThrowState` calls this on entry.
---@param weaponName string Ranged weapon registry name.
---@param dirX number
---@param dirY number
---@param targetWorldZ? number Optional lower target height in pixels for downhill throws.
---@param targetDist? number Optional ground-plane distance from player to target in pixels.
---@param isDownhill? boolean True when aiming downhill toward `targetWorldZ`.
---@return nil
function Player:fireRangedWeapon(weaponName, dirX, dirY, targetWorldZ, targetDist, isDownhill)
    local px, py = self:getPosition()

    ---@type ProjectileSpawnDef
    local projectileDef = {
        weaponName = weaponName,
        x = px,
        y = py,
        elevation = self.elevation,
        z = self.z - Player.CHEST_OFFSET_Y,
        dirX = dirX,
        dirY = dirY,
        targetWorldZ = targetWorldZ,
        targetDist = targetDist,
        isDownhill = isDownhill,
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
    self:cancelAim()
    self:applyKnockback(hit.x, hit.y, hit.knockbackSpeed)
    -- Keep the impact flash brief enough to see the hurt expression during stun.
    self:flash(math.min(FLASH_INTERVAL, hit.stunDuration))

    self.stunTimer = hit.stunDuration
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

---Advance the action buffer and aim alongside the active player state.
---Aim runs first so the state's animation refresh already sees aim facing.
---@param dt number Delta time in seconds.
---@return nil
function Player:update(dt)
    self:updateActionBuffer(dt)
    self:updateAim(dt)
    Soul.update(self, dt)
end

---Apply any pose-specific vertical draw offset (e.g. centering the tucked roll on the jump arc).
---@return number drawX
---@return number drawY
function Player:getDrawPosition()
    local x, y = Soul.getDrawPosition(self)
    local offsetY = playerAnimations.POSE_DRAW_OFFSET_Y[self.animations.pose]
    if offsetY then
        y = y + offsetY * self.scale
    end
    return x, y
end

---Return the world-space draw coordinates for chest-height weapons and melee arcs.
---@return number drawX
---@return number drawY
function Player:getWeaponDrawPosition()
    local drawX, drawY = self:getDrawPosition()
    return drawX, drawY + Player.CHEST_OFFSET_Y
end

---Draw the held ranged weapon's aim sprite between the player and the cursor.
---@param dirX number Aim direction X component.
---@param dirY number Aim direction Y component.
---@return nil
function Player:drawAimedWeapon(dirX, dirY)
    local weapon = WeaponRegistry.ranged[self.aim.weaponName]
    if not weapon or not weapon.aimSprite then
        return
    end

    local sprite = GArt[weapon.aimSprite]
    local offset = weapon.aimOffset or 0
    local scale = weapon.aimScale or 1
    local drawX, drawY = self:getWeaponDrawPosition()
    love.graphics.draw(
        sprite,
        drawX + dirX * offset,
        drawY + dirY * offset,
        math.atan2(dirY, dirX),
        scale,
        scale,
        sprite:getWidth() / 2,
        sprite:getHeight() / 2
    )
end

---Draw the player, flashing while invincible after taking damage.
---The aimed weapon renders behind the body when pointing up and in front otherwise.
---@return nil
function Player:draw()
    local isAiming = self:isAiming()
    local aimX, aimY = 0, 0
    if isAiming then
        aimX, aimY = self:getAimVector()
    end

    if isAiming and aimY < 0 then
        self:drawAimedWeapon(aimX, aimY)
    end

    if self.damagedTimer > 0 then
        local alpha = self.damagedFlashVisible and 0.8 or 0.5
        Util.safeDraw(function()
            love.graphics.setColor(1, 1, 1, alpha)
            Soul.draw(self)
        end)
    else
        Soul.draw(self)
    end

    if isAiming and aimY >= 0 then
        self:drawAimedWeapon(aimX, aimY)
    end

    -- state overlays (e.g. the melee swing) draw on top of the body
    self.stateMachine:draw()
end

---Assign Player fields on top of `Soul:init`. Fields only; `Vessel.new` enters idle afterwards,
---which zeroes dirX/dirY and refreshes the animation from the facing set here.
---@param def PlayerDef
---@return nil
function Player:init(def)
    local soulDef = Util.shallowCopy(def)
    soulDef.originX = def.originX or playerAnimations.SPRITE.originX
    soulDef.originY = def.originY or playerAnimations.SPRITE.originY
    soulDef.occlusionInsets = def.occlusionInsets or playerAnimations.SPRITE.occlusionInsets
    soulDef.linearDamping = PLAYER_LINEAR_DAMPING
    soulDef.density = def.density or PLAYER_DENSITY
    soulDef.team = def.team or Damage.TEAMS.PLAYER
    -- TODO: temporary effectively-invincible health for combat testing; restore `def.health or 4`
    soulDef.health = math.huge
    Soul.init(self, soulDef)

    self.damagedTimer = 0
    self.damagedFlashTimer = 0
    self.damagedFlashVisible = true
    self.stunTimer = 0
    self.flipTimeLeft = 0
    self.wasAirborne = false
    self.bufferedAction = nil
    self.comboCount = 0
    self.impulseX = 0
    self.impulseY = 0
    self.aimResolver = def.aimResolver

    -- TODO: we shouldn't hardcode weapons here, we should pass in the def
    -- Slots are keyed by the attack input that uses them, so a weapon picker only rewrites `slots`.
    self.inventory = {
        slots = {
            [Input.ACTION.PRIMARY_ATTACK] = WeaponRegistry.melee.unarmed.name,
            [Input.ACTION.SECONDARY_ATTACK] = WeaponRegistry.ranged.shuriken.name,
        },
    }
    self.aim = nil

    self.dirX = def.dirX or 0
    self.dirY = def.dirY or 1
    self:setFacingFromVector(self.dirX, self.dirY)
end

---Create a new Player.
---@param def PlayerDef
---@return Player
function Player.new(def)
    return Vessel.new(def, Player)
end

return Player
