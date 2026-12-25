---Central registry of all pub/sub event name constants.
---@class events
local events = {}

events.GAME_DEBUG_COLLIDERS = "game:debug_colliders"
events.GAME_DEBUG_TOGGLED = "game:debug_toggled"

events.REALM_WARP_TRIGGERED = "realm:warp_triggered"
events.REALM_FIRE_PROJECTILE = "realm:fire_projectile"
-- payload: (hit: DamageHit), decreed after the target's hurt() ran
events.REALM_HIT_LANDED = "realm:hit_landed"
---Payload: `(mapData: MapData, player: Player)`, decreed after the map is installed and the player placed.
events.REALM_MAP_ENTERED = "realm:map_entered"

return events
