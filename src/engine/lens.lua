---Camera control module.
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

local cam = HumpCamera()
cam.smoother = HumpCamera.smooth.damped(CAMERA_STIFFNESS)
local smoothedElevation = 0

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
---@param map {width: number, height: number, tileWidth?: number, tileHeight?: number, tilewidth?: number, tileheight?: number, topOverhangPx?: number} Map bounds (MapData or STI)
---@return number clampedX
---@return number clampedY
local function clampToMap(x, y, map)
    local tileW = map.tileWidth or map.tilewidth
    local tileH = map.tileHeight or map.tileheight
    local mapWidth = map.width * tileW
    local mapHeight = map.height * tileH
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
---@param map {width: number, height: number, tileWidth?: number, tileHeight?: number, tilewidth?: number, tileheight?: number, topOverhangPx?: number} Map bounds (MapData or STI)
---@param dt? number Delta time in seconds for elevation smoothing (defaults to `love.timer.getDelta()`).
---@return nil
function lens.follow(player, map, dt)
    local targetElev = player.elevation or 0
    local stepDt = dt or love.timer.getDelta()
    local elevDiff = targetElev - smoothedElevation
    if math.abs(elevDiff) <= ELEVATION_SETTLE_EPS then
        smoothedElevation = targetElev
    else
        smoothedElevation = smoothedElevation + elevDiff * (1 - math.exp(-ELEVATION_SMOOTH_SPEED * stepDt))
    end

    local targetX, targetY = clampToMap(player.x, player.y - smoothedElevation, map)
    local dx = targetX - cam.x
    local dy = targetY - cam.y
    local settleDistance = CAMERA_SETTLE_SCREEN_PIXELS / cam.scale

    if isPlayerStopped(player) and math.abs(targetElev - smoothedElevation) <= ELEVATION_SETTLE_EPS
        and dx * dx + dy * dy <= settleDistance * settleDistance
    then
        return
    end

    cam:lockPosition(targetX, targetY)
end

---Snap the camera immediately to the clamped target position.
---@param player Soul Entity with x and y fields representing its center position
---@param map {width: number, height: number, tileWidth?: number, tileHeight?: number, tilewidth?: number, tileheight?: number, topOverhangPx?: number} Map bounds (MapData or STI)
---@return nil
function lens.snapTo(player, map)
    smoothedElevation = player.elevation or 0
    local targetX, targetY = clampToMap(player.x, player.y - smoothedElevation, map)
    cam:lookAt(targetX, targetY)
end

-- World-space cursor set by scripted dev input (`dev/scenario.lua`); nil in normal runs.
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
---@param map? {width: number, height: number, tileWidth?: number, tileHeight?: number, tilewidth?: number, tileheight?: number, topOverhangPx?: number}
---@param margin? number Extra border margin in world pixels (default 48).
---@return number clampedX
---@return number clampedY
function lens.panTo(x, y, map, margin)
    local cx, cy = x, y
    if map then
        local tileW = map.tileWidth or map.tilewidth
        local tileH = map.tileHeight or map.tileheight
        local mapW = map.width * tileW
        local mapH = map.height * tileH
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

---Set the camera zoom level. Values greater than 1 zoom in; less than 1 zoom out.
---Zoom is accounted for in lens.follow's map boundary clamping.
---@param zoom number Zoom scale factor (e.g. 1 = default, 2 = 2x zoom in)
---@return nil
function lens.setZoom(zoom)
    cam.scale = zoom
end

return lens
