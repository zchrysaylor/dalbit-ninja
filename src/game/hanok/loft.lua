local Plan = require("src.game.hanok.plan")
local p = Plan.props
local decks = require("maps.hanok.rooms").decks
local lofts = {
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

return function(level, home)
    local room = lofts[home]
    local title = decks[home].loft

    local m = Plan.new(15, 10, level, "tiles.hanokLofts", room.offset)
    m:frame(64, 24, 12)
    m:wall(156, 88, 50, 28)
    m:wall(166, 82, 30, 40)
    m:place(unpack(room.props))
    m.area.loft, m.area.home, m.area.title = true, home, title
    local stair = m:link(180, 102, "Down to " .. decks[home].rooms[1].name:lower(), home, 1, "spiral")
    stair.rx, stair.ry, stair.marker = 36, 27, true
    m.area.stair = stair
    local tag = m:point(81, 88, { kind = "info", label = room.label, prompt = room.prompt, detail = room.story })
    tag.rx, tag.ry, tag.marker = 26, 24, true
    m:point(120, 101, { kind = "info", label = title, detail = room.detail, rx = 115, ry = 40 })
    m:effect(home == 11 and "stars" or "petals", 88, 17, 64, 36)
    return m:build("loft-" .. home, 148, 102)
end
