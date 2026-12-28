---Debug overlay module. Toggled via the GAME_DEBUG_TOGGLED event.
---@class dbg
local dbg = {}

---True while the collider outlines are visible.
---@type boolean
dbg.showColliders = false

---True while the FPS counter is visible on its own (the menu's "Show FPS" setting).
---@type boolean
dbg.showFPS = false

---True while the debug overlay is visible.
---@type boolean
dbg.showDebugMenu = false

Herald.hearken(Events.GAME_DEBUG_COLLIDERS, function()
    dbg.showColliders = not dbg.showColliders
end)

Herald.hearken(Events.GAME_DEBUG_TOGGLED, function()
    dbg.showDebugMenu = not dbg.showDebugMenu
end)

---Draw collider outlines and recorded query outlines in the given world.
---@param world love.World The Box2D world to draw fixtures for
---@param alpha? number Opacity of the outlines (default 1)
---@return nil
function dbg.drawAll(world, alpha)
    Collision.drawColliders(world, alpha)
    Collision.drawQueries(alpha)
end

---Draw height-aware sort diagnostics for dynamic entries in a custom tilemap's merged render stream:
---baseline tick, draw index, `sortY`, `effectiveSortY`, `depthSortY`, `supportId`, and cliff run.
---@param entries RenderEntry[] Merged entries in drawn order.
---@param count integer Number of active entries in `entries`.
---@param alpha? number Opacity of the overlay (default 1).
---@return nil
function dbg.drawSortInspector(entries, count, alpha)
    Util.safeDraw(function()
        alpha = alpha or 1
        local zoom = View.getScale()

        ---@type {x: number, y: number, w: number, h: number}[]
        local placedBoxes = {}
        local lineH = math.ceil(Fonts.measureHeight("small", zoom))
        local labelH = lineH * 2
        local left, top, right, bottom = Lens.getVisibleBounds()

        for i = 1, count do
            local entry = entries[i]
            if entry.kind == "vessel" or entry.kind == "overhang" then
                local vessel = entry.vessel
                local sortY = entry.sortY
                local visualY = sortY - entry.worldZ
                local halfW = (
                    (vessel.colliderWidth and vessel.colliderWidth > 0) and vessel.colliderWidth or vessel.width
                ) / 2
                local line1 = string.format("#%d %s y%.0f z%.0f", i, entry.sortReason or "base", sortY, entry.worldZ)
                local meta = { string.format("%.7g/%.7g", entry.effectiveSortY, entry.depthSortY) }
                if entry.clusterId then
                    meta[#meta + 1] = "s" .. entry.clusterId
                end
                if entry.columnRun then
                    meta[#meta + 1] = string.format("c%d:%d", entry.columnRun.clusterId, entry.columnRun.col)
                end
                local line2 = table.concat(meta, " ")
                local labelW = math.ceil(
                    math.max(Fonts.measureWidth("small", line1, zoom), Fonts.measureWidth("small", line2, zoom))
                )
                local labelX = math.floor(vessel.x + halfW + 2)
                if labelX + labelW > right then
                    labelX = math.floor(vessel.x - halfW - labelW - 2)
                end
                labelX = math.max(labelX, math.ceil(left + 1))
                local labelY = math.max(math.floor(visualY - 8), math.ceil(top + 1))

                -- Nudge vertically when another actor's debug label occupies the same box.
                for bi = 1, #placedBoxes do
                    local box = placedBoxes[bi]
                    if
                        labelX < box.x + box.w + 2
                        and labelX + labelW + 2 > box.x
                        and labelY < box.y + box.h
                        and labelY + labelH > box.y
                    then
                        labelY = box.y + box.h + 1
                    end
                end
                labelY = math.min(labelY, math.floor(bottom - labelH))
                placedBoxes[#placedBoxes + 1] = { x = labelX, y = labelY, w = labelW, h = labelH }

                if entry.worldZ > 0 then
                    love.graphics.setColor(love.math.colorFromBytes(232, 193, 112, alpha * 110))
                    love.graphics.line(vessel.x, visualY, vessel.x, sortY)
                end

                love.graphics.setColor(0, 0, 0, alpha * 0.78)
                love.graphics.rectangle("fill", labelX - 1, labelY - 1, labelW + 2, labelH + 1)
                love.graphics.setColor(love.math.colorFromBytes(232, 193, 112, alpha * 255))
                love.graphics.line(vessel.x - halfW, visualY, vessel.x + halfW, visualY)
                Fonts.print("small", line1, labelX, labelY, { scale = zoom })
                Fonts.print("small", line2, labelX, labelY + lineH, { scale = zoom })
            end
        end
    end)
end

---Draw the current FPS counter in the top-left corner of the screen.
---@return nil
function dbg.drawFPS()
    local scale = View.getScale()
    local font = Fonts.get("debug", scale)
    local text = "FPS: " .. love.timer.getFPS()
    local padding = math.max(4, math.floor(1.6 * scale + 0.5))
    local screenMargin = math.max(6, math.floor(3.2 * scale + 0.5))

    local textWidth = font:getWidth(text)
    local textHeight = font:getHeight()
    local textX = screenMargin + padding
    local textY = screenMargin + padding

    Util.safeDraw(function()
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", screenMargin, screenMargin, textWidth + padding * 2, textHeight + padding * 2)

        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setFont(font)
        love.graphics.print(text, textX, textY)
    end)
end

---Draw the debug menu backdrop.
---@return nil
function dbg.drawMenu()
    -- TODO: finish implementing with option to show FPS, spawn enemies, change map, etc
    local screenWidth = View.getWidth()
    local screenHeight = View.getHeight()
    local menuWidth = screenWidth / 2
    local menuHeight = screenHeight / 2
    local menuX = (screenWidth - menuWidth) / 2
    local menuY = (screenHeight - menuHeight) / 2

    Util.safeDraw(function()
        love.graphics.setColor(0, 0, 0, 0.4)
        love.graphics.rectangle("fill", menuX, menuY, menuWidth, menuHeight)
    end)
end

return dbg
