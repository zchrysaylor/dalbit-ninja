---Upper loft room builder for decks that feature a spiral-stair attic.
local RoomBuilder = require("src.game.hanok.RoomBuilder")
local decks = require("src.game.hanok.rooms").decks
local p = RoomBuilder.props

---@class HanokLoft
local loft = {}

local LOFTS = {
    [11] = {
        offset = 0,
        detail = "The oldest scrolls sleep up here. Down below, the brass ladder in the archives leads to the scrolls of other worlds.",
        prompt = "Read the scroll",
        label = "Unfinished scroll",
        story = "A ninja climbs the spiral stair and unrolls a scroll. It describes this very loft, right down to the wet ink on this line.",
        props = { p.Lectern(81, 93), p.Scroll(39, 85), p.Lamp(116, 82), p.OpenBook(43, 120) },
    },
    [5] = {
        offset = 10,
        detail = "Paper robes for rainy days, fox masks for the moon festival and a very convincing log costume. Someone has watered it.",
        prompt = "Read the tag",
        label = "Festival robe",
        story = "Hand wash in moonlight. Hang out to dry before sunrise. If a fox steals the sash, leave two rice cakes on the windowsill.",
        props = { p.RedRobe(81, 93), p.BlueRobe(38, 85), p.Armour(121, 85), p.Trunk(46, 119), p.Linen(117, 120) },
    },
}

---Build the loft `MapData` reached from `home` deck.
---@param level integer Hanok loft level index.
---@param home integer Originating deck index (5 or 11).
---@return MapData
function loft.build(level, home)
    local room = LOFTS[home]
    local title = decks[home].loft

    local map = RoomBuilder.new(15, 10, level, "tiles.hanokLofts", room.offset)
    map:frame(64, 24, 12)
    map:wall(156, 88, 50, 28)
    map:wall(166, 82, 30, 40)
    map:place(unpack(room.props))
    map.area.loft = true
    map.area.home = home
    map.area.title = title
    local stair = map:link(180, 102, "Down to " .. decks[home].rooms[1].name:lower(), home, 1, "spiral")
    stair.rx = 36
    stair.ry = 27
    stair.marker = true
    map.area.stair = stair
    local tag = map:point(81, 88, { kind = "info", label = room.label, prompt = room.prompt, detail = room.story })
    tag.rx = 26
    tag.ry = 24
    tag.marker = true
    map:point(120, 101, { kind = "info", label = title, detail = room.detail, rx = 115, ry = 40 })
    map:effect(home == 11 and "stars" or "petals", 88, 17, 64, 36)
    return map:build("loft-" .. home, 148, 102)
end

return loft
