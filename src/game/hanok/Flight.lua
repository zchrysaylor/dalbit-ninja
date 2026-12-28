---Session state independent of any loaded map, console or menu.
---@class Flight
---@field phase "landed"|"powered"|"demat"|"flight"|"landing"
---@field berth integer Last solid landing site
---@field previous? integer
---@field target? integer
---@field elapsed number Seconds in this phase
---@field brake boolean
---@field lever number Physical travel, from 0 (upright, set) to 1 (down, released)
---@field skin integer
---@field console integer Main console design, shared across map changes
---@field shells table<integer, boolean>
local Flight = {}
Flight.__index = Flight

-- Door anchors are the bottom centre of the shell. Chart positions are pixels
-- in astral-map.png. The order also selects the matching scanner panorama.
Flight.sites = {
    { name = "Moon Camp", map = "map-start", x = 136, y = 116, u = 25, v = 35 },
    { name = "Camp Tent", map = "map-tent", x = 138, y = 134, u = 53, v = 47 },
    { name = "Snow Shrine", map = "map-shrine", x = 120, y = 144, u = 117, v = 24 },
    { name = "Petal Isle", map = "map-isle", x = 168, y = 144, u = 162, v = 59 },
}

-- A skin's ID is its row on both the full-size and miniature sheets.
Flight.skins = {
    { name = "Stunt Log", detail = "A perfect body double. Mostly bark." },
    { name = "Rice Spy", detail = "Undercover in a seaweed mask." },
    { name = "Ramen Ronin", detail = "Never leaves a noodle behind." },
    { name = "Toad Sensei", detail = "A master of sitting very still." },
    { name = "Silent Steep", detail = "The whistle took a vow of silence." },
    { name = "Roadside Shrine", detail = "Moss, red rope and a blue lantern." },
    { name = "Tea Hut", detail = "A stone lamp under thatched eaves." },
    { name = "Bell Pavilion", detail = "The old bell lifts as you approach." },
    { name = "Castle Gate", detail = "Twin doors beneath a gold crescent." },
    { name = "Hilltop Onsen", detail = "Step through the indigo curtains." },
    { name = "Giwa Hanok", detail = "Paper doors beneath dark roof tiles." },
}

---@class SkinGroup
---@field name string Display tab title.
---@field ids integer[] Ordered disguise IDs belonging to this tab.

-- The selector tabs (left to right) and display hall shelves share this order independent of the sheets.
local GIWA_HANOK = 11
---@type SkinGroup[]
Flight.skinGroups = {
    { name = "Traditional", ids = { GIWA_HANOK, 6, 7, 8, 9, 10 } },
    { name = "Playful", ids = { 1, 2, 3, 4, 5 } },
}
for group, spec in ipairs(Flight.skinGroups) do
    for slot, id in ipairs(spec.ids) do
        Flight.skins[id].group = group
        Flight.skins[id].slot = slot
    end
end

Flight.consoles = {
    { name = "Original", detail = "Brass levers and a glass time rotor." },
    { name = "Moon Tide", element = "Water", detail = "Twin scrolls ride the rising tide." },
    { name = "Foxfire Gate", element = "Fire", detail = "Fox spirits light the shrine gate." },
    { name = "Jade Lotus", element = "Wood", detail = "A jade spindle turns among petals." },
    { name = "Honcheonui", element = "Wind", detail = "Wind turns the rings of the heavens." },
}

local DEPART, TRAVEL, ARRIVE = 0.85, 3.2, 1.1
local THROW = 0.32
local HONCHEONUI = 5

---Create a new `Flight` session landed at Moon Camp with default disguise and console design.
---@return Flight
function Flight.new()
    local flight = setmetatable({
        phase = "landed",
        berth = 1,
        elapsed = 0,
        brake = true,
        lever = 0,
        shells = {},
        skin = GIWA_HANOK,
        console = HONCHEONUI,
    }, Flight)
    flight.shells[flight.skin] = true
    return flight
end

---@class SaveHanok
---@field berth number 1-based berth site index
---@field skin number 1-based exterior shell skin index
---@field console number 1-based bridge console design index

---Return the parts of this session kept in a save file.
---@return SaveHanok
function Flight:snapshot()
    return { berth = self.berth, skin = self.skin, console = self.console }
end

---Apply a snapshot to a landed ship. Missing or unknown values keep their current setting.
---Call before loading a map so the ship appears at the restored berth.
---@param saved { berth: number?, skin: number?, console: number? }
---@return nil
function Flight:restore(saved)
    if Flight.sites[saved.berth] then
        self.berth = saved.berth
    end
    if Flight.skins[saved.skin] then
        self.skin = saved.skin
        self.shells[saved.skin] = true
    end
    self:setConsole(saved.console)
end

---Select the active primary console design.
---@param design integer
---@return nil
function Flight:setConsole(design)
    if Flight.consoles[design] then
        self.console = design
    end
end

---Return whether the Hanok is currently departing, in flight, or landing.
---@return boolean
function Flight:inTransit()
    return self.phase == "demat" or self.phase == "flight" or self.phase == "landing"
end

---Toggle console power while landed; clears any plotted course.
---@return boolean changed
function Flight:power()
    if self:inTransit() then
        return false
    end
    self.phase = self.phase == "landed" and "powered" or "landed"
    self.target = nil
    self.elapsed = 0
    return true
end

---Plot a destination `site` index while powered.
---@param site? integer
---@return boolean plotted
function Flight:plot(site)
    if self.phase ~= "powered" or not Flight.sites[site] or site == self.berth then
        return false
    end
    self.target = site
    return true
end

---Return the currently available handbrake action label, or nil when locked.
---@return string?
function Flight:brakeAction()
    if self.phase == "powered" and self.target then
        return "Release brake"
    elseif self.phase == "flight" and not self.brake then
        return "Pull brake"
    end
    return nil
end

---Throw the handbrake (`release = true` launches; `false` engages landing).
---@param release boolean
---@return boolean moved
function Flight:moveBrake(release)
    if release ~= self.brake or not self:brakeAction() then
        return false
    end
    self.brake = not release
    if release then
        self.phase = "demat"
        self.elapsed = 0
    end
    return true
end

---Return normalized flight progress in [0, 1].
---@return number
function Flight:progress()
    return self.phase == "flight" and math.min(1, self.elapsed / TRAVEL) or self.phase == "landing" and 1 or 0
end

---Return normalized landing progress in [0, 1].
---@return number
function Flight:landingProgress()
    return self.phase == "landing" and self.elapsed / ARRIVE or 0
end

---Advance lever travel and flight phases. Without setting the brake the ship waits in orbit
---indefinitely; the previous berth stays active until landing finishes.
---@param dt number
---@return nil
function Flight:update(dt)
    local travel = self.brake and -dt or dt
    self.lever = math.max(0, math.min(1, self.lever + travel / THROW))
    self.elapsed = self.elapsed + dt
    if self.phase == "demat" and self.elapsed >= DEPART then
        self.phase = "flight"
        self.elapsed = self.elapsed - DEPART
    end
    if self.phase == "flight" and self.elapsed >= TRAVEL then
        if not self.brake then
            self.elapsed = TRAVEL
            return
        end
        self.phase = "landing"
        self.elapsed = self.elapsed - TRAVEL
    end
    if self.phase == "landing" and self.elapsed >= ARRIVE then
        self.previous = self.berth
        self.berth = assert(self.target)
        self.target = nil
        self.phase = "landed"
        self.elapsed = 0
    end
end

local statusLabels = { landed = "Landed", powered = "Powered", demat = "Departing", landing = "Landing" }

---Return a human-readable flight phase status string.
---@return string
function Flight:status()
    if self.phase ~= "flight" then
        return statusLabels[self.phase]
    end
    local progress = self:progress()
    return progress == 1 and "In orbit" or ("In flight %d%%"):format(math.floor(progress * 100))
end

---Return the recommended default console control slot for the current flight phase.
---@return integer
function Flight:nextControl()
    if self:inTransit() then
        return 4
    end
    return self.phase == "landed" and 1 or self.target and 3 or 2
end

return Flight
