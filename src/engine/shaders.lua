---Shared pixel shaders, exposed globally as `GShaders`.
---@class shaders
---@field whiteout love.Shader Paints every visible pixel solid white, keeping sprite alpha.
---@field surfaceMaskEncode love.Shader Writes encoded `(heightPx, clusterId)` RGBA8 bytes for opaque tile pixels.
---@field shadowMask love.Shader Clips dynamic shadows to pixels matching the shadow's supporting surface in the mask.
---@field immersion love.Shader Clips sprites below a screen-space waterline, tints a crest band, and supports whiteout.
local shaders = {}

---Multiplying by color.a keeps setColor alpha (e.g. the player's i-frame flicker) working.
shaders.whiteout = love.graphics.newShader([[
    vec4 effect(vec4 color, Image tex, vec2 textureCoords, vec2 screenCoords) {
        float alpha = Texel(tex, textureCoords).a;
        return vec4(1.0, 1.0, 1.0, alpha * color.a);
    }
]])

---Rasterizes opaque surface pixels with a 16-bit height (R+256*G) and 16-bit cluster/group ID (B+256*A).
---Callers must draw with `love.graphics.setBlendMode("replace", "premultiplied")` so `uEncoded.a == 0` writes verbatim.
shaders.surfaceMaskEncode = love.graphics.newShader([[
    extern vec4 uEncoded;

    vec4 effect(vec4 color, Image tex, vec2 textureCoords, vec2 screenCoords) {
        if (Texel(tex, textureCoords).a < 0.5) {
            discard;
        }
        return uEncoded;
    }
]])

---Samples the 1-texel-per-world-pixel surface mask and discards shadow fragments off the target surface.
---Supports seamless cliff-to-bridge seams (`maskCluster == 0` on platforms) and overhang drop-shadow
---projection onto lower terraces (`uProjectionDrop > 0` discards pixels covered by the caster's ledge/bridge).
shaders.shadowMask = love.graphics.newShader([[
    extern Image uSurfaceMask;
    extern vec2 uMaskOrigin;
    extern vec2 uMaskInvSize;
    extern vec2 uCamWorldOffset;
    extern number uCamInvScale;
    extern number uTargetHeight;
    extern number uTargetCluster;
    extern number uGroundVoid;
    extern number uProjectionDrop;
    extern number uCasterHeight;

    vec4 effect(vec4 color, Image tex, vec2 textureCoords, vec2 screenCoords) {
        vec4 texel = Texel(tex, textureCoords) * color;
        if (texel.a <= 0.0) {
            discard;
        }

        vec2 worldPos = screenCoords * uCamInvScale + uCamWorldOffset;
        vec2 maskUV = (worldPos - uMaskOrigin) * uMaskInvSize;
        if (maskUV.x < 0.0 || maskUV.x >= 1.0 || maskUV.y < 0.0 || maskUV.y >= 1.0) {
            if (uTargetHeight > 0.5 || uTargetCluster > 0.5 || uGroundVoid > 0.5) {
                discard;
            }
            return texel;
        }

        vec4 enc = Texel(uSurfaceMask, maskUV);
        number maskHeight = floor(enc.r * 255.0 + 0.5) + floor(enc.g * 255.0 + 0.5) * 256.0;
        number maskCluster = floor(enc.b * 255.0 + 0.5) + floor(enc.a * 255.0 + 0.5) * 256.0;

        if (abs(maskHeight - uTargetHeight) > 0.5) {
            discard;
        }
        // Platform decks encode maskCluster == 0 at their deck height so shadows cross cliff-to-bridge seams cleanly.
        if (uTargetCluster > 0.5 && maskCluster > 0.5 && abs(maskCluster - uTargetCluster) > 0.5) {
            discard;
        }

        // Overhang projection: discard pixels whose corresponding point on the caster's plane is still covered
        // by a surface at or above the caster's height (prevents leaking underneath bridges and overhangs).
        if (uProjectionDrop > 0.5) {
            vec2 casterPos = worldPos - vec2(0.0, uProjectionDrop);
            vec2 casterUV = (casterPos - uMaskOrigin) * uMaskInvSize;
            if (casterUV.x >= 0.0 && casterUV.x < 1.0 && casterUV.y >= 0.0 && casterUV.y < 1.0) {
                vec4 casterEnc = Texel(uSurfaceMask, casterUV);
                number casterMaskH = floor(casterEnc.r * 255.0 + 0.5) + floor(casterEnc.g * 255.0 + 0.5) * 256.0;
                if (casterMaskH >= uCasterHeight - 0.5 && casterMaskH < 65534.5) {
                    discard;
                }
            }
        }

        return texel;
    }
]])

---Discards sprite fragments below framebuffer-pixel `uClipY` (`transformPoint * dpiScale`), tints the
---`uCrestHeight`-tall band immediately above the waterline with `uCrestColor` (alpha = blend amount),
---and paints solid white when `uWhiteout > 0.5` so hit flashes still read cleanly while immersed.
shaders.immersion = love.graphics.newShader([[
    extern number uClipY;
    extern number uCrestHeight;
    extern vec4 uCrestColor;
    extern number uWhiteout;

    vec4 effect(vec4 color, Image tex, vec2 textureCoords, vec2 screenCoords) {
        vec4 texel = Texel(tex, textureCoords);
        if (texel.a <= 0.0 || screenCoords.y > uClipY) {
            discard;
        }
        if (uWhiteout > 0.5) {
            return vec4(1.0, 1.0, 1.0, texel.a * color.a);
        }
        vec4 outColor = texel * color;
        if (uCrestHeight > 0.0 && screenCoords.y >= uClipY - uCrestHeight) {
            outColor.rgb = mix(outColor.rgb, uCrestColor.rgb, uCrestColor.a);
        }
        return outColor;
    }
]])

return shaders
