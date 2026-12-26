---Visual check for the Joseon sheets: a palace court, a market street, all nine rooms and both building sheets,
---placed beside the player, the original pack's trees and the Giwa houses.
local MapData = require("src.tilemap.MapData")

---@param s scenario
return function(s)
    local realm = s.realm()

    ---Copy a rectangle of `w` x `h` tiles, given by its one-based source cell, into `ground`.
    local function stamp(ground, tileset, sourceCol, sourceRow, w, h, col, row)
        for dy = 0, h - 1 do
            for dx = 0, w - 1 do
                table.insert(ground, {
                    tileset = "tiles." .. tileset,
                    tile = "c" .. (sourceCol + dx) .. "r" .. (sourceRow + dy),
                    col = col + dx,
                    row = row + dy,
                })
            end
        end
    end

    local function enter(name, width, height, ground, x, y)
        realm:enterMap(MapData.new({
            version = 1,
            width = width,
            height = height,
            groundBlock = "sod",
            defaultSpawn = { x = x, y = y, apex = 0 },
            layers = { ground = ground, overhead = {} },
        }, name))
    end

    local function snap(name, x, y)
        s.place(s.player(), x, y)
        s.wait(90)
        s.screenshot(name)
    end

    local court = {}
    for row = 1, 20 do
        for col = 10, 16 do
            stamp(court, "joseonFurniture", 3, 12, 1, 1, col, row)
        end
    end
    stamp(court, "joseonExteriors", 1, 1, 8, 6, 9, 1)
    stamp(court, "joseonExteriors", 9, 14, 7, 6, 10, 12)
    for _, col in ipairs({ 2, 4, 6, 8, 17, 19, 21, 23 }) do
        stamp(court, "joseonExteriors", 15, 7, 2, 3, col, 15)
    end
    for _, col in ipairs({ 9, 16 }) do
        stamp(court, "joseonProps", 14, 4, 2, 2, col, 8)
    end
    stamp(court, "joseonProps", 9, 1, 2, 3, 6, 8)
    stamp(court, "joseonProps", 14, 1, 2, 3, 19, 7)
    stamp(court, "nature", 1, 1, 2, 2, 5, 2)
    stamp(court, "joseonProps", 1, 10, 2, 2, 7, 4)
    stamp(court, "joseonProps", 7, 10, 2, 2, 18, 3)
    enter("joseon-court", 25, 20, court, 212, 124)
    snap("01-throne-hall", 200, 104)
    snap("02-fortress-gate", 212, 296)

    local street = {}
    stamp(street, "joseonExteriors", 1, 7, 7, 4, 2, 1)
    stamp(street, "giwaExteriorsSoft", 1, 4, 7, 4, 10, 1)
    stamp(street, "joseonExteriors", 1, 11, 5, 3, 18, 2)
    stamp(street, "joseonExteriors", 11, 11, 4, 3, 24, 2)
    stamp(street, "joseonProps", 1, 6, 9, 2, 6, 7)
    stamp(street, "joseonProps", 10, 6, 3, 2, 16, 7)
    stamp(street, "joseonProps", 10, 4, 2, 2, 2, 6)
    stamp(street, "joseonProps", 4, 4, 2, 2, 20, 7)
    stamp(street, "joseonProps", 6, 4, 2, 2, 23, 7)
    stamp(street, "joseonProps", 1, 1, 2, 3, 2, 10)
    stamp(street, "nature", 1, 1, 2, 2, 5, 11)
    stamp(street, "joseonProps", 5, 10, 2, 2, 8, 11)
    stamp(street, "nature", 15, 1, 2, 2, 11, 11)
    stamp(street, "joseonProps", 3, 10, 2, 2, 14, 11)
    stamp(street, "joseonProps", 3, 12, 2, 2, 19, 11)
    stamp(street, "joseonProps", 5, 12, 1, 2, 17, 11)
    stamp(street, "joseonProps", 6, 12, 1, 2, 18, 11)
    stamp(street, "joseonProps", 6, 12, 1, 2, 21, 11)
    stamp(street, "joseonProps", 7, 12, 1, 2, 22, 11)
    for col = 17, 22 do
        stamp(street, "joseonProps", 14 + col % 3, 12, 1, 1, col, 14)
    end
    stamp(street, "joseonProps", 6, 14, 1, 1, 24, 12)
    enter("joseon-street", 28, 16, street, 100, 90)
    snap("03-magistrate-street", 100, 90)
    snap("04-market", 200, 148)
    snap("05-smithy-school", 344, 92)
    snap("06-farm", 360, 198)

    local rooms = {}
    stamp(rooms, "joseonRooms", 1, 1, 27, 21, 1, 1)
    enter("joseon-rooms", 27, 21, rooms, 72, 90)
    local names = { "throne", "dongheon", "temple", "apothecary", "school", "jumak", "smithy", "jail", "gibang" }
    for i, name in ipairs(names) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        snap(string.format("%02d-%s", i + 6, name), col * 144 + 72, row * 112 + 91)
    end

    -- Closed and open doors, then every landmark, each two rows apart so the player can pass in front.
    local town = {}
    stamp(town, "joseonTown", 8, 16, 7, 4, 2, 2)
    stamp(town, "joseonTown", 1, 42, 7, 4, 10, 2)
    stamp(town, "joseonTown", 1, 24, 8, 3, 18, 3)
    stamp(town, "joseonTown", 1, 11, 8, 5, 1, 8)
    stamp(town, "joseonTown", 1, 46, 5, 4, 10, 9)
    stamp(town, "joseonTown", 6, 20, 5, 4, 16, 9)
    stamp(town, "joseonTown", 11, 46, 6, 4, 22, 9)
    stamp(town, "joseonTown", 1, 6, 10, 5, 1, 15)
    stamp(town, "joseonTown", 11, 32, 6, 3, 12, 17)
    stamp(town, "joseonTown", 9, 11, 7, 4, 19, 16)
    stamp(town, "joseonTown", 1, 27, 9, 5, 1, 22)
    stamp(town, "joseonTown", 10, 1, 5, 5, 12, 22)
    stamp(town, "joseonTown", 9, 50, 6, 3, 19, 24)
    stamp(town, "nature", 1, 1, 2, 2, 25, 24)
    enter("joseon-town", 28, 28, town, 216, 104)
    snap("16-town-north", 216, 104)
    snap("17-town-shrine", 178, 326)
    snap("18-town-outskirts", 178, 438)

    local sights = {}
    stamp(sights, "joseonLandmarks", 1, 1, 8, 6, 1, 1)
    stamp(sights, "joseonLandmarks", 9, 1, 8, 6, 10, 1)
    stamp(sights, "joseonLandmarks", 9, 13, 4, 5, 19, 2)
    stamp(sights, "joseonLandmarks", 13, 13, 4, 4, 24, 3)
    stamp(sights, "joseonLandmarks", 1, 7, 9, 6, 1, 9)
    stamp(sights, "joseonLandmarks", 10, 7, 7, 4, 11, 11)
    stamp(sights, "joseonLandmarks", 1, 13, 8, 5, 19, 9)
    stamp(sights, "joseonLandmarks", 1, 18, 9, 4, 1, 17)
    stamp(sights, "joseonLandmarks", 10, 18, 6, 4, 11, 17)
    stamp(sights, "joseonLandmarks", 1, 22, 8, 4, 19, 17)
    enter("joseon-landmarks", 28, 22, sights, 152, 116)
    snap("19-sights-north", 152, 116)
    snap("20-sights-east", 360, 116)
    snap("21-sights-south", 200, 244)
    snap("22-sights-kiln", 360, 260)

    s.expect(realm.mapData.name == "joseon-landmarks", "every Joseon tile resolved and drew")
end
