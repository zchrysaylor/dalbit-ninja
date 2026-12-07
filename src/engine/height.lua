---Height physics, z-range overlap checks, Box2D `preSolve` contact filtering,
---diamond footing, falling, jumping, and ceiling clamping.
---Simulation stays in ground-plane `(x, y)` coordinates; height is represented by
---`elevation` (supporting surface) + `z` (airborne offset above `elevation`).

---@class height
local height = {}

local GRAVITY = 480
-- Peak jump height: v^2 / (2g) = 144^2 / 960 = 21.6px (clears a 2-step 16px ledge, not a 3-step 24px cliff).
local DEFAULT_JUMP_SPEED = 144
-- Tight stance diamond for footing checks so actors cannot stand past a cliff edge with their feet in mid-air.
local FOOT_SAMPLE_RATIO = 0.12
-- Full collider-footprint diamond for overhead ceiling clamps and lifting actors out of newly placed blocks.
local BODY_SAMPLE_RATIO = 0.45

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

---Return true if a z-ranged block `[base, top)` collides with `vessel`.
---@param block {kind: string, base: number, top: number}
---@param vessel Vessel
---@return boolean
function height.blockCollidesVessel(block, vessel)
    local worldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local stepUp = getStepUp(vessel)
    return worldZ + stepUp < block.top and worldZ + zHeight > block.base
end

---Return whether two non-sensor Box2D fixtures should collide given their vertical intervals.
---Barriers and legacy non-block walls are z-agnostic and always collide.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return boolean
function height.shouldCollide(fixtureA, fixtureB)
    local bodyA = fixtureA:getBody()
    local bodyB = fixtureB:getBody()
    local metaA = bodyA:getUserData()
    local metaB = bodyB:getUserData()
    local colA = fixtureA:getUserData()
    local colB = fixtureB:getUserData()

    local blockA = type(metaA) == "table" and metaA.kind == "block" and metaA or nil
    local blockB = type(metaB) == "table" and metaB.kind == "block" and metaB or nil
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

    -- Barriers, warps, and legacy static walls collide at every height.
    return true
end

---Box2D `preSolve` callback: disables solid contacts that do not overlap vertically.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@param contact love.Contact
---@return nil
function height.preSolve(fixtureA, fixtureB, contact)
    if not height.shouldCollide(fixtureA, fixtureB) then
        contact:setEnabled(false)
    end
end

---Sample the highest reachable surface under `vessel`'s foot diamond up to `maxZ`.
---Checks both the cell matrix and `surfaceOnly` platform decks (bridges).
---@param vessel Vessel
---@param mapData MapData
---@param maxZ number Maximum surface height in pixels (`worldZ + stepUp`).
---@param currentZ number Vessel's current `worldZ` in pixels.
---@return number bestElev
---@return integer? bestClusterId
---@return PlatformRecord? bestPlatform
local function sampleFootSurface(vessel, mapData, maxZ, currentZ)
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * FOOT_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * FOOT_SAMPLE_RATIO

    local bestElev = 0
    local bestClusterId = nil
    local bestPlatform = nil

    local points = {
        { x, y },
        { x - rx, y },
        { x + rx, y },
        { x, y - ry },
        { x, y + ry },
    }

    for i = 1, 5 do
        local elev, clusterId, platform = mapData:surfaceAtPoint(points[i][1], points[i][2], maxZ, currentZ)
        if elev > bestElev then
            bestElev = elev
            bestClusterId = clusterId
            bestPlatform = platform
        end
    end

    return bestElev, bestClusterId, bestPlatform
end

---Find the lowest overhead block or platform underside (`base > floorZ`) above `vessel`'s body footprint.
---@param vessel Vessel
---@param mapData MapData
---@param floorZ number
---@return number? ceilingPx
local function sampleOverheadCeiling(vessel, mapData, floorZ)
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * BODY_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * BODY_SAMPLE_RATIO
    local ceiling = nil

    local points = {
        { x, y },
        { x - rx, y },
        { x + rx, y },
        { x, y - ry },
        { x, y + ry },
    }

    local platforms = mapData:getPlatforms()

    for i = 1, 5 do
        local px, py = points[i][1], points[i][2]
        local col, row = mapData:worldToCell(px, py)
        local cell = mapData:getCell(col, row)
        if cell then
            local layers = cell.layers
            for li = 1, #layers do
                local basePx = layers[li].bottom * TILE_Z
                if basePx > floorZ and (not ceiling or basePx < ceiling) then
                    ceiling = basePx
                end
            end
        end

        for pi = 1, #platforms do
            local plat = platforms[pi]
            if px >= plat.left and px < plat.right and py >= plat.top and py < plat.bottom then
                if plat.underside > floorZ and (not ceiling or plat.underside < ceiling) then
                    ceiling = plat.underside
                end
            end
        end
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

---Advance vertical velocity and gravity for an airborne Vessel, clamping against overhead ceilings.
---Leaves `z` untouched when `not vessel.isAirborne` so animation-driven hops (e.g. NPC nudges) stay intact.
---@param vessel Vessel
---@param dt number Delta time in seconds.
---@param mapData? MapData Optional custom map for overhead ceiling checks.
---@return nil
function height.updateVertical(vessel, dt, mapData)
    if not vessel or vessel:isRemoved() or not vessel.isAirborne then
        return
    end

    local prevWorldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local newZ = vessel.z + vessel.vz * dt
    local newVz = vessel.vz - GRAVITY * dt

    -- Prevent jumping upward through the underside of a floating block.
    if mapData and vessel.vz > 0 then
        local ceiling = sampleOverheadCeiling(vessel, mapData, prevWorldZ)
        if ceiling and (vessel.elevation + newZ + zHeight) > ceiling then
            newZ = math.max(0, ceiling - vessel.elevation - zHeight)
            newVz = math.min(0, newVz)
        end
    end

    if newZ <= 0 then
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
---@param mapData? MapData
---@return nil
function height.updateFooting(vessel, mapData)
    if not vessel or vessel:isRemoved() or not mapData then
        return
    end

    local worldZ = height.getWorldZ(vessel)
    local stepUp = getStepUp(vessel)
    local newElev, clusterId, platform = sampleFootSurface(vessel, mapData, worldZ + stepUp, worldZ)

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
---@param mapData? MapData
---@return boolean lifted
function height.liftEnclosedVessel(vessel, mapData)
    if not vessel or vessel:isRemoved() or not mapData then
        return false
    end

    local worldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * BODY_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * BODY_SAMPLE_RATIO
    local points = {
        { x, y },
        { x - rx, y },
        { x + rx, y },
        { x, y - ry },
        { x, y + ry },
    }

    local lifted = false
    for _ = 1, 16 do
        local liftTop = nil
        for i = 1, 5 do
            local col, row = mapData:worldToCell(points[i][1], points[i][2])
            local cell = mapData:getCell(col, row)
            if cell then
                local layers = cell.layers
                for li = 1, #layers do
                    local basePx = layers[li].bottom * TILE_Z
                    local topPx = layers[li].top * TILE_Z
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

---Keep a flat-flying projectile's `worldZ` constant while updating `elevation`/`supportId`
---to the surface directly beneath it so its shadow drops onto lower ground naturally.
---@param projectile Projectile
---@param mapData? MapData
---@return nil
function height.updateProjectileSurface(projectile, mapData)
    if not projectile or projectile:isRemoved() or not mapData then
        return
    end

    local worldZ = height.getWorldZ(projectile)
    local newElev, clusterId, platform = mapData:surfaceAtPoint(projectile.x, projectile.y, worldZ, worldZ)

    projectile.elevation = newElev
    projectile.z = math.max(0, worldZ - newElev)
    projectile.supportId = clusterId
    projectile.supportPlatform = platform
end

return height
