---@class ProjectileSpawnDef
---@field weaponName string Ranged weapon registry name to spawn.
---@field x number Origin X position.
---@field y number Origin Y position.
---@field elevation? number Supporting surface height in pixels (defaults to 0).
---@field z? number Launch height in pixels above `elevation`.
---@field dirX number Launch direction X component. Normalized centrally before spawning.
---@field dirY number Launch direction Y component. Normalized centrally before spawning.
---@field targetWorldZ? number Optional lower target height in pixels for downhill parabolic descent.
---@field targetDist? number Optional ground-plane distance from origin to target in pixels.
---@field isDownhill? boolean True when aiming downhill toward `targetWorldZ`.
---@field owner? any Entity that fired the projectile.

---@class ProjectileSpawner
local ProjectileSpawner = {}

---Return a normalized direction vector, or nil when the vector has no direction.
---@param dirX number Direction X component.
---@param dirY number Direction Y component.
---@return number? normalizedDirX
---@return number? normalizedDirY
local function normalizeDirection(dirX, dirY)
    local magnitude = math.sqrt(dirX * dirX + dirY * dirY)
    if magnitude == 0 then
        return nil, nil
    end

    return dirX / magnitude, dirY / magnitude
end

---Spawn a projectile for a ranged weapon definition, `weapon.spawnOffset` ahead of the origin
---along the launch direction (clamped for close downhill targets so it never spawns past them).
---@param physics physics Physics instance used to create projectile colliders.
---@param projectileDef ProjectileSpawnDef
---@param mapQuery? MapQuery Optional map query used to clear the shooter's launch rim on downhill shots.
---@return Projectile?
function ProjectileSpawner.spawn(physics, projectileDef, mapQuery)
    local weapon = WeaponRegistry.ranged[projectileDef.weaponName]
    if not weapon then
        return nil
    end

    local dirX, dirY = normalizeDirection(projectileDef.dirX, projectileDef.dirY)
    if not dirX or not dirY then
        return nil
    end

    local offset = weapon.spawnOffset
    if projectileDef.isDownhill and projectileDef.targetDist and projectileDef.targetDist > 0 then
        offset = math.min(offset, projectileDef.targetDist * 0.5)
    end

    local spawnX = projectileDef.x + dirX * offset
    local spawnY = projectileDef.y + dirY * offset
    local launchElev = projectileDef.elevation or 0
    local launchZ = projectileDef.z or 0
    local launchWorldZ = launchElev + launchZ

    local dropStartDist = 0
    local dropCoeff = 0
    if projectileDef.isDownhill and projectileDef.targetWorldZ and projectileDef.targetDist then
        local remainingDist = projectileDef.targetDist - offset
        if remainingDist > 0 then
            dropStartDist = ProjectileFlight.findPlateauRimDistance(
                mapQuery,
                spawnX,
                spawnY,
                dirX,
                dirY,
                remainingDist,
                launchElev,
                weapon.hitRadius
            )
            local dropRun = remainingDist - dropStartDist
            if dropRun > 0 then
                dropCoeff = ProjectileFlight.computeDownhillDropCoeff(launchWorldZ, projectileDef.targetWorldZ, dropRun)
            end
        end
    end

    return weapon.spawn({ physics = physics }, {
        x = spawnX,
        y = spawnY,
        elevation = launchElev,
        z = launchZ,
        launchWorldZ = launchWorldZ,
        dropCoeff = dropCoeff,
        dropStartDist = dropStartDist,
        dirX = dirX,
        dirY = dirY,
        owner = projectileDef.owner,
    })
end

---Destroy all projectiles in the provided array.
---@param projectiles Projectile[]
---@return nil
function ProjectileSpawner.destroyAll(projectiles)
    for _, projectile in pairs(projectiles) do
        projectile:destroy()
    end
end

return ProjectileSpawner
