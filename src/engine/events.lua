---Central registry of all pub/sub event name constants.
---@class events
local events = {}

---Payload: none.
events.GAME_DEBUG_COLLIDERS = "game:debug_colliders"
---Payload: none.
events.GAME_DEBUG_TOGGLED = "game:debug_toggled"

---Payload: `(warp: WarpDestination)`, decreed when the player enters a warp zone.
events.REALM_WARP_TRIGGERED = "realm:warp_triggered"
---Payload: `(projectileDef: ProjectileSpawnDef)`, decreed to spawn a ranged projectile.
events.REALM_FIRE_PROJECTILE = "realm:fire_projectile"
---Payload: `(hit: DamageHit)`, decreed after the target's `hurt()` ran.
events.REALM_HIT_LANDED = "realm:hit_landed"
---Payload: `(mapData: MapData, player: Player)`, decreed after the map is installed and the player placed.
events.REALM_MAP_ENTERED = "realm:map_entered"
---Payload: `(triggerId: string, value: boolean)`, decreed when a trigger flag changes.
events.REALM_TRIGGER_CHANGED = "realm:trigger_changed"
---Payload: `(source?: Vessel)`, decreed when a checkpoint is reached.
events.REALM_CHECKPOINT_REACHED = "realm:checkpoint_reached"

return events
