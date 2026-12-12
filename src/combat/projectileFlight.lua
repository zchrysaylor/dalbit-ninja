---@class projectileFlight
local projectileFlight = {}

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
function projectileFlight.computeDownhillDropCoeff(launchWorldZ, targetWorldZ, horizontalDist)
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
        return mapQuery:surfaceAtPoint(x, y, shooterElev, shooterElev) == shooterElev
    end

    for i = 1, 9 do
        local sx = x + RIM_CIRCLE_DX[i] * clearanceRadius
        local sy = y + RIM_CIRCLE_DY[i] * clearanceRadius
        if mapQuery:surfaceAtPoint(sx, sy, shooterElev, shooterElev) == shooterElev then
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
function projectileFlight.findPlateauRimDistance(
    mapQuery,
    startX,
    startY,
    dirX,
    dirY,
    maxDist,
    shooterElev,
    clearanceRadius
)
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

---Update a projectile's height and supporting surface after physics has moved `(x, y)`.
---Flat projectiles (`dropCoeff == 0`) keep `worldZ` constant while their shadow drops onto lower surfaces.
---Descending projectiles (`dropCoeff > 0` with `launchWorldZ`) stay level until `dropStartDist` (clearing the
---shooter's own plateau lip), then follow `worldZ(s) = launchWorldZ - dropCoeff * (s - dropStartDist)^2`,
---setting `projectile.hitGround = true` upon touching the surface below (side-wall blocks are handled by Box2D).
---@param projectile Projectile
---@param mapQuery? MapQuery
---@return nil
function projectileFlight.updateSurface(projectile, mapQuery)
    if not projectile or projectile:isRemoved() or not mapQuery then
        return
    end

    local prevWorldZ = Height.getWorldZ(projectile)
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

    newElev = newElev or 0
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

return projectileFlight
