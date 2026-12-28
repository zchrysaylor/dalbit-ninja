---No-op base class for all game states.
---Subclasses override the lifecycle methods they need; unoverridden methods are harmless no-ops.
---@class BaseState
---@field stateName string Name assigned by each concrete state.
---@field inputContext InputContext? Input binding context for stacked game states.
---@field ACCEPTS_ACTIONS? boolean Whether `Player:canAct()` permits starting attacks/jumps from this state.
local BaseState = {}
BaseState.__index = BaseState

---Called when this state becomes active. Override to perform setup.
---@param opts? table Optional options.
---@return nil
function BaseState:enterState(opts) end

---Called when this state is deactivated. Override to perform teardown.
---@return nil
function BaseState:exitState() end

---Called when an input action bound in this state's `inputContext` fires while on top of the stack.
---@param action InputAction
---@param phase InputPhase
---@return nil
function BaseState:handleInput(action, phase) end

---Called every frame while this state is active.
---@param dt number Delta time in seconds
---@return nil
function BaseState:update(dt) end

---Called every frame after the physics world steps.
---@param dt number Delta time in seconds
---@return nil
function BaseState:postPhysicsUpdate(dt) end

---Called every frame to render this state.
---@return nil
function BaseState:draw() end

---Create a new BaseState
---@generic T : BaseState
---@param subclass? T Metatable to use (defaults to BaseState)
---@return T
function BaseState.new(subclass)
    return setmetatable({}, subclass or BaseState)
end

return BaseState
