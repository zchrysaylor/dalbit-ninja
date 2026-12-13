---Thin wrapper around MapBuilder preconfigured for generated Hanok interiors.
local MapBuilder = require("src.tilemap.MapBuilder")
local plan = { props = MapBuilder.props }

---@param width integer
---@param height integer
---@param level integer
---@param background? string
---@param offset? integer
---@return MapBuilder
function plan.new(width, height, level, background, offset)
    return MapBuilder.new(width, height, {
        level = level,
        background = background,
        offset = offset,
        defaultSheet = "tiles.hanok",
        areaKey = "hanok",
        namePrefix = "hanok-",
    })
end

return plan
