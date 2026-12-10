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

---@class RangedAimTarget
---@field dirX number Normalized ground-plane launch direction X.
---@field dirY number Normalized ground-plane launch direction Y.
---@field targetX number Ground-plane target X in pixels.
---@field targetY number Ground-plane target Y in pixels.
---@field targetWorldZ number Target height in pixels above height 0.
---@field targetDist number Ground-plane distance from shooter to target in pixels.
---@field isDownhill boolean True when aiming at a surface or entity lower than launch height.
---@field targetVessel? Vessel Locked lower target Vessel when cursor directly hits one.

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
            end
            blocked = true
            return 0
        end
        return -1
    end)

    return not blocked
end

---Return whether two non-sensor Box2D fixtures should collide given their vertical intervals.
---Barriers and non-block static walls are z-agnostic and always collide.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return boolean
function height.shouldCollide(fixtureA, fixtureB)
    local colA = fixtureA:getUserData()
    local colB = fixtureB:getUserData()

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
---@param mapQuery MapQuery
---@param floorZ number
---@return number? ceilingPx
local function sampleOverheadCeiling(vessel, mapQuery, floorZ)
    local x, y = vessel.x, vessel.y
    local rx = (vessel.colliderWidth or 8) * BODY_SAMPLE_RATIO
    local ry = (vessel.colliderHeight or 8) * BODY_SAMPLE_RATIO
    local ceiling = nil
    local platforms = mapQuery:getPlatforms()

    for i = 1, 5 do
        local px = x + DIAMOND_DX[i] * rx
        local py = y + DIAMOND_DY[i] * ry
        local col, row = mapQuery:worldToCell(px, py)
        local cell = mapQuery:getCell(col, row)
        if cell then
            local layers = cell.layers
            for li = 1, #layers do
                local basePx = height.toPixels(layers[li].bottom)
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
---@param mapQuery? MapQuery Optional map query facade for overhead ceiling checks.
---@return nil
function height.updateVertical(vessel, dt, mapQuery)
    if not vessel or vessel:isRemoved() or not vessel.isAirborne then
        return
    end

    local prevWorldZ = height.getWorldZ(vessel)
    local zHeight = vessel.zHeight or vessel.height or 16
    local newZ = vessel.z + vessel.vz * dt
    local newVz = vessel.vz - GRAVITY * dt

    -- Prevent jumping upward through the underside of a floating block or platform deck.
    if mapQuery and vessel.vz > 0 then
        local ceiling = sampleOverheadCeiling(vessel, mapQuery, prevWorldZ)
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

---Shared default height offset (px) above feet where projectiles launch and aim onto empty surfaces.
height.DEFAULT_PROJECTILE_LAUNCH_OFFSET_Z = 3
local TARGET_PICK_PADDING_PX = 2
local TARGET_TORSO_OFFSET_Z = 5
local OWN_CLIFF_BASE_LEAD_PX = 8
local RIM_SCAN_STEP_PX = 4
-- 9-point circle sample (center + 4 cardinals + 4 diagonals) for rim-clearance checks.
local RIM_CIRCLE_DX = { 0, -1, 1, 0, 0, -0.70710678, 0.70710678, -0.70710678, 0.70710678 }
local RIM_CIRCLE_DY = { 0, 0, 0, -1, 1, -0.70710678, -0.70710678, 0.70710678, 0.70710678 }

---Compute the parabolic drop coefficient `a` (`worldZ(s) = launchWorldZ - a * s^2`) so a projectile
---launched horizontally at `launchWorldZ` descends to `targetWorldZ` after traveling `horizontalDist`
---ground-plane pixels. Returns `0` for flat or uphill shots.
---@param launchWorldZ number Launch height in pixels.
---@param targetWorldZ number Target height in pixels.
---@param horizontalDist number Ground-plane drop run distance in pixels.
---@return number dropCoeff
function height.computeDownhillDropCoeff(launchWorldZ, targetWorldZ, horizontalDist)
    local drop = launchWorldZ - targetWorldZ
    if drop <= 0 or horizontalDist <= 0 then
        return 0
    end
    -- Clamp sub-pixel runs to 1px so tiny horizontal distances cannot blow up the parabola slope.
    local safeDist = math.max(horizontalDist, 1)
    return drop / (safeDist * safeDist)
end

---Return true when a projectile centered at `(x, y)` with `clearanceRadius` still overlaps any
---surface at or above `shooterElev`.
---@param mapQuery MapQuery
---@param x number
---@param y number
---@param shooterElev number
---@param clearanceRadius number
---@return boolean
local function overlapsLaunchPlateau(mapQuery, x, y, shooterElev, clearanceRadius)
    if clearanceRadius <= 0 then
        return mapQuery:surfaceAtPoint(x, y, shooterElev, shooterElev) >= shooterElev
    end

    for i = 1, 9 do
        local sx = x + RIM_CIRCLE_DX[i] * clearanceRadius
        local sy = y + RIM_CIRCLE_DY[i] * clearanceRadius
        if mapQuery:surfaceAtPoint(sx, sy, shooterElev, shooterElev) >= shooterElev then
            return true
        end
    end
    return false
end

---Bisect `(lo, hi]` where `lo` overlaps the launch plateau and `hi` has cleared it, returning the
---tightest upper bound `hi` that still clears `shooterElev`.
---@param mapQuery MapQuery
---@param startX number
---@param startY number
---@param dirX number
---@param dirY number
---@param lo number
---@param hi number
---@param shooterElev number
---@param clearanceRadius number
---@return number
local function bisectPlateauRim(mapQuery, startX, startY, dirX, dirY, lo, hi, shooterElev, clearanceRadius)
    for _ = 1, 3 do
        local mid = (lo + hi) * 0.5
        if overlapsLaunchPlateau(mapQuery, startX + dirX * mid, startY + dirY * mid, shooterElev, clearanceRadius) then
            lo = mid
        else
            hi = mid
        end
    end
    return hi
end

---Walk the ground-plane ray from `(startX, startY)` along `(dirX, dirY)` up to `maxDist` and return
---the horizontal distance where the supporting surface first drops below `shooterElev` (with optional
---`clearanceRadius` padding so a projectile's hit circle clears its own cliff wall before descending).
---Used so downhill projectiles launched while set back from a cliff rim stay level over their own
---plateau and begin descending once past the rim. (Stops at the first rim even if a second
---equal-height plateau lies farther along the ray.)
---@param mapQuery? MapQuery
---@param startX number
---@param startY number
---@param dirX number
---@param dirY number
---@param maxDist number
---@param shooterElev number
---@param clearanceRadius? number Optional projectile hit radius in pixels (defaults to 0).
---@return number rimDist
function height.findPlateauRimDistance(mapQuery, startX, startY, dirX, dirY, maxDist, shooterElev, clearanceRadius)
    if not mapQuery or shooterElev <= 0 or maxDist <= 0 then
        return 0
    end

    local radius = math.max(0, clearanceRadius or 0)
    if not overlapsLaunchPlateau(mapQuery, startX, startY, shooterElev, radius) then
        return 0
    end

    local prevS = 0
    local s = RIM_SCAN_STEP_PX
    while s < maxDist do
        if not overlapsLaunchPlateau(mapQuery, startX + dirX * s, startY + dirY * s, shooterElev, radius) then
            return bisectPlateauRim(mapQuery, startX, startY, dirX, dirY, prevS, s, shooterElev, radius)
        end
        prevS = s
        s = s + RIM_SCAN_STEP_PX
    end

    if not overlapsLaunchPlateau(mapQuery, startX + dirX * maxDist, startY + dirY * maxDist, shooterElev, radius) then
        return bisectPlateauRim(mapQuery, startX, startY, dirX, dirY, prevS, maxDist, shooterElev, radius)
    end
    return maxDist
end

---Return whether `candidate` is occluded from the camera by the frontmost picked surface at `(mouseX, mouseY)`.
---@param candidate Vessel
---@param surfaceHit? SurfacePickHit
---@param tileHeight number
---@return boolean occluded
local function isTargetOccludedBySurface(candidate, surfaceHit, tileHeight)
    if not surfaceHit then
        return false
    end

    local candWorldZ = height.getWorldZ(candidate)
    if surfaceHit.platform then
        return candWorldZ < surfaceHit.platform.elevation and candidate:getSortY() <= surfaceHit.platform.bottom
    end

    local surfaceElev = height.toPixels(surfaceHit.apex)
    if candWorldZ >= surfaceElev then
        return false
    end

    local surfaceSouthY = surfaceHit.row * tileHeight
    return candidate:getSortY() <= surfaceSouthY
end

---Find the frontmost visible, damageable Vessel under visual point `(mouseX, mouseY)`.
---Checks all elevations so a same-level or higher enemy in front blocks locking onto a lower enemy behind it.
---@param shooter Vessel
---@param mouseX number
---@param mouseY number
---@param surfaceHit? SurfacePickHit
---@param tileHeight number
---@param targetGroups? Vessel[][]
---@return Vessel?
local function pickVisibleTargetAt(shooter, mouseX, mouseY, surfaceHit, tileHeight, targetGroups)
    if not targetGroups then
        return nil
    end

    local best = nil
    local bestSortY = -math.huge
    local bestDistSq = math.huge

    for gi = 1, #targetGroups do
        local group = targetGroups[gi]
        if group then
            for i = 1, #group do
                local cand = group[i]
                local hurtbox = cand and cand.hurtbox or nil
                local hurtboxActive = hurtbox ~= nil
                    and hurtbox.damageable ~= false
                    and not (hurtbox.fixture and hurtbox.fixture:isDestroyed())
                if
                    cand
                    and cand ~= shooter
                    and not cand:isRemoved()
                    and hurtboxActive
                    and not (cand.canTakeDamage and not cand:canTakeDamage())
                    and not (shooter.team and cand.team and shooter.team == cand.team)
                then
                    local drawX, drawY = cand:getDrawPosition()
                    local scale = cand.scale or 1
                    local originX = cand.originX or (cand.width / 2)
                    local originY = cand.originY or (cand.height / 2)
                    local left = drawX - originX * scale - TARGET_PICK_PADDING_PX
                    local right = left + cand.width * scale + TARGET_PICK_PADDING_PX * 2
                    local top = drawY - originY * scale - TARGET_PICK_PADDING_PX
                    local bottom = top + cand.height * scale + TARGET_PICK_PADDING_PX * 2

                    if
                        mouseX >= left
                        and mouseX <= right
                        and mouseY >= top
                        and mouseY <= bottom
                        and not isTargetOccludedBySurface(cand, surfaceHit, tileHeight)
                    then
                        local sortY = cand:getSortY()
                        local cx = (left + right) * 0.5
                        local cy = (top + bottom) * 0.5
                        local distSq = (mouseX - cx) * (mouseX - cx) + (mouseY - cy) * (mouseY - cy)
                        if sortY > bestSortY or (sortY == bestSortY and distSq < bestDistSq) then
                            best = cand
                            bestSortY = sortY
                            bestDistSq = distSq
                        end
                    end
                end
            end
        end
    end

    return best
end

---Resolve a ranged aim target from visual cursor `(mouseX, mouseY)` for `shooter`.
---When `shooter` stands on an elevated surface (`shooter.elevation > 0`) and the cursor points at a
---lower visible damageable target or surface (cap, ground, bridge, or wall face), unprojects onto that
---lower target/surface for downhill flight. Level/uphill shots and shots while over height-0 ground
---(including mid-jump over ground) remain flat on the shooter's height plane.
---Empty lower surfaces target `surfaceElev + offsetZ` (chest height), so leading shots pass through a
---ground target's hurtbox and touch down slightly past the cursor. Non-own lower wall faces target
---`(mouseX, wallY, faceZ)` (shots approaching from north of that terrace may land on its top cap first).
---@param shooter Vessel
---@param mouseX number Visual world cursor X.
---@param mouseY number Visual world cursor Y.
---@param mapQuery? MapQuery
---@param targetGroups? Vessel[][] Candidate live target arrays (e.g. `{ souls, husks }`).
---@param launchOffsetZ? number Launch height above shooter's feet (defaults to `DEFAULT_PROJECTILE_LAUNCH_OFFSET_Z`).
---@param fallbackDirX? number Fallback normalized direction X when cursor coincides with shooter.
---@param fallbackDirY? number Fallback normalized direction Y when cursor coincides with shooter.
---@return RangedAimTarget
function height.resolveRangedAim(
    shooter,
    mouseX,
    mouseY,
    mapQuery,
    targetGroups,
    launchOffsetZ,
    fallbackDirX,
    fallbackDirY
)
    local px, py = shooter:getPosition()
    local offsetZ = launchOffsetZ or height.DEFAULT_PROJECTILE_LAUNCH_OFFSET_Z
    local shooterElev = shooter.elevation or 0
    local shooterWorldZ = height.getWorldZ(shooter)
    local launchWorldZ = shooterWorldZ + offsetZ

    local targetX = mouseX
    local targetY = mouseY + launchWorldZ
    local targetWorldZ = launchWorldZ
    local isDownhill = false
    local targetVessel = nil

    if mapQuery and shooterElev > 0 then
        local surfaceHit = mapQuery:pickSurfaceAt(mouseX, mouseY)
        local visibleTarget =
            pickVisibleTargetAt(shooter, mouseX, mouseY, surfaceHit, mapQuery.tileHeight, targetGroups)

        if visibleTarget then
            local candElev = visibleTarget.elevation or 0
            local candWorldZ = height.getWorldZ(visibleTarget)
            if candElev < shooterElev and candWorldZ < shooterWorldZ then
                local tx, ty = visibleTarget:getPosition()
                local candHeight = visibleTarget.zHeight or visibleTarget.height or 16
                local torsoZ = math.min(math.max(offsetZ, TARGET_TORSO_OFFSET_Z), candHeight * 0.5)
                local candTargetZ = candWorldZ + torsoZ
                if candTargetZ < launchWorldZ then
                    targetX = tx
                    targetY = ty
                    targetWorldZ = candTargetZ
                    isDownhill = true
                    targetVessel = visibleTarget
                end
            end
        elseif surfaceHit then
            if surfaceHit.wallFace then
                local face = surfaceHit.wallFace
                local wallY = face.row * mapQuery.tileHeight
                local floorPx = height.toPixels(face.floorZ)
                local apexPx = height.toPixels(face.apex)
                if shooter.supportId and face.clusterId == shooter.supportId then
                    -- Aiming at the south cliff face of the shooter's own plateau targets the floor just past its base.
                    if floorPx < shooterElev then
                        targetX = mouseX
                        targetY = wallY + OWN_CLIFF_BASE_LEAD_PX
                        targetWorldZ = floorPx + offsetZ
                        isDownhill = targetWorldZ < launchWorldZ
                    end
                else
                    local faceZ = math.max(floorPx, math.min(apexPx, wallY - mouseY))
                    if faceZ < launchWorldZ then
                        targetX = mouseX
                        targetY = wallY
                        targetWorldZ = faceZ
                        isDownhill = true
                    end
                end
            else
                local surfaceElev = surfaceHit.platform and surfaceHit.platform.elevation
                    or height.toPixels(surfaceHit.apex)
                if surfaceElev < shooterElev then
                    targetWorldZ = surfaceElev + offsetZ
                    targetX = mouseX
                    targetY = mouseY + targetWorldZ
                    isDownhill = true
                end
            end
        end
    end

    local dx = targetX - px
    local dy = targetY - py
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist == 0 then
        return {
            dirX = fallbackDirX or 0,
            dirY = fallbackDirY or 1,
            targetX = px,
            targetY = py,
            targetWorldZ = launchWorldZ,
            targetDist = 0,
            isDownhill = false,
            targetVessel = nil,
        }
    end

    return {
        dirX = dx / dist,
        dirY = dy / dist,
        targetX = targetX,
        targetY = targetY,
        targetWorldZ = targetWorldZ,
        targetDist = dist,
        isDownhill = isDownhill,
        targetVessel = targetVessel,
    }
end

---Update a projectile's height and supporting surface after physics has moved `(x, y)`.
---Flat projectiles (`dropCoeff == 0`) keep `worldZ` constant while their shadow drops onto lower surfaces.
---Descending projectiles (`dropCoeff > 0` with `launchWorldZ`) stay level until `dropStartDist` (clearing the
---shooter's own plateau lip), then follow `worldZ(s) = launchWorldZ - dropCoeff * (s - dropStartDist)^2`,
---setting `projectile.hitGround = true` upon touching the surface below (side-wall blocks are handled by Box2D).
---@param projectile Projectile
---@param mapQuery? MapQuery
---@return nil
function height.updateProjectileSurface(projectile, mapQuery)
    if not projectile or projectile:isRemoved() or not mapQuery then
        return
    end

    local prevWorldZ = height.getWorldZ(projectile)
    local dropCoeff = projectile.dropCoeff or 0
    local isDescending = dropCoeff > 0 and projectile.launchWorldZ ~= nil
    local hasDropped = false
    local worldZ = prevWorldZ

    if isDescending then
        local prevX = projectile.prevX or projectile.x
        local prevY = projectile.prevY or projectile.y
        local dx = projectile.x - prevX
        local dy = projectile.y - prevY
        local travel = (projectile.travelDist or 0) + math.sqrt(dx * dx + dy * dy)
        projectile.travelDist = travel

        local dropStart = projectile.dropStartDist or 0
        local dropS = travel - dropStart
        if dropS > 0 then
            hasDropped = true
            worldZ = projectile.launchWorldZ - dropCoeff * dropS * dropS
        else
            worldZ = projectile.launchWorldZ
        end
    end

    projectile.prevX = projectile.x
    projectile.prevY = projectile.y

    -- Query at `prevWorldZ` once descending so crossing downward through a terrace cap or
    -- sensor bridge deck registers a surface impact (caps above `prevWorldZ` are handled as walls by Box2D).
    local queryZ = hasDropped and math.max(0, prevWorldZ) or math.max(0, worldZ)
    local newElev, clusterId, platform = mapQuery:surfaceAtPoint(projectile.x, projectile.y, queryZ, queryZ)

    if hasDropped and worldZ <= newElev then
        projectile.elevation = newElev
        projectile.z = 0
        projectile.supportId = clusterId
        projectile.supportPlatform = platform
        projectile.hitGround = true
        return
    end

    projectile.elevation = newElev
    projectile.z = math.max(0, worldZ - newElev)
    projectile.supportId = clusterId
    projectile.supportPlatform = platform
end

return height
