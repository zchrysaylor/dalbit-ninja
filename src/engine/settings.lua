---Player preferences: volumes, display options, and input bindings.
---Only values that differ from `DEFAULTS` are stored, so changed defaults reach existing players.

local serialize = require("src.engine.serialize")

local PATH = "settings.lua"
local MIN_WINDOW_WIDTH = 320
local MIN_WINDOW_HEIGHT = 180
local MAX_WINDOW_SIZE = 16384

---@class SettingsValues
---@field volumes table<AudioBus, number> Volume of each bus in [0, 1].
---@field fullscreen boolean
---@field vsync boolean
---@field showFps boolean
---@field windowWidth integer Windowed size, kept while fullscreen.
---@field windowHeight integer
---@field bindings InputBindings

---@class settings
local settings = {}

---@type SettingsValues
settings.DEFAULTS = {
    volumes = { master = 1, sfx = 1, music = 1, ambience = 1, ui = 1 },
    fullscreen = false,
    vsync = true,
    showFps = false,
    windowWidth = WINDOW_WIDTH,
    windowHeight = WINDOW_HEIGHT,
    bindings = Util.deepCopy(Input.DEFAULT_BINDINGS),
}

---Settings currently in effect.
---@type SettingsValues
settings.values = Util.deepCopy(settings.DEFAULTS)

---Serialized overrides as of the last load or save, or nil before either.
---@type string?
local savedText = nil

---@param value number
---@param low number
---@param high number
---@return number
local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

---Storage validator: stored settings are always a table.
---@param value any
---@return boolean
local function isTable(value)
    return type(value) == "table"
end

---Return whether `value` is a table merged key by key. Arrays, including `{}`, are replaced whole.
---@param value any
---@return boolean
local function isRecord(value)
    return type(value) == "table" and not serialize.isArray(value)
end

---Return whether `value` is an array holding only strings.
---@param value any
---@return boolean
local function isStringArray(value)
    if type(value) ~= "table" or not serialize.isArray(value) then
        return false
    end
    for _, item in ipairs(value) do
        if type(item) ~= "string" then
            return false
        end
    end
    return true
end

---Return whether an action can use `list` as its bindings on `device`.
---@param device InputDevice
---@param list string[]
---@return boolean
local function areBindable(device, list)
    for _, binding in ipairs(list) do
        if not Input.isBindable(device, binding) then
            return false
        end
    end
    return #list > 0
end

---Copy the current window size into `values` unless the window is fullscreen.
---@return nil
local function captureWindowSize()
    local width, height, flags = love.window.getMode()
    if flags.fullscreen then
        return
    end
    settings.values.windowWidth = width
    settings.values.windowHeight = height
end

---Return only the entries of `current` that differ from `defaults`. Arrays are compared and kept whole.
---@param current table
---@param defaults table
---@return table overrides Empty when nothing differs.
function settings.diff(current, defaults)
    local overrides = {}
    for key, value in pairs(current) do
        local default = defaults[key]
        if isRecord(value) and isRecord(default) then
            local nested = settings.diff(value, default)
            if next(nested) ~= nil then
                overrides[key] = nested
            end
        elseif default == nil or serialize.lua(value) ~= serialize.lua(default) then
            overrides[key] = Util.deepCopy(value)
        end
    end
    return overrides
end

---Return a fresh copy of `defaults` with `overrides` applied.
---Unknown keys and values of the wrong type are dropped. Arrays replace the default whole and may
---hold only strings.
---@param defaults table
---@param overrides? table
---@return table patched
function settings.patch(defaults, overrides)
    local patched = Util.deepCopy(defaults)
    for key, default in pairs(defaults) do
        local override = overrides and overrides[key]
        if type(override) == type(default) then
            if isRecord(default) then
                patched[key] = settings.patch(default, override)
            elseif type(default) ~= "table" or isStringArray(override) then
                patched[key] = Util.deepCopy(override)
            end
        end
    end
    return patched
end

---Load stored settings into `values` and apply volumes, bindings, and the FPS counter.
---Missing or corrupt settings fall back to the defaults. The caller applies the window mode.
---@return nil
function settings.load()
    local _, overrides = Storage.read(PATH, isTable)

    ---@type SettingsValues
    local values = settings.patch(settings.DEFAULTS, overrides)
    values.windowWidth = math.floor(clamp(values.windowWidth, MIN_WINDOW_WIDTH, MAX_WINDOW_SIZE))
    values.windowHeight = math.floor(clamp(values.windowHeight, MIN_WINDOW_HEIGHT, MAX_WINDOW_SIZE))
    for device, actions in pairs(values.bindings) do
        for action, list in pairs(actions) do
            if not areBindable(device, list) then
                actions[action] = Util.deepCopy(settings.DEFAULTS.bindings[device][action])
            end
        end
    end
    settings.values = values

    for bus, volume in pairs(values.volumes) do
        settings.setVolume(bus, volume)
    end
    settings.setShowFps(values.showFps)
    Input.setBindings(values.bindings)
    savedText = serialize.lua(settings.diff(values, settings.DEFAULTS))
end

---Store the settings that differ from `DEFAULTS`, skipping the write when they have not changed.
---@return nil
function settings.save()
    captureWindowSize()
    local overrides = settings.diff(settings.values, settings.DEFAULTS)
    local text = serialize.lua(overrides)
    if text == savedText then
        return
    end
    local ok, err = Storage.write(PATH, overrides, isTable)
    if ok then
        savedText = text
    else
        print("Could not save settings: " .. tostring(err))
    end
end

---Apply the configured window size, vsync, and fullscreen mode as a resizable window,
---then notify `love.resize`.
---@return nil
function settings.applyWindow()
    local values = settings.values
    love.window.setMode(values.windowWidth, values.windowHeight, {
        vsync = values.vsync and 1 or 0,
        fullscreen = values.fullscreen,
        resizable = true,
    })
    love.resize(love.graphics.getDimensions())
end

---Reset `values` to a fresh copy of `DEFAULTS` and forget the last saved snapshot.
---@return nil
function settings.reset()
    settings.values = Util.deepCopy(settings.DEFAULTS)
    savedText = nil
end

---Set and apply the volume of an audio bus.
---Applies immediately to live audio; persisted only on `settings.save()`.
---@param bus AudioBus
---@param volume number Volume, clamped to [0, 1].
---@return nil
function settings.setVolume(bus, volume)
    local clamped = clamp(volume, 0, 1)
    settings.values.volumes[bus] = clamped
    Audio.setVolume(bus, clamped)
end

---Set and apply fullscreen mode, remembering the windowed size on the way in and restoring it on the way out.
---Applies immediately to the live window; persisted only on `settings.save()`.
---@param on boolean
---@return nil
function settings.setFullscreen(on)
    if on then
        captureWindowSize()
    end
    local values = settings.values
    values.fullscreen = on
    love.window.setFullscreen(on, "desktop")

    if not on then
        -- A game started in fullscreen has no earlier window size for LÖVE to return to.
        local width, height = love.window.getMode()
        if width ~= values.windowWidth or height ~= values.windowHeight then
            love.window.updateMode(values.windowWidth, values.windowHeight)
        end
    end

    -- LÖVE does not reliably call love.resize for mode changes made from code.
    love.resize(love.graphics.getDimensions())
end

---Set and apply vertical sync.
---Applies immediately to the live window; persisted only on `settings.save()`.
---@param on boolean
---@return nil
function settings.setVsync(on)
    settings.values.vsync = on
    love.window.setVSync(on and 1 or 0)
end

---Set and apply FPS counter visibility.
---Applies immediately to the live debug overlay; persisted only on `settings.save()`.
---@param on boolean
---@return nil
function settings.setShowFps(on)
    settings.values.showFps = on
    Debug.showFPS = on
end

---Set and apply the primary binding of an action. See `Input.rebind` for how conflicts are resolved.
---Applies immediately to live input; persisted only on `settings.save()`.
---@param device InputDevice
---@param action InputAction
---@param binding string
---@return boolean changed False when the action, binding, or their device is not allowed.
function settings.rebind(device, action, binding)
    Input.setBindings(settings.values.bindings)
    local changed = Input.rebind(device, action, binding)
    if changed then
        settings.values.bindings = Input.getBindings()
    end
    return changed
end

---Restore and apply the default input bindings.
---Applies immediately to live input; persisted only on `settings.save()`.
---@return nil
function settings.resetBindings()
    settings.values.bindings = Util.deepCopy(Input.DEFAULT_BINDINGS)
    Input.setBindings(settings.values.bindings)
end

return settings
