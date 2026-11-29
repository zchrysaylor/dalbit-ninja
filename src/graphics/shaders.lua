---Shared pixel shaders, exposed globally as `GShaders`.
---@class shaders
---@field whiteout love.Shader Paints every visible pixel solid white, keeping sprite alpha.
local shaders = {}

-- Multiplying by color.a keeps setColor alpha (e.g. the player's i-frame flicker) working.
shaders.whiteout = love.graphics.newShader([[
    vec4 effect(vec4 color, Image tex, vec2 textureCoords, vec2 screenCoords) {
        float alpha = Texel(tex, textureCoords).a;
        return vec4(1.0, 1.0, 1.0, alpha * color.a);
    }
]])

return shaders
