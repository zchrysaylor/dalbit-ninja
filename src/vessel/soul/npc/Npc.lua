local Soul = require("src.vessel.soul.Soul")
local Vessel = require("src.vessel.Vessel")

---@class NpcAIConfig
---@field homeX number Home X position.
---@field homeY number Home Y position.
---@field type string AI behavior type.
---@field wanderRadius number Maximum wander distance.
---@field idleDurationMin number Minimum idle seconds.
---@field idleDurationMax? number Maximum idle seconds.
---@field wanderDurationMin? number Optional minimum seconds per wander stroll before idling.
---@field wanderDurationMax? number Optional maximum seconds per wander stroll before idling.
---@field wanderBufferDuration? number Pause before wandering.
---@field moveDirX? number Current X move direction.
---@field moveDirY? number Current Y move direction.
---@field detectionRadius? number Initial aggro range to start chasing.
---@field chaseRadius? number Wider leash range kept while already chasing (defaults to `detectionRadius`).
---@field chaseTarget? Soul Soul to chase.
---@field chaseForce? number Chase movement force.
---@field homeElevation? number Home surface elevation in pixels.
---@field maxChasePathLength? number Optional max NavGraph chase detour cost in pixels.
---@field navPath? NavWaypoint[] Cached height-aware navigation path.
---@field navIndex? integer Active 1-based waypoint index into `navPath`.
---@field navTimer? number Seconds until next NavGraph repath.
---@field reachTimer? number Seconds until next reachability NavGraph query.
---@field lastReachable? boolean Cached reachability result from the most recent NavGraph query.
---@field reachCacheKey? string Cached `(npcCell, targetCell)` key for `lastReachable`.

---@class NpcDef : SoulDef
---@field ai? NpcAIConfig Optional AI behavior.
---@field navGraph? NavGraph Optional height-aware navigation graph for pathfinding.

---AI-driven Soul (Challacade's "NPC"/"Enemy"). Hostility is data on the scantling, not a subclass.
---@class Npc : Soul
---@field ai? NpcAIConfig Optional AI behavior.
---@field navGraph? NavGraph Height-aware navigation graph passed via spawn context.
local Npc = {}
Npc.__index = Npc
setmetatable(Npc, { __index = Soul })

Npc.INITIAL_STATE = NpcIdleState.STATE_NAME

local BLOCKED_MOVEMENT_FACTOR = 0.2
local BLOCKED_MIN_EXPECTED_DISTANCE = 0.01
local BLOCKED_FRAME_THRESHOLD = 3
local NUDGE_MIN_DURATION = 0.16
local NUDGE_HOP_HEIGHT = 3
local NAV_REPATH_INTERVAL = 0.2
local NAV_WAYPOINT_REACH_RADIUS = 6

---Build the state machine.
---Overrides Vessel:createStateMachine() to wire NPC AI states.
---@return nil
function Npc:createStateMachine()
    self.stateMachine = StateMachine.new({
        [NpcIdleState.STATE_NAME] = function()
            return NpcIdleState.new(self)
        end,
        [NpcWanderState.STATE_NAME] = function()
            return NpcWanderState.new(self)
        end,
        [NpcChaseState.STATE_NAME] = function()
            return NpcChaseState.new(self)
        end,
        [NpcReturnState.STATE_NAME] = function()
            return NpcReturnState.new(self)
        end,
        [NpcHurtState.STATE_NAME] = function()
            return NpcHurtState.new(self)
        end,
    })
end

---Advance Npc AI path timers, then delegate to `Soul:update`.
---@param dt number Delta time in seconds
---@return nil
function Npc:update(dt)
    local ai = self.ai
    if ai then
        if ai.reachTimer and ai.reachTimer > 0 then
            ai.reachTimer = math.max(0, ai.reachTimer - dt)
        end
        if ai.navTimer and ai.navTimer > 0 then
            ai.navTimer = math.max(0, ai.navTimer - dt)
        end
    end
    Soul.update(self, dt)
end

---Turn this Npc to face a world position and refresh its animation.
---@param targetX number
---@param targetY number
---@return nil
function Npc:facePosition(targetX, targetY)
    local x, y = self:getPosition()
    local dx, dy = targetX - x, targetY - y
    if dx == 0 and dy == 0 then
        return
    end

    self:setFacingFromVector(dx, dy)
    self:refreshAnimation()
end

---Push this Npc without dealing damage or flashing, hopping gently and turning toward the source.
---@param hit DamageHit
---@return nil
function Npc:nudge(hit)
    Soul.nudge(self, hit)
    if self:isRemoved() then
        return
    end

    local duration = math.max(hit.stunDuration, NUDGE_MIN_DURATION)
    -- capture current height before changeState's exitState zeroes z, so mid-hop re-nudges don't snap
    local startZ = self.z
    -- Projectiles may already be past this Npc's center, so look back along their path instead.
    local faceX, faceY = hit.x, hit.y
    if hit.dirX and hit.dirY then
        faceX, faceY = self.x - hit.dirX, self.y - hit.dirY
    end
    self:changeState(NpcHurtState.STATE_NAME, {
        duration = duration,
        hopHeight = NUDGE_HOP_HEIGHT,
        startZ = startZ,
        faceX = faceX,
        faceY = faceY,
    })
end

---Apply damage and knockback, then stun so the knockback is not overwritten by AI movement.
---@param hit DamageHit
---@return nil
function Npc:hurt(hit)
    Soul.hurt(self, hit)
    if self:isRemoved() or hit.stunDuration <= 0 then
        return
    end

    self:changeState(NpcHurtState.STATE_NAME, { duration = hit.stunDuration })
end

---Return whether this Npc is stunned from a hit.
---@return boolean
function Npc:isStunned()
    return self.stateMachine.currentState.stateName == NpcHurtState.STATE_NAME
end

---Stunned Npcs deal no contact damage, so knocking one back into the player is safe.
---@return boolean
function Npc:canDealDamage()
    return Soul.canDealDamage(self) and not self:isStunned()
end

---Return whether this Npc has AI behavior configured.
---@return boolean
function Npc:hasAI()
    return self.ai ~= nil and self.ai.type ~= nil
end

---Return whether this Npc is using a specific AI behavior type.
---@param aiType string
---@return boolean
function Npc:hasAIType(aiType)
    return self:hasAI() and self.ai.type == aiType
end

---Return whether the given point (and optional elevation) would be outside the Npc's wander zone.
---@param x number
---@param y number
---@return boolean
function Npc:isOutsideWanderRadius(x, y)
    assert(self:hasAI(), "isOutsideWanderRadius called for non-AI npc")

    local homeElev = self.ai.homeElevation or 0
    if math.abs((self.elevation or 0) - homeElev) > STEP_UP then
        return true
    end
    return Util.distanceSquared(x, y, self.ai.homeX, self.ai.homeY) > self.ai.wanderRadius * self.ai.wanderRadius
end

---Pick a random idle duration from AI config bounds.
---@return number
function Npc:getRandomIdleDuration()
    assert(self:hasAI(), "getRandomIdleDuration called for non-AI npc")

    local minDuration = self.ai.idleDurationMin
    local maxDuration = self.ai.idleDurationMax or minDuration
    if maxDuration < minDuration then
        minDuration, maxDuration = maxDuration, minDuration
    end

    return love.math.random() * (maxDuration - minDuration) + minDuration
end

---Pick a random wander stroll duration from AI config bounds, or nil when unbounded.
---@return number?
function Npc:getRandomWanderDuration()
    assert(self:hasAI(), "getRandomWanderDuration called for non-AI npc")

    local minDuration = self.ai.wanderDurationMin
    if not minDuration then
        return nil
    end

    local maxDuration = self.ai.wanderDurationMax or minDuration
    if maxDuration < minDuration then
        minDuration, maxDuration = maxDuration, minDuration
    end

    return love.math.random() * (maxDuration - minDuration) + minDuration
end

---Set the AI movement vector and keep facing/animation in sync.
---@param dirX number
---@param dirY number
---@return nil
function Npc:setMoveVector(dirX, dirY)
    assert(self:hasAI(), "setMoveVector called for non-AI npc")

    local length = math.sqrt(dirX * dirX + dirY * dirY)
    if length == 0 then
        self.ai.moveDirX = 0
        self.ai.moveDirY = 0
        self:refreshAnimation()
        return
    end

    self.ai.moveDirX = dirX / length
    self.ai.moveDirY = dirY / length
    self:setFacingFromVector(self.ai.moveDirX, self.ai.moveDirY)

    self:refreshAnimation()
end

---Choose a new movement vector biased back toward the Npc's home.
---@return nil
function Npc:chooseWanderDirection()
    assert(self:hasAI(), "chooseWanderDirection called for non-AI npc")

    local x, y = self:getPosition()
    local dirX, dirY

    if x < self.ai.homeX and y < self.ai.homeY then
        dirX = 0
        dirY = 1
    elseif x > self.ai.homeX and y < self.ai.homeY then
        dirX = -1
        dirY = 0
    elseif x < self.ai.homeX and y > self.ai.homeY then
        dirX = 1
        dirY = 0
    else
        dirX = 0
        dirY = -1
    end

    local angle = (-math.pi / 2) * love.math.random()
    local cosAngle = math.cos(angle)
    local sinAngle = math.sin(angle)
    local rotatedDirX = dirX * cosAngle - dirY * sinAngle
    local rotatedDirY = dirX * sinAngle + dirY * cosAngle

    self:setMoveVector(rotatedDirX, rotatedDirY)
end

---Set the active chase target for this Npc.
---@param target? Soul
---@return nil
function Npc:setChaseTarget(target)
    assert(self:hasAI(), "setChaseTarget called for non-AI npc")
    self.ai.chaseTarget = target
end

---Return whether a straight path from this Npc to `(toX, toY)` is free of static obstacles/cliffs
---at our height and (when elevated or over void ground) stays continuously over walkable nav surfaces.
---@param toX number
---@param toY number
---@param ignoreBody? love.Body
---@param toElev? number Target surface elevation in pixels (defaults to `self.elevation`).
---@return boolean
function Npc:hasDirectGroundPathTo(toX, toY, ignoreBody, toElev)
    local fromBody = self.collider.body
    local fromX, fromY = fromBody:getPosition()
    if fromX == toX and fromY == toY then
        return true
    end

    local clear = Height.hasLineOfSight(fromBody:getWorld(), fromX, fromY, toX, toY, {
        ignoreBodyA = fromBody,
        ignoreBodyB = ignoreBody,
        vessel = self,
    })
    if not clear then
        return false
    end

    local fromElev = self.elevation or 0
    local targetElev = toElev ~= nil and toElev or fromElev
    if self.navGraph and (fromElev > 0 or targetElev > 0 or self.navGraph:hasVoidGround()) then
        return self.navGraph:isWalkableLine(fromX, fromY, fromElev, toX, toY, targetElev)
    end

    return true
end

---Query the bound lazy `NavGraph` for a height-aware path to `(goalX, goalY, goalElev)`.
---@param goalX number
---@param goalY number
---@param goalElev number
---@param maxCost? number
---@return NavWaypoint[]? path
---@return number? totalCost
function Npc:findNavPath(goalX, goalY, goalElev, maxCost)
    if not self.navGraph then
        return nil, nil
    end
    local x, y = self:getPosition()
    return self.navGraph:findPath(
        x,
        y,
        self.elevation or 0,
        goalX,
        goalY,
        goalElev or 0,
        maxCost and { maxCost = maxCost } or nil
    )
end

---Clear any cached `NavGraph` path and reachability cache on this Npc.
---@return nil
function Npc:clearNavPath()
    if self.ai then
        self.ai.navPath = nil
        self.ai.navIndex = 1
        self.ai.navTimer = 0
        self.ai.reachTimer = 0
        self.ai.lastReachable = nil
        self.ai.reachCacheKey = nil
    end
end

---Return whether this Npc can reach `target` either directly or via `NavGraph` (stairs/bridges) within pursuit range.
---Caches the `NavGraph` reachability result for `NAV_REPATH_INTERVAL` (invalidated earlier if the target moves cell/height)
---so chasing/wandering NPCs never run A* every frame.
---@param target Vessel
---@return boolean
function Npc:canReachTargetElevation(target)
    local targetX, targetY = target:getPosition()
    local targetElev = target.elevation or 0
    local sameHeight = math.abs(targetElev - (self.elevation or 0)) <= STEP_UP
    local directClear = sameHeight
        and self:hasDirectGroundPathTo(targetX, targetY, target.collider and target.collider.body or nil, targetElev)
    if directClear then
        self.ai.lastReachable = true
        return true
    end

    if self.navGraph then
        local ai = self.ai
        local tCol, tRow = self.navGraph:worldToCell(targetX, targetY)
        local tApex = Height.fromPixels(targetElev)
        local cacheKey = string.format("%d:%d:%d", tCol, tRow, tApex)
        if ai.reachTimer and ai.reachTimer > 0 and ai.reachCacheKey == cacheKey and ai.lastReachable ~= nil then
            return ai.lastReachable
        end

        local detectionRadius = ai.detectionRadius or ai.wanderRadius or 40
        local maxPathCost = ai.maxChasePathLength or math.max(detectionRadius * 3, 96)
        local path = self:findNavPath(targetX, targetY, targetElev, maxPathCost)
        ai.reachCacheKey = cacheKey
        ai.reachTimer = NAV_REPATH_INTERVAL
        if path and #path > 0 then
            ai.lastReachable = true
            ai.navPath = path
            ai.navIndex = 1
            ai.navTimer = NAV_REPATH_INTERVAL
            return true
        end

        ai.lastReachable = false
        ai.navPath = nil
        ai.navIndex = 1
        ai.navTimer = 0
        return false
    end

    return directClear
end

---Return whether this Npc can currently detect (or maintain chase on) its chase target.
---@param isChasing? boolean When true, uses the wider `chaseRadius` leash so stair/cliff detours don't drop aggro.
---@return boolean
function Npc:canDetectChaseTarget(isChasing)
    assert(self:hasAI(), "canDetectChaseTarget called for non-AI npc")

    local target = self.ai.chaseTarget
    if not target then
        return false
    end

    local npcX, npcY = self:getPosition()
    local targetX, targetY = target:getPosition()
    local baseRadius = self.ai.detectionRadius or self.ai.wanderRadius
    local radius = isChasing and (self.ai.chaseRadius or baseRadius) or baseRadius

    if Util.distanceSquared(targetX, targetY, npcX, npcY) > radius * radius then
        return false
    end

    return self:canReachTargetElevation(target)
end

---Follow a cached `NavGraph` waypoint array toward `(goalX, goalY, goalElev)`, refreshing only when timer expires.
---@param goalX number
---@param goalY number
---@param goalElev number
---@param maxCost? number
---@return boolean steered
function Npc:steerAlongNavPath(goalX, goalY, goalElev, maxCost)
    local ai = self.ai
    if not ai.navPath or ai.navIndex > #ai.navPath or (ai.navTimer or 0) <= 0 then
        local path = self:findNavPath(goalX, goalY, goalElev, maxCost)
        if not path or #path == 0 then
            self:clearNavPath()
            return false
        end
        ai.navPath = path
        ai.navIndex = 1
        ai.navTimer = NAV_REPATH_INTERVAL
    end

    local npcX, npcY = self:getPosition()
    local npcElev = self.elevation or 0
    local reachSq = NAV_WAYPOINT_REACH_RADIUS * NAV_WAYPOINT_REACH_RADIUS
    while ai.navIndex < #ai.navPath do
        local wp = ai.navPath[ai.navIndex]
        if math.abs(wp.elevation - npcElev) <= STEP_UP and Util.distanceSquared(npcX, npcY, wp.x, wp.y) <= reachSq then
            ai.navIndex = ai.navIndex + 1
        else
            break
        end
    end

    local wp = ai.navPath[ai.navIndex]
    if not wp then
        return false
    end

    local dx = wp.x - npcX
    local dy = wp.y - npcY
    if dx == 0 and dy == 0 then
        return false
    end
    self:setMoveVector(dx, dy)
    return true
end

---Point this Npc toward its chase target (directly when unobstructed at matching height, else via `NavGraph`).
---@return boolean
function Npc:aimAtChaseTarget()
    assert(self:hasAI(), "aimAtChaseTarget called for non-AI npc")

    local target = self.ai.chaseTarget
    if not target then
        self:setMoveVector(0, 0)
        return false
    end

    local npcX, npcY = self:getPosition()
    local targetX, targetY = target:getPosition()
    local targetElev = target.elevation or 0
    local sameHeight = math.abs(targetElev - (self.elevation or 0)) <= STEP_UP
    local directClear = sameHeight
        and self:hasDirectGroundPathTo(targetX, targetY, target.collider and target.collider.body or nil, targetElev)

    if not directClear and self.navGraph then
        local detectionRadius = self.ai.detectionRadius or self.ai.wanderRadius or 40
        local maxPathCost = self.ai.maxChasePathLength or math.max(detectionRadius * 3, 96)
        if self:steerAlongNavPath(targetX, targetY, targetElev, maxPathCost) then
            return true
        end
    else
        self:clearNavPath()
    end

    local dirX = targetX - npcX
    local dirY = targetY - npcY

    if dirX == 0 and dirY == 0 then
        self:setMoveVector(0, 0)
        return false
    end

    self:setMoveVector(dirX, dirY)
    return true
end

---Steer this Npc back toward its home anchor, using `NavGraph` when returning across elevations or cliffs.
---If no route back to home exists (e.g. after dropping off a one-way ledge), adopts the current spot
---as the new home so the Npc settles into wandering instead of pushing into a cliff forever.
---@return boolean hasRoute True when steering toward home; false when home was unreachable and adopted here.
function Npc:aimAtReturnHome()
    assert(self:hasAI(), "aimAtReturnHome called for non-AI npc")

    local npcX, npcY = self:getPosition()
    local homeX, homeY = self.ai.homeX, self.ai.homeY
    local homeElev = self.ai.homeElevation or 0
    local sameHeight = math.abs(homeElev - (self.elevation or 0)) <= STEP_UP
    local directClear = sameHeight and self:hasDirectGroundPathTo(homeX, homeY, nil, homeElev)

    if not directClear and self.navGraph then
        if self:steerAlongNavPath(homeX, homeY, homeElev) then
            return true
        end
        -- Home is unreachable from this elevation/location: adopt the current spot as the new home.
        self.ai.homeX = npcX
        self.ai.homeY = npcY
        self.ai.homeElevation = self.elevation or 0
        self:clearNavPath()
        self:setMoveVector(0, 0)
        return false
    else
        self:clearNavPath()
    end

    local dx = homeX - npcX
    local dy = homeY - npcY
    if dx == 0 and dy == 0 then
        self:setMoveVector(0, 0)
        return false
    end
    self:setMoveVector(dx, dy)
    return true
end

---Enter chase state if this Npc is a chase type and can detect its target.
---@return boolean True when the state changed.
function Npc:tryStartChase()
    if self:hasAIType("chase") and self:canDetectChaseTarget() then
        self:changeState(NpcChaseState.STATE_NAME)
        return true
    end

    return false
end

---Update blocked-frame count from post-physics movement and report when blocked.
---@param dt number Delta time in seconds
---@param blockedFrames number Current consecutive blocked-frame count
---@return number blockedFrames Updated consecutive blocked-frame count
---@return boolean isBlocked True when blocked long enough to trigger recovery behavior
function Npc:updateBlockedFrames(dt, blockedFrames)
    local movedX = self.x - self.previousX
    local movedY = self.y - self.previousY
    local movedDistanceSq = movedX * movedX + movedY * movedY
    local expectedDistance = math.max(self.speed * dt * BLOCKED_MOVEMENT_FACTOR, BLOCKED_MIN_EXPECTED_DISTANCE)
    local expectedDistanceSq = expectedDistance * expectedDistance

    if movedDistanceSq < expectedDistanceSq then
        blockedFrames = blockedFrames + 1
    else
        blockedFrames = 0
    end

    return blockedFrames, blockedFrames >= BLOCKED_FRAME_THRESHOLD
end

---Assign Npc fields on top of `Soul:init`. Fields only.
---@param def NpcDef
---@return nil
function Npc:init(def)
    Soul.init(self, def)

    self.navGraph = def.navGraph
    self.ai = def.ai
    if self.ai then
        self.ai.moveDirX = self.ai.moveDirX or 0
        self.ai.moveDirY = self.ai.moveDirY or 0
        self.ai.wanderBufferDuration = self.ai.wanderBufferDuration or 0.2
        self.ai.homeElevation = self.ai.homeElevation or self.elevation or 0
    end
end

---Create a new Npc.
---@param def NpcDef
---@return Npc
function Npc.new(def)
    return Vessel.new(def, Npc)
end

return Npc
