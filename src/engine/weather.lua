---Generic ambient weather and area particle renderer.
---Configure once at startup with a sprite sheet, frame size, and named presets.
---@class WeatherPreset
---@field first integer First 1-based frame index in the configured sprite grid
---@field count integer Number of particles across the area
---@field speed number Vertical velocity in pixels/sec
---@field drift number Horizontal velocity in pixels/sec
---@field sway? boolean Apply sinusoidal horizontal sway
---@field fps? number Animation frame rate (defaults to 4)
---@field frames? integer Number of animation frames per preset (defaults to 4)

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
local halfFrame = 8
local presets = {}

---Configure the sprite sheet, square frame size, and named presets.
---@param image love.Image
---@param frameSize integer
---@param specTable table<string, WeatherPreset>
---@return nil
function weather.configure(image, frameSize, specTable)
    sheet = image
    halfFrame = math.floor(frameSize / 2)
    local w, h = image:getDimensions()
    local cols = math.floor(w / frameSize)
    local rows = math.floor(h / frameSize)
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

    local spanW = math.max(1, area.w - 12)
    local spanH = math.max(1, area.h - 12)
    local fps = spec.fps or 4
    local frameCount = spec.frames or 4
    Util.safeDraw(function()
        love.graphics.setColor(1, 1, 1, 1)
        for i = 1, spec.count do
            local phase = i * 31 + time * (0.8 + i % 6 * 0.05)
            local x = (17 * i * i + phase * spec.drift) % spanW
            local y = (61 * i + phase * spec.speed) % spanH
            if spec.sway then
                x = (x + math.sin(phase * 2) * 9) % spanW
            end
            local frame = math.floor(phase * fps) % frameCount
            love.graphics.draw(
                sheet,
                frames[spec.first + frame],
                math.floor(area.x + 6 + x + 0.5) - halfFrame,
                math.floor(area.y + 6 + y + 0.5) - halfFrame
            )
        end
    end)
end

return weather
