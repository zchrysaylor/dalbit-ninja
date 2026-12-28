local Flight = require("src.game.hanok.Flight")
local fittings = require("src.game.hanok.fittings")
local interior = require("src.game.hanok.interior")
local overlays = require("src.game.hanok.overlays")
local hanokView = require("src.ui.views.hanokView")

local sound = Audio.bank("audio/hanok/", ".flac")
local CLICK_SOUND = "audio/ui/click.flac"
local FADE_EXIT = 0.3
local FADE_INTERIOR = 0.18

---@alias HanokMode "console"|"map"|"skins"|"designs"|"guide"|"rooms"|"lift"|"annexes"|"lock"|"survey"|"info"|"window"

---@class HanokDestination
---@field kind? string Interaction or passage kind (`"link"`, `"exit"`, `"loft"`, `"shaft"`, `"trail"`, `"board"`, etc.)
---@field level? integer Target Hanok level index
---@field room? integer Target room bay index
---@field address? integer Target annex address
---@field via? string Named arrival anchor key on the destination map
---@field ladder? string Tower ladder side (`"west"` or `"east"`)

---@class HanokPoint : HanokDestination
---@field label? string Display prompt or destination label
---@field detail? string Description text shown in info panels
---@field prompt? string Prompt override for info points
---@field x number World X anchor
---@field y number World Y anchor
---@field rx? number Interaction half-width in pixels
---@field ry? number Interaction half-height in pixels
---@field walk? string Auto-walk direction (`"up"` or `"down"`)
---@field marker? boolean Whether to draw a floor marker
---@field primary? boolean True on the main bridge flight console
---@field dx? number Arrival offset X from prop anchor
---@field dy? number Arrival offset Y from prop anchor

---@class HanokStation
---@field kind string Station kind (`"console"` or `"scanner"`)
---@field x number World X position
---@field y number World Y position
---@field row? integer Sheet row for console/relay art
---@field ry? number Interaction half-height override
---@field primary? boolean True on the main bridge flight console
---@field husk? Husk Spawned station Husk instance
---@field label? string Interaction prompt label when acting as a point
---@field rx? number Interaction half-width when acting as a point
---@field design? integer Active console design index
---@field pose? integer Active handbrake grip pose index

---@class HanokArea
---@field level integer Deck/level index
---@field room? integer Active room bay index
---@field address? integer Annex address number
---@field title? string Display title for annexes and lofts
---@field origin? integer[] Original `{ level, room }` route home from an annex
---@field home? integer Home level for lofts and annexes
---@field loft? boolean True for upper spiral-stair loft rooms
---@field grounds? boolean True for outdoor grounds area
---@field shaft? boolean True for central sky pagoda shaft
---@field library? boolean True for wrapping library room
---@field landing? integer Active pagoda shaft landing level
---@field stair? HanokPoint Spiral stair point for loft routing
---@field pads? { x: number, y: number }[] Display pad coordinates in the shell hall
---@field points HanokPoint[] Interactive points and doorway links
---@field stations HanokStation[] Instrument station specs
---@field effects WeatherArea[] Ambient indoor weather patches
---@field arrivals table<string, { x: number, y: number }> Named arrival coordinates

---Coordinates the flying Hanok's persistent `Flight` session with its active exterior
---shell or generated interior area, handling fittings, doorways, wayfinding, and SFX.
---@class Hanok
---@field flight Flight Persistent ship flight state
---@field area? HanokArea The current generated interior, absent outdoors
---@field exterior? Husk Spawned outdoor disguise shell
---@field stations HanokStation[] Active interior console and scanner stations
---@field clock number Shared animation clock in seconds (keeps ticking while panels are open)
---@field door number Exterior door open fraction from 0 (closed) to 1 (open)
---@field waypoint? { level: integer, room?: integer, loft?: boolean } Active interior navigation target
---@field boarding? HanokDestination Last set of doors used to leave the hanok
---@field crossed? boolean Wait for a held walk direction to release after using a doorway
---@field snacks? integer Number of wafers dispensed at the snack stall
local Hanok = {}
Hanok.__index = Hanok

---Play a diegetic Hanok sound effect from `audio/hanok/`.
---@param name string Sound filename without extension
---@param opts? AudioPlayOpts Optional playback options (bus, volume, pitch, etc.)
---@return AudioVoice? voice
function Hanok.playSound(name, opts)
    return sound(name, opts)
end

---Create a new `Hanok` controller anchored to a fresh `Flight` session.
---@return Hanok
function Hanok.new()
    return setmetatable({ flight = Flight.new(), clock = 0, stations = {}, door = 0 }, Hanok)
end

---Return the ship state kept in a save file.
---@return SaveHanok
function Hanok:snapshot()
    return self.flight:snapshot()
end

---Apply saved ship state, ignoring unknown values. Call before loading a map.
---@param saved { berth: number?, skin: number?, console: number? }
---@return nil
function Hanok:restore(saved)
    self.flight:restore(saved)
end

---Return whether the player is currently inside a generated Hanok interior.
---@return boolean
function Hanok:isInterior()
    return self.area ~= nil
end

---Return optional camera focus coordinates for the active Hanok room, or nil outdoors.
---@param player Player
---@return number? focusX
---@return number? focusY
function Hanok:getCameraFocus(player)
    return interior.focus(self.area, player)
end

---Draw interior weather patches, exit seals, glints, markers, and guidance lights.
---@param player Player
---@return nil
function Hanok:drawOverlays(player)
    overlays.draw(self, player)
end

---Draw the Hanok contextual HUD banner and interaction prompt when applicable.
---@param realm Realm
---@return nil
function Hanok:drawHud(realm)
    hanokView.hud(realm)
end

---Clear transient room references when unloading or switching maps.
---@return nil
function Hanok:detach()
    self.area = nil
    self.exterior = nil
    self.stations = {}
    self.door = 0
    self.crossed = nil
end

---Animated fittings share one clock, including while a console is open.
---@return nil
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
    realm:addHusk(husk)
    return husk
end

---Install a newly chosen exterior disguise and place its miniature in the shell hall.
---@param realm Realm
---@param index integer
---@return nil
function Hanok:disguise(realm, index)
    local flight = self.flight
    local pads = self.area.pads
    flight.skin = index
    if pads and not flight.shells[index] then
        add(realm, fittings.model(index), pads[index])
    end
    flight.shells[index] = true
end

---Add transient objects after the authored spawns and before the nav graph
---is built. Repeating this on an editor refresh keeps a single solid shell.
---@param realm Realm
---@return nil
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
    self.stations = fittings.install({ physics = realm.physics }, area, nil, self.area.points)
    for _, station in ipairs(self.stations) do
        realm:addHusk(station.husk)
    end
    self:sync()
end

---Transition through a Hanok doorway or exterior exit with a fade.
---Boarding from a map with unsaved editor edits prompts first.
---@param realm Realm
---@param destination HanokDestination
---@return nil
function Hanok:go(realm, destination)
    local outside = destination.kind == "exit"
    if Transition.isActive or outside and self.flight:inTransit() then
        return
    end
    -- Cancelling the prompt leaves the player in the doorway, so wait for the walk key to release.
    self.crossed = true
    UnsavedMapState.guard(realm, function()
        self:cross(realm, destination, outside)
    end)
end

---Fade to `destination` and place the player there.
---@param realm Realm
---@param destination HanokDestination
---@param outside boolean Whether the destination is the landing site outdoors.
---@return nil
function Hanok:cross(realm, destination, outside)
    if outside then
        local area = self.area
        self.waypoint = nil
        self.boarding = area.room and { level = area.level, room = area.room, via = "outside" } or nil
    end
    sound(destination.kind == "loft" and "upstairs" or destination.via == "spiral" and "downstairs" or "latch")
    Transition.fade(outside and FADE_EXIT or FADE_INTERIOR, function()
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

---Return the closest Hanok interaction point in reach of `player`, or nil.
---Uses the same footprint for both the HUD prompt and the action.
---@param player Player
---@return HanokPoint?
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

---Throw the handbrake lever if the flight interlock allows it and play audio feedback.
---@param release boolean
---@return boolean moved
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

---Return the available brake prompt and whether `player` stands at the right-hand grip edge.
---@param player Player
---@param point? HanokPoint
---@return string? action
---@return boolean? besideGrip
function Hanok:brakePrompt(player, point)
    if not point or not point.primary then
        return
    end
    local action = self.flight:brakeAction()
    local dx = player.x - point.x
    return action, action and dx >= 10 and dx <= 36 and player.y >= point.y + 11
end

---Operate the primary console's handbrake via hotkey or direct mouse click `(x, y)`.
---@param player Player
---@param x? number
---@param y? number
---@return boolean used
function Hanok:useLever(player, x, y)
    local point = self:nearby(player)
    if not point or not point.primary or (x and y and not fittings.onBrake(point, x, y)) then
        return false
    end
    self:throwBrake(self.flight.brake)
    return true
end

---Handle Hanok-specific gameplay inputs (interact, handbrake, directory, or lever click).
---@param realm Realm
---@param action InputAction
---@param phase InputPhase
---@return boolean handled
function Hanok:handleInput(realm, action, phase)
    if phase == Input.PHASE.RELEASED then
        return false
    end

    local player = realm.player
    if action == Input.ACTION.INTERACT then
        return self:interact(realm)
    elseif action == Input.ACTION.HANDBRAKE then
        self:useLever(player)
        return true
    elseif action == Input.ACTION.DIRECTORY and self.area then
        GStateStack:push(HanokState.new(realm, "guide"))
        return true
    elseif action == Input.ACTION.PRIMARY_ATTACK and Input.activeDevice ~= "gamepad" then
        -- A gamepad attack has no cursor, so a parked pointer must not work the lever.
        return self:useLever(player, Lens.getMouseWorldPosition())
    end
    return false
end

local recipes = { "hot guksu", "honey yakgwa", "yuja tea", "pine-scented songpyeon", "steamed rice" }
local passages = { link = true, shaft = true, trail = true, loft = true, exit = true }

---Context-sensitive notes use the same panel as room descriptions, which resolves prompt tokens.
local function notes(hanok, kind)
    local f = hanok.flight
    if kind == "food" then
        hanok.snacks = (hanok.snacks or 0) + 1
        local flavour = recipes[(hanok.snacks - 1) % #recipes + 1]
        Audio.play(CLICK_SOUND, { bus = "sfx" })
        return "Snack stall", "A paper plate slides out. One white wafer, tasting exactly like " .. flavour .. "."
    elseif kind == "manual" then
        local element = Flight.consoles[f.console].element
        local start = element and "Awaken the altar." or "Turn on the ignition."
        local launch = element and element:lower() .. " seal" or "throttle"
        local card =
            "%s Plot a stop on the star map. Press {{input:back}}, then {{input:handbrake}} by the desk to depart. Press {{input:handbrake}} in flight to land. The %s can also launch you."
        return "Pilot card", card:format(start, launch)
    elseif kind == "status" then
        local brake = f.brake and "Brake set" or "Brake free"
        local doors = f:inTransit() and "Doors sealed" or "Doors ready"
        local site = Flight.sites[f.target or f.berth].name
        return "Reality check", ("A14D  %s.  QR18  %s.  K17  %s.  L05  %s."):format(f:status(), site, brake, doors)
    end
end

---Activate the nearby Hanok interaction point (passage, console, lever, bell, or note).
---@param realm Realm
---@param point? HanokPoint
---@return boolean interacted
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

---Advance the Hanok flight clock, audio cues, and animated fittings.
---@param dt number
---@return nil
function Hanok:advance(dt)
    local flight = self.flight
    local period = fittings.ROTOR_PERIOD
    local phase = flight.phase
    local last = self.clock
    self.clock = last + dt
    flight:update(dt)
    if phase ~= flight.phase then
        sound(flight.phase == "landed" and "land" or "latch")
    end
    if flight.phase == "flight" and math.floor(last / period) ~= math.floor(self.clock / period) then
        sound("rotor")
    end
    self:sync()
end

---Advance interior/exterior state, doorway auto-walk, and indoor player float offset.
---@param realm Realm
---@param dt number
---@return nil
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
        player.drawOffsetY = interior.float(self.area, player, self.clock)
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
