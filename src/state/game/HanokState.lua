local BaseState = require("src.state.BaseState")
local Flight = require("src.game.hanok.Flight")
local interior = require("src.game.hanok.interior")
local monitor = require("src.ui.views.hanokMonitor")
local view = require("src.ui.views.hanokView")

---The player stays where they were standing. Instruments and flight time keep
---running here because the play state beneath this panel no longer updates.
---@class HanokState : BaseState
---@field realm Realm
---@field hanok Hanok
---@field flight Flight
---@field mode HanokMode
---@field focus integer
---@field column? integer Column to return to from the full-width design button
---@field point? HanokPoint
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
local CLICK_SOUND = "audio/ui/click.flac"
local CTRL_IGNITION = 1
local CTRL_MAP = 2
local CTRL_THROTTLE = 3
local CTRL_BRAKE = 4
local CTRL_DISGUISE = 6
local CTRL_DESIGN = 7
local DEFAULT_ANNEX_ADDRESS = 68

local function wrap(n, max)
    return (n - 1) % max + 1
end

local function refreshSurveyFeed(self)
    if self.mode == "survey" and (not self.feed or self.feed.id ~= self.focus) then
        self.feed = monitor.capture(self.focus)
    end
end

local function setSkinGroup(self, group)
    local ids = Flight.skinGroups[wrap(group, #Flight.skinGroups)].ids
    self.focus = ids[math.min(Flight.skins[self.focus].slot, #ids)]
end

---Switch the active instrument panel `mode` and initial `focus` slot.
---@param mode HanokMode
---@param focus? integer
---@return nil
function HanokState:open(mode, focus)
    self.mode = mode
    self.focus = focus or 1
    self.notice = nil
    self.pressed = nil
    refreshSurveyFeed(self)
end

local parentButton = { map = CTRL_MAP, skins = CTRL_DISGUISE, designs = CTRL_DESIGN }

---Return to the parent console/directory mode, or close the panel stack.
---@param focus? integer
---@return nil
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

---Execute the currently focused flight console control slot.
---@return nil
function HanokState:control()
    local flight = self.flight
    local id = self.focus
    self.notice = nil
    if id == CTRL_DESIGN and self.point.primary then
        self:open("designs", flight.console)
    elseif id == CTRL_DISGUISE then
        self:open("skins", flight.skin)
    elseif id == CTRL_BRAKE or (id == CTRL_THROTTLE and flight.phase == "powered") then
        if self.hanok:throwBrake(id == CTRL_THROTTLE) then
            self.focus = CTRL_BRAKE
            if self.point.primary then
                self:back()
            end
        elseif id == CTRL_THROTTLE then
            self.notice = "Choose a stop on the map first."
        else
            self.notice = flight.phase == "demat" and "Wait for the vortex." or "The brake is set."
        end
    elseif flight:inTransit() then
        self.notice = "Course locked until landing."
    elseif id == CTRL_IGNITION then
        flight:power()
        self.focus = flight:nextControl()
        Audio.play(CLICK_SOUND, { bus = "ui" })
    elseif flight.phase == "landed" then
        self.notice = self.point.primary and flight.console > 1 and "Awaken the altar first."
            or "Flip the ignition first."
    elseif id == CTRL_MAP then
        self:open("map", flight.target or wrap(flight.berth + 1, #Flight.sites))
    elseif flight:plot(flight.previous) then
        Audio.play(CLICK_SOUND, { bus = "ui" })
        self.focus = CTRL_THROTTLE
    else
        self.notice = "No previous landing yet."
    end
    self.hanok:sync()
end

---Confirm the currently focused item in the active panel mode.
---@return nil
function HanokState:select()
    local mode = self.mode
    local id = self.focus
    local flight = self.flight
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
        Audio.play(CLICK_SOUND, { bus = "ui" })
        return self:back(CTRL_THROTTLE)
    elseif mode == "designs" or mode == "skins" then
        if mode == "skins" then
            self.hanok:disguise(self.realm, id)
        else
            flight:setConsole(id)
            self.hanok:sync()
        end
        Audio.play(CLICK_SOUND, { bus = "ui" })
        return self:back(flight:nextControl())
    elseif mode == "lock" then
        self.switches[id] = true
        Audio.play(CLICK_SOUND, { bus = "ui" })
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

---Move panel focus by `(dx, dy)` according to the active mode's grid topology.
---@param dx integer
---@param dy integer
---@return nil
function HanokState:move(dx, dy)
    local mode = self.mode
    local id = self.focus
    local count = view.count(self)
    self.notice = nil
    if mode == "annexes" then
        self.focus = wrap(id + dx, count)
        self.address = wrap(self.address - dy * 10 ^ (count - self.focus), #interior.annexes)
    elseif mode == "skins" then
        local skin = Flight.skins[id]
        if dx ~= 0 then
            setSkinGroup(self, skin.group + dx)
        else
            local ids = Flight.skinGroups[skin.group].ids
            local slot = skin.slot + dy
            if not ids[slot] then
                ids = Flight.skinGroups[wrap(skin.group + dy, #Flight.skinGroups)].ids
                slot = dy > 0 and 1 or #ids
            end
            self.focus = ids[slot]
        end
    elseif mode == "guide" or mode == "lift" then
        local row = id + dy * 2
        if id == 1 then
            self.focus = dy + dx < 0 and count or 2
        elseif dx ~= 0 then
            self.focus = id % 2 == 0 and id + 1 or id - 1
        else
            self.focus = (row < 2 or row > count) and 1 or row
        end
    elseif mode == "console" and id == CTRL_DESIGN then
        local column = self.column or 1
        self.focus = dx ~= 0 and (dx < 0 and CTRL_DISGUISE or CTRL_IGNITION) or column + (dy < 0 and 3 or 0)
    elseif mode == "console" then
        local cell = id + dx + dy * 3
        if self.point.primary and dy ~= 0 and (cell < CTRL_IGNITION or cell > CTRL_DISGUISE) then
            self.column = (id - 1) % 3 + 1
            self.focus = CTRL_DESIGN
        else
            self.focus = wrap(cell, CTRL_DISGUISE)
        end
    elseif mode == "rooms" and interior.decks[self.level].loft and dy ~= 0 then
        local row = id + 2 * dy
        if id == count then
            self.focus = dy > 0 and 1 or count - 2
        else
            self.focus = (row < 1 or row >= count) and count or row
        end
    else
        self.focus = wrap(id + dx + dy * (mode == "rooms" and 2 or 1), count)
    end
    refreshSurveyFeed(self)
end

local directions = {
    [A.NAVIGATE_LEFT] = { -1, 0 },
    [A.NAVIGATE_RIGHT] = { 1, 0 },
    [A.NAVIGATE_UP] = { 0, -1 },
    [A.NAVIGATE_DOWN] = { 0, 1 },
}

---Route UI input actions (mouse click, keyboard navigation, confirm, back) to the active panel.
---@param action InputAction
---@param phase InputPhase
---@return nil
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
            setSkinGroup(self, -id)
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

---Advance flight simulation while the panel is open and track real mouse hover movement.
---@param dt number
---@return nil
function HanokState:update(dt)
    if self.pressed and not Input.isActionDown(A.CLICK, Input.CONTEXT.UI) then
        self.pressed = nil
    end

    local phase = self.flight.phase
    self.hanok:advance(dt)
    if phase ~= self.flight.phase then
        self.notice = nil
        if self.mode == "console" and self.flight.phase == "landed" then
            self.focus = CTRL_IGNITION
        end
    end

    local x, y = Input.getMousePosition()
    if x ~= self.mouseX or y ~= self.mouseY then
        self.mouseX = x
        self.mouseY = y
        local id = view.hit(self, x, y)
        if id and id > 0 and id ~= self.focus then
            self.notice = nil
            self.focus = id
            refreshSurveyFeed(self)
        end
    end
end

---Draw the modal Hanok instrument panel.
---@return nil
function HanokState:draw()
    view.panel(self)
end

---Create a new `HanokState` modal panel for `mode`.
---@param realm Realm
---@param mode HanokMode
---@param point? HanokPoint
---@return HanokState
function HanokState.new(realm, mode, point)
    local self = BaseState.new(HanokState)
    self.stateName = HanokState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.realm = realm
    self.hanok = realm.hanok
    self.flight = realm.hanok.flight
    self.mouseX, self.mouseY = Input.getMousePosition()
    self.point = point or { kind = mode }
    local area = self.hanok.area
    local focus
    if mode == "guide" or mode == "lift" then
        local destination = self.hanok.waypoint and self.hanok.waypoint.level
        local here = area.landing or area.home or area.level
        focus = (destination or area.level == 0 and 1 or self.flight:inTransit() and 0 or here) + 1
    elseif mode == "annexes" then
        self.address = area.address or DEFAULT_ANNEX_ADDRESS
        focus = 2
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
