---Single-target interaction arbitration and world-space prompt rendering.
---Resolves the closest valid interactable in front of the player with elevation/LOS filtering,
---then draws a crisp screen-space prompt pill projected from the target's world anchor.

local QUERY_RADIUS = 18
local QUERY_FORWARD_OFFSET = 4
local FACING_BONUS = 6
local HYSTERESIS_MIN_DISTANCE = 2
local HYSTERESIS_RATIO = 0.12
local SIGHT_HEIGHT_OFFSET = 6
local DEFAULT_PROMPT = "Interact"
local ANCHOR_HEIGHT_FACTOR = 0.6
local ANCHOR_GAP = 6
local PILL_PAD_X = 4
local PILL_PAD_Y = 2
local PILL_MARGIN = 2
local PILL_ANCHOR_GAP = 2

---@type table<string, {x: number, y: number}>
local FACING_DIRECTIONS = {
    up = { x = 0, y = -1 },
    down = { x = 0, y = 1 },
    left = { x = -1, y = 0 },
    right = { x = 1, y = 0 },
    upLeft = { x = -math.sqrt(0.5), y = -math.sqrt(0.5) },
    upRight = { x = math.sqrt(0.5), y = -math.sqrt(0.5) },
    downLeft = { x = -math.sqrt(0.5), y = math.sqrt(0.5) },
    downRight = { x = math.sqrt(0.5), y = math.sqrt(0.5) },
}

---@class InteractionResolver
local InteractionResolver = {}

---Return an interactable's display prompt label.
---@param owner table
---@return string
local function promptFor(owner)
    local label
    if owner.getInteractPrompt then
        label = owner:getInteractPrompt()
    end
    if label == nil then
        label = owner.interactPrompt
    end
    return label or DEFAULT_PROMPT
end

---Return the world anchor used to position a target's prompt badge.
---@param target table
---@return number x
---@return number y
local function promptAnchor(target)
    local x = target.x or 0
    local elevation = target.elevation or 0
    local z = target.z or 0
    local height = target.height or 0
    local y = (target.y or 0) - elevation - z - height * ANCHOR_HEIGHT_FACTOR - ANCHOR_GAP
    return x, y
end

---Resolve the single interaction target in front of `player`, or nil when none is valid.
---Applies elevation overlap, target interaction gating, line-of-sight, facing alignment, and
---hysteresis favoring `prevTarget` until another candidate clearly beats it.
---@param player Player
---@param world? love.World Physics world (defaults to the player's collider world).
---@param prevTarget? table Previously highlighted target for hysteresis.
---@return table? target
---@return string? label
function InteractionResolver.resolve(player, world, prevTarget)
    if not player or player:isRemoved() or player:isDead() or player.isAirborne or not player:canAct() then
        return nil
    end

    local collider = player.collider
    if not collider or collider:isDestroyed() then
        return nil
    end

    world = world or collider.body:getWorld()
    local px, py = collider:getPosition()
    local facing = FACING_DIRECTIONS[player.direction or "down"] or FACING_DIRECTIONS.down
    local queryX = px + facing.x * QUERY_FORWARD_OFFSET
    local queryY = py + facing.y * QUERY_FORWARD_OFFSET

    local colliders = Collision.queryCircleArea(world, queryX, queryY, QUERY_RADIUS, function(col)
        if not col:hasTag("interactable") then
            return false
        end
        local owner = col.owner
        return owner ~= nil and owner ~= player
    end)

    local playerWorldZ = Height.getWorldZ(player)
    local playerBody = collider.body
    local seenOwners = {}
    local entries = {}

    for _, col in ipairs(colliders) do
        local owner = col.owner
        if owner and owner ~= player and not seenOwners[owner] and not owner:isRemoved() then
            seenOwners[owner] = true

            if Height.vesselsOverlapZ(player, owner) then
                local allowed = not owner.canInteract or owner:canInteract(player)
                if allowed then
                    local ox, oy
                    if owner.getPosition then
                        ox, oy = owner:getPosition()
                    else
                        ox, oy = col:getPosition()
                    end

                    local ownerBody = owner.collider and owner.collider.body or col.body
                    local sightZ = math.min(playerWorldZ, Height.getWorldZ(owner)) + SIGHT_HEIGHT_OFFSET
                    local clear = Height.hasLineOfSight(world, px, py, ox, oy, {
                        ignoreBodyA = playerBody,
                        ignoreBodyB = ownerBody,
                        sightZ = sightZ,
                    })

                    if clear then
                        local dx = ox - px
                        local dy = oy - py
                        local distance = math.sqrt(dx * dx + dy * dy)
                        local alignment = 0
                        if distance > 0 then
                            alignment = (dx * facing.x + dy * facing.y) / distance
                        end
                        local score = distance - math.max(0, alignment) * FACING_BONUS
                        entries[#entries + 1] = {
                            owner = owner,
                            distance = distance,
                            score = score,
                        }
                    end
                end
            end
        end
    end

    if #entries == 0 then
        return nil
    end

    local winner = entries[1]
    for i = 2, #entries do
        local entry = entries[i]
        if entry.score < winner.score then
            winner = entry
        end
    end

    if prevTarget and prevTarget ~= winner.owner then
        local previous = nil
        for _, entry in ipairs(entries) do
            if entry.owner == prevTarget then
                previous = entry
                break
            end
        end
        if previous then
            local margin = math.max(HYSTERESIS_MIN_DISTANCE, previous.distance * HYSTERESIS_RATIO)
            if winner.score >= previous.score - margin then
                winner = previous
            end
        end
    end

    return winner.owner, promptFor(winner.owner)
end

---Draw the prompt pill above `target` in native screen pixels.
---Call after `Lens.detach()` so the text stays crisp at any camera zoom.
---@param target table
---@param label? string Prompt label (defaults to the target's prompt or `"Interact"`).
---@return nil
function InteractionResolver.drawPrompt(target, label)
    if not target then
        return
    end

    label = label or promptFor(target)
    local anchorX, anchorY = promptAnchor(target)
    local sx, sy = Lens.worldToScreen(anchorX, anchorY)

    local keyText = Input.resolvePrompts("{{input:interact}}")
    local resolvedLabel = Input.resolvePrompts(label)
    local scale = Fonts.scale
    local font = Fonts.get("small")
    local padX = PILL_PAD_X * scale
    local padY = PILL_PAD_Y * scale
    local keyPrefixWidth = keyText ~= "" and font:getWidth(keyText .. " ") or 0
    local pillW = keyPrefixWidth + font:getWidth(resolvedLabel) + padX * 2
    local pillH = font:getHeight() + padY * 2
    local margin = PILL_MARGIN * scale
    local screenW = View.getWidth()
    local screenH = View.getHeight()
    local pillX = math.floor(sx - pillW / 2 + 0.5)
    local pillY = math.floor(sy - pillH - PILL_ANCHOR_GAP * scale + 0.5)
    pillX = math.max(margin, math.min(screenW - pillW - margin, pillX))
    pillY = math.max(margin, math.min(screenH - pillH - margin, pillY))

    Util.safeDraw(function()
        love.graphics.setColor(GTheme.colors.promptBg)
        love.graphics.rectangle("fill", pillX, pillY, pillW, pillH, pillH / 2, pillH / 2)
        love.graphics.setColor(GTheme.colors.promptBorder)
        love.graphics.setLineWidth(math.max(1, math.floor(scale + 0.5)))
        love.graphics.rectangle("line", pillX, pillY, pillW, pillH, pillH / 2, pillH / 2)

        local textX = pillX + padX
        local textY = pillY + padY
        if keyText ~= "" then
            Fonts.printScreen("small", keyText, textX, textY, { color = GTheme.colors.promptKey })
            Fonts.printScreen("small", resolvedLabel, textX + keyPrefixWidth, textY, {
                color = GTheme.colors.promptText,
            })
        else
            Fonts.printScreen("small", resolvedLabel, textX, textY, { color = GTheme.colors.promptText })
        end
    end)
end

return InteractionResolver
