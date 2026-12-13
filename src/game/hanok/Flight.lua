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
-- Each group occupies one page in the selector and one shelf in the hall.
Flight.SKINS_PER_GROUP = 5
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
}
Flight.consoles = {
    { name = "Original", detail = "Brass levers and a glass time rotor." },
    { name = "Moon Tide", element = "Water", detail = "Twin scrolls ride the rising tide." },
    { name = "Foxfire Gate", element = "Fire", detail = "Fox spirits light the shrine gate." },
    { name = "Jade Lotus", element = "Wood", detail = "A jade spindle turns among petals." },
    { name = "Shogun's Desk", element = "Wind", detail = "Wind stirs the lantern and scrolls." },
}

local DEPART, TRAVEL, ARRIVE = 0.85, 3.2, 1.1
local THROW = 0.32
local ROADSIDE_SHRINE, SHOGUN_DESK = 6, 5

---@return Flight
function Flight.new()
    local f = setmetatable({ phase = "landed", berth = 1, elapsed = 0, brake = true, lever = 0, shells = {} }, Flight)
    f.skin, f.console = ROADSIDE_SHRINE, SHOGUN_DESK
    f.shells[f.skin] = true
    return f
end

function Flight:inTransit()
    return self.phase == "demat" or self.phase == "flight" or self.phase == "landing"
end

function Flight:power()
    if self:inTransit() then
        return false
    end
    self.phase = self.phase == "landed" and "powered" or "landed"
    self.target, self.elapsed = nil, 0
    return true
end

function Flight:plot(site)
    if self.phase ~= "powered" or not Flight.sites[site] or site == self.berth then
        return false
    end
    self.target = site
    return true
end

-- The physical handle and the control panel have the same interlock.
function Flight:brakeAction()
    if self.phase == "powered" and self.target then
        return "Release brake"
    elseif self.phase == "flight" and not self.brake then
        return "Pull brake"
    end
end

function Flight:moveBrake(release)
    if release ~= self.brake or not self:brakeAction() then
        return false
    end
    self.brake = not release
    if release then
        self.phase, self.elapsed = "demat", 0
    end
    return true
end

function Flight:progress()
    return self.phase == "flight" and math.min(1, self.elapsed / TRAVEL) or self.phase == "landing" and 1 or 0
end

function Flight:landingProgress()
    return self.phase == "landing" and self.elapsed / ARRIVE or 0
end

---The brake can be set early. Without it the ship waits in orbit indefinitely.
---Keep the old berth until the arrival animation finishes.
function Flight:update(dt)
    local travel = self.brake and -dt or dt
    self.lever = math.max(0, math.min(1, self.lever + travel / THROW))
    self.elapsed = self.elapsed + dt
    if self.phase == "demat" and self.elapsed >= DEPART then
        self.phase, self.elapsed = "flight", self.elapsed - DEPART
    end
    if self.phase == "flight" and self.elapsed >= TRAVEL then
        if not self.brake then
            self.elapsed = TRAVEL
            return
        end
        self.phase, self.elapsed = "landing", self.elapsed - TRAVEL
    end
    if self.phase == "landing" and self.elapsed >= ARRIVE then
        self.previous, self.berth, self.target = self.berth, assert(self.target), nil
        self.phase, self.elapsed = "landed", 0
    end
end

local status = { landed = "Landed", powered = "Powered", demat = "Departing", landing = "Landing" }
function Flight:status()
    if self.phase ~= "flight" then
        return status[self.phase]
    end
    local progress = self:progress()
    return progress == 1 and "In orbit" or ("In flight %d%%"):format(math.floor(progress * 100))
end

function Flight:nextControl()
    if self:inTransit() then
        return 4
    end
    return self.phase == "landed" and 1 or self.target and 3 or 2
end

return Flight
