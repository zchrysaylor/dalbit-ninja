---@class RangedAimTarget
---@field dirX number Normalized ground-plane launch direction X.
---@field dirY number Normalized ground-plane launch direction Y.
---@field targetX number Ground-plane target X in pixels.
---@field targetY number Ground-plane target Y in pixels.
---@field targetWorldZ number Target height in pixels above height 0.
---@field targetDist number Ground-plane distance from shooter to target in pixels.
---@field isDownhill boolean True when aiming at a surface or entity lower than launch height.
---@field targetVessel? Vessel Locked lower target Vessel when cursor directly hits one.

---@class rangedAim
local rangedAim = {}

---Shared default height offset (px) above feet where projectiles launch and aim onto empty surfaces.
local DEFAULT_LAUNCH_OFFSET_Z = 3
local TARGET_PICK_PADDING_PX = 2
local TARGET_TORSO_OFFSET_Z = 5
local OWN_CLIFF_BASE_LEAD_PX = 8

---Return whether `candidate` is occluded from the camera by the frontmost picked surface at `(mouseX, mouseY)`.
---@param candidate Vessel
---@param surfaceHit? SurfacePickHit
---@param tileHeight number
---@return boolean occluded
local function isTargetOccludedBySurface(candidate, surfaceHit, tileHeight)
    if not surfaceHit then
        return false
    end

    local candWorldZ = Height.getWorldZ(candidate)
    if surfaceHit.platform then
        return candWorldZ < surfaceHit.platform.elevation and candidate:getSortY() <= surfaceHit.platform.bottom
    end

    local surfaceElev = Height.toPixels(surfaceHit.apex)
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
---@param launchOffsetZ? number Launch height above shooter's feet (defaults to `DEFAULT_LAUNCH_OFFSET_Z`).
---@param fallbackDirX? number Fallback normalized direction X when cursor coincides with shooter.
---@param fallbackDirY? number Fallback normalized direction Y when cursor coincides with shooter.
---@return RangedAimTarget
function rangedAim.resolve(shooter, mouseX, mouseY, mapQuery, targetGroups, launchOffsetZ, fallbackDirX, fallbackDirY)
    local px, py = shooter:getPosition()
    local offsetZ = launchOffsetZ or DEFAULT_LAUNCH_OFFSET_Z
    local shooterElev = shooter.elevation or 0
    local shooterWorldZ = Height.getWorldZ(shooter)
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
            local candWorldZ = Height.getWorldZ(visibleTarget)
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
                local floorPx = Height.toPixels(face.floorZ)
                local apexPx = Height.toPixels(face.apex)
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
                    or Height.toPixels(surfaceHit.apex)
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

return rangedAim
