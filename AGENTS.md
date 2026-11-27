# AGENTS.md

Guidelines for AI coding agents working on this LOVE 2D game project.

## Project Overview

- **Type**: LOVE 2D (Lua) game project, version 11.5
- **Style**: GBA-inspired top-down game with a low-res camera framing that scales to the current window size via `View` and `Lens`
- **Physics**: Box2D via `love.physics`
- **Architecture**: Global dependency loader in `src/deps.lua`, stack-based game states, per-entity state machines, event-driven cross-system communication via `Herald`

## Build / Run / Test Commands

```bash
love .                                    # Run from project root
love . 2>&1 | tee debug.log              # Run with console output
luac -p path/to/file.lua                 # Check Lua syntax after changes
zip -r game.love . -x "*.git*" "*.DS_Store" "AGENTS.md"  # Distributable
```

No tests exist yet. Do not write tests unless asked. Always run `luac -p` on changed Lua files
after edits are complete to catch syntax errors before handing work back.

## Project Structure

```
dalbit-ninja/
├── main.lua
├── conf.lua
├── src/
│   ├── deps.lua
│   ├── constants.lua
│   ├── util.lua
│   ├── engine/
│   │   ├── collision.lua
│   │   ├── input.lua
│   │   ├── lens.lua
│   │   ├── view.lua
│   │   ├── herald.lua
│   │   ├── events.lua
│   │   ├── physics.lua
│   │   ├── shapes.lua
│   │   ├── dbg.lua
│   │   └── transition.lua
│   ├── combat/
│   │   ├── Combat.lua           # per-Realm hitbox/hurtbox resolver (owns contact callbacks)
│   │   ├── damage.lua
│   │   ├── Hitbox.lua
│   │   ├── HurtBox.lua
│   │   ├── melee.lua
│   │   ├── weaponRegistry.lua
│   │   └── weapons/             # shuriken (ranged), unarmed (melee)
│   ├── graphics/
│   │   ├── nineSlice.lua
│   │   └── theme.lua
│   ├── realm/
│   │   ├── Realm.lua
│   │   ├── SoulSpawner.lua
│   │   ├── HuskSpawner.lua
│   │   ├── WallSpawner.lua
│   │   ├── WarpSpawner.lua
│   │   ├── ProjectileSpawner.lua
│   │   └── mapTransitions.lua
│   ├── state/                   # generic state machinery + screen states only
│   │   ├── BaseState.lua
│   │   ├── StateMachine.lua
│   │   ├── StateStack.lua
│   │   └── game/
│   └── vessel/
│       ├── Vessel.lua           # base class for every Box2D-backed world object
│       ├── soul/                # Soul (Mob)
│       │   ├── Soul.lua
│       │   ├── soulRegistry.lua
│       │   ├── scantlings/
│       │   ├── player/          # Player.lua + states/
│       │   └── npc/             # Npc.lua + states/
│       └── husk/                # Husk (Prop)
│           ├── Husk.lua
│           ├── Projectile.lua
│           ├── huskRegistry.lua
│           ├── scantlings/
│           └── states/
├── lib/                         # Third-party; do not modify
├── art/
├── fonts/
└── maps/
```

Entity states live next to the class that owns them (`<kind>/states/`), not under `src/state/`.
A subclass gets its own folder only when it has its own states (`soul/player/`, `soul/npc/`).

## Code Style Guidelines

### Formatting

- **Indentation**: Spaces, not tabs (4 spaces)
- **String quotes**: Double quotes preferred
- **Line length**: ~100 chars when practical
- **Spacing**: Spaces after commas and around operators
- Prefer trailing commas in multi-line tables

### Naming Conventions

| Type | Convention | Example |
|------|------------|---------|
| Classes | PascalCase | `Soul`, `Realm`, `StateStack` |
| Utility modules | camelCase | `collision`, `physics`, `input` |
| Global instances | PascalCase | `GStateStack`, `Input`, `Lens` |
| Global asset tables | G-prefix PascalCase | `GArt`, `GFonts`, `GTheme` |
| Constants | SCREAMING_SNAKE_CASE | `WINDOW_WIDTH`, `KEY_MENU` |
| Local variables | camelCase | `dirX`, `idleTimer` |
| Instance methods | colon-syntax | `self:changeState()` |
| Utility functions | dot-syntax | `collision.isColliding()` |

Follow the file you are editing. Some instance methods use lower camelCase; preserve surrounding style rather than renaming for consistency.

### Module / Class Definition Pattern

Classes use raw metatables:

```lua
---@class MyClass
local MyClass = {}
MyClass.__index = MyClass

---@return MyClass
function MyClass.new()
	local self = setmetatable({}, MyClass)
	return self
end

return MyClass
```

### Inheritance Pattern

Subclasses delegate to parent constructors via a `subclass` parameter:

```lua
local Soul = require("src.vessel.soul.Soul")
local Player = {}
Player.__index = Player
setmetatable(Player, { __index = Soul })

function Player.new(def)
	local self = Soul.new(def, Player)
	return self
end
```

The same pattern applies to `BaseState` subclasses and to the entity hierarchy: `Soul` and `Husk` inherit
from `Vessel` and expose the physics body as `self.collider`.

### Require Conventions

- Shared systems are loaded in `src/deps.lua` as globals
- File-local dependencies use `require` at the top: `require("src.state.game.PlayState")`
- Load order in `deps.lua` matters: `View` should be available before modules that size UI/overlays from the current window, `Debug` depends on `Herald`/`Events`, and `Transition` depends on `Flux`/`Util`

### Type Annotations

Use LuaLS annotations (`---@`) on public modules, classes, methods, aliases, and important fields. If a constructor accepts a `subclass` metatable, annotate with a constrained generic (`---@generic T : BaseState`).

- Do not add a custom alias or class when it only wraps a single primitive type like `string`, `boolean`, or `number`; use the primitive directly.
- Reserve custom annotations for table-shaped data, like `SoulDef`, or for long/ugly field types that are clearer behind an alias, like `PlayerDirection`.
- For `opts` parameters: use `---@param opts? table Optional options.` when the function accepts legacy or currently-unused options for API consistency/posterity, use an inline table type or named options type for `opts` when the function actually reads specific `opts` fields (for example `physics:collider` or `Vessel.new`).

### Error Handling

- `assert()` for invariants; `or` defaults for optional fields
- Mark optional params with `?` in annotations
- Avoid `pcall`/`xpcall` in game runtime code

### Comments

- `-- ` for normal comments; `---` for LuaLS docs
- `-- TODO:` for follow-up work
- Comment Box2D quirks, render ordering, or lifecycle subtleties when not obvious

## Key Architectural Patterns

### Globals

All globals are defined in `src/deps.lua`. Read it to see the current set. Convention: `G`-prefix for assets/runtime tables (`GArt`, `GStateStack`), PascalCase for systems and classes.

### Game State Model

- `StateStack` for game/screen layering (only top state updates; all draw bottom-to-top)
- `StateMachine` for entity-local behavior (stores factory functions, not instances)
- `BaseState` lifecycle hooks: `enterState(opts)`, `exitState()`, `update(dt)`, `postPhysicsUpdate(dt)`, `draw()`
- Every state module defines `STATE_NAME`. Use `self.stateName` when a state instance refers to itself
  (for example state-scoped input subscriptions), use `OtherState.STATE_NAME` when transitioning or
  registering another state, and use `SomeState.STATE_NAME` for `StateMachine` table keys.
- On entity state transitions: `exitState() -> factory() -> enterState(opts)`. Add `return` after `changeState(...)` unless follow-up is needed.

### Input

Centralized in `src/engine/input.lua`. Input is routed to the top stacked state via Herald events built from `Events.STATE_INPUT_PREFIX .. topState.stateName`.

### Events (Herald)

- `Herald.hearken(name, cb)` subscribes; `Herald.decree(name, ...)` dispatches synchronously
- Returning `false` from a handler stops propagation
- `Herald.muster()` groups subscriptions for bulk cleanup via `unhearkenAll()`
- Event names defined in `src/engine/events.lua`

### Physics and Collision

- Zero-gravity Box2D world created per `Realm`
- `Vessel` owns the collider; colliders are tagged (`"soul"`, `"husk"`, `"projectile"`, `"interactable"`)
- Player and NPCs use physics velocity; NPC AI validates motion in `postPhysicsUpdate`
- `Realm:update` steps physics, syncs positions, runs soul `postPhysicsUpdate`, resolves combat, then
  runs projectile `postPhysicsUpdate` (wall stops)
- Fixture categories (`COLLISION_CATEGORY_*` in `constants.lua`): body fixtures use the default category;
  hitbox and hurtbox sensors only overlap each other. `Collision.queryCircleArea` skips sensors
- `Combat` owns each Realm world's contact callbacks; do not call `world:setCallbacks` elsewhere

### Realm / Map System

`Realm` owns the current map, physics world, map-scoped entities, and the persistent player. `Realm:loadMap(mapName, destX, destY)` tears down existing objects, loads an STI map, spawns from object layers, and re-snaps the camera. Warp destinations are in `src/realm/mapTransitions.lua`.

`SoulSpawner` and `HuskSpawner` resolve Tiled object names through `SoulRegistry` / `HuskRegistry` and
delegate creation to scantling modules under `src/vessel/<kind>/scantlings/`. A scantling (Early Modern
English: a pattern or sample) is a camelCase data module with a `spawn(ctx, obj)` function. Prefer adding
new variants by registering another scantling instead of subclassing or growing a conditional in a spawner.

### Entity Hierarchy

```text
Vessel        collider, position sync, removal lifecycle, state delegation, centered drawing
├── Soul      Mob: directional animations, facing, health, hurtbox, knockback
│   ├── Player  input-driven; 8-directional anims, interaction, equipped weapons
│   └── Npc     AI config + idle/wander/chase/return states (hostility is scantling data)
└── Husk      Prop: static body, optional single animation, overridable interact()
    └── Projectile  dynamic body with lifetime and hit checks
```

- Every concrete `Soul` subclass registers its states and enters its idle state at the end of its constructor.
- `Soul` tracks `previousX/Y` for post-physics blocked-movement checks.

### Combat

- Damage uses native Box2D sensors. A `Hitbox` (deals damage) and a `HurtBox` (receives it) are
  massless circle sensor fixtures on their owner's body.
- `Combat` (one per Realm) records hitbox/hurtbox overlaps from `beginContact`/`endContact` during the
  physics step and applies hits in `Combat:resolve()` after it. Never modify the world inside a callback.
- A hit lands when: owner and target are active, target is not the owner or `hitbox.ignore`, teams differ
  (a team-less hitbox hits everyone), the hurtbox accepts the damage type, `target:canTakeDamage()`,
  the hit-once rule allows it, and line of sight is clear when required.
- Teams (`Damage.TEAMS`) decide allegiance and live on the Vessel (`team`); hitboxes default to their
  owner's team, and projectiles inherit their thrower's. Damage types (`Damage.TYPES`) describe the kind
  of damage only; hurtboxes may filter by type via `damageTypes`.
- Contact hitboxes hit repeatedly while overlapping (gated by the target's i-frames). Melee swing and
  projectile hitboxes use `hitOnce`.
- Weapons are not Vessels. `WeaponRegistry.ranged` weapons spawn a `Projectile` (sensor body + hitbox);
  `WeaponRegistry.melee` weapons are data turned into a swing hitbox by `Melee.createSwingHitbox`, active
  for `swingDuration`. The player's melee is the `unarmed` weapon.

### Rendering Pipeline

```text
love.draw()
  GStateStack:draw()          -- all states bottom-to-top
    PlayState -> Realm:draw()
      Lens.attach / detach    -- camera-space world rendering using current View size
    Transition.draw()         -- fade overlay sized to the window
    MenuState:draw()          -- if stacked
  Debug.drawFPS()             -- debug overlay when enabled
```

Use `Util.safeDraw(fn)` to scope temporary graphics state changes.

### Camera

`Lens` owns the shared HUMP camera instance and uses `View.getScale()` for zoom. `Realm:update()` follows the player after physics/state updates, `Realm:loadMap()` uses `Lens.snapTo(...)` to avoid map-load easing, and `Realm:draw()` wraps world rendering in `Lens.attach/detach` using the current view size. Do not create other camera instances.

### Window Scaling

`main.lua` creates a resizable window with `love.window.setMode(...)`, and screen-space UI or overlays should size themselves from `View.getWidth()`, `View.getHeight()`, and `View.getScale()`.

### UI Theme

`src/graphics/theme.lua` builds `GTheme` from `GArt` and `GFonts`. Extend `GTheme` rather than hardcoding panel/font/color choices in each state.

### Third-Party Libraries

See `lib/` and `src/deps.lua`. Do not modify files under `lib/` unless asked.
