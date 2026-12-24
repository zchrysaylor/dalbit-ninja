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
---@field navPartial? boolean Whether `navPath` stops short of its goal.
---@field navRevision? integer `NavGraph.revision` the cached nav fields belong to.
---@field navClock? number Seconds of AI time, used to expire `navBlocked`.
---@field navBlocked? table<integer, number> `navClock` until which to route around each `NavNode` ID this Npc got stuck on.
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
-- Lets an actor walk flush along a wall without its side rays counting as blocked.
local NAV_RADIUS_SLOP = 0.5

---Share one obstacle refresh between all Npcs in a tick; before the first tick, always refresh.
---@param navGraph NavGraph
---@return integer?
local function getObstacleToken(navGraph)
    return navGraph.frame > 0 and navGraph.frame or nil
end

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
        ai.navClock = (ai.navClock or 0) + dt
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

---Return whether a straight path from this Npc to `(toX, toY)` is free of static colliders at our height
---and wide enough for us over open nav nodes. The ray cast catches walls that are not aligned to cells;
---the nav line adds our width, cliffs, voids and dynamic props.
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

    local navGraph = self.navGraph
    if not navGraph then
        return true
    end
    self:syncNavRevision()
    local fromElev = self.elevation or 0
    return navGraph:isWalkableLine(
        fromX,
        fromY,
        fromElev,
        toX,
        toY,
        toElev or fromElev,
        self:getNavRadius(),
        self:getBlockedNavNodes(),
        nil,
        getObstacleToken(navGraph)
    )
end

---Return the nodes this Npc is still routing around after getting stuck, or nil when there are none.
---@return table<integer, number>?
function Npc:getBlockedNavNodes()
    local ai = self.ai
    if not ai or not ai.navBlocked then
        return nil
    end
    for id, expiresAt in pairs(ai.navBlocked) do
        if expiresAt <= (ai.navClock or 0) then
            ai.navBlocked[id] = nil
        end
    end
    if not next(ai.navBlocked) then
        ai.navBlocked = nil
    end
    return ai.navBlocked
end

---Return the half-width kept clear of cliffs and props when walking in a straight line.
---@return number
function Npc:getNavRadius()
    return math.max(self.colliderWidth, self.colliderHeight) / 2 - NAV_RADIUS_SLOP
end

---Return the longest `NavGraph` detour in pixels this Npc accepts while chasing.
---@return number
function Npc:getMaxChasePathCost()
    local detectionRadius = self.ai.detectionRadius or self.ai.wanderRadius or 40
    return self.ai.maxChasePathLength or math.max(detectionRadius * 3, 96)
end

---Query the bound lazy `NavGraph` for a height-aware path to `(goalX, goalY, goalElev)`,
---sized to this Npc and avoiding the nodes it recently got stuck on.
---@param goalX number
---@param goalY number
---@param goalElev number
---@param opts? {maxCost?: number, allowPartial?: boolean}
---@return NavWaypoint[]? path
---@return number? totalCost
---@return boolean? isPartial
function Npc:findNavPath(goalX, goalY, goalElev, opts)
    if not self.navGraph then
        return nil, nil
    end
    self:syncNavRevision()
    local x, y = self:getPosition()
    return self.navGraph:findPath(x, y, self.elevation or 0, goalX, goalY, goalElev or 0, {
        maxCost = opts and opts.maxCost,
        allowPartial = opts and opts.allowPartial,
        radius = self:getNavRadius(),
        blockedNodes = self:getBlockedNavNodes(),
        obstacleToken = getObstacleToken(self.navGraph),
    })
end

---Drop the cached path, reachability and stuck nodes when the `NavGraph` changed since they were computed.
---@return nil
function Npc:syncNavRevision()
    local ai = self.ai
    if ai and self.navGraph and ai.navRevision ~= self.navGraph.revision then
        self:clearNavPath()
        ai.navBlocked = nil
        ai.navRevision = self.navGraph.revision
    end
end

---Route around the node this Npc is pushing into for `duration` seconds.
---@param duration number
---@return nil
function Npc:avoidNavNodeAhead(duration)
    local navGraph, ai = self.navGraph, self.ai
    if not navGraph or not navGraph:ensureBuilt() then
        return
    end
    self:syncNavRevision()

    local x, y = self:getPosition()
    local elevation = self.elevation or 0
    local startNode = navGraph:findNearestNode(x, y, elevation)
    local radius = self:getNavRadius()
    for _, reach in ipairs({ navGraph.tileWidth * 0.5 + radius, navGraph.tileWidth + radius }) do
        local node = navGraph:findNearestNode(x + ai.moveDirX * reach, y + ai.moveDirY * reach, elevation)
        if node and node ~= startNode then
            ai.navBlocked = ai.navBlocked or {}
            ai.navBlocked[node.id] = (ai.navClock or 0) + duration
            break
        end
    end
    self:clearNavPath()
end

---Clear any cached `NavGraph` path and reachability cache on this Npc.
---@return nil
function Npc:clearNavPath()
    if self.ai then
        self.ai.navPath = nil
        self.ai.navPartial = nil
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
---@param allowPartial? boolean Also accept a route that only gets closer to `target` (see `findPath`).
---@return boolean
function Npc:canReachTargetElevation(target, allowPartial)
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
        self:syncNavRevision()
        local tCol, tRow = self.navGraph:worldToCell(targetX, targetY)
        local tApex = Height.fromPixels(targetElev)
        local cacheKey = string.format("%d:%d:%d:%s", tCol, tRow, tApex, tostring(allowPartial == true))
        if ai.reachTimer and ai.reachTimer > 0 and ai.reachCacheKey == cacheKey and ai.lastReachable ~= nil then
            return ai.lastReachable
        end

        local path, _, isPartial = self:findNavPath(targetX, targetY, targetElev, {
            maxCost = self:getMaxChasePathCost(),
            allowPartial = allowPartial,
        })
        ai.reachCacheKey = cacheKey
        ai.reachTimer = NAV_REPATH_INTERVAL
        if path then
            ai.lastReachable = true
            ai.navPath = path
            ai.navPartial = isPartial
            ai.navIndex = 1
            ai.navTimer = NAV_REPATH_INTERVAL
            return true
        end

        ai.lastReachable = false
        ai.navPath = nil
        ai.navPartial = nil
        ai.navIndex = 1
        ai.navTimer = 0
        return false
    end

    return directClear
end

---Return whether this Npc can currently detect (or maintain chase on) its chase target.
---@param isChasing? boolean When true, uses the wider `chaseRadius` leash so stair/cliff detours don't drop aggro,
---and waits out a jam (`navBlocked`) instead of treating the target as unreachable.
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

    return self:canReachTargetElevation(target, isChasing and self:getBlockedNavNodes() ~= nil)
end

---Follow a cached `NavGraph` waypoint array toward `(goalX, goalY, goalElev)`, refreshing only when timer expires.
---Waits in place at the end of a partial path.
---@param goalX number
---@param goalY number
---@param goalElev number
---@param opts? {maxCost?: number, allowPartial?: boolean}
---@return boolean steered
function Npc:steerAlongNavPath(goalX, goalY, goalElev, opts)
    local ai = self.ai
    self:syncNavRevision()
    if not ai.navPath or (ai.navTimer or 0) <= 0 then
        local path, _, isPartial = self:findNavPath(goalX, goalY, goalElev, opts)
        if not path then
            self:clearNavPath()
            return false
        end
        ai.navPath = path
        ai.navPartial = isPartial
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
    if ai.navPartial and (not wp or Util.distanceSquared(npcX, npcY, wp.x, wp.y) <= reachSq) then
        self:setMoveVector(0, 0)
        return true
    end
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
        local opts = { maxCost = self:getMaxChasePathCost(), allowPartial = self:getBlockedNavNodes() ~= nil }
        if self:steerAlongNavPath(targetX, targetY, targetElev, opts) then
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
