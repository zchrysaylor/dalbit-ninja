---Central registry of all pub/sub event name constants.
---@class events
---@field INPUT_ACTION table<string, string> State input action constants.
---@field INPUT_PHASE table<string, string> Whether an input action was pressed or released.
local events = {}

events.GAME_DEBUG_COLLIDERS = "game:debug_colliders"
events.GAME_DEBUG_TOGGLED = "game:debug_toggled"

events.REALM_WARP_TRIGGERED = "realm:warp_triggered"
events.REALM_FIRE_PROJECTILE = "realm:fire_projectile"
-- payload: (hit: DamageHit), decreed after the target's hurt() ran
events.REALM_HIT_LANDED = "realm:hit_landed"

---Input action payloads sent to state-scoped events.
---@enum InputAction
events.INPUT_ACTION = {
    INTERACT = "interact",
    TOGGLE_MENU = "toggle_menu",
    TOGGLE_PAUSE = "toggle_pause",
    PRIMARY_ATTACK = "primary_attack",
    SECONDARY_ATTACK = "secondary_attack",
}

---Second payload sent with every input action. Every bound key and mouse button sends both, so
---hold/release behavior (like hold-to-aim) can be built on them. Toggle-style handlers should
---ignore RELEASED.
---@enum InputPhase
events.INPUT_PHASE = {
    PRESSED = "pressed",
    RELEASED = "released",
}

-- Prefix for event names scoped to a state: append the state's name.
events.STATE_INPUT_PREFIX = "state:input:"

return events
