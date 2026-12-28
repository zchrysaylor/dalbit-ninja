---Named countdown timers owned by an entity or system and advanced by its `update`.
---Use for entities with multiple named timers that need to be stopped or cleared together;
---plain float fields are preferred for a single state-private countdown.

---@class TimerOpts
---@field onFinish? fun() Called once when the timer runs out (not when it is stopped, cleared or restarted).
---@field onTrigger? fun() Called once when `triggerAt` seconds have elapsed.
---@field triggerAt? number Seconds after the start at which `onTrigger` fires.

---@class TimerEntry : TimerOpts
---@field name string
---@field duration number
---@field remaining number
---@field triggered boolean

---@class TimersInstance
---@field order TimerEntry[] Entries in start order, so updates and callbacks are deterministic.
---@field active table<string, TimerEntry>
local timers = {}
timers.__index = timers

-- Subtracting dt repeatedly can leave a tiny floating-point remainder at expiry.
local EPSILON = 1e-9

---Create an empty timer set.
---@return TimersInstance
function timers.new()
    return setmetatable({ order = {}, active = {} }, timers)
end

---Start a timer, replacing any timer with the same name.
---A duration of 0 or less is never active and finishes on the next update.
---@param name string
---@param duration number Seconds.
---@param opts? TimerOpts
---@return nil
function timers:start(name, duration, opts)
    opts = opts or {}
    assert(not opts.onTrigger or opts.triggerAt, "Timer onTrigger requires triggerAt")

    self:stop(name)
    duration = math.max(0, duration)
    local entry = {
        name = name,
        duration = duration,
        remaining = duration,
        triggered = false,
        onFinish = opts.onFinish,
        onTrigger = opts.onTrigger,
        triggerAt = opts.triggerAt,
    }
    self.active[name] = entry
    table.insert(self.order, entry)
end

---Remove a timer without calling its callbacks.
---@param name string
---@return nil
function timers:stop(name)
    local entry = self.active[name]
    if not entry then
        return
    end

    self.active[name] = nil
    for i, other in ipairs(self.order) do
        if other == entry then
            table.remove(self.order, i)
            return
        end
    end
end

---Return whether a timer is running.
---@param name string
---@return boolean
function timers:isActive(name)
    return self:remaining(name) > 0
end

---Return the seconds left on a timer, or 0 when it is not running.
---@param name string
---@return number
function timers:remaining(name)
    local entry = self.active[name]
    return entry and entry.remaining > EPSILON and entry.remaining or 0
end

---Remove every timer without calling callbacks.
---@return nil
function timers:clear()
    self.order = {}
    self.active = {}
end

---Advance every timer, then fire due callbacks in start order.
---Callbacks may start, stop or restart any timer. Doing so cancels that timer's callbacks still due this update.
---@param dt number
---@return nil
function timers:update(dt)
    ---@type { entry: TimerEntry, finished: boolean }[]?
    local due = nil
    for _, entry in ipairs(self.order) do
        entry.remaining = entry.remaining - dt

        local elapsed = entry.duration - entry.remaining
        if entry.onTrigger and not entry.triggered and elapsed >= entry.triggerAt - EPSILON then
            entry.triggered = true
            due = due or {}
            table.insert(due, { entry = entry, finished = false })
        end
        if entry.remaining <= EPSILON then
            due = due or {}
            table.insert(due, { entry = entry, finished = true })
        end
    end

    if not due then
        return
    end

    -- A finished timer already reads as inactive, but stays registered until its turn so that an
    -- earlier callback can still stop or replace it.
    for _, item in ipairs(due) do
        local entry = item.entry
        if self.active[entry.name] == entry then
            if item.finished then
                self:stop(entry.name)
                if entry.onFinish then
                    entry.onFinish()
                end
            else
                entry.onTrigger()
            end
        end
    end
end

return timers
