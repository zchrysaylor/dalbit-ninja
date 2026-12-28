---Camera control module. Owns the single shared HUMP camera instance.
local HumpCamera = require("lib.hump.camera")

---@class lens
local lens = {}

-- NOTE: as camera stiffness decreases, settle screen pixels should increase
local CAMERA_STIFFNESS = 8
local CAMERA_SETTLE_SCREEN_PIXELS = 1.5
local CAMERA_STOPPED_SPEED = 0.01
local ELEVATION_SMOOTH_SPEED = 10
local ELEVATION_SETTLE_EPS = 0.05

local SHAKE_DURATION = 0.1
local SHAKE_INTENSITY = 2
local SHAKE_SPEED = 0.03
local SHAKE_FADE_SPEED = 15

-- Named damping modes relative to the default follow stiffness.
local SMOOTHER_STIFFNESS = {
    default = CAMERA_STIFFNESS,
    fast = CAMERA_STIFFNESS * 2,
    medium = CAMERA_STIFFNESS * 0.65,
    slow = CAMERA_STIFFNESS * 0.25,
}

---Build a damped HUMP smoother clamped to `[0, 1]` so high stiffness or long frames never overshoot.
---@param stiffness number
---@return fun(dx: number, dy: number, s?: number): number, number
local function makeDampedSmoother(stiffness)
    assert(type(stiffness) == "number" and stiffness > 0, "Camera smoother stiffness must be positive")
    return function(dx, dy, s)
        local dts = math.min(1, love.timer.getDelta() * (s or stiffness))
        return dx * dts, dy * dts
    end
end

---@type table<string, fun(dx: number, dy: number, s?: number): number, number>
local namedSmoothers = {
    instant = HumpCamera.smooth.none(),
}
for mode, stiffness in pairs(SMOOTHER_STIFFNESS) do
    namedSmoothers[mode] = makeDampedSmoother(stiffness)
end

---@type table<number, fun(dx: number, dy: number, s?: number): number, number>
local numericSmoothers = {}

---Resolve a named mode or numeric stiffness to a cached HUMP smoother closure.
---@param mode string|number
---@return fun(dx: number, dy: number, s?: number): number, number
local function resolveSmoother(mode)
    if type(mode) == "number" then
        local smoother = numericSmoothers[mode]
        if not smoother then
            smoother = makeDampedSmoother(mode)
            numericSmoothers[mode] = smoother
        end
        return smoother
    end

    local smoother = namedSmoothers[mode]
    assert(smoother, "Unknown camera smoother mode: " .. tostring(mode))
    return smoother
end

local cam = HumpCamera()
cam.smoother = namedSmoothers.default
local smoothedElevation = 0
local baseZoom = 1
local zoomState = { multiplier = 1 }

---Sync `cam.scale` from `baseZoom` and the active cutscene `zoomState.multiplier`.
---@return nil
local function syncScale()
    cam.scale = baseZoom * zoomState.multiplier
end

---Optional camera focus override set by scripted cutscenes or pans.
---@type { x: number, y: number }?
local overrideTarget = nil

---Pending deferred smoother restoration after `lens.restoreCameraState` with temporary damping.
---@type { snapshotSmoother: any, tempSmoother: any, timeLeft: number }?
local pendingSmootherRestore = nil

---Active zoom tween created by `lens.easeZoom`.
---@type any
local zoomTween = nil

---Stop and clear any active zoom tween.
---@return nil
local function stopZoomTween()
    if zoomTween then
        zoomTween:stop()
        zoomTween = nil
    end
end

local shake = {
    time = 0,
    intensity = 0,
    speed = 0,
    speedTimer = 0,
    fade = true,
    fadeSpeed = SHAKE_FADE_SPEED,
    dir = 1,
    offsetX = 0,
}

---Snap a world-space camera coordinate to the nearest screen pixel.
---@param value number Coordinate value in world pixels
---@param scale number Current camera scale
---@return number snappedValue
local function snapToScreenPixel(value, scale)
    return math.floor(value * scale + 0.5) / scale
end

---Return whether the player's physics velocity is below the camera settle threshold.
---@param player Vessel Followed entity; may not have a collider yet
---@return boolean stopped
local function isPlayerStopped(player)
    if not player.collider then
        return false
    end

    local vx, vy = player:getLinearVelocity()
    return vx * vx + vy * vy <= CAMERA_STOPPED_SPEED * CAMERA_STOPPED_SPEED
end

---Clamp a camera center point so the viewport never exceeds map bounds.
---@param x number Camera center X in world pixels
---@param y number Camera center Y in world pixels
---@param map MapQuery|MapData Map bounds
---@return number clampedX
---@return number clampedY
local function clampToMap(x, y, map)
    local mapWidth = map.width * map.tileWidth
    local mapHeight = map.height * map.tileHeight
    local topOverhang = map.topOverhangPx or 0
    local halfViewW = View.getWidth() / (2 * cam.scale)
    local halfViewH = View.getHeight() / (2 * cam.scale)
    local minX = halfViewW
    local maxX = mapWidth - halfViewW
    local minY = halfViewH - topOverhang
    local maxY = mapHeight - halfViewH
    local clampedX = x
    local clampedY = y

    if minX > maxX then
        clampedX = mapWidth / 2
    else
        clampedX = math.max(minX, math.min(maxX, clampedX))
    end

    if minY > maxY then
        clampedY = (mapHeight - topOverhang) / 2
    else
        clampedY = math.max(minY, math.min(maxY, clampedY))
    end

    return clampedX, clampedY
end

---Clamp `(x, y)` to the camera viewport bounds of `map`.
---@param x number
---@param y number
---@param map? {width: number, height: number, tileWidth?: number, tileHeight?: number, topOverhangPx?: number}
---@return number clampedX
---@return number clampedY
function lens.clampToMap(x, y, map)
    if not map then
        return x, y
    end
    return clampToMap(x, y, map)
end

---Begin rendering through the camera viewport. All draw calls made between
---attach and detach will be transformed by the camera.
---@param x number Viewport top-left X in screen coordinates
---@param y number Viewport top-left Y in screen coordinates
---@param w number Viewport width in pixels
---@param h number Viewport height in pixels
---@param noclip? boolean If true, disables scissor clipping (default false)
---@return nil
function lens.attach(x, y, w, h, noclip)
    local camX, camY = cam.x, cam.y
    local scale = cam.scale
    local drawX, drawY = cam.x + shake.offsetX, cam.y
    cam.x = snapToScreenPixel(drawX, scale)
    cam.y = snapToScreenPixel(drawY, scale)
    cam:attach(x, y, w, h, noclip)
    cam.x, cam.y = camX, camY
end

---End rendering through the camera viewport.
---@return nil
function lens.detach()
    cam:detach()
end

---Center the camera on the player and clamp so the viewport never exceeds map bounds.
---Accounts for the current zoom level when computing clamp boundaries.
---Should be called every frame before drawing, including during fades.
---@param player Soul Entity with x and y fields representing its center position
---@param map {width: number, height: number, tileWidth?: number, tileHeight?: number, topOverhangPx?: number} Map bounds (`MapQuery`)
---@param dt? number Delta time in seconds for elevation smoothing (defaults to `love.timer.getDelta()`).
---@param focusX? number Optional room framing target
---@param focusY? number
---@return nil
function lens.follow(player, map, dt, focusX, focusY)
    local targetElev = player.elevation or 0
    local stepDt = dt or love.timer.getDelta()
    local elevDiff = targetElev - smoothedElevation
    if math.abs(elevDiff) <= ELEVATION_SETTLE_EPS then
        smoothedElevation = targetElev
    else
        smoothedElevation = smoothedElevation + elevDiff * (1 - math.exp(-ELEVATION_SMOOTH_SPEED * stepDt))
    end

    local targetX, targetY
    if overrideTarget then
        targetX, targetY = clampToMap(overrideTarget.x, overrideTarget.y, map)
    else
        targetX, targetY = clampToMap(focusX or player.x, (focusY or player.y) - smoothedElevation, map)
    end
    local dx = targetX - cam.x
    local dy = targetY - cam.y
    local settleDistance = CAMERA_SETTLE_SCREEN_PIXELS / cam.scale
    local elevationSettled = overrideTarget ~= nil or math.abs(targetElev - smoothedElevation) <= ELEVATION_SETTLE_EPS

    if isPlayerStopped(player) and elevationSettled and dx * dx + dy * dy <= settleDistance * settleDistance then
        return
    end

    cam:lockPosition(targetX, targetY)
end

---Snap the camera immediately to the clamped target position, clearing any active override,
---zoom tween, or pending temporary smoother restore.
---@param player Soul Entity with x and y fields representing its center position
---@param map {width: number, height: number, tileWidth?: number, tileHeight?: number, topOverhangPx?: number} Map bounds (`MapQuery`)
---@param focusX? number
---@param focusY? number
---@return nil
function lens.snapTo(player, map, focusX, focusY)
    overrideTarget = nil
    if pendingSmootherRestore then
        local pending = pendingSmootherRestore
        pendingSmootherRestore = nil
        if cam.smoother == pending.tempSmoother and pending.snapshotSmoother then
            cam.smoother = pending.snapshotSmoother
        end
    end
    stopZoomTween()
    zoomState.multiplier = 1
    syncScale()
    smoothedElevation = player.elevation or 0
    local targetX, targetY = clampToMap(focusX or player.x, (focusY or player.y) - smoothedElevation, map)
    cam:lookAt(targetX, targetY)
end

---World-space cursor set by scripted dev input (`dev/scenario.lua`); nil in normal runs.
---@type {x: number, y: number}?
local virtualMouse = nil

---Return the mouse cursor position in world coordinates.
---Uses the same full-window viewport as `Realm:draw`'s `lens.attach` call.
---@return number worldX
---@return number worldY
function lens.getMouseWorldPosition()
    if virtualMouse then
        return virtualMouse.x, virtualMouse.y
    end

    local screenX, screenY = Input.getMousePosition()
    return cam:worldCoords(screenX, screenY, 0, 0, View.getWidth(), View.getHeight())
end

---Pin the cursor to a world position for scripted dev input, or pass nil to use `Input.getMousePosition`.
---@param x? number
---@param y? number
---@return nil
function lens.setVirtualMouseWorldPosition(x, y)
    virtualMouse = x and { x = x, y = y } or nil
end

---Start a short horizontal camera shake.
---@param duration? number Duration at full intensity in seconds
---@param intensity? number Horizontal offset amount in world pixels
---@param speed? number Seconds between direction flips
---@param fade? boolean Whether to fade out after duration
---@param fadeSpeed? number Intensity fade speed in pixels per second
---@return nil
function lens.shake(duration, intensity, speed, fade, fadeSpeed)
    shake.time = duration or SHAKE_DURATION
    shake.intensity = intensity or SHAKE_INTENSITY
    shake.speed = speed or SHAKE_SPEED
    shake.speedTimer = shake.speed
    shake.fade = fade ~= false
    shake.fadeSpeed = fadeSpeed or SHAKE_FADE_SPEED
    shake.dir = 1
    shake.offsetX = shake.intensity * shake.dir
end

---Advance the active camera shake. Call after normal follow logic.
---@param dt number Delta time in seconds
---@return nil
function lens.update(dt)
    if pendingSmootherRestore then
        pendingSmootherRestore.timeLeft = pendingSmootherRestore.timeLeft - dt
        if pendingSmootherRestore.timeLeft <= 0 then
            local pending = pendingSmootherRestore
            pendingSmootherRestore = nil
            if cam.smoother == pending.tempSmoother and pending.snapshotSmoother then
                cam.smoother = pending.snapshotSmoother
            end
        end
    end

    if shake.time > 0 then
        shake.time = math.max(0, shake.time - dt)
    end

    if shake.time <= 0 and (not shake.fade or shake.intensity <= 0) then
        shake.offsetX = 0
        return
    end

    shake.offsetX = shake.intensity * shake.dir

    if shake.speedTimer <= 0 then
        shake.dir = shake.dir * -1
        shake.speedTimer = shake.speed
    else
        shake.speedTimer = math.max(0, shake.speedTimer - dt)
    end

    if shake.time <= 0 and shake.fade and shake.intensity > 0 then
        shake.intensity = math.max(0, shake.intensity - dt * shake.fadeSpeed)
        if shake.intensity <= 0 then
            shake.offsetX = 0
        end
    end
end

---Return the camera's visible world-space bounds `(minX, minY, maxX, maxY)`.
---@return number minX
---@return number minY
---@return number maxX
---@return number maxY
function lens.getVisibleBounds()
    local w = View.getWidth()
    local h = View.getHeight()
    local minX, minY = cam:worldCoords(0, 0, 0, 0, w, h)
    local maxX, maxY = cam:worldCoords(w, h, 0, 0, w, h)
    return minX, minY, maxX, maxY
end

---Return the current camera center coordinates in world space.
---@return number x
---@return number y
function lens.getPosition()
    return cam.x, cam.y
end

---Move the camera directly to `(x, y)` clamped within map bounds plus optional margin (used by free-pan editor).
---@param x number
---@param y number
---@param map? {width: number, height: number, tileWidth?: number, tileHeight?: number, topOverhangPx?: number}
---@param margin? number Extra border margin in world pixels (default 48).
---@return number clampedX
---@return number clampedY
function lens.panTo(x, y, map, margin)
    local cx, cy = x, y
    if map then
        local mapW = map.width * map.tileWidth
        local mapH = map.height * map.tileHeight
        local topOverhang = map.topOverhangPx or 0
        local pad = margin or 48
        cx = math.max(-pad, math.min(mapW + pad, cx))
        cy = math.max(-topOverhang - pad, math.min(mapH + pad, cy))
    end
    cam:lookAt(cx, cy)
    return cx, cy
end

---Return the exact world-offset and inverse pixel scale matching `lens.attach` for screen-space shaders.
---Accounts for camera pixel snapping, active horizontal shake, and active target DPI scale (window or canvas).
---@param viewW? number Viewport width in logical pixels (defaults to `View.getWidth()`).
---@param viewH? number Viewport height in logical pixels (defaults to `View.getHeight()`).
---@return number worldOffsetX
---@return number worldOffsetY
---@return number invPixelScale
function lens.getShaderTransform(viewW, viewH)
    local w = viewW or View.getWidth()
    local h = viewH or View.getHeight()
    local scale = cam.scale
    local snappedX = snapToScreenPixel(cam.x + shake.offsetX, scale)
    local snappedY = snapToScreenPixel(cam.y, scale)
    local canvas = love.graphics.getCanvas()
    local dpiScale = canvas and canvas:getDPIScale() or love.graphics.getDPIScale()
    local worldOffsetX = snappedX - (w / 2) / scale
    local worldOffsetY = snappedY - (h / 2) / scale
    return worldOffsetX, worldOffsetY, 1 / (scale * dpiScale)
end

---Set the base camera zoom level (e.g. from `View.getScale()` on window resize).
---Preserves any active cutscene zoom multiplier so resizing during a cutscene stays consistent.
---@param zoom number Base zoom scale factor (e.g. 1 = default, 2 = 2x zoom in)
---@return nil
function lens.setZoom(zoom)
    baseZoom = zoom
    syncScale()
end

---Project a world-space point to screen pixels using the same snapping and shake as `lens.attach`.
---@param x number World X coordinate.
---@param y number World Y coordinate.
---@return number screenX
---@return number screenY
function lens.worldToScreen(x, y)
    local scale = cam.scale
    local snappedX = snapToScreenPixel(cam.x + shake.offsetX, scale)
    local snappedY = snapToScreenPixel(cam.y, scale)
    local screenW = View.getWidth()
    local screenH = View.getHeight()
    return screenW / 2 + (x - snappedX) * scale, screenH / 2 + (y - snappedY) * scale
end

---Select the follow damping mode by name (`default`, `fast`, `medium`, `slow`, `instant`) or numeric stiffness.
---@param mode string|number Named damping mode or stiffness in HUMP damping units.
---@return nil
function lens.setSmoother(mode)
    pendingSmootherRestore = nil
    cam.smoother = resolveSmoother(mode)
end

---Direct `lens.follow` at an arbitrary world point (clamped to map bounds) instead of the player.
---@param x? number World X coordinate, or nil to clear the override.
---@param y? number World Y coordinate.
---@return nil
function lens.setOverride(x, y)
    if x == nil or y == nil then
        overrideTarget = nil
        return
    end
    overrideTarget = { x = x, y = y }
end

---Clear any active camera override so `lens.follow` tracks the player again.
---@return nil
function lens.clearOverride()
    overrideTarget = nil
end

---Snapshot the camera's current smoother and relative zoom multiplier for later restoration.
---@return { smoother: any, zoomMultiplier: number }
function lens.saveCameraState()
    return { smoother = cam.smoother, zoomMultiplier = zoomState.multiplier }
end

---Restore a camera snapshot from `lens.saveCameraState`, clearing any override and easing zoom back.
---When `restoreDamping` and a positive `duration` are given, the smoother temporarily uses
---`restoreDamping` and restores `snapshot.smoother` only if nobody replaced it in the meantime.
---@param snapshot { smoother?: any, zoomMultiplier?: number, zoom?: number }
---@param opts? { restoreDamping?: string|number, duration?: number }
---@return nil
function lens.restoreCameraState(snapshot, opts)
    if not snapshot then
        return
    end

    overrideTarget = nil
    pendingSmootherRestore = nil
    stopZoomTween()

    local duration = opts and opts.duration or 0
    local restoreDamping = opts and opts.restoreDamping
    if restoreDamping ~= nil and duration > 0 then
        local tempSmoother = resolveSmoother(restoreDamping)
        cam.smoother = tempSmoother
        pendingSmootherRestore = {
            snapshotSmoother = snapshot.smoother,
            tempSmoother = tempSmoother,
            timeLeft = duration,
        }
    elseif snapshot.smoother ~= nil then
        cam.smoother = snapshot.smoother
    end

    if snapshot.zoomMultiplier ~= nil then
        lens.easeZoom(baseZoom * snapshot.zoomMultiplier, duration)
    elseif snapshot.zoom ~= nil then
        lens.easeZoom(snapshot.zoom, duration)
    end
end

---Tween the camera zoom to `targetZoom` over `duration` seconds using `GWorldFlux`.
---Stored as a multiplier over `baseZoom` so window resizes never leave stale zoom after a cutscene.
---Sets zoom immediately when `duration` is omitted or non-positive.
---@param targetZoom number Target zoom scale factor.
---@param duration? number Tween duration in seconds.
---@param ease? string Optional Flux easing name (defaults to Flux's quadratic ease-out).
---@return nil
function lens.easeZoom(targetZoom, duration, ease)
    stopZoomTween()

    local targetMult = baseZoom > 0 and (targetZoom / baseZoom) or 1
    if not duration or duration <= 0 then
        zoomState.multiplier = targetMult
        syncScale()
        return
    end

    local tween = GWorldFlux:to(zoomState, duration, { multiplier = targetMult })
    if ease then
        tween:ease(ease)
    end
    tween:onupdate(syncScale)
    tween:oncomplete(function()
        syncScale()
        if zoomTween == tween then
            zoomTween = nil
        end
    end)
    zoomTween = tween
end

return lens
