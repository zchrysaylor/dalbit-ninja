local BaseState = require("src.state.BaseState")
local Flight = require("src.game.hanok.Flight")
local interior = require("src.game.hanok.interior")
local view = require("src.ui.views.hanokView")

local sound = Audio.bank("audio/hanok/", ".flac")

---The player stays where they were standing. Instruments and flight time keep
---running here because the play state beneath this panel no longer updates.
---@class HanokState : BaseState
---@field realm Realm
---@field hanok Hanok
---@field flight Flight
---@field mode string
---@field focus integer
---@field column? integer Column to return to from the full-width design button
---@field point? table
---@field mouseX number
---@field mouseY number
---@field pressed? integer
---@field notice? string
---@field level integer
---@field address integer
---@field switches boolean[]
---@field feed? table
local HanokState = {}
HanokState.__index = HanokState
setmetatable(HanokState, { __index = BaseState })
HanokState.STATE_NAME = "hanok"

local A = Input.ACTION
local function wrap(n, max)
    return (n - 1) % max + 1
end

function HanokState:open(mode, focus)
    self.mode, self.focus = mode, focus or 1
    self.notice, self.pressed = nil, nil
end

local parentButton = { map = 2, skins = 6, designs = 7 }
function HanokState:back(focus)
    local id = parentButton[self.mode]
    if id and self.point.kind == "console" then
        self:open("console", focus or id)
    elseif self.mode == "rooms" then
        self:open("guide", self.level + 1)
    else
        GStateStack:pop()
    end
end

function HanokState:control()
    local flight, id = self.flight, self.focus
    self.notice = nil
    if id == 7 and self.point.primary then
        self:open("designs", flight.console)
    elseif id == 6 then
        self:open("skins", flight.skin)
    elseif id == 4 or id == 3 and flight.phase == "powered" then
        if self.hanok:throwBrake(id == 3) then
            self.focus = 4
            if self.point.primary then
                self:back()
            end
        elseif id == 3 then
            self.notice = "Choose a stop on the map first."
        else
            self.notice = flight.phase == "demat" and "Wait for the vortex." or "The brake is set."
        end
    elseif flight:inTransit() then
        self.notice = "Course locked until landing."
    elseif id == 1 then
        flight:power()
        self.focus = flight:nextControl()
        sound("click")
    elseif flight.phase == "landed" then
        self.notice = self.point.primary and flight.console > 1 and "Awaken the altar first."
            or "Flip the ignition first."
    elseif id == 2 then
        self:open("map", flight.target or wrap(flight.berth + 1, #Flight.sites))
    elseif flight:plot(flight.previous) then
        sound("click")
        self.focus = 3
    else
        self.notice = "No previous landing yet."
    end
    self.hanok:sync()
end

function HanokState:select()
    local mode, id, flight = self.mode, self.focus, self.flight
    if mode == "console" then
        return self:control()
    elseif mode == "survey" then
        return self:move(1, 0)
    elseif mode == "guide" and id > 1 then
        self.level = id - 1
        local area = self.hanok.area
        return self:open("rooms", self.level == area.level and area.room or 1)
    elseif mode == "rooms" then
        local loft = id > #interior.decks[self.level].rooms
        self.hanok.waypoint = { level = self.level, room = loft and 1 or id, loft = loft }
        return GStateStack:pop()
    elseif mode == "guide" then
        self.hanok.waypoint = { level = 0 }
    elseif mode == "map" and flight.phase == "powered" then
        if not flight:plot(id) then
            self.notice = "Already here. Choose another stop."
            return
        end
        sound("click")
        return self:back(3)
    elseif mode == "designs" or mode == "skins" then
        if mode == "skins" then
            self.hanok:disguise(self.realm, id)
        else
            flight.console = id
            self.hanok:sync()
        end
        sound("click")
        return self:back(flight:nextControl())
    elseif mode == "lock" then
        self.switches[id] = true
        sound("click")
        for step = 1, 2 do
            local nextId = wrap(id + step, 3)
            if not self.switches[nextId] then
                self.focus = nextId
                return
            end
        end
        self.address = #interior.annexes
    end

    self:back()
    if mode == "lift" then
        self.hanok:go(self.realm, { level = id - 1, via = "lift" })
    elseif mode == "annexes" or mode == "lock" then
        local via = self.hanok.area.address and "selector" or "annex"
        self.hanok:go(self.realm, { level = interior.ANNEX_LEVEL, address = self.address, via = via })
    end
end

function HanokState:move(dx, dy)
    local mode, id, count = self.mode, self.focus, view.count(self)
    self.notice = nil
    if mode == "annexes" then
        self.focus = wrap(id + dx, count)
        self.address = wrap(self.address - dy * 10 ^ (count - self.focus), #interior.annexes)
    elseif mode == "guide" or mode == "lift" then
        local row = id + dy * 2
        if id == 1 then
            self.focus = dy + dx < 0 and count or 2
        elseif dx ~= 0 then
            self.focus = id % 2 == 0 and id + 1 or id - 1
        else
            self.focus = (row < 2 or row > count) and 1 or row
        end
    elseif mode == "console" and id == 7 then
        local column = self.column or 1
        self.focus = dx ~= 0 and (dx < 0 and 6 or 1) or column + (dy < 0 and 3 or 0)
    elseif mode == "console" then
        local cell = id + dx + dy * 3
        if self.point.primary and dy ~= 0 and (cell < 1 or cell > 6) then
            self.column, self.focus = (id - 1) % 3 + 1, 7
        else
            self.focus = wrap(cell, 6)
        end
    elseif mode == "rooms" and interior.decks[self.level].loft and dy ~= 0 then
        local row = id + 2 * dy
        if id == count then
            self.focus = dy > 0 and 1 or count - 2
        else
            self.focus = (row < 1 or row >= count) and count or row
        end
    else
        local stride = mode == "skins" and Flight.SKINS_PER_GROUP or 1
        self.focus = wrap(id + dx * stride + dy * (mode == "rooms" and 2 or 1), count)
    end
end

local directions = {
    [A.NAVIGATE_LEFT] = { -1, 0 },
    [A.NAVIGATE_RIGHT] = { 1, 0 },
    [A.NAVIGATE_UP] = { 0, -1 },
    [A.NAVIGATE_DOWN] = { 0, 1 },
}

function HanokState:handleInput(action, phase)
    if action == A.CLICK then
        local id, dy = view.hit(self, Input.getMousePosition())
        if phase == Input.PHASE.PRESSED then
            self.pressed = id
            return
        end
        local clicked = id and self.pressed == id
        self.pressed = nil
        if not clicked then
            return
        elseif id == 0 then
            self:back()
        elseif self.mode == "skins" and id < 0 then
            self.focus = (-id - 1) * Flight.SKINS_PER_GROUP + (self.focus - 1) % Flight.SKINS_PER_GROUP + 1
        elseif self.mode == "survey" then
            self:move(id == -1 and -1 or 1, 0)
        elseif self.mode == "annexes" and dy then
            self.focus = id
            self:move(0, dy)
        else
            self.focus = id
            self:select()
        end
    elseif phase == Input.PHASE.PRESSED then
        if action == A.BACK or action == A.DIRECTORY then
            self:back()
        elseif action == A.CONFIRM or action == A.INTERACT then
            self:select()
        elseif directions[action] then
            self:move(unpack(directions[action]))
        end
    end
end

function HanokState:update(dt)
    local phase = self.flight.phase
    self.hanok:advance(dt)
    if phase ~= self.flight.phase then
        self.notice = nil
        if self.mode == "console" and self.flight.phase == "landed" then
            self.focus = 1
        end
    end
    local x, y = Input.getMousePosition()
    if x ~= self.mouseX or y ~= self.mouseY then
        self.mouseX, self.mouseY = x, y
        local id = view.hit(self, x, y)
        if id and id > 0 and id ~= self.focus then
            self.notice = nil
            self.focus = id
        end
    end
end

function HanokState:draw()
    view.panel(self)
end

---@param realm Realm
---@param mode string
---@param point? table
---@return HanokState
function HanokState.new(realm, mode, point)
    local self = BaseState.new(HanokState)
    self.stateName = HanokState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.realm, self.hanok, self.flight = realm, realm.hanok, realm.hanok.flight
    self.mouseX, self.mouseY = Input.getMousePosition()
    self.point = point or { kind = mode }
    local area = self.hanok.area
    local focus
    if mode == "guide" or mode == "lift" then
        local destination = self.hanok.waypoint and self.hanok.waypoint.level
        local here = area.landing or area.home or area.level
        focus = (destination or area.level == 0 and 1 or self.flight:inTransit() and 0 or here) + 1
    elseif mode == "annexes" then
        self.address, focus = area.address or 68, 2
    elseif mode == "lock" then
        self.switches = {}
    elseif mode == "console" then
        focus = self.flight:nextControl()
    elseif mode == "map" then
        focus = self.flight.target or self.flight.berth
    elseif mode == "skins" then
        focus = self.flight.skin
    end
    self:open(mode, focus)
    return self
end

return HanokState
