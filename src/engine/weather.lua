---Generic ambient weather and area particle renderer.
---Configure once at startup with a sprite sheet, frame size, and named presets.
---@class WeatherPreset
---@field first integer First 1-based frame index in the configured sprite grid
---@field count integer Number of particles across the area
---@field speed number Vertical velocity in pixels/sec
---@field drift number Horizontal velocity in pixels/sec
---@field sway? boolean Apply sinusoidal horizontal sway
---@field fps? number Animation frame rate (defaults to 4)

---@class WeatherArea
---@field kind string Preset key
---@field x number
---@field y number
---@field w number
---@field h number

---@class weather
local weather = {}

local sheet = nil
local frames = nil
local presets = {}

---Configure the sprite sheet, square frame size, and named presets.
---@param image love.Image
---@param frameSize integer
---@param specTable table<string, WeatherPreset>
---@return nil
function weather.configure(image, frameSize, specTable)
    sheet = image
    local w, h = image:getDimensions()
    local cols, rows = math.floor(w / frameSize), math.floor(h / frameSize)
    frames = Anim8.newGrid(frameSize, frameSize, w, h)(("1-%d"):format(cols), ("1-%d"):format(rows))
    presets = specTable
end

---Draw an ambient particle patch at the given simulation clock time.
---@param area WeatherArea
---@param time number
---@return nil
function weather.draw(area, time)
    if not sheet or not frames then
        return
    end
    local spec = presets[area.kind]
    if not spec then
        return
    end
    local half = 8
    local fps = spec.fps or 4
    for i = 1, spec.count do
        local phase = i * 31 + time * (0.8 + i % 6 * 0.05)
        local x = (17 * i * i + phase * spec.drift) % (area.w - 12)
        local y = (61 * i + phase * spec.speed) % (area.h - 12)
        if spec.sway then
            x = (x + math.sin(phase * 2) * 9) % (area.w - 12)
        end
        local frame = math.floor(phase * fps) % 4
        love.graphics.draw(
            sheet,
            frames[spec.first + frame],
            math.floor(area.x + 6 + x + 0.5) - half,
            math.floor(area.y + 6 + y + 0.5) - half
        )
    end
end

return weather
