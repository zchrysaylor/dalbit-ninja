---Hanok interior sprite overlays: room weather patches, door seals, route guides, and glints.
---Motion follows hanok time so a console can stay open in flight, while pause freezes everything.
local interior = require("src.game.hanok.interior")
local fittings = require("src.game.hanok.fittings")

---@class HanokOverlays
local overlays = {}
local frames = nil
local seals = nil

local function ensureSprites()
    if frames then
        return
    end
    local moteW, moteH = GArt["hanok-motes"]:getDimensions()
    local sealW, sealH = GArt["hanok-seal"]:getDimensions()
    frames = Anim8.newGrid(16, 16, moteW, moteH)("1-8", "1-4")
    seals = Anim8.newGrid(32, 16, sealW, sealH)("1-5", 1)
end

local function drawMote(i, x, y)
    ensureSprites()
    love.graphics.draw(GArt["hanok-motes"], frames[i], math.floor(x + 0.5) - 8, math.floor(y + 0.5) - 8)
end

---Draw the glowing transit seal across an exterior exit doorway.
---@param hanok Hanok
---@param point table
---@return nil
function overlays.drawSeal(hanok, point)
    ensureSprites()
    local flight = hanok.flight
    local frame = 4 + math.floor(hanok.clock * 3) % 2
    if flight.phase == "demat" then
        frame = math.min(frame, 1 + math.floor(flight.elapsed * 9))
    end
    local y = point.walk == "down" and point.y - 12 or point.y - 20
    love.graphics.draw(GArt["hanok-seal"], seals[frame], point.x - 16, y)
end

local function route(hanok, player)
    local _, x, y = interior.guidance(hanok, player, hanok:nearby(player))
    if not x then
        return
    end
    local dx, dy = x - player.x, y - player.y
    if math.abs(dx) < 9 and math.abs(dy) < 8 then
        return
    end
    local horizontal = math.abs(dx) > math.abs(dy)
    local frame = horizontal and (dx > 0 and 2 or 4) or (dy > 0 and 3 or 1)
    local distance = math.sqrt(dx * dx + dy * dy)
    -- A pair of guide lights advances from the player to the next doorway.
    for j = 0, 1 do
        local r = math.min(distance, 19 + j * 19 + (hanok.clock * 18) % 16)
        drawMote(frame, player.x + dx / distance * r, player.y - 4 + dy / distance * r)
        if r == distance then
            break
        end
    end
end

---Draw active Hanok interior weather patches, lever glints, exit seals, markers, and guide lights.
---@param hanok Hanok
---@param player Player
---@return nil
function overlays.draw(hanok, player)
    local area = hanok.area
    local time = hanok.clock
    if not area then
        return
    end
    local left, top, right, bottom = Lens.getVisibleBounds()
    Util.safeDraw(function()
        love.graphics.setColor(1, 1, 1, 1)
        for _, patch in ipairs(area.effects) do
            if patch.x <= right and patch.y <= bottom and patch.x + patch.w >= left and patch.y + patch.h >= top then
                Weather.draw(patch, time)
            end
        end
        -- Catch the light briefly on the grip itself when it can be thrown.
        local glint = math.floor(time * 10) % 14
        local console = area.level == 0 and glint < 2 and hanok:nearby(player)
        if console and hanok:brakePrompt(player, console) then
            local x, y = fittings.brakePosition(console)
            if Util.distanceSquared(x, y, player.x, player.y - 6) > 12 * 12 then
                drawMote(7, x - 1.5 + glint, y - 1.5)
            end
        end
        for _, point in ipairs(area.points) do
            if point.kind == "exit" and hanok.flight:inTransit() then
                overlays.drawSeal(hanok, point)
            elseif point.marker and point.x > left and point.x < right and point.y > top and point.y < bottom then
                local y = point.y + 9
                if Util.distanceSquared(point.x, y, player.x, player.y - 5) > 12 * 12 then
                    drawMote(5, point.x, y + math.sin(time * 4))
                end
            end
        end
        if hanok.waypoint then
            route(hanok, player)
        end
    end)
end

return overlays
