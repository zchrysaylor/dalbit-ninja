---Shared 208 x 136 hologram panel. Hit testing uses the very same regions
---as drawing and only follows a real cursor movement, never a parked pointer.
local Flight = require("src.game.hanok.Flight")
local interior = require("src.game.hanok.interior")
local monitor = require("src.ui.views.hanokMonitor")
local fittings = require("src.game.hanok.fittings")

---@class HanokView
local view = {}
local W = 208
local H = 136
local controls, seals, rings, stand, crests
local skins = {}
local skinPages = {}
local pages = {}

local function sheetFrames(key, w, h)
    local width, height = GArt[key]:getDimensions()
    local grid = Anim8.newGrid(w, h, width, height)
    return grid(("1-%d"):format(width / w), ("1-%d"):format(height / h))
end

local function init()
    if controls then
        return
    end
    controls = sheetFrames("hanok-controls", 32, 24)
    seals = sheetFrames("hanok-seals", 32, 24)
    rings = sheetFrames("hanok-rings", 36, 36)
    local w, h = GArt["hanok-stand"]:getDimensions()
    stand = love.graphics.newQuad(0, 0, 80, 80, w, h)
    -- One crest per design followed by the fan on the main menu.
    crests = Anim8.newGrid(16, 16, w, h)(("1-%d"):format(#Flight.consoles + 1), 6)
    local shells = Anim8.newGrid(48, 48, GArt["hanok-disguises"]:getDimensions())
    for i = 1, #Flight.skins do
        skins[i] = shells(fittings.shellFrames(i), i)
    end
end

local function transform()
    local scale = math.min(View.getScale(), View.getWidth() / (W + 4))
    scale = scale >= 1 and math.floor(scale) or scale
    return math.floor((View.getWidth() - W * scale) / 2), math.floor((View.getHeight() - H * scale) / 2), scale
end

local function rect(x, y, w, h, color)
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", x, y, w, h)
end

local function panelScale()
    local _, _, scale = transform()
    return scale
end

-- Resolves prompt tokens. Callers that measure or wrap text must resolve it first.
local function line(text, x, y, color, width, align)
    Fonts.print("small", Input.resolvePrompts(text), x, y - 0.5, {
        width = width,
        align = width and (align or "center") or "left",
        color = color,
    })
end

local function label(text, x, y, color, width, align)
    line(text, x, y, color, width, align)
end

local function image(sheet, ...)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(GArt[sheet], ...)
end

-- Buttons, hit areas and keyboard traversal share the same ordered grid.
local function grid(n, columns, x, y, w, h, dx, dy)
    local boxes = {}
    for i = 0, n - 1 do
        boxes[i + 1] = { x + (i % columns) * dx, y + math.floor(i / columns) * dy, w, h }
    end
    return boxes
end

local deckList = grid(#interior.decks, 2, 10, 36, 93, 12, 95, 13)
table.insert(deckList, 1, { 10, 23, 188, 12 })
local layouts = {
    console = grid(6, 3, 10, 26, 61, 39, 63, 41),
    primary = grid(6, 3, 10, 25, 61, 34, 63, 35),
    designs = grid(#Flight.consoles, 1, 92, 21, 106, 17, 0, 17),
    guide = deckList,
    lift = deckList,
    rooms = grid(8, 2, 10, 25, 93, 20, 95, 22),
    loft = grid(8, 2, 10, 24, 93, 16, 95, 18),
    annexes = grid(2, 2, 62, 41, 40, 47, 44, 0),
    lock = grid(3, 3, 33, 43, 44, 40, 49, 0),
    survey = {},
    map = {},
}
layouts.primary[7] = { 10, 95, 188, 14 }
layouts.loft[9] = { 10, 96, 188, 16 }
local skinTabBoxes = {
    { 67, 6, 65, 15 },
    { 134, 6, 48, 15 },
}
for i, group in ipairs(Flight.skinGroups) do
    local step = math.floor(80 / #group.ids)
    skinPages[i] = grid(#group.ids, 1, 84, 24, 112, step - 1, 0, step)
end
for i, site in ipairs(Flight.sites) do
    layouts.map[i] = { site.u - 4, site.v + 11, 24, 22 }
end
local close = { { 14, 107, 180, 15 } }
local dismiss = { 187, 7, 14, 13 }
local function boxes(s)
    if s.mode == "console" and s.point.primary then
        return layouts.primary
    elseif s.mode == "skins" then
        return skinPages[Flight.skins[s.focus].group]
    elseif s.mode == "rooms" and interior.decks[s.level].loft then
        return layouts.loft
    end
    return layouts[s.mode] or close
end

---Return the number of selectable items in `s.mode`.
---@param s HanokState
---@return integer
function view.count(s)
    local mode = s.mode
    return mode == "skins" and #Flight.skins or mode == "survey" and #interior.powerRooms or #boxes(s)
end

---Hit-test screen coordinates `(sx, sy)` against the active Hanok panel layout.
---@param s HanokState
---@param sx number
---@param sy number
---@return integer? id
---@return integer? dy
function view.hit(s, sx, sy)
    local x, y, scale = transform()
    local u, v = (sx - x) / scale, (sy - y) / scale
    local items = boxes(s)
    local group = s.mode == "skins" and Flight.skinGroups[Flight.skins[s.focus].group]
    for id = group and -#Flight.skinGroups or 0, #items do
        local box = id < 0 and skinTabBoxes[-id] or id == 0 and dismiss or items[id]
        local bx, by, bw, bh = unpack(box)
        if u >= bx and u < bx + bw and v >= by and v < by + bh then
            if group and id > 0 then
                return group.ids[id]
            end
            if id > 0 and s.mode == "annexes" then
                return id, v < by + bh / 2 and -1 or 1
            end
            return id
        end
    end
    -- The etched outer edge is also clickable. Give the nearby tent and
    -- campsite first claim on their own markers where the ring overlaps.
    if s.mode == "map" and s.point.primary and s.flight.console > 1 then
        local site = Flight.sites[s.focus]
        if Util.distanceSquared(u, v, site.u + 8, site.v + 22) <= 18 * 18 then
            return s.focus
        end
    end
    if s.mode == "annexes" and u >= 10 and u < 198 and v >= 100 and v < 120 then
        return s.focus
    end
    if s.mode == "survey" and u >= 12 and u < 196 and v >= 24 and v < 105 then
        return u < 104 and -1 or -2
    end
end

local function button(s, id)
    local holo = GTheme.hologram
    local c = holo.colors
    local slot = s.mode == "skins" and Flight.skins[id].slot or id
    local x, y, w, h = unpack(boxes(s)[slot])
    local active = s.focus == id
    local skin = s.pressed == id and holo.slot.pressed or (active and holo.slot.selected or holo.slot.normal)
    love.graphics.setColor(1, 1, 1, 1)
    skin:draw(x, y, w, h)
    return x, y + (s.pressed == id and 1 or 0), w, h, active and c.textFocused or c.text
end

local labels = { "Ignition", "Star map", "Throttle", "Handbrake", "Fast return", "Disguise" }
local sealLabels = { "Awaken", "Star map", "", "Land", "Recall", "Disguise" }
local tips = {
    [7] = "Choose a main console.",
    [6] = "Choose an exterior.",
    demat = "Doors sealed. Entering the vortex.",
    landing = "Materialising. Hold tight.",
}
local function hint(s, element)
    local f, id = s.flight, s.focus
    local message = s.notice or tips[id] or tips[f.phase]
    if message then
        return message
    elseif f.phase == "flight" then
        return f.brake and "Brake set. Landing on arrival."
            or element and "Press Land to set the brake."
            or "Pull the handbrake to land."
    elseif f.phase == "landed" then
        return element and "Touch the palm to awaken." or "Flip the ignition to begin."
    elseif id == 1 then
        return element and "Rest the altar and clear course." or "Switch off and clear course."
    elseif id == 5 then
        return f.previous and ("Plot return to " .. Flight.sites[f.previous].name) or "No previous landing yet."
    elseif not f.target or id == 2 then
        return element and "Turn the star ring to plot a stop." or "Select your destination."
    elseif id == 4 then
        return element and "The seal releases the brake." or "Throttle releases the brake."
    elseif s.point.primary then
        return "{{input:back}} to use the red lever by hand."
    end
    return element and ("Channel " .. element:lower() .. " to depart.") or "Open the throttle to depart."
end

function pages.console(s, c)
    local f = s.flight
    local holo = GTheme.hologram
    label(f:status(), 11, 11, c.textMuted)
    label(Flight.sites[f.target or f.berth].name, 11, 11, c.textFocused, 169, "right")
    love.graphics.setColor(1, 1, 1, 1)
    holo.fillbar.track:draw(10, 19, 188, 5)
    local fillW = math.floor(186 * f:progress())
    if fillW >= 2 then
        love.graphics.setColor(1, 1, 1, 1)
        holo.fillbar.fill:draw(11, 20, fillW, 3)
    elseif fillW == 1 then
        rect(11, 20, 1, 3, c.textMuted)
    end
    local lit = { f.phase ~= "landed", f.target ~= nil, f:inTransit(), f.brake, f.previous ~= nil, true }
    local primary = s.point.primary
    local design = Flight.consoles[f.console]
    local element = primary and design.element
    for i, name in ipairs(element and sealLabels or labels) do
        local x, y, w, _, color = button(s, i)
        if element then
            local turn = (s.focus == i or f:inTransit()) and math.floor(s.hanok.clock * 5) % 4 or 0
            local row = (f.console - 2) * 8 + (lit[i] and 4 or 0) + turn
            image("hanok-seals", seals[row * 6 + i], x + 14, y + 1)
            if i == 3 then
                name = element .. " seal"
            end
        else
            image("hanok-controls", controls[i + (lit[i] and 6 or 0)], x + 14, y + (primary and 1 or 3))
        end
        label(name, x, y + (primary and 25 or 29), color, w)
        rect(x + w - 7, y + 4, 3, 3, lit[i] and c.on or c.edge)
    end
    if primary then
        local x, y, w, _, color = button(s, 7)
        image("hanok-stand", crests[#crests], x + 5, y - 1)
        label("Console design", x + 24, y + 4, color)
        label(design.name, x, y + 4, c.textMuted, w - 16, "right")
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(holo.icons.arrowRight, x + w - 13, y + 2)
    end
    label(hint(s, element), 0, 111, c.gold, W)
    label("{{input:confirm}}  Use     {{input:navigate}}  Move     {{input:back}}  Close", 0, 121, c.textMuted, W)
end

function pages.designs(s, c)
    label("Console design", 11, 11, c.gold)
    label("Flight preview", 10, 11, c.textMuted, 170, "right")
    image("hanok-stand", stand, 9, 22)
    local art = fittings.consoleArt(s.focus)
    local id = fittings.rotorFrame(s.focus, s.hanok.clock)
    image(art.sheet, art.frames[id], 17, 25)
    image(art.sheet, art.grips[#art.grips], 17, 25)
    for i, item in ipairs(Flight.consoles) do
        local x, y, w, _, color = button(s, i)
        image("hanok-stand", crests[i], x + 5, y)
        label(item.name, x + 24, y + 5, color)
        if i == s.flight.console then
            rect(x + w - 8, y + 7, 3, 3, c.on)
        end
    end
    label(Flight.consoles[s.focus].detail, 0, 108, c.text, W)
    label("{{input:confirm}}  Apply     {{input:back}}  Cancel", 0, 120, c.textMuted, W)
end

function pages.map(s, c)
    local altar = s.point.primary and s.flight.console > 1
    local holo = GTheme.hologram
    label("Star map", 11, 11, c.gold)
    label("From " .. Flight.sites[s.flight.berth].name, 10, 11, c.textMuted, 169, "right")
    image("hanok-chart", 8, 22)
    local here, to = Flight.sites[s.flight.berth], Flight.sites[s.focus]
    local d = math.max(1, math.floor(math.sqrt(Util.distanceSquared(here.u, here.v, to.u, to.v)) / 5))
    for i = 1, d - 1 do
        local t = i / d
        local x = math.floor(8 + here.u + (to.u - here.u) * t)
        local y = math.floor(22 + here.v + (to.v - here.v) * t - 9 * math.sin(math.pi * t))
        if not altar or Util.distanceSquared(x, y, 8 + to.u, 22 + to.v) > 18 * 18 then
            rect(x - 1, y - 1, 3, 3, c.ink)
            rect(x, y, 1, 1, c.textFocused)
        end
    end
    for id, site in ipairs(Flight.sites) do
        local u, v = 8 + site.u, 22 + site.v
        local picked = id == s.focus
        local color = picked and c.gold or c.textFocused
        if id == s.flight.berth then
            local y = v + (picked and altar and 17 or 8)
            rect(u - 7, y, 15, 4, c.ink)
            rect(u - 6, y + 1, 13, 2, c.textMuted)
        end
        if picked and altar then
            local turn = math.floor(s.hanok.clock * 8) % 12
            image("hanok-rings", rings[(s.flight.console - 2) * 12 + turn + 1], u - 18, v - 18)
        elseif picked then
            love.graphics.setColor(1, 1, 1, 1)
            holo.reticle:draw(u - 12, v - 11, 24, 22)
        end
        if not (picked and altar) then
            v = v - 9 - (picked and math.floor(1.5 + math.sin(s.hanok.clock * 6) * 1.5) or 0)
            for j = 0, 3 do
                rect(u - 3 + j, v + j, 7 - j * 2, 1, c.ink)
            end
            rect(u - 1, v, 3, 1, color)
            rect(u, v + 1, 1, 1, color)
        end
    end
    label(to.name, 0, 107, c.gold, W)
    if altar then
        -- Read-only ship time and door anchor. Pilots still choose a fixed berth.
        local t = math.floor(s.hanok.clock)
        local clock = ("T %02d:%02d:%02d"):format(math.floor(t / 3600) % 24, math.floor(t / 60) % 60, t % 60)
        label(clock, 10, 107, c.textMuted)
        label(("X%d Y%d"):format(to.x, to.y), 10, 107, c.textMuted, 188, "right")
    end
    local help = here == to and "Current berth" or "{{input:navigate}}  Browse     {{input:confirm}}  Set course"
    if s.flight.phase ~= "powered" then
        help = "{{input:navigate}}  Browse     {{input:confirm}}  Close"
    end
    label(s.notice or help, 0, 120, c.textMuted, W)
end

function pages.skins(s, c)
    local holo = GTheme.hologram
    label("Disguises", 11, 11, c.gold)
    local group = Flight.skins[s.focus].group
    for i, tab in ipairs(Flight.skinGroups) do
        local x, y, w, h = unpack(skinTabBoxes[i])
        local active = i == group
        local tabSkin = active and holo.tab.selected or holo.tab.normal
        love.graphics.setColor(1, 1, 1, 1)
        tabSkin:draw(x, y, w, h)
        label(tab.name, x, y + (s.pressed == -i and 5 or 4), active and c.textFocused or c.text, w)
    end
    local t = s.hanok.clock % 4
    local door = math.max(0, math.min(1, (t - 1.25) / 0.4, (2.95 - t) / 0.4))
    local pose = fittings.shellFrame(s.focus, door, t >= 0.85 and t < 3.25, s.hanok.clock)
    image("hanok-garden", 10, 24)
    image("hanok-disguises", skins[s.focus][pose], 21, 30)
    label(s.focus == s.flight.skin and "In use" or "Preview", 10, 91, c.textMuted, 70)
    for _, i in ipairs(Flight.skinGroups[group].ids) do
        local x, y, w, h, color = button(s, i)
        label(Flight.skins[i].name, x, y + math.floor((h - 6) / 2), color, w)
        if i == s.flight.skin then
            rect(x + w - 8, y + math.floor((h - 3) / 2), 3, 3, c.on)
        end
    end
    label(Flight.skins[s.focus].detail, 0, 108, c.text, W)
    label("{{input:confirm}}  Apply     {{input:navigate}}  Browse     {{input:back}}  Back", 0, 120, c.textMuted, W)
end

local function directory(s, c)
    local rooms = s.mode == "rooms"
    local title = rooms and interior.decks[s.level].name or (s.mode == "lift" and "Lift" or "Deck guide")
    label(title, 11, 11, c.gold)
    for id = 1, #boxes(s) do
        local x, y, w, h, color = button(s, id)
        local text
        if rooms then
            local deck = interior.decks[s.level]
            local room = deck.rooms[id]
            text = room and (room.secret and "Uncharted" or room.name) or (deck.loft .. "   /   Upstairs")
        else
            text = id == 1 and "Main console" or ("%02d %s"):format(id - 1, interior.decks[id - 1].name)
        end
        local _, lines = Fonts.wrap("small", text, w - 6, panelScale())
        for i, part in ipairs(lines) do
            line(part, x, y + math.floor((h - #lines * 8) / 2) + 1 + (i - 1) * 8, color, w)
        end
    end
    local help = s.mode == "lift" and "{{input:confirm}}  Ride lift"
        or (rooms or s.focus == 1) and "{{input:confirm}}  Guide me here"
        or "{{input:confirm}}  View rooms"
    label(help .. "     {{input:back}}  Back", 0, 119, c.textMuted, W)
end

function pages.annexes(s, c)
    label("Annex dial", 11, 11, c.gold)
    label(interior.annexes[s.address].name, 0, 27, c.text, W)
    local digits = ("%02d"):format(s.address)
    for i = 1, 2 do
        local x, y, w, _, color = button(s, i)
        label("+", x, y + 5, color, w)
        label(digits:sub(i, i), x, y + 20, c.gold, w)
        label("-", x, y + 35, color, w)
    end
    label("{{input:navigate}}  Turn dial", 0, 93, c.textMuted, W)
    label(("{{input:confirm}}  Visit annex %02d"):format(s.address), 0, 108, c.gold, W)
    label("{{input:back}}  Back", 0, 120, c.text, W)
end

function pages.info(s, c)
    label(s.point.label, 11, 11, c.gold)
    local _, lines = Fonts.wrap("small", Input.resolvePrompts(s.point.detail), 170, panelScale())
    for i, part in ipairs(lines) do
        line(part, 0, 60 - #lines * 6 + i * 12, c.textFocused, W)
    end
    local x, y, w = button(s, 1)
    label("{{input:confirm}}  Close", x, y + 4, c.textMuted, w)
end

function pages.lock(s, c)
    label("Time seal", 11, 11, c.gold)
    label("Light all three seals", 0, 29, c.text, W)
    for i = 1, 3 do
        local x, y, w = button(s, i)
        local color = s.switches[i] and c.on or c.edge
        rect(x + 11, y + 12, 22, 16, color)
        rect(x + 14, y + 9, 16, 22, color)
        rect(x + 15, y + 12, 10, 2, c.text)
        label(tostring(i), x, y + 17, c.ink, w)
    end
    label("Open the relic store", 0, 96, c.text, W)
    label("{{input:confirm}}  Press     {{input:back}}  Back", 0, 117, c.textMuted, W)
end

function pages.window(s, c)
    local f = s.flight
    local id = fittings.scannerFrame(f, s.hanok.clock)
    label("Spyglass", 11, 11, c.gold)
    love.graphics.setColor(1, 1, 1, 1)
    GTheme.hologram.panelInner:draw(14, 22, 180, 84)
    image("hanok-scanner", fittings.getScannerQuad(id), 16, 24, 0, 4)
    local x, y, w = button(s, 1)
    label(f:status() .. "    " .. Flight.sites[f.target or f.berth].name, x, y + 4, c.textMuted, w)
end

function pages.survey(s, c)
    label(("Watch mirrors    %02d / %02d"):format(s.focus, #interior.powerRooms), 11, 11, c.gold)
    local holo = GTheme.hologram
    love.graphics.setColor(1, 1, 1, 1)
    holo.panelInner:draw(46, 21, 116, 84)
    if s.feed then
        monitor.draw(s.feed, s.hanok)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(holo.icons.arrowLeft, 22, 58)
    love.graphics.draw(holo.icons.arrowRight, 176, 58)
    label(s.feed and s.feed.name or "", 0, 108, c.textFocused, W)
    label("{{input:navigate}}  Scan     {{input:back}}  Back", 0, 120, c.textMuted, W)
end

pages.guide = directory
pages.lift = directory
pages.rooms = directory

local function startPanel()
    local x, y, scale = transform()
    love.graphics.translate(x, y)
    love.graphics.scale(scale, scale)
    return GTheme.hologram.colors
end

---Draw the modal Hanok hologram panel for `s`.
---@param s HanokState
---@return nil
function view.panel(s)
    init()
    Util.safeDraw(function()
        rect(0, 0, View.getWidth(), View.getHeight(), GTheme.hologram.colors.backdrop)
        local c = startPanel()
        local hologram = GTheme.hologram
        love.graphics.setColor(1, 1, 1, 1)
        hologram.panel:draw(0, 0, W, H)
        pages[s.mode](s, c)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(hologram.icons.close, 190, 9)
    end)
end

local function tag(text, x, y, color, align)
    text = Input.resolvePrompts(text)
    local w = math.ceil(Fonts.measureWidth("small", text, panelScale())) + 10
    x = align == "right" and x - w or align == "center" and math.floor(x - w / 2) or x
    love.graphics.setColor(1, 1, 1, 1)
    GTheme.hologram.tag:draw(x, y, w, 13)
    line(text, x + 5, y + 3, color)
end

---Draw the Hanok gameplay HUD banner, room prompt, and guidance hint over `PlayState`.
---@param realm Realm
---@return nil
function view.hud(realm)
    local hanok = realm.hanok
    local player = realm.player
    local area = hanok.area
    local flight = hanok.flight
    local point = hanok:nearby(player)
    if not area and not point then
        return
    end
    Util.safeDraw(function()
        local c = startPanel()
        if not area then
            return tag("{{input:interact}}  " .. point.label, 104, 122, c.gold, "center")
        end

        local bridge = area.level == 0
        local flying = flight:inTransit()
        local prompt = point and "{{input:interact}}  " .. point.label
        if point and point.kind == "info" then
            prompt = "{{input:interact}}  " .. (point.prompt or "Room notes")
        end
        local guide = "{{input:directory}}  Guide"
        if bridge then
            if flying then
                tag(flight:status(), 0, 0, c.textMuted)
                tag(Flight.sites[flight.target].name, W, 0, c.textMuted, "right")
            end
            local brake, beside = hanok:brakePrompt(player, point)
            local pointer = point
                and brake
                and Input.activeDevice ~= "gamepad"
                and fittings.onBrake(point, Lens.getMouseWorldPosition())
            local click = pointer and ("{{input:primary_attack}} to " .. (flight.brake and "release" or "brake"))
            if point and point.kind == "console" then
                prompt = beside and (click or "{{input:interact}}  " .. brake) or "{{input:interact}}  Console"
            end
            if brake and not beside then
                guide = click or "{{input:handbrake}}  " .. brake
            elseif flight.phase == "flight" and not brake then
                guide = flight.brake and "Brake set" or "Brake at desk"
            end
        else
            local location = interior.location(area)
            local status = flying and flight:status() or guide
            local scale = panelScale()
            if
                flying
                and Fonts.measureWidth("small", location, scale) + Fonts.measureWidth("small", status, scale)
                    > W - 22
            then
                status = "In flight"
            end
            tag(location, 0, 0, c.textFocused)
            tag(status, W, 0, c.textMuted, "right")
            guide = flying and (not point or point.kind == "info") and guide
            local north, south = interior.door(area, player)
            if north and not hanok.waypoint then
                tag("N   " .. north, 104, 18, c.textMuted, "center")
                tag("S   " .. south, 104, 108, c.textMuted, "center")
            end
        end
        if guide then
            tag(guide, W, 123, c.textMuted, "right")
        end
        local route = hanok.waypoint and interior.guidance(hanok, player, point)
        if route then
            tag(route, 104, 16, c.gold, "center")
        end
        if flying and point and point.kind == "exit" then
            tag(bridge and "Doors sealed" or "Doors sealed in flight", 0, 123, c.warning)
        elseif prompt then
            tag(prompt, 0, 123, c.gold)
        end
    end)
end

return view
