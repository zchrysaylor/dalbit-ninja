# Gameplay Systems

## Realm, Maps & Scantlings

- `Realm` owns the current `MapData`, compiled geometry (`MapCompiler`), runtime spatial query facade (`MapQuery`), lazy `NavGraph`, physics world, map-scoped entities, and persistent player. `Realm:loadMap(mapName, destX, destY, destApex)` tears down existing objects, loads a custom `MapData` Lua room under `maps/`, spawns barriers/warps/souls/husks, builds z-ranged block colliders, `MapQuery`, and `TileRenderer` batches via `Realm:rebuildMap()`, and re-snaps the camera.
- Warp destinations live in `src/realm/mapTransitions.lua`.
- `SoulSpawner` and `HuskSpawner` resolve authored spawn IDs through `SoulRegistry` / `HuskRegistry` and delegate creation to scantlings (`{ spawn(ctx, obj) }` presets under `src/vessel/<kind>/scantlings/`). Both `soul/` and `husk/` bundle declarative presets via factory helpers (`src/vessel/soul/soulFactory.lua` -> `scantlings/npcs.lua`, `src/vessel/husk/huskFactory.lua` -> `scantlings/props.lua`). Add new variants by registering another scantling rather than subclassing or growing conditionals in a spawner. Platform props (e.g. `pointWoodBridgeH`, `pointWoodBridgeV`) declare a `platform = { width, height, thickness, surfaceOnly }` descriptor.
- Both `Soul` and `Husk` scantlings treat `(obj.x, obj.y)` as the ground-contact anchor (`y = obj.y - colliderHeight / 2`, so `getSortY() == obj.y` by default; presets like `props.tent` may override `colliderOffsetY` or `sortOffsetY`). All offsets in `soulFactory.define` and `huskFactory.define` (`sortOffsetY`, `shadow.offsetY`, `hurtbox.offsetY`, `hitbox.offsetY`, `overhang.sortOffsetY`, `extraColliders`) are relative to `(obj.x, obj.y)`. Escalate complexity progressively: pure data → `onInteract` / reusable `behaviors/` → `states/` → subclass (`HurtBox` setup must move down from `Soul` before Husks can be damaged by `Combat`). See `src/vessel/soul/README.md` and `src/vessel/husk/README.md` for directory guides.

## Entity Hierarchy

```text
Vessel        collider, position sync, removal lifecycle, state delegation, Y-sort/height/shadow drawing
├── Soul      Mob: directional animations, facing, health, hurtbox, knockback
│   ├── Player  input-driven; 8-directional anims, interaction, equipped weapons
│   └── Npc     AI config + idle/wander/chase/return/hurt states (hostility is scantling data)
└── Husk      Prop: static body, optional single animation, overridable interact()
    └── Projectile  dynamic body with lifetime, z-height hitbox, and wall hit checks
```

- `Vessel` subclasses use two-phase `init`/`new` construction and declare `INITIAL_STATE` (see [lua-conventions.md](lua-conventions.md)).
- `Vessel` keeps `self.x, self.y` as the Box2D body center while decoupling footprint (`colliderWidth`/`colliderHeight` plus optional multi-fixture `extraColliders`), sprite origin (`originX`/`originY`), visual offsets (`drawOffsetX`/`drawOffsetY`), sort baseline (`sortOffsetY`, `getSortY()`, monotonic `drawId`), height (`elevation`, `z`, `zHeight`, `supportId`), optional ground `shadow` (`drawShadow()`), and optional static foreground `overhang` (an independently Y-sorted proxy for walk-under arches/shells). `getDrawPosition()` subtracts `elevation + z`; `drawShadow()` draws on `(x + offsetX, y + offsetY - elevation)` ignoring `z` and `drawOffset`.
- Foot-centered characters (`Player`, NPCs) shift torso hurtboxes/hitboxes upward via `offsetY`: `Player.CHEST_OFFSET_Y` (`-3`) is measured from the body center, while `TORSO_OFFSET_Y` (`-7`) in `scantlings/npcs.lua` is measured from the ground-contact anchor and converted to body-relative by `soulFactory`. Ranged projectiles launch at ground `(px, py)` with `z = -Player.CHEST_OFFSET_Y` and hitbox `offsetY = -self.z` so wall stops and Y-sorting stay on the ground plane while visual draw and hurtbox hits align at chest height.
- `Soul` tracks `previousX`/`previousY` for post-physics blocked-movement checks.

## Physics & Collision

- Each `Realm` creates its own zero-gravity Box2D world.
- `Vessel` owns `self.collider`; colliders are tagged (`"soul"`, `"husk"`, `"projectile"`, `"interactable"`, `"pushable"`).
- Player and NPCs move via physics velocity; NPC AI validates motion in `postPhysicsUpdate`.
- `Realm:update` order: entity updates + `Height.updateVertical` -> step physics -> sync positions + `Height.updateFooting` -> soul `postPhysicsUpdate` -> `Combat:resolve()` -> projectile `postPhysicsUpdate` (wall stops).
- Height filtering (`src/engine/height.lua`): Box2D runs in ground-plane `(x, y)` while `Combat.new` forwards `preSolve` to `Height.preSolve` for z-range overlap checks against `"block"`-tagged colliders and Vessels. Footing checks `MapQuery:surfaceAtPoint` (cell matrix + `surfaceOnly` platform decks) with auto-climb up to `STEP_UP` (`8px`).
- Fixture categories (`COLLISION_CATEGORY_*` in `src/constants.lua`): body fixtures use the default category; hitbox and hurtbox sensors only overlap each other. `Collision.queryCircleArea` skips sensors.
- `Combat` owns each Realm world's contact callbacks (including `preSolve` forwarding to `Height.preSolve`) — do not call `world:setCallbacks` elsewhere.

## Combat & Weapons

### Sensors & Hit Resolution

- Damage uses massless Box2D sensor fixtures on their owner's body: `Hitbox` (circle or convex slash-arc sensor) and `HurtBox` (circle sensor).
- `Combat` (one per `Realm`) records hitbox/hurtbox overlaps in `beginContact`/`endContact` during the physics step and applies hits in `Combat:resolve()` afterward. Never modify the Box2D world inside a contact callback.
- A hit lands when: owner and target are active, target is neither the owner nor `hitbox.ignore`, teams differ (a team-less hitbox hits everyone), the hurtbox accepts the damage type, `attacker:canDealDamage()` (stunned NPCs deal no contact damage), the hit-once rule allows it, and line of sight is clear when required.
- Damageable hurtboxes (`damageable ~= false`) also require `target:canTakeDamage()` and call `target:hurt(hit)`. Non-damageable hurtboxes (`damageable = false`, e.g., friendly NPCs) only accept `hitOnce` hitboxes (so enemy contact hitboxes do not shove them every frame) and call `target:nudge(hit)` with knockback scaled by `hurtbox.knockbackScale`.
- Teams (`Damage.TEAMS`) live on the `Vessel` (`team`); hitboxes default to their owner's team and projectiles inherit their thrower's. Damage types (`Damage.TYPES`) describe damage kind only; hurtboxes may filter via `damageTypes`.
- Contact hitboxes hit repeatedly while overlapping (gated by target i-frames). Melee swing and projectile hitboxes use `hitOnce`.

### Hit Feel

- Hit feel lives in the damage source: `stunDuration` (NPCs enter `NpcHurtState`, suspending AI while knockback plays out, then stop dead and chase or idle) and `hitstopDuration`.
- After each damaging hit `Combat` decrees `Events.REALM_HIT_LANDED`; `Realm` freezes gameplay for hitstop (running only `Lens.update`) and adds light camera shake.
- Every `Soul:hurt` flashes the sprite white via `Soul:flash` / `GShaders.whiteout`.
- Non-damageable `nudge` hits skip `Events.REALM_HIT_LANDED`, hitstop, camera shake, and white hit-flash; `Npc:nudge` enters `NpcHurtState` with a brief vertical hop (`z`) and turns to face the hit source when it lands.

### Weapons & Player Attack Flow

- Weapons are data, not `Vessel`s. `WeaponRegistry.ranged` weapons spawn a `Projectile` (sensor body + hitbox); `WeaponRegistry.melee` weapons become a swing hitbox via `Melee.createSwingHitbox`, active for `swingDuration` after windup. Melee hitboxes are convex slash-arc sensors (`shapes.arc`, max 8 Box2D vertices, `spread <= pi`). Timing and movement (windup, lunge, recovery, recoil) live in weapon data.
- Attacks aim at the cursor: left click is `PRIMARY_ATTACK`, Command (`lgui`/`rgui`) is `SECONDARY_ATTACK`, mapped to weapon names via `player.inventory.slots`.
- Melee swings on press; ranged fires on release toward the cursor (quick tap throws; holding past `AIM_HOLD_THRESHOLD` shows the aim first).
- Attacks run as player states (`PlayerMeleeState`, `PlayerThrowState`). Only states with `ACCEPTS_ACTIONS = true` (idle, walk) start them immediately; otherwise `Player:requestAction` buffers the latest attack for `ACTION_BUFFER_DURATION`, replayed via `performBufferedAction()`.
- During attack states, movement uses `Player:steerDuringAction`: a decaying impulse (lunge/recoil) plus half-speed steering so the player retains partial control.
