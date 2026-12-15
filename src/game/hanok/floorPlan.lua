---Compose the walkable interior out of ordinary map features. A bay is 12
---by 10 tiles. The two rows share a continuous four-tile-wide service tunnel.
---Only changes of level (or a space-time bridge) require a map transition.
local rooms = require("src.game.hanok.rooms")
local decks = rooms.decks
local annexes = rooms.annexes
local library = require("src.game.hanok.library")
local Flight = require("src.game.hanok.Flight")
local RoomBuilder = require("src.game.hanok.RoomBuilder")

---@class HanokFloorPlan
local plan = {}

-- Each finish has four rows of trim and a continuous 16 x 8 tile floor.
-- The floor swatches follow the trim, junctions and ponds at row 41.
local ONDOL = 107 -- oiled paper after the two display shelves
local function finish(index, window, panel)
    return { row = 1 + (index - 1) * 4, wood = 41 + (index - 1) * 8, window = window, panel = panel }
end

local finishes = {
    ivory = finish(1, 7, 9),
    cedar = finish(2, 7, 15),
    slate = finish(3, 11, 9),
    foundry = finish(4, 9, 15),
    sky = finish(5, 11, 7),
    grove = finish(6, 13, 9),
    rose = finish(7, 7, 13),
    aqua = finish(8, 13, 7),
}

local function boards(self, x, y, wood, seed)
    -- Shift the entire pattern together so joints and knots cross tile
    -- boundaries intact, without consuming the simulation random stream.
    self:stamp(x, y, 1 + (x + 5 * seed) % 16, wood + (y + 3 * seed) % 8)
end

local function panel(self, y, finish, door, index)
    local row = finish.row + 1
    for i = 0, 11 do
        self:stamp(i, y, (i == 0 or i == 11) and 3 or (i + index) % 2 + 1, row, 1, 2)
    end
    for _, x in ipairs({ 1, 9 }) do
        local col = (x == 1) == (index % 3 == 0) and finish.panel or finish.window
        self:stamp(x, y, col, row, 2, 2)
    end
    self:stamp(4, y, 4, row, 1, 2)
    self:stamp(7, y, 4, row, 1, 2)
    self:stamp(5, y, door and 5 or finish.panel, row, 2, 2)
    if door then
        self:wall(0, y * 16, 84, 32)
        self:wall(108, y * 16, 84, 32)
    else
        self:wall(0, y * 16, 192, 32)
    end
end

local function floor(self, index, room)
    local finish = finishes[room.finish]
    local row = finish.row
    local north = index and index % 2 == 1
    local standalone = not index
    index = index or 1
    local seed = self.area.level * 10 + index
    local stop = north and 7 or 9
    -- In the gardens a wooden walkway runs between two planted beds.
    local bed = room.weather == "snow" and finishes.sky or room.finish == "grove" and finishes.grove
    for y = 2, stop do
        for x = 0, 11 do
            if bed and (x < 4 or x > 7) then
                self:stamp(x, y, 9 + (x * 3 + y * 5 + x * y + seed) % 4, bed.row + 3)
                if bed == finishes.grove and (y * 3 + x * 11 + seed) % 7 == 0 then
                    self:stamp(x, y, 12 + (x + y) % 5, 37 + (seed + y) % 2)
                end
            elseif room.grate and (x == 4 or x == 7) then
                self:stamp(x, y, 12, row)
            elseif room.ondol then
                -- Keep the light on the paper aligned with the north windows.
                self:stamp(x, y, x + 1, ONDOL + y - 2)
            else
                boards(self, x, y, finish.wood, seed)
            end
        end
        if bed then
            self:stamp(4, y, 13, bed.row + 3)
            self:stamp(7, y, 14, bed.row + 3)
        end
        self:stamp(0, y, 5, row)
        self:stamp(11, y, 6, row)
    end
    self:wall(0, 0, 9, 160)
    self:wall(183, 0, 9, 160)
    panel(self, 0, finish, not north and not standalone, index)
    if north then
        panel(self, 8, finish, true, index)
    else
        for x = 0, 11 do
            self:stamp(x, 9, 7 + x % 2, row)
        end
        self:wall(0, 148, 192, 12)
    end
    if not bed and not room.shells and not room.ondol then
        self:stamp(1, stop - 1, 10, row)
        self:stamp(10, stop - 1, 10, row)
    end
    if room.rug then
        self:stamp(4, north and 6 or 7, 13, row, 4)
    end
    if room.cross then
        for _, cell in ipairs({ { 5, 4 }, { 5, 5 }, { 5, 6 }, { 4, 5 }, { 6, 5 } }) do
            self:stamp(cell[1], cell[2], 11, 29)
        end
    end
    if room.pond then
        local x = room.pond == "left" and 1 or 8
        self:stamp(x, 4, 4, 37, 3, 3)
        self:stamp(x + 1, 4, 7, 37)
        if room.fish then
            self:stamp(x + 1, 5, 1, 40)
        end
        self:wall(x * 16 + 6, 70, 36, 36)
    end
    if room.pool then
        self:effect("ripples", 32, 64, 128, 48)
        for x = 2, 9 do
            local col = x == 2 and 7 or x == 9 and 9 or 8
            self:stamp(x, 4, col, 39)
            local edge = x == 2 or x == 9
            self:stamp(x, 5, edge and col or 8 + x % 4, edge and 38 or 37)
            self:stamp(x, 6, col, 40)
        end
    end
    if room.weather then
        self:effect(room.weather, 10, 32, 172, north and 96 or 116)
    end
end

local function bay(self, room, index)
    floor(self, index, room)
    self.index = index
    self:place(unpack(room.props))
    -- A low-priority room label stays available away from actual controls.
    self:point(96, 81, { kind = "info", label = room.name, detail = room.detail, rx = 90, ry = 46 })
    if room.console then
        self:station(96, 95, "console", room.console)
    end
    if room.scanner then
        self:station(96, 26, "scanner")
    end
    if room.shells then
        -- Centre the models on the two inlaid shelves, 180 px across.
        local pads = {}
        for row, group in ipairs(Flight.skinGroups) do
            self:stamp(0, row * 3, 1, 104 + row, 12)
            for slot, id in ipairs(group.ids) do
                local x = 6 + (slot - 0.5) * 180 / #group.ids
                pads[id] = { x = self.x + x, y = self.y + 62 + (row - 1) * 43 }
            end
        end
        self.area.pads = pads
    end
    if room.emergency or room.mainDoors or room.lock then
        local x = room.mainDoors and 5 or 8
        self:stamp(x, 0, room.mainDoors and 11 or room.lock and 13 or 15, 33, 2, 2)
        local label = room.mainDoors and "Main doors" or room.lock and "Time seal" or "Emergency exit"
        self:point(x * 16 + 16, 32, { kind = room.lock and "lock" or "exit", label = label, ry = 21 })
        if index == self.area.room then
            -- Step past the tall rotor on the silver console's threshold.
            self:arrival(room.lock and "annex" or "outside", x * 16 + (room.mainDoors and 32 or 16), 44)
        end
    end
end

local function gallery(self, level, finish)
    local trim = finishes[finish]
    self:stamp(24, 0, 1, 1, 8, 24, "tiles.hanokShaft")
    for x = 0, 55 do
        for y = 10, 13 do
            boards(self, x, y, trim.wood, level)
        end
        if x < 24 or x > 31 then
            local col = (x < 24 and x or x - 32) % 12
            local door = col == 5 or col == 6
            local row = door and trim.row + 3 or x < 24 and 36 or 35
            self:stamp(x, 10, door and 1 or level, row)
            self:stamp(x, 13, door and 2 or level, row)
        end
    end
    self:wall(384, 0, 128, 160)
    self:wall(384, 224, 128, 160)
    -- West and east sides of the ring join at a dimensional junction.
    self:sides(160, 1, 64)
    local up, down = level - 1, level % #decks + 1
    local prev = up == 0 and "Main console" or ("Level %02d"):format(up)
    local nextLevel = ("Level %02d"):format(down)
    for i, slot in ipairs({ 3, 1, 5 }) do
        local x = 24 + (i - 1) * 3
        self:stamp(x, 8, slot, 33, 2, 2)
        self:stamp(x, 14, ({ 7, 11, 9 })[i], 33, 2, 2)
    end
    self:stamp(27, 10, 5, trim.row + 3, 2)
    self:stamp(27, 13, 5, trim.row + 3, 2)
    self:link(400, 160, "Stairs  " .. prev, up, nil, up == 0 and "gallery" or "escalator", "up")
    self:point(448, 160, { kind = "lift", label = "Lift" })
    self:link(496, 160, "Escalator  " .. nextLevel, down, nil, "stairs", "up")
    self:point(400, 224, { kind = "shaft", label = "Shaft ladder", walk = "down", ladder = "west" })
    self:link(448, 224, "Main console", 0, nil, "lift", "down")
    self:point(496, 224, { kind = "shaft", label = "Shaft ladder", walk = "down", ladder = "east" })
    for i, name in ipairs({ "stairs", "lift", "escalator", "west", "gate", "east" }) do
        self:arrival(name, 400 + (i - 1) % 3 * 48, i <= 3 and 176 or 208)
    end
end

---Return the horizontal center pixel X of bay `index` along a multi-bay deck.
---@param index integer
---@return number
function plan.center(index)
    local bayIdx = math.floor((index - 1) / 2)
    return 96 + bayIdx * 192 + (bayIdx >= 2 and 128 or 0)
end

---Build a standalone local-coordinate bay map for the internal watch-mirror preview.
---@param level integer
---@param index integer
---@return table rawMap
---@return string roomName
function plan.preview(level, index)
    local builder = RoomBuilder.new(12, 10, level)
    local room = decks[level].rooms[index]
    bay(builder, room, index)
    return builder.map, room.name
end

---Build a full 8-bay Hanok deck `MapData` for `level`, spawning at `index` (or gallery center).
---@param level integer
---@param index? integer
---@return MapData
function plan.deck(level, index)
    local deck = decks[level]
    local builder = RoomBuilder.new(56, 24, level)
    gallery(builder, level, deck.finish)
    builder.area.room = index
    local spawnX = 448
    local spawnY = 192
    for i, room in ipairs(deck.rooms) do
        local cx = plan.center(i)
        local north = i % 2 == 1
        builder.x = cx - 96
        builder.y = north and 0 or 224
        bay(builder, room, i)
        if index == i then
            spawnX = cx
            spawnY = north and 115 or 266
        end
    end
    return builder:build("deck-" .. level, spawnX, spawnY)
end

---Build an annex room `MapData` for `address`, preserving the pilot's `origin` return route.
---@param level integer
---@param address integer
---@param origin? integer[]
---@return MapData
function plan.annex(level, address, origin)
    local room = assert(annexes[address], "Invalid annex")
    local builder = RoomBuilder.new(room.library and 48 or 12, room.library and 20 or 12, level)
    builder.area.address = address
    builder.area.title = room.name
    origin = origin or room.origin or { 9, 1 }
    builder.area.origin = origin
    builder.area.home = origin[1]
    local center = 96
    local foot = 148
    local span = 64
    if room.library then
        library.install(builder)
        center = 384
        foot = 292
        span = 80
    else
        bay(builder, room)
        builder:stamp(5, 0, 13, 33, 2, 2)
        builder:point(96, 32, { kind = "annexes", label = "Annex dial" })
        builder:arrival("selector", 96, 48)
        for x = 0, 11 do
            builder:stamp(x, 10, 1, 18, 1, 2)
        end
        for i, col in ipairs({ 3, 11, 5 }) do
            builder:stamp(1 + (i - 1) * 4, 10, col, 33, 2, 2)
        end
    end
    for _, dir in ipairs({ -1, 1 }) do
        local target = (address - 1 + dir) % #annexes + 1
        local x = center + dir * span
        local via = dir == -1 and "next" or "previous"
        builder:link(x, foot, annexes[target].name, level, nil, via, "down").address = target
        builder:arrival(via, center - dir * span, foot - 12)
    end
    builder:arrival("annex", center, foot - 16)
    local label = "Back to " .. decks[origin[1]].rooms[origin[2]].name:lower()
    builder:link(center, foot, label, origin[1], origin[2], "annex", "down")
    return builder:build("annex-" .. address, center, foot - 16)
end

return plan
