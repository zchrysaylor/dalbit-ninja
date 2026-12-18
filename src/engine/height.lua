---Height physics, unit conversions, z-range overlap checks, Box2D `preSolve` contact filtering,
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
-- Peak jump height: v^2 / (2g) = 144^2 / 960 = 21.6px (clears a 2-step 16px ledge, not a 3-step 24px cliff).
local DEFAULT_JUMP_SPEED = 144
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

---@class TemporaryIgnore
---@field a collider
---@field b collider
---@field remaining number Seconds left before the pair collides again.

---@type TemporaryIgnore[]
local temporaryIgnores = {}
-- Actors queued during `world:update` to rebound once the step finishes (set; dedups per frame).
---@type table<Vessel, true>
local pendingBounces = {}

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
---barriers and untagged static geometry block at every height.
---@param collider collider
---@param worldZ number
---@param vessel? Vessel Optional flying Vessel for Vessel-vs-Vessel vertical overlap checks.
---@return boolean
function height.staticColliderBlocksAtZ(collider, worldZ, vessel)
    if collider.body:getType() ~= "static" then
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
        if body ~= ignoreA and body ~= ignoreB and body:getType() == "static" and not fixture:isSensor() then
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

---Return whether `colA` and `colB` currently ignore each other after a top-bounce.
---@param colA collider
---@param colB collider
---@return boolean
function height.isPairIgnored(colA, colB)
    for i = 1, #temporaryIgnores do
        local entry = temporaryIgnores[i]
        if (entry.a == colA and entry.b == colB) or (entry.a == colB and entry.b == colA) then
            return true
        end
    end
    return false
end

---Stop `colA` and `colB` from colliding for `duration` seconds (refreshes an existing pair).
---@param colA collider
---@param colB collider
---@param duration? number Seconds; defaults to 0.25.
---@return nil
function height.addTemporaryIgnore(colA, colB, duration)
    duration = duration or DEFAULT_IGNORE_DURATION
    for i = 1, #temporaryIgnores do
        local entry = temporaryIgnores[i]
        if (entry.a == colA and entry.b == colB) or (entry.a == colB and entry.b == colA) then
            entry.remaining = math.max(entry.remaining, duration)
            return
        end
    end
    temporaryIgnores[#temporaryIgnores + 1] = { a = colA, b = colB, remaining = duration }
end

---Count down temporary pair-ignores, dropping expired or destroyed pairs.
---@param dt number Delta time in seconds.
---@return nil
function height.updateTemporaryIgnores(dt)
    for i = #temporaryIgnores, 1, -1 do
        local entry = temporaryIgnores[i]
        entry.remaining = entry.remaining - dt
        if entry.remaining <= 0 or entry.a:isDestroyed() or entry.b:isDestroyed() then
            table.remove(temporaryIgnores, i)
        end
    end
end

---Drop every temporary pair-ignore and queued bounce (e.g. on map teardown).
---@return nil
function height.clearTemporaryIgnores()
    temporaryIgnores = {}
    pendingBounces = {}
end

---Apply rebounds queued by `preSolve` top-bounces. Call after `world:update(dt)`.
---@return nil
function height.flushBounces()
    for actor in pairs(pendingBounces) do
        if not actor:isRemoved() then
            actor.vz = BOUNCE_JUMP_SPEED
            actor.isAirborne = true
            height.wake(actor)
            if actor.onPropBounce then
                actor:onPropBounce()
            end
        end
    end
    pendingBounces = {}
end

---Return whether two non-sensor Box2D fixtures should collide given their vertical intervals.
---Barriers and non-block static walls are z-agnostic and always collide.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return boolean
function height.shouldCollide(fixtureA, fixtureB)
    local colA = fixtureA:getUserData()
    local colB = fixtureB:getUserData()

    if type(colA) == "table" and type(colB) == "table" and height.isPairIgnored(colA, colB) then
        return false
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

---Queue a rebound when airborne `actor` descends onto `prop`'s top this step, ignoring the pair so it clears.
---@param actorCol collider
---@param propCol collider
---@param actor Vessel
---@param prop Vessel
---@param propFixture love.Fixture
---@return boolean bounced
local function tryTopBounce(actorCol, propCol, actor, prop, propFixture)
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
    if not propFixture:testPoint(ax, ay) then
        return false
    end

    height.addTemporaryIgnore(actorCol, propCol, DEFAULT_IGNORE_DURATION)
    pendingBounces[actor] = true
    return true
end

---Box2D `preSolve` callback: disables solid contacts that do not overlap vertically,
---and turns an airborne actor descending onto a bounceable prop's top into a rebound.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@param contact love.Contact
---@return nil
function height.preSolve(fixtureA, fixtureB, contact)
    if not height.shouldCollide(fixtureA, fixtureB) then
        contact:setEnabled(false)
        return
    end

    local colA = fixtureA:getUserData()
    local colB = fixtureB:getUserData()
    local vesselA = type(colA) == "table" and colA.owner or nil
    local vesselB = type(colB) == "table" and colB.owner or nil
    if not vesselA or not vesselB then
        return
    end

    if tryTopBounce(colA, colB, vesselA, vesselB, fixtureB) or tryTopBounce(colB, colA, vesselB, vesselA, fixtureA) then
        contact:setEnabled(false)
    end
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

---Launch a grounded Vessel into a jump. Returns true when a jump started.
---@param vessel Vessel
---@param jumpSpeed? number Upward launch speed in pixels/sec (defaults to `DEFAULT_JUMP_SPEED`).
---@return boolean jumped
function height.jump(vessel, jumpSpeed)
    if not vessel or vessel:isRemoved() then
        return false
    end
    if vessel.isAirborne or (vessel.z or 0) > 0 then
        return false
    end

    vessel.vz = jumpSpeed or DEFAULT_JUMP_SPEED
    vessel.isAirborne = true
    height.wake(vessel)
    return true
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
