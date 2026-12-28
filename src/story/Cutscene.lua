---Step-based cutscene sequencer owned by a Realm. Supports player locking, waits, smooth actor
---movement, dialogue hand-off, camera pans with rollback-safe cancellation, triggers, and callbacks.

local DEFAULT_MOVE_SPEED = 50
local DEFAULT_PAN_TIMEOUT = 5
local ARRIVAL_EPSILON = 1e-4
local MAX_STEPS_PER_UPDATE = 10000

---@class CutsceneContext
---@field player? Player Player acting in the cutscene.
---@field souls? table[] Realm souls indexed for uid lookup.
---@field husks? table[] Realm husks indexed for uid lookup.
---@field mapQuery? MapQuery Active map bounds used to clamp camera pan arrival targets.
---@field openDialogue? fun(opts: table) Opens a dialogue overlay; `opts.onClose` fires when it closes.
---@field setTrigger? fun(trigger: string, value: boolean) Sets a persistent trigger flag.

---@class Cutscene
---@field ctx CutsceneContext
---@field active boolean
---@field steps table[]
---@field stepIndex integer
---@field currentStep? table
---@field stepState? table
---@field cameraSnapshot? { smoother: any, zoomMultiplier: number }
---@field playerLockSnapshot boolean
---@field opts? table
local Cutscene = {}
Cutscene.__index = Cutscene

---Resolve a `"player"`, vessel, or uid actor reference from the cutscene context.
---@param ctx CutsceneContext
---@param target any
---@return table?
local function resolveActor(ctx, target)
    if target == nil then
        return nil
    end
    if target == "player" then
        return ctx.player
    end
    if type(target) == "table" then
        return target
    end
    if type(target) ~= "string" then
        return nil
    end

    local player = ctx.player
    if player and player.uid == target then
        return player
    end

    local lists = { ctx.souls, ctx.husks }
    for i = 1, 2 do
        local list = lists[i]
        if type(list) == "table" then
            for _, actor in ipairs(list) do
                if actor and actor.uid == target then
                    return actor
                end
            end
        end
    end
    return nil
end

---Return an actor's current world position.
---@param actor table
---@return number x
---@return number y
local function getActorPosition(actor)
    if actor.getPosition then
        return actor:getPosition()
    end
    return actor.x or 0, actor.y or 0
end

---Return an actor's visual camera focus point (ground position lifted by elevation + z).
---@param actor table
---@return number x
---@return number y
local function getActorCameraFocus(actor)
    local x, y = getActorPosition(actor)
    local worldZ = (actor.elevation or 0) + (actor.z or 0)
    return x, y - worldZ
end

---Place an actor at `(x, y)` and sync any physics-backed fields.
---@param actor table
---@param x number
---@param y number
---@return nil
local function setActorPosition(actor, x, y)
    if actor.setPosition then
        actor:setPosition(x, y)
    end
    if actor.syncPosition then
        actor:syncPosition()
    end
    actor.x, actor.y = x, y
end

---Apply an optional facing direction to an actor and refresh its animation.
---@param actor table
---@param facing? string
---@return nil
local function applyFacing(actor, facing)
    if not facing then
        return
    end
    actor.direction = facing
    if actor.refreshAnimation then
        actor:refreshAnimation()
    elseif actor.syncDirectionalAnimation then
        actor:syncDirectionalAnimation()
    end
end

---Return whether an actor has been marked for removal or destroyed.
---@param actor table?
---@return boolean
local function isActorRemoved(actor)
    return actor == nil or (actor.isRemoved ~= nil and actor:isRemoved() == true)
end

---Return whether the cutscene player is currently locked.
---@param ctx CutsceneContext
---@return boolean
local function getPlayerLocked(ctx)
    local player = ctx.player
    if not player then
        return false
    end
    local raw = player --[[@as table<string, any>]]
    if raw.isLocked then
        return raw:isLocked() == true
    end
    return raw.locked == true
end

---Set or restore the cutscene player's control lock.
---@param ctx CutsceneContext
---@param locked boolean
---@return nil
local function setPlayerLocked(ctx, locked)
    local player = ctx.player
    if not player then
        return
    end
    local raw = player --[[@as table<string, any>]]
    if raw.setLocked then
        raw:setLocked(locked)
    else
        raw.locked = locked
    end
end

---Create a new cutscene runner bound to `ctx`.
---@param ctx? CutsceneContext
---@return Cutscene
function Cutscene.new(ctx)
    local self = setmetatable({}, Cutscene)
    self.ctx = ctx or {}
    self.active = false
    self.steps = {}
    self.stepIndex = 1
    self.currentStep = nil
    self.stepState = nil
    self.cameraSnapshot = nil
    self.playerLockSnapshot = false
    self.opts = nil
    return self
end

---Return whether the cutscene is currently running.
---@return boolean
function Cutscene:isActive()
    return self.active
end

---Restore the player lock snapshot and camera snapshot captured at `start()`.
---@param opts? table
---@return nil
function Cutscene:restorePlayerAndCamera(opts)
    if self.ctx then
        setPlayerLocked(self.ctx, self.playerLockSnapshot)
    end

    local snapshot = self.cameraSnapshot
    self.cameraSnapshot = nil
    if snapshot then
        local restoreOpts = nil
        if opts and (opts.restoreDamping ~= nil or opts.restoreDuration ~= nil) then
            restoreOpts = {
                restoreDamping = opts.restoreDamping,
                duration = opts.restoreDuration or 0,
            }
        end
        Lens.restoreCameraState(snapshot, restoreOpts)
    end
end

---Complete the current step and advance the sequence without mutating the caller's step table.
---@return nil
function Cutscene:completeStep()
    if not self.currentStep then
        return
    end
    self.currentStep = nil
    self.stepState = nil
    self.stepIndex = self.stepIndex + 1
    if self.stepIndex > #self.steps then
        self:finish()
    end
end

---Finish the cutscene normally, restoring player control and the camera snapshot.
---@return nil
function Cutscene:finish()
    if not self.active then
        return
    end
    self.active = false
    local opts = self.opts
    self.currentStep = nil
    self.stepState = nil
    self.steps = {}
    self.stepIndex = 1
    self.opts = nil
    self:restorePlayerAndCamera(opts)
    if opts and opts.onComplete then
        opts.onComplete()
    end
end

---Abort the cutscene, running `onCancel` callbacks on uncompleted steps (`stepIndex..#steps`)
---in reverse order without mutating caller step tables, then restoring player control and camera.
---@return nil
function Cutscene:cancel()
    if not self.active then
        return
    end
    self.active = false

    local steps = self.steps
    local firstUncompleted = self.stepIndex
    local opts = self.opts
    self.currentStep = nil
    self.stepState = nil
    self.steps = {}
    self.stepIndex = 1
    self.opts = nil

    for i = #steps, firstUncompleted, -1 do
        local step = steps[i]
        if step and step.onCancel then
            step.onCancel(self.ctx, step)
        end
    end

    self:restorePlayerAndCamera(opts)
    if opts and opts.onCancel then
        opts.onCancel()
    end
end

---Handle completion of a dialogue step (inline or pushed through `ctx.openDialogue`).
---@param step table
---@param state table
---@return nil
local function onDialogueStepClosed(self, step, state)
    if not self.active or self.currentStep ~= step then
        return
    end
    if step.onClose and not state.onCloseCalled then
        state.onCloseCalled = true
        step.onClose(self.ctx)
    end
    if self.active and self.currentStep == step then
        self:completeStep()
    end
end

---Initialize per-step state before its first update.
---@param step table
---@return boolean ok False when setup cancelled the cutscene.
function Cutscene:beginStep(step)
    local ctx = self.ctx
    local state = {}
    self.stepState = state
    local stepType = step.type

    if stepType == "moveActor" then
        local actor = resolveActor(ctx, step.target)
        if isActorRemoved(actor) then
            self:cancel()
            return false
        end
        if step.x == nil or step.y == nil then
            error("Cutscene moveActor step requires x and y")
        end
        state.actor = actor
        state.trackedActor = actor
        state.tx = step.x
        state.ty = step.y
        state.speed = step.speed or DEFAULT_MOVE_SPEED
        state.facing = step.facing
        if actor and actor.setLinearVelocity then
            actor:setLinearVelocity(0, 0)
        end
        return true
    end

    if stepType == "panCamera" then
        local targetActor = nil
        if step.target ~= nil then
            targetActor = resolveActor(ctx, step.target)
            if isActorRemoved(targetActor) then
                self:cancel()
                return false
            end
        end
        local camX, camY = Lens.getPosition()
        local targetX, targetY = camX, camY
        if targetActor then
            targetX, targetY = getActorCameraFocus(targetActor)
        else
            targetX = step.x or camX
            targetY = step.y or camY
        end
        state.targetActor = targetActor
        state.trackedActor = targetActor
        state.x = targetX
        state.y = targetY
        state.delay = math.max(0, step.delay or 0)
        state.duration = math.max(0, step.duration or 0)
        state.hold = math.max(0, step.hold or 0)
        state.arriveThreshold = step.arriveThreshold
        state.timeout = math.max(0, step.timeout or DEFAULT_PAN_TIMEOUT)
        state.damping = step.damping
        state.zoom = step.zoom
        state.stage = "delay"
        state.timer = state.delay
        return true
    end

    if stepType == "dialogue" then
        local function closed()
            if state.closed then
                return
            end
            state.closed = true
            if state.beginning then
                return
            end
            onDialogueStepClosed(self, step, state)
        end
        state.closed = false
        state.onCloseCalled = false
        assert(ctx.openDialogue, "Cutscene dialogue step requires ctx.openDialogue")
        state.beginning = true
        ctx.openDialogue({
            pages = step.pages,
            speaker = step.speaker,
            portrait = step.portrait,
            speed = step.speed,
            boxWidth = step.boxWidth,
            onClose = closed,
        })
        state.beginning = false
        return true
    end

    if stepType == "wait" then
        state.timer = math.max(0, step.duration or 0)
        return true
    end

    if stepType == "lockPlayer" or stepType == "setTrigger" or stepType == "callback" then
        return true
    end

    error("Unknown cutscene step type: " .. tostring(stepType))
end

---Update the active step, returning `("done"|"waiting"|"cancelled", leftoverDt)`.
---@param step table
---@param state table
---@param dt number
---@return "done"|"waiting"|"cancelled" status
---@return number leftover
function Cutscene:updateStep(step, state, dt)
    local ctx = self.ctx
    local stepType = step.type

    if stepType == "lockPlayer" then
        setPlayerLocked(ctx, step.locked ~= false)
        return "done", dt
    end

    if stepType == "setTrigger" then
        if ctx.setTrigger then
            ctx.setTrigger(step.trigger, step.value ~= false)
        end
        return "done", dt
    end

    if stepType == "callback" then
        if step.fn then
            step.fn(ctx)
        end
        if self.active and self.currentStep == step then
            return "done", dt
        end
        return "cancelled", 0
    end

    if stepType == "wait" then
        state.timer = state.timer - dt
        if state.timer <= 0 then
            return "done", math.max(0, -state.timer)
        end
        return "waiting", 0
    end

    if stepType == "moveActor" then
        local actor = state.actor
        if isActorRemoved(actor) then
            self:cancel()
            return "cancelled", 0
        end
        local x, y = getActorPosition(actor)
        local dx = state.tx - x
        local dy = state.ty - y
        local distanceSq = dx * dx + dy * dy
        if distanceSq <= ARRIVAL_EPSILON * ARRIVAL_EPSILON then
            setActorPosition(actor, state.tx, state.ty)
            if actor.setLinearVelocity then
                actor:setLinearVelocity(0, 0)
            end
            applyFacing(actor, state.facing)
            return "done", dt
        end
        local distance = math.sqrt(distanceSq)
        local speed = state.speed
        if not speed or speed <= 0 then
            setActorPosition(actor, state.tx, state.ty)
            if actor.setLinearVelocity then
                actor:setLinearVelocity(0, 0)
            end
            applyFacing(actor, state.facing)
            return "done", dt
        end
        local maxStep = speed * dt
        if maxStep >= distance then
            setActorPosition(actor, state.tx, state.ty)
            if actor.setLinearVelocity then
                actor:setLinearVelocity(0, 0)
            end
            applyFacing(actor, state.facing)
            return "done", dt - distance / speed
        end
        setActorPosition(actor, x + dx / distance * maxStep, y + dy / distance * maxStep)
        return "waiting", 0
    end

    if stepType == "dialogue" then
        if state.closed then
            if step.onClose and not state.onCloseCalled then
                state.onCloseCalled = true
                step.onClose(self.ctx)
            end
            if self.active and self.currentStep == step then
                return "done", dt
            end
            return "cancelled", 0
        end
        return "waiting", 0
    end

    if stepType == "panCamera" then
        local remaining = dt
        while true do
            if state.trackedActor and isActorRemoved(state.trackedActor) then
                self:cancel()
                return "cancelled", 0
            end

            if state.stage == "delay" then
                if remaining < state.timer then
                    state.timer = state.timer - remaining
                    return "waiting", 0
                end
                remaining = remaining - state.timer
                state.timer = 0

                if state.damping ~= nil then
                    Lens.setSmoother(state.damping)
                end
                if state.targetActor then
                    state.x, state.y = getActorCameraFocus(state.targetActor)
                end
                Lens.setOverride(state.x, state.y)
                if state.zoom ~= nil then
                    Lens.easeZoom(state.zoom, state.duration)
                end
                if state.duration > 0 or state.arriveThreshold ~= nil then
                    state.stage = "pan"
                    state.timer = state.duration > 0 and state.duration or state.timeout
                else
                    state.stage = "hold"
                    state.timer = state.hold
                end
            elseif state.stage == "pan" then
                if state.targetActor then
                    state.x, state.y = getActorCameraFocus(state.targetActor)
                end
                Lens.setOverride(state.x, state.y)
                local arrived = false
                if state.arriveThreshold ~= nil then
                    local camX, camY = Lens.getPosition()
                    local goalX, goalY = Lens.clampToMap(state.x, state.y, ctx.mapQuery)
                    local dx = goalX - camX
                    local dy = goalY - camY
                    arrived = dx * dx + dy * dy <= state.arriveThreshold * state.arriveThreshold
                end
                if not arrived then
                    if remaining < state.timer then
                        state.timer = state.timer - remaining
                        return "waiting", 0
                    end
                    remaining = remaining - state.timer
                end
                state.timer = 0
                state.stage = "hold"
                state.timer = state.hold
            elseif state.stage == "hold" then
                if state.targetActor then
                    state.x, state.y = getActorCameraFocus(state.targetActor)
                end
                Lens.setOverride(state.x, state.y)
                if remaining < state.timer then
                    state.timer = state.timer - remaining
                    return "waiting", 0
                end
                remaining = remaining - state.timer
                state.timer = 0
                return "done", remaining
            else
                error("Invalid panCamera stage: " .. tostring(state.stage))
            end
        end
    end

    error("Unknown cutscene step type: " .. tostring(stepType))
end

---Start a cutscene sequence, snapshotting the camera and player lock before any step mutates state.
---@param steps? table[]
---@param opts? { restoreDamping?: string|number, restoreDuration?: number, onComplete?: fun(), onCancel?: fun() }
---@return nil
function Cutscene:start(steps, opts)
    assert(not self.active, "Cutscene is already active")
    self.opts = opts or {}
    self.cameraSnapshot = Lens.saveCameraState()
    self.playerLockSnapshot = getPlayerLocked(self.ctx)
    self.steps = steps or {}
    self.stepIndex = 1
    self.currentStep = nil
    self.stepState = nil
    self.active = true
    self:update(0)
end

---Advance the active step and any immediately completing following steps.
---@param dt number Delta time in seconds.
---@return nil
function Cutscene:update(dt)
    if not self.active then
        return
    end

    local remaining = dt or 0
    local guard = 0
    while self.active do
        guard = guard + 1
        if guard > MAX_STEPS_PER_UPDATE then
            error("Cutscene exceeded maximum steps in one update")
        end

        if not self.currentStep then
            if self.stepIndex > #self.steps then
                self:finish()
                return
            end
            self.currentStep = self.steps[self.stepIndex]
            if not self:beginStep(self.currentStep) then
                return
            end
        end

        local step = self.currentStep
        local state = self.stepState
        if not step or not state then
            return
        end
        if state.trackedActor and isActorRemoved(state.trackedActor) then
            self:cancel()
            return
        end

        local status, leftover = self:updateStep(step, state, remaining)
        if not self.active or self.currentStep ~= step then
            return
        end
        if status ~= "done" then
            return
        end

        self:completeStep()
        if not self.active then
            return
        end
        remaining = leftover
    end
end

return Cutscene
