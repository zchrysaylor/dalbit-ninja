---Height physics, unit conversions, z-range overlap checks, `preSolve` vertical filtering and top-bounces,
---height-aware raycasts, diamond footing, falling, jumping, and ceiling clamping.
---Simulation stays in ground-plane `(x, y)` coordinates; height is represented by
---`elevation` (supporting surface) + `z` (airborne offset above `elevation`).

---@class BlockHeightMeta
---@field base number Bottom height in pixels.
---@field top number Top height in pixels.
---@field clusterId integer Owning compiled cluster ID.

---@class LineOfSightOpts
---@field ignoreBodyA? love.Body First body ignored by the raycast (e.g. attacker/caster).
---@field ignoreBodyB? love.Body Second body ignored by the raycast (e.g. target).
---@field sightZ? number Fixed ray elevation in pixels; blocks obstruct when `base <= sightZ < top`.
---@field vessel? Vessel Moving actor tested with `blockCollidesVessel(block, vessel)` instead of `sightZ`.

---@class height
local height = {}

local GRAVITY = 480
height.GRAVITY = GRAVITY
-- Peak jump height: v^2 / (2g) = 144^2 / 960 = 21.6px (clears a 2-step 16px ledge, not a 3-step 24px cliff).
height.JUMP_VELOCITY = 144
height.JUMP_PEAK = height.JUMP_VELOCITY * height.JUMP_VELOCITY / (2 * GRAVITY)
-- Tight stance diamond for footing checks so actors cannot stand past a cliff edge with their feet in mid-air.
local FOOT_SAMPLE_RATIO = 0.12
-- Full collider-footprint diamond for overhead ceiling clamps and lifting actors out of newly placed blocks.
local BODY_SAMPLE_RATIO = 0.45

-- Reusable 5-point diamond sample offsets (center, W, E, N, S) to avoid per-frame allocations.
local DIAMOND_DX = { 0, -1, 1, 0, 0 }
local DIAMOND_DY = { 0, 0, 0, -1, 1 }

-- Rebound speed after landing on a bounceable prop's top (apex ~24px, a springy hop under room ceilings).
local BOUNCE_JUMP_SPEED = 152
-- Pixels a descending actor may already sit below a prop's top on the crossing frame and still bounce.
local TOP_BOUNCE_TOLERANCE = 2
-- Seconds an actor/prop pair stays non-colliding after a top-bounce so the rebound clears the prop.
local DEFAULT_IGNORE_DURATION = 0.25
-- Actors with a rebound already deferred this step (weak keys; each entry clears when its rebound runs).
---@type table<Vessel, true>
local bounceQueued = setmetatable({}, { __mode = "k" })

---Convert height steps (`TILE_Z` units) into world pixels.
---@param steps? number
---@return number
function height.toPixels(steps)
    return (steps or 0) * TILE_Z
end

---Convert a world-pixel height to the nearest discrete height step (round-half-up).
---Use when snapping an existing surface elevation (e.g. platform, player footing) to its step index.
---@param px? number
---@return integer
function height.fromPixels(px)
    return math.floor((px or 0) / TILE_Z + 0.5)
end

---Convert a world-pixel height ceiling to the highest discrete height step at or below `px` (floor).
---Use for upper-bound surface queries (e.g. `surfaceAtPoint`) so fractional `z` never snaps up a step.
---@param px? number
---@return integer
function height.floorSteps(px)
    return math.floor((px or 0) / TILE_Z)
end

---Return a Vessel's absolute height (`elevation + z`) in pixels.
---@param vessel Vessel
---@return number
function height.getWorldZ(vessel)
    return (vessel.elevation or 0) + (vessel.z or 0)
end

---Return a Vessel's vertical occupancy interval `[minZ, maxZ)` in pixels.
---@param vessel Vessel
---@return number minZ
---@return number maxZ
function height.getZRange(vessel)
    local minZ = height.getWorldZ(vessel)
    return minZ, minZ + (vessel.zHeight or vessel.height or 16)
end

---Return true when two half-open vertical intervals `[aMin, aMax)` and `[bMin, bMax)` overlap.
---@param aMin number
---@param aMax number
---@param bMin number
---@param bMax number
---@return boolean
function height.rangesOverlap(aMin, aMax, bMin, bMax)
    return aMin < bMax and bMin < aMax
end

---Return true when two Vessels overlap vertically.
---@param vesselA Vessel
---@param vesselB Vessel
---@return boolean
function height.vesselsOverlapZ(vesselA, vesselB)
    local aMin, aMax = height.getZRange(vesselA)
    local bMin, bMax = height.getZRange(vesselB)
    return height.rangesOverlap(aMin, aMax, bMin, bMax)
end

---Wake a Vessel's Box2D body so height changes immediately re-evaluate `preSolve` contacts.
---@param vessel Vessel
---@return nil
function height.wake(vessel)
    if vessel and vessel.collider and not vessel.collider:isDestroyed() then
        vessel.collider.body:setAwake(true)
    end
end

---Return the effective auto-step height for `vessel`: `STEP_UP` when grounded, `0` while airborne.
---@param vessel Vessel
---@return number
local function getStepUp(vessel)
    return (vessel.z or 0) <= 0 and STEP_UP or 0
end

---Return the `BlockHeightMeta` for a Box2D fixture or `collider` tagged `"block"`, or nil otherwise.
---@param fixtureOrCollider love.Fixture|collider|nil
---@return BlockHeightMeta?
function height.getBlockMeta(fixtureOrCollider)
    if not fixtureOrCollider then
        return nil
    end
    local col = type(fixtureOrCollider) == "table" and fixtureOrCollider or fixtureOrCollider:getUserData()
    if type(col) == "table" and col.hasTag and col:hasTag("block") then
        return col.block
    end
    return nil
end

---Return true when `col` carries a tag that ignores Souls (never obstructs projectiles or line of sight).
---@param col any
---@return boolean
local function isNonObstructing(col)
    return type(col) == "table" and col.tags ~= nil and Physics.colliderIgnores(col, "soul")
end

---Return true if a z-ranged block `[base, top)` collides with `vessel`.
---@param block BlockHeightMeta
---@param vessel Vessel
---@return boolean
function height.blockCollidesVessel(block, vessel)
    local worldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local stepUp = getStepUp(vessel)
    return worldZ + stepUp < block.top and worldZ + zHeight > block.base
end

---Return true if a static collider blocks a point/projectile flying at `worldZ`.
---Block colliders stop only when `base <= worldZ < top`; vessel-owned colliders check vertical overlap;
---barriers and untagged static geometry block at every height; soul-ignored tags (`"effect"`, `"ghost"`,
---`"ignore"`, `"warp"`) never block.
---@param collider collider
---@param worldZ number
---@param vessel? Vessel Optional flying Vessel for Vessel-vs-Vessel vertical overlap checks.
---@return boolean
function height.staticColliderBlocksAtZ(collider, worldZ, vessel)
    if collider.body:getType() ~= "static" or isNonObstructing(collider) then
        return false
    end

    local block = height.getBlockMeta(collider)
    if block then
        return worldZ >= block.base and worldZ < block.top
    end

    if collider.owner and vessel then
        return height.vesselsOverlapZ(vessel, collider.owner)
    end

    return true
end

---Return whether a straight line in `world` from `(fromX, fromY)` to `(toX, toY)` is free of
---static solid geometry at the requested height (`opts.vessel` or `opts.sightZ`).
---@param world love.World
---@param fromX number
---@param fromY number
---@param toX number
---@param toY number
---@param opts? LineOfSightOpts
---@return boolean clear
function height.hasLineOfSight(world, fromX, fromY, toX, toY, opts)
    if fromX == toX and fromY == toY then
        return true
    end

    local ignoreA = opts and opts.ignoreBodyA or nil
    local ignoreB = opts and opts.ignoreBodyB or nil
    local sightZ = opts and opts.sightZ or nil
    local vessel = opts and opts.vessel or nil

    local blocked = false
    world:rayCast(fromX, fromY, toX, toY, function(fixture)
        local body = fixture:getBody()
        if
            body ~= ignoreA
            and body ~= ignoreB
            and body:getType() == "static"
            and not fixture:isSensor()
            and not isNonObstructing(fixture:getUserData())
        then
            local block = height.getBlockMeta(fixture)
            if block then
                if vessel then
                    if height.blockCollidesVessel(block, vessel) then
                        blocked = true
                        return 0
                    end
                    return -1
                elseif sightZ ~= nil then
                    if block.base <= sightZ and sightZ < block.top then
                        blocked = true
                        return 0
                    end
                    return -1
                end
            else
                -- Vessel-owned props (e.g. Husks) obstruct only the heights they occupy.
                local col = fixture:getUserData()
                local owner = type(col) == "table" and col.owner or nil
                if owner then
                    if vessel then
                        if height.vesselsOverlapZ(vessel, owner) then
                            blocked = true
                            return 0
                        end
                        return -1
                    elseif sightZ ~= nil then
                        local minZ, maxZ = height.getZRange(owner)
                        if minZ <= sightZ and sightZ < maxZ then
                            blocked = true
                            return 0
                        end
                        return -1
                    end
                end
            end
            -- Barriers and untagged static geometry block at every height.
            blocked = true
            return 0
        end
        return -1
    end)

    return not blocked
end

---Return whether two colliders (or their fixtures) should collide given their vertical intervals.
---Barriers, warps and non-block static walls are z-agnostic and always collide.
---@param colA collider|love.Fixture
---@param colB collider|love.Fixture
---@return boolean
function height.shouldCollide(colA, colB)
    if type(colA) ~= "table" then
        colA = colA:getUserData()
    end
    if type(colB) ~= "table" then
        colB = colB:getUserData()
    end

    local blockA = height.getBlockMeta(colA)
    local blockB = height.getBlockMeta(colB)
    local vesselA = type(colA) == "table" and colA.owner or nil
    local vesselB = type(colB) == "table" and colB.owner or nil

    if blockA and vesselB then
        return height.blockCollidesVessel(blockA, vesselB)
    end
    if blockB and vesselA then
        return height.blockCollidesVessel(blockB, vesselA)
    end
    if vesselA and vesselB then
        return height.vesselsOverlapZ(vesselA, vesselB)
    end

    -- Barriers and warps collide at every height.
    return true
end

---Return true when airborne `actor` descends onto `prop`'s top this step, inside `propFixture`.
---@param actorCol collider
---@param actor Vessel
---@param prop Vessel
---@param propFixture love.Fixture
---@return boolean
local function landsOnTop(actorCol, actor, prop, propFixture)
    local prevWorldZ = actor.prevWorldZ
    if not actor.isAirborne or prevWorldZ == nil or prop.bounceable ~= true or actor.bounceable then
        return false
    end

    local curWorldZ = height.getWorldZ(actor)
    if prevWorldZ <= curWorldZ then
        return false
    end

    local propTop = height.getWorldZ(prop) + (prop.zHeight or prop.height or 16)
    if prevWorldZ < propTop - TOP_BOUNCE_TOLERANCE or curWorldZ > propTop then
        return false
    end
    local ax, ay = actorCol.body:getPosition()
    return propFixture:testPoint(ax, ay)
end

---Ignore the actor/prop pair so the rebound clears the prop, and queue the rebound after the step.
---An actor landing on two adjacent bounceable props in one step ignores both but rebounds once.
---@param physics physics
---@param actorCol collider
---@param propCol collider
---@param actor Vessel
---@return nil
local function queueBounce(physics, actorCol, propCol, actor)
    physics:addTemporaryIgnore(actorCol, propCol, DEFAULT_IGNORE_DURATION)
    if bounceQueued[actor] then
        return
    end
    bounceQueued[actor] = true
    physics:defer(function()
        bounceQueued[actor] = nil
        if actor:isRemoved() then
            return
        end
        actor.vz = BOUNCE_JUMP_SPEED
        actor.isAirborne = true
        height.wake(actor)
        if actor.onPropBounce then
            actor:onPropBounce()
        end
    end)
end

---`preSolve` hook: when an airborne actor descends onto a bounceable prop's top, ignore the pair and
---queue a rebound through `physics:defer`. Checks both directions. Returns true when a bounce triggered.
---@param physics physics
---@param colA collider
---@param colB collider
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return boolean bounced
function height.tryTopBounce(physics, colA, colB, fixtureA, fixtureB)
    local vesselA = colA.owner
    local vesselB = colB.owner
    if not vesselA or not vesselB then
        return false
    end
    if landsOnTop(colA, vesselA, vesselB, fixtureB) then
        queueBounce(physics, colA, colB, vesselA)
        return true
    end
    if landsOnTop(colB, vesselB, vesselA, fixtureA) then
        queueBounce(physics, colB, colA, vesselB)
        return true
    end
    return false
end

---Sample the highest reachable surface under `vessel`'s foot diamond up to `maxZ`.
---Checks both the cell matrix and `surfaceOnly` platform decks (bridges).
---@param vessel Vessel
---@param mapQuery MapQuery
---@param maxZ number Maximum surface height in pixels (`worldZ + stepUp`).
---@param currentZ number Vessel's current `worldZ` in pixels.
---@return number bestElev
---@return integer? bestClusterId
---@return PlatformRecord? bestPlatform
local function sampleFootSurface(vessel, mapQuery, maxZ, currentZ)
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * FOOT_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * FOOT_SAMPLE_RATIO

    local bestElev = 0
    local bestClusterId = nil
    local bestPlatform = nil

    for i = 1, 5 do
        local px = x + DIAMOND_DX[i] * rx
        local py = y + DIAMOND_DY[i] * ry
        local elev, clusterId, platform = mapQuery:surfaceAtPoint(px, py, maxZ, currentZ)
        if elev and elev > bestElev then
            bestElev = elev
            bestClusterId = clusterId
            bestPlatform = platform
        end
    end

    return bestElev, bestClusterId, bestPlatform
end

---Find the lowest overhead block or platform underside (`base > floorZ`) above `vessel`'s body footprint.
---@param vessel Vessel
---@param mapQuery MapQuery
---@param floorZ number
---@return number ceilingPx
local function sampleOverheadCeiling(vessel, mapQuery, floorZ)
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * BODY_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * BODY_SAMPLE_RATIO
    local ceiling = math.huge
    for i = 1, 5 do
        local px = x + DIAMOND_DX[i] * rx
        local py = y + DIAMOND_DY[i] * ry
        local limit = mapQuery:ceilingAt(px, py, floorZ)
        ceiling = math.min(ceiling, limit)
    end
    return ceiling
end

---Launch a Vessel into a jump from its current height. Returns true when a jump started.
---@param vessel Vessel
---@param fromAir? boolean Also allow the jump while airborne (e.g. coyote time).
---@return boolean jumped
function height.jump(vessel, fromAir)
    if not vessel or vessel:isRemoved() then
        return false
    end
    if not fromAir and (vessel.isAirborne or (vessel.z or 0) > 0) then
        return false
    end

    vessel.vz = height.JUMP_VELOCITY
    vessel.isAirborne = true
    height.wake(vessel)
    return true
end

---Return the seconds until an airborne Vessel falls back to its current `elevation`, or 0 when grounded.
---@param vessel Vessel
---@return number
function height.timeToLand(vessel)
    local z, vz = vessel.z or 0, vessel.vz or 0
    if not vessel.isAirborne or z <= 0 then
        return 0
    end
    return math.max(0, (vz + math.sqrt(vz * vz + 2 * GRAVITY * z)) / GRAVITY)
end

---Raise a jump's apex by a fixed distance without moving the vessel or bypassing ceilings.
---@param vessel Vessel
---@param extraHeight number Additional height in pixels.
---@return boolean boosted
function height.boostJump(vessel, extraHeight)
    if not vessel or vessel:isRemoved() or not vessel.isAirborne or (vessel.z or 0) <= 0 then
        return false
    end

    -- On either side of the apex, vz^2 / (2g) is the distance to the original peak.
    -- Taking the positive root redirects a falling jump upward without changing the target height.
    vessel.vz = math.sqrt(vessel.vz * vessel.vz + 2 * GRAVITY * extraHeight)
    height.wake(vessel)
    return true
end

---Advance vertical velocity and gravity for an airborne Vessel, clamping against overhead ceilings.
---Records `vessel.prevWorldZ` every tick for `preSolve` top-bounce crossing checks.
---Leaves `z` untouched when `not vessel.isAirborne` so animation-driven hops (e.g. NPC nudges) stay intact.
---@param vessel Vessel
---@param dt number Delta time in seconds.
---@param mapQuery? MapQuery Optional map query facade for overhead ceiling checks.
---@return nil
function height.updateVertical(vessel, dt, mapQuery)
    if not vessel or vessel:isRemoved() then
        return
    end

    -- Recorded every tick so `preSolve` top-bounces compare against this step's exact crossing.
    local prevWorldZ = height.getWorldZ(vessel)
    vessel.prevWorldZ = prevWorldZ
    if not vessel.isAirborne then
        return
    end

    local zHeight = vessel.zHeight or vessel.height or 16
    local newZ = vessel.z + vessel.vz * dt - 0.5 * GRAVITY * dt * dt
    local newVz = vessel.vz - GRAVITY * dt

    -- Prevent jumping upward through the underside of a floating block or platform deck.
    if mapQuery and vessel.vz > 0 then
        local ceiling = sampleOverheadCeiling(vessel, mapQuery, prevWorldZ)
        if vessel.elevation + newZ + zHeight > ceiling then
            newZ = math.max(0, ceiling - vessel.elevation - zHeight)
            newVz = math.min(0, newVz)
        end
    end

    -- A full arc can leave a few trillionths of a pixel above the floor at touchdown.
    if newZ <= 1e-9 then
        vessel.z = 0
        vessel.vz = 0
        vessel.isAirborne = false
    else
        vessel.z = newZ
        vessel.vz = newVz
    end

    height.wake(vessel)
end

---Update `vessel.elevation` and `vessel.supportId` from the highest surface under its foot diamond.
---Preserves `worldZ` on drop-offs so the sprite starts falling from its current visual height with no snap.
---@param vessel Vessel
---@param mapQuery? MapQuery
---@return nil
function height.updateFooting(vessel, mapQuery)
    if not vessel or vessel:isRemoved() or not mapQuery then
        return
    end

    local worldZ = height.getWorldZ(vessel)
    local stepUp = getStepUp(vessel)
    local newElev, clusterId, platform = sampleFootSurface(vessel, mapQuery, worldZ + stepUp, worldZ)

    if newElev ~= vessel.elevation then
        local newZ = math.max(0, worldZ - newElev)
        vessel.elevation = newElev
        vessel.z = newZ
        vessel.supportId = clusterId
        vessel.supportPlatform = platform

        if newZ > 0 then
            if not vessel.isAirborne then
                vessel.vz = 0
                vessel.isAirborne = true
            end
        else
            vessel.vz = 0
            vessel.isAirborne = false
        end

        height.wake(vessel)
    else
        vessel.supportId = clusterId
        vessel.supportPlatform = platform
    end
end

---Lift `vessel` onto the top of any block layer enclosing its vertical extent at its body footprint.
---Called on `Realm:rebuildMap()` so placing a block onto a standing actor lifts it instead of trapping it.
---@param vessel Vessel
---@param mapQuery? MapQuery
---@return boolean lifted
function height.liftEnclosedVessel(vessel, mapQuery)
    if not vessel or vessel:isRemoved() or not mapQuery then
        return false
    end

    local worldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * BODY_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * BODY_SAMPLE_RATIO

    local lifted = false
    for _ = 1, 16 do
        local liftTop = nil
        for i = 1, 5 do
            local px = x + DIAMOND_DX[i] * rx
            local py = y + DIAMOND_DY[i] * ry
            local col, row = mapQuery:worldToCell(px, py)
            local cell = mapQuery:getCell(col, row)
            if cell then
                local layers = cell.layers
                for li = 1, #layers do
                    local basePx = height.toPixels(layers[li].bottom)
                    local topPx = height.toPixels(layers[li].top)
                    if worldZ < topPx and (worldZ + zHeight) > basePx then
                        if not liftTop or topPx > liftTop then
                            liftTop = topPx
                        end
                    end
                end
            end
        end

        if not liftTop then
            break
        end

        worldZ = liftTop
        lifted = true
    end

    if not lifted then
        return false
    end

    vessel.elevation = worldZ
    vessel.z = 0
    vessel.vz = 0
    vessel.isAirborne = false
    height.wake(vessel)
    return true
end

return height
