local Flight = require("src.game.hanok.Flight")
local fittings = require("src.vessel.husk.scantlings.hanok")
local interior = require("src.game.hanok.interior")

local sound = Audio.bank("audio/hanok/", ".flac")

---@class Hanok
---@field flight Flight
---@field area? table The current generated interior, absent outdoors
---@field exterior? Husk
---@field stations table[]
---@field clock number
---@field door number
---@field waypoint? table
---@field boarding? table Last set of doors used to leave the hanok
---@field crossed? boolean Wait for a held walk direction to release after passing through a doorway
---@field snacks? integer
local Hanok = {}
Hanok.__index = Hanok

---@return Hanok
function Hanok.new()
    return setmetatable({ flight = Flight.new(), clock = 0, stations = {}, door = 0 }, Hanok)
end

function Hanok:detach()
    self.area, self.exterior, self.stations = nil, nil, {}
    self.door, self.crossed = 0, nil
end

---Animated fittings share one clock, including while a console is open.
function Hanok:sync()
    if self.exterior then
        local frame = fittings.shellFrame(self.flight.skin, self.door, self.flight.phase == "powered", self.clock)
        self.exterior.animations.current:gotoFrame(frame)
        return
    end
    fittings.sync(self.stations, self.flight, self.clock)
end

local function add(realm, scantling, point)
    local husk = scantling.spawn({ physics = realm.physics }, point)
    table.insert(realm.husks, husk)
    return husk
end

---The storage relay is on the same continuous deck as the shell gallery.
---Install a new display immediately. Visited shapes never need a second copy.
---@param realm Realm
---@param index integer
function Hanok:disguise(realm, index)
    local f, pads = self.flight, self.area.pads
    f.skin = index
    if pads and not f.shells[index] then
        add(realm, fittings.model(index), pads[index])
        realm.navGraph:bind(realm.mapQuery, realm.husks)
    end
    f.shells[index] = true
end

---Add transient objects after the authored spawns and before the nav graph
---is built. Repeating this on an editor refresh keeps a single solid shell.
---@param realm Realm
function Hanok:populate(realm)
    self:detach()
    local map = realm.mapData
    local site = Flight.sites[self.flight.berth]
    local area = map.properties.hanok
    if not area then
        if map.name == site.map and not self.flight:inTransit() then
            self.exterior = add(realm, fittings.exterior(self.flight.skin), site)
            self:sync()
        end
        return
    end
    -- Console hit areas and the pilot's current room are runtime state.
    self.area = Util.shallowCopy(area)
    self.area.points = Util.shallowCopy(area.points)
    for index, pad in ipairs(area.pads or {}) do
        if self.flight.shells[index] then
            add(realm, fittings.model(index), pad)
        end
    end
    self.stations = fittings.install({ physics = realm.physics }, area, realm.husks, self.area.points)
    self:sync()
end

---@param realm Realm
function Hanok:go(realm, destination)
    local outside = destination.kind == "exit"
    if Transition.isActive or outside and self.flight:inTransit() then
        return
    end
    if outside then
        local a = self.area
        self.waypoint = nil
        self.boarding = a.room and { level = a.level, room = a.room, via = "outside" } or nil
    end
    sound(destination.kind == "loft" and "upstairs" or destination.via == "spiral" and "downstairs" or "latch")
    Transition.fade(outside and 0.3 or 0.18, function()
        if outside then
            local site = Flight.sites[self.flight.berth]
            realm:loadMap(site.map, site.x, site.y + 16)
            self.door = 1
            self:sync()
        else
            realm:enterMap(interior.arrive(self.area, destination))
        end
        local _, dy = Input.getDirection()
        self.crossed = dy < 0 or (not outside and dy > 0)
    end)
end

---Use the same footprint for the prompt and the action, even when approaching
---a wide console from the side. Never board through the rear wall.
---@param player Player
function Hanok:nearby(player)
    if player.isAirborne or player.elevation ~= 0 then
        return
    end
    if self.exterior then
        local site = Flight.sites[self.flight.berth]
        local dx, dy = math.abs(player.x - site.x), player.y - site.y
        if dx <= 14 and dy >= -5 and dy <= 22 then
            return { kind = "board", label = "Enter Hanok", x = site.x, y = site.y, walk = "up" }
        end
    elseif self.area then
        local hit, best = nil, math.huge
        for _, p in ipairs(self.area.points) do
            local dx, dy = math.abs(player.x - p.x), math.abs(player.y - p.y)
            if dx <= (p.rx or 16) and dy <= (p.ry or 18) then
                local notes = p.kind == "info" and not p.prompt
                local score = dx * dx + dy * dy + (notes and 10000 or 0)
                if score < best then
                    best, hit = score, p
                end
            end
        end
        return hit
    end
end

function Hanok:throwBrake(release)
    if not self.flight:moveBrake(release) then
        return false
    end
    if release then
        sound("launch")
    end
    sound("brake")
    return true
end

---The grip can be operated from the main console. Standing directly at
---its right edge also makes it the normal E interaction while it can move.
function Hanok:brakePrompt(player, point)
    if not point or not point.primary then
        return
    end
    local action = self.flight:brakeAction()
    local dx = player.x - point.x
    return action, action and dx >= 10 and dx <= 36 and player.y >= point.y + 11
end

function Hanok:useLever(player, x, y)
    local point = self:nearby(player)
    if not point or not point.primary or (x and not fittings.onBrake(point, x, y)) then
        return false
    end
    self:throwBrake(self.flight.brake)
    return true
end

local recipes = { "miso ramen", "pickled plum", "peach tea", "fresh mochi", "steamed rice" }
local passages = { link = true, shaft = true, trail = true, loft = true, exit = true }

-- Context-sensitive notes use the same panel as room descriptions.
local function notes(hanok, kind)
    local f = hanok.flight
    if kind == "food" then
        hanok.snacks = (hanok.snacks or 0) + 1
        local flavour = recipes[(hanok.snacks - 1) % #recipes + 1]
        sound("click")
        return "Snack stall", "A paper plate slides out. One white wafer, tasting exactly like " .. flavour .. "."
    elseif kind == "manual" then
        local element = Flight.consoles[f.console].element
        local start = element and "Awaken the altar." or "Turn on the ignition."
        local launch = element and element:lower() .. " seal" or "throttle"
        local card =
            "%s Plot a stop on the star map. Press Esc, then B by the desk to depart. Press B in flight to land. The %s can also launch you."
        return "Pilot card", card:format(start, launch)
    elseif kind == "status" then
        local brake = f.brake and "Brake set" or "Brake free"
        local doors = f:inTransit() and "Doors sealed" or "Doors ready"
        local site = Flight.sites[f.target or f.berth].name
        return "Reality check", ("A14D  %s.  QR18  %s.  K17  %s.  L05  %s."):format(f:status(), site, brake, doors)
    end
end

---@param realm Realm
function Hanok:interact(realm, point)
    local p = point or self:nearby(realm.player)
    if not p then
        return false
    end
    local _, beside = self:brakePrompt(realm.player, p)
    if beside then
        self:throwBrake(self.flight.brake)
    elseif p.kind == "board" then
        self:go(realm, self.boarding or { level = 0 })
    elseif passages[p.kind] then
        self:go(realm, p)
    elseif p.kind == "bell" then
        sound("bell")
    else
        local label, detail = notes(self, p.kind)
        if label then
            p = { kind = "info", label = label, detail = detail }
        end
        GStateStack:push(HanokState.new(realm, p.kind, p))
    end
    return true
end

function Hanok:advance(dt)
    local f, period = self.flight, fittings.ROTOR_PERIOD
    local phase, last = f.phase, self.clock
    self.clock = last + dt
    f:update(dt)
    if phase ~= f.phase then
        sound(f.phase == "landed" and "land" or "latch")
    end
    if f.phase == "flight" and math.floor(last / period) ~= math.floor(self.clock / period) then
        sound("rotor")
    end
    self:sync()
end

---@param realm Realm
function Hanok:update(realm, dt)
    if Transition.isActive then
        return
    end
    local player = realm.player
    if self.exterior then
        self.clock = self.clock + dt
    end
    if self.area then
        self:advance(dt)
        interior.update(self, realm)
    elseif self.exterior then
        local site = Flight.sites[self.flight.berth]
        local close = math.abs(player.x - site.x) < 16 and player.y >= site.y - 4 and player.y <= site.y + 29
        self.door = math.min(1, math.max(0, self.door + (close and 1 or -1) * dt * 5))
        self:sync()
    else
        return
    end
    local _, dy = Input.getDirection()
    if dy == 0 then
        self.crossed = nil
    elseif not self.crossed then
        local p = self:nearby(player)
        if not p or not p.walk or math.abs(player.x - p.x) > (p.kind == "board" and 6 or 12) then
            return
        end
        local up = p.walk == "up" and dy < 0 and player.y <= p.y + 5
        if up or p.walk == "down" and dy > 0 and player.y >= p.y - 6 then
            self:interact(realm, p)
        end
    end
end

return Hanok
