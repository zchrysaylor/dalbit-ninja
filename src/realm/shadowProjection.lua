---Overhang drop-shadow projection survey and GPU shadow-mask shader state management.
---Separates shadow projection math and uniform caching from depth sorting and tile batch drawing.

---@class ProjectedShadowTarget
---@field elevation number Lower target surface elevation in pixels.
---@field clusterId? integer Lower target cluster ID (for support-bump sorting), or nil for ground/platform.
---@field capGroupId integer Lower target cap-group ID written into the surface mask (0 for ground/platform).
---@field drop number Vertical drop distance `casterElev - elevation` in pixels.

---@class ShadowShaderPass
---@field maskTex? love.Canvas
---@field shader? love.Shader
---@field surfaceMask SurfaceMask
---@field clusterCapGroup? table<integer, integer>
---@field primed boolean
---@field active boolean
---@field lastTargetHeight? number
---@field lastTargetCluster? integer
---@field lastProjectionDrop? number
---@field lastCasterHeight? number

---@class shadowProjection
local shadowProjection = {}

-- 8 perimeter sample offsets (4 corners + 4 edge midpoints) around a shadow AABB; hoisted to avoid per-frame tables.
local SAMPLE_DX = { -1, 1, -1, 1, 0, 0, -1, 1 }
local SAMPLE_DY = { -1, -1, 1, 1, -1, 1, 0, 0 }

-- Reusable scratch tables for `collectOverhangTargets` (results are consumed immediately per vessel).
local seenKeys = {}
local scratchTargets = {}
for i = 1, 8 do
    scratchTargets[i] = { elevation = 0, clusterId = nil, capGroupId = 0, drop = 0 }
end

---Survey the 8 perimeter points of an elevated Vessel's shadow footprint for distinct lower receiving surfaces.
---Returns a reused scratch array `targets[1..count]` (consume before the next call).
---@param mapQuery MapQuery
---@param clusterCapGroup? table<integer, integer>
---@param centerX number Shadow center ground-plane X.
---@param centerY number Shadow center ground-plane Y.
---@param halfW number Half shadow width in pixels.
---@param halfH number Half shadow height in pixels.
---@param casterElev number Caster supporting surface elevation in pixels.
---@return ProjectedShadowTarget[] targets
---@return integer count
function shadowProjection.collectOverhangTargets(mapQuery, clusterCapGroup, centerX, centerY, halfW, halfH, casterElev)
    local count = 0
    for k in pairs(seenKeys) do
        seenKeys[k] = nil
    end

    for i = 1, 8 do
        local px = centerX + SAMPLE_DX[i] * halfW
        local py = centerY + SAMPLE_DY[i] * halfH
        local lowerElev, lowerCid = mapQuery:surfaceAtPoint(px, py, casterElev, casterElev)
        if lowerElev < casterElev then
            local lowerGroup = (lowerElev > 0 and lowerCid and clusterCapGroup)
                and (clusterCapGroup[lowerCid] or lowerCid)
                or 0
            local key = lowerElev * 65536 + lowerGroup
            if not seenKeys[key] then
                seenKeys[key] = true
                count = count + 1
                local target = scratchTargets[count]
                target.elevation = lowerElev
                target.clusterId = lowerCid
                target.capGroupId = lowerGroup
                target.drop = casterElev - lowerElev
            end
        end
    end

    return scratchTargets, count
end

---Create a reusable per-frame shadow-mask shader state object.
---@param surfaceMask SurfaceMask
---@return ShadowShaderPass
function shadowProjection.newShaderPass(surfaceMask)
    return {
        maskTex = nil,
        shader = nil,
        surfaceMask = surfaceMask,
        clusterCapGroup = nil,
        primed = false,
        active = false,
        lastTargetHeight = nil,
        lastTargetCluster = nil,
        lastProjectionDrop = nil,
        lastCasterHeight = nil,
    }
end

---Reset shader pass caches at the beginning of Pass 2.
---@param pass ShadowShaderPass
---@param enabled boolean
---@param clusterCapGroup? table<integer, integer>
---@return nil
function shadowProjection.beginPass(pass, enabled, clusterCapGroup)
    local maskTex = enabled and pass.surfaceMask:getTexture() or nil
    pass.maskTex = maskTex
    pass.shader = maskTex and GShaders.shadowMask or nil
    pass.clusterCapGroup = clusterCapGroup
    pass.primed = false
    pass.active = false
    pass.lastTargetHeight = nil
    pass.lastTargetCluster = nil
    pass.lastProjectionDrop = nil
    pass.lastCasterHeight = nil
end

---Bind `GShaders.shadowMask` and send only changed uniforms for a `shadow` or `proxyShadow` entry.
---@param pass ShadowShaderPass
---@param entry RenderEntry
---@return nil
function shadowProjection.bindForEntry(pass, entry)
    local shader = pass.shader
    if not shader then
        return
    end

    if not pass.primed then
        local originX, originY, maskW, maskH = pass.surfaceMask:getBounds()
        local worldOffsetX, worldOffsetY, invScale = Lens.getShaderTransform()
        shader:send("uSurfaceMask", pass.maskTex)
        shader:send("uMaskOrigin", { originX, originY })
        shader:send("uMaskInvSize", { 1 / maskW, 1 / maskH })
        shader:send("uCamWorldOffset", { worldOffsetX, worldOffsetY })
        shader:send("uCamInvScale", invScale)
        shader:send("uGroundVoid", pass.surfaceMask.groundVoid and 1 or 0)
        pass.primed = true
    end

    if not pass.active then
        love.graphics.setShader(shader)
        pass.active = true
    end

    local targetHeight, targetCluster, projectionDrop, casterHeight
    if entry.kind == "proxyShadow" then
        targetHeight = entry.shadowTargetElev or 0
        targetCluster = entry.shadowTargetCluster or 0
        projectionDrop = entry.shadowProjectionDrop or 0
        casterHeight = entry.shadowCasterHeight or 0
    else
        targetHeight = entry.vessel.elevation or 0
        local supportId = entry.vessel.supportId
        local capGroups = pass.clusterCapGroup
        targetCluster = (targetHeight > 0 and supportId and capGroups)
            and (capGroups[supportId] or supportId)
            or 0
        projectionDrop = 0
        casterHeight = targetHeight
    end

    if targetHeight ~= pass.lastTargetHeight then
        shader:send("uTargetHeight", targetHeight)
        pass.lastTargetHeight = targetHeight
    end
    if targetCluster ~= pass.lastTargetCluster then
        shader:send("uTargetCluster", targetCluster)
        pass.lastTargetCluster = targetCluster
    end
    if projectionDrop ~= pass.lastProjectionDrop then
        shader:send("uProjectionDrop", projectionDrop)
        pass.lastProjectionDrop = projectionDrop
    end
    if casterHeight ~= pass.lastCasterHeight then
        shader:send("uCasterHeight", casterHeight)
        pass.lastCasterHeight = casterHeight
    end
end

---Deactivate the shadow shader before drawing non-shadow entries or exiting Pass 2.
---@param pass ShadowShaderPass
---@return nil
function shadowProjection.deactivate(pass)
    if pass.active then
        love.graphics.setShader()
        pass.active = false
    end
end

return shadowProjection
