---Resolve depth constraints before merging actors with the pre-sorted tile stream.
local layers = require("src.tilemap.drawLayers")
local EPS = layers.CLIFF_RULE_EPS

---@class occlusion
local occlusion = {}

---Total draw-order comparator shared by static sorting, dynamic sorting, and the final merge.
---@param a RenderEntry
---@param b RenderEntry
---@return boolean
function occlusion.before(a, b)
    if a.effectiveSortY ~= b.effectiveSortY then
        return a.effectiveSortY < b.effectiveSortY
    end
    if a.depthSortY ~= b.depthSortY then
        return a.depthSortY < b.depthSortY
    end
    if a.typePriority ~= b.typePriority then
        return a.typePriority < b.typePriority
    end
    if a.tilesetOrder ~= b.tilesetOrder then
        return a.tilesetOrder < b.tilesetOrder
    end
    if a.sortY ~= b.sortY then
        return a.sortY < b.sortY
    end
    return a.drawId < b.drawId
end

local before = occlusion.before

---Index the projected tiles of each cliff run by column in draw order.
---@param tiles RenderEntry[]
---@return table<integer, RenderEntry[][]>
function occlusion.index(tiles)
    local columns, byRun = {}, {}
    for _, tile in ipairs(tiles) do
        local run = tile.columnRun
        if run then
            local strip = byRun[run]
            if not strip then
                strip = {}
                byRun[run] = strip
                local column = columns[run.col] or {}
                columns[run.col] = column
                column[#column + 1] = strip
            end
            strip[#strip + 1] = tile
        end
    end
    return columns
end

---Return the first and last tiles in `strip` whose draw rect overlaps `entry`'s sprite box.
local function overlappingTiles(strip, entry)
    local first, last
    for _, tile in ipairs(strip) do
        if
            tile.y < entry.spriteBottom
            and tile.y + tile.height > entry.spriteTop
            and tile.x < entry.spriteRight
            and tile.x + tile.width > entry.spriteLeft
        then
            first = first or tile
            last = tile
        end
    end
    return first, last
end

---Move `entry` to `(y, depth)` unless it would violate its attached `floorTile`/`coverTile` cliff bounds.
---If the interval is empty, the floor wins.
local function move(entry, y, depth, reason)
    local oldY, oldDepth = entry.effectiveSortY, entry.depthSortY
    entry.effectiveSortY, entry.depthSortY = y, depth
    if
        (entry.floorTile and not before(entry.floorTile, entry))
        or (entry.coverTile and not before(entry, entry.coverTile))
    then
        entry.effectiveSortY, entry.depthSortY = oldY, oldDepth
        return
    end
    entry.sortReason = reason
end

local EMPTY = {}

---Place a dynamic `entry` relative to its supporting floor and any overlapping cliff runs.
---@param sorter DepthSorter
---@param entry RenderEntry
---@return nil
function occlusion.place(sorter, entry)
    local z = entry.worldZ
    local top = z + (entry.kind == "shadow" and 1 or entry.vessel.zHeight)
    local support = entry.clusterId and sorter.clusterMax[entry.clusterId]
    if entry.groundEffect then
        entry.sortReason = "groundEffect"
        if not support then
            -- Flat floor props on the ground draw right after the flat ground pass.
            entry.effectiveSortY, entry.depthSortY = -math.huge, entry.sortY
            return
        end
        entry.effectiveSortY, entry.depthSortY = support + layers.SUPPORT_BUMP_EPS, -math.huge
    elseif support then
        entry.effectiveSortY = support + layers.SUPPORT_BUMP_EPS
        entry.sortReason = "support"
    end
    local width = sorter.compiled.tileWidth
    local left = math.floor(entry.spriteLeft / width) + 1
    local right = math.ceil(entry.spriteRight / width)
    local floor, cover, front
    for col = left, right do
        for _, strip in ipairs(sorter.columns[col] or EMPTY) do
            local run = strip[1].columnRun
            local own = run.clusterId == entry.clusterId
            if own or (run.elevation > z and run.bottom > entry.sortY) then
                local first, last = overlappingTiles(strip, entry)
                if first then
                    if own then
                        if not floor or before(floor, last) then
                            floor = last
                        end
                    elseif entry.sortY <= run.top or top <= run.elevation then
                        -- Ground actors can tuck behind the whole run. On a
                        -- raised floor only the overlapping part may cover us.
                        local limit = support and first or strip[1]
                        if not cover or before(limit, cover) then
                            cover = limit
                        end
                    elseif not front or before(front, last) then
                        front = last
                    end
                end
            end
        end
    end

    entry.floorTile = floor
    entry.coverTile = cover
    if cover and not before(entry, cover) then
        -- Keep foot order for actors behind the same cliff. When a stack
        -- shares one primary key, the secondary key separates its rows.
        if floor and floor.effectiveSortY == cover.effectiveSortY then
            move(entry, cover.effectiveSortY, cover.depthSortY - EPS, "behind")
        else
            move(entry, cover.effectiveSortY - EPS, entry.sortY, "behind")
        end
        if before(entry, cover) then
            entry.columnRun = cover.columnRun
        else
            entry.coverTile = nil
            entry.sortReason = "floor"
        end
    elseif front and before(entry, front) then
        move(entry, front.effectiveSortY, front.depthSortY + EPS, "front")
        entry.columnRun = front.columnRun
    end
end

local function overlap(a, b)
    return a.spriteRight > b.spriteLeft
        and a.spriteLeft < b.spriteRight
        and a.spriteBottom > b.spriteTop
        and a.spriteTop < b.spriteBottom
end

---Lift floating decks above actors underneath them, then place riders and shadows above the deck.
local function orderDeck(deck, entries)
    local owner = deck.vessel
    local platform = owner.platform
    local deckW, deckH
    if platform then
        deckW, deckH = platform.width, platform.height
    else
        deckW, deckH = owner.colliderWidth, owner.colliderHeight
    end
    local topZ = deck.platformTopZ or deck.worldZ
    local function onDeck(entry, margin)
        return math.abs(entry.vessel.x - owner.x) <= deckW / 2 + margin
            and math.abs(entry.vessel.y - owner.y) <= deckH / 2 + margin
    end
    -- First settle a floating deck above everyone underneath it. Solid tops
    -- rest on the ground and Y-sort normally against actors around them.
    if not deck.isSolidTop then
        for _, entry in ipairs(entries) do
            if
                not entry.isPlatform
                and entry.worldZ < deck.worldZ
                and before(deck, entry)
                and (onDeck(entry, 0) or (entry.sortY <= owner.y + deckH / 2 and overlap(entry, deck)))
            then
                move(deck, entry.effectiveSortY + EPS, deck.sortY, "over actor")
            end
        end
    end
    -- Then place riders and their shadows above the final deck position.
    for _, entry in ipairs(entries) do
        if
            not entry.isPlatform
            and entry.worldZ >= topZ
            and before(entry, deck)
            and (onDeck(entry, layers.PLATFORM_DECK_MARGIN_PX) or overlap(entry, deck))
        then
            move(entry, deck.effectiveSortY + layers.SUPPORT_BUMP_EPS, entry.sortY, "on deck")
        end
    end
end

local function byHeight(a, b)
    local az, bz = a.platformTopZ or a.worldZ, b.platformTopZ or b.worldZ
    if az ~= bz then
        return az < bz
    end
    return a.drawId < b.drawId
end

local function byAltitude(a, b)
    if a.worldZ ~= b.worldZ then
        return a.worldZ < b.worldZ
    end
    if a.sortY ~= b.sortY then
        return a.sortY < b.sortY
    end
    return a.drawId < b.drawId
end

local function byFeet(a, b)
    if a.sortY ~= b.sortY then
        return a.sortY < b.sortY
    end
    if a.typePriority ~= b.typePriority then
        return a.typePriority < b.typePriority
    end
    return a.drawId < b.drawId
end

---Resolve platform decks, pairwise body overlap, jump-over ordering, and primary shadow clamping.
---@param entries RenderEntry[]
---@return nil
function occlusion.resolve(entries)
    local decks = {}
    local bodies = {}
    for _, entry in ipairs(entries) do
        if entry.isPlatform then
            decks[#decks + 1] = entry
        elseif (entry.kind == "vessel" or entry.kind == "overhang") and not entry.groundEffect then
            bodies[#bodies + 1] = entry
        end
    end
    table.sort(decks, byHeight)
    for _, deck in ipairs(decks) do
        orderDeck(deck, entries)
    end

    table.sort(bodies, byFeet)
    for i, back in ipairs(bodies) do
        for j = i + 1, #bodies do
            local front = bodies[j]
            if
                front.vessel ~= back.vessel
                and front.worldZ >= back.worldZ
                and overlap(back, front)
                and before(front, back)
            then
                move(front, back.effectiveSortY, math.max(front.depthSortY, back.depthSortY + EPS), "overlap")
            end
        end
    end

    -- Bodies clearing the top of an overlapping lower body draw over it.
    table.sort(bodies, byAltitude)
    for j, upper in ipairs(bodies) do
        for i = 1, j - 1 do
            local lower = bodies[i]
            local lowerTop = lower.worldZ + (lower.vessel.zHeight or lower.vessel.height or 0)
            if
                upper.vessel ~= lower.vessel
                and upper.worldZ > lower.worldZ
                and upper.worldZ >= lowerTop
                and overlap(lower, upper)
                and before(upper, lower)
            then
                move(upper, lower.effectiveSortY, math.max(upper.depthSortY, lower.depthSortY + EPS), "above")
            end
        end
    end

    for _, entry in ipairs(entries) do
        local owner = entry.ownerEntry
        if owner and before(owner, entry) then
            entry.effectiveSortY = owner.effectiveSortY
            entry.depthSortY = owner.depthSortY
        end
    end
end

return occlusion
