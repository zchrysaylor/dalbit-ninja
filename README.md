# Dalbit Ninja

*달빛 닌자*

> 달빛  /dal.bit/  n.  moonlight

A well-structured, thoroughly documented LÖVE (Love2d) project. This project contains many of the primitives needed to build up a GBA-style top-down game with a GBA-inspired presentation layer.

## Project Structure

### Architecture Overview

```mermaid
flowchart TD
	A[main.lua] --> B[src/deps.lua<br/>loads libs, modules, assets, theme]
	A --> C[GStateStack<br/>screen state stack]
	C --> D[StartState]
	C --> E[PlayState]
	C --> F[MenuState<br/>overlay state]
	F -.draws over.-> E

	G[Input + Herald events<br/>state-scoped actions] --> C
	U[View + Lens<br/>window sizing and camera zoom] --> D
	U --> F
	U --> I
	H[Transition + Debug<br/>window-space overlays] --> E
	R[GTheme + NineSlice UI] --> F

	E --> I[Realm]
	I --> J[MapData + TileRenderer]
	I --> K[Box2D world]
	I --> CB[Combat<br/>hit resolver]
	K -.contact callbacks.-> CB
	I --> L[Spawners<br/>Wall / Warp / Soul / Husk / Projectile]
	I --> M[Player]
	L --> SR[Soul / Husk registries]
	SR --> SA[Scantlings]
	SA --> N[Npcs]
	SA --> O[Husks]
	L --> W[WeaponRegistry]
	M -.equips.-> W
	W --> PR[Projectiles]

	M -.inherits.-> P[Vessel]
	N -.inherits.-> P
	O -.inherits.-> P
	PR -.inherits.-> P
	P --> Q[Entity StateMachine]
	P -.may carry.-> HB[Hitbox / HurtBox<br/>sensor fixtures]
	HB -.overlaps.-> CB
```

### Source Layout

| Path | Contents |
|---|---|
| `src/engine/` | Input, camera (`Lens`, `View`), events (`Herald`), physics and collision wrappers, debug overlay, transitions |
| `src/graphics/` | UI theme and nine-slice panels |
| `src/realm/` | `Realm` (current map, physics world, entity lists), spawners, map transitions |
| `src/vessel/` | The `Vessel` hierarchy, scantlings, and each entity's states |
| `src/combat/` | Damage types and teams, hitboxes, hurtboxes, the `Combat` resolver, weapons |
| `src/state/` | `BaseState`, `StateMachine`, `StateStack`, and screen states under `game/` |

The project rests on three concepts: Vessels, combat, and state-driven runtime flow.

### Vessels

Heavily inspired by the great Challacade (see Resources), all things that exist in the world as Box2D-backed objects are considered "Vessels". `Vessel` is the shared parent class: it owns the collider, position sync, the removal lifecycle, state machine delegation, and centered sprite drawing.

```text
Vessel
├── Soul          a moving, animated entity (Challacade's "Mob")
│   ├── Player
│   └── Npc       AI-driven; friendly or hostile
└── Husk          a static or lightly animated prop, such as a chest (Challacade's "Prop")
    └── Projectile
```

Inheritance is reserved for *kinds* of Vessel that add real behavior. Variants of a kind, like a red camo enemy or a little blue chest, are *scantlings*: small data modules under `src/vessel/<kind>/scantlings/` that spawn a configured instance. (A scantling is an Early Modern English word for a pattern or sample.) Prefer a new scantling over a new subclass.

Each kind keeps its states next to it in a `states/` folder, for example `src/vessel/soul/npc/states/`. A subclass gets its own folder only when it has states of its own, which is why `player/` and `npc/` are folders and `Projectile.lua` is a single file.

### Combat

Combat lives in `src/combat/` and uses native Box2D sensors:

- A `Hitbox` deals damage and a `HurtBox` receives it. Both are massless circle sensor fixtures attached to their owner's body, so they move with it and don't change its physics.
- Fixture categories (`COLLISION_CATEGORY_*` in `constants.lua`) let hitboxes and hurtboxes overlap only each other. Attacks never collide with walls or bodies, and `Collision.queryCircleArea` ignores sensors.
- Each `Realm` creates a `Combat` resolver that owns the world's contact callbacks. During the physics step it only records which hitboxes overlap which hurtboxes; after the step, `Combat:resolve()` applies the hits. Box2D doesn't allow changing the world from inside a callback, so damage, knockback, and removal all happen in `resolve()`.

A hit lands when all of these hold:

1. The attacker and target are both still active, and the target is neither the attacker nor the hitbox's `ignore` entity (such as a shuriken's thrower).
2. The hitbox's team differs from the target's team. A hitbox with no team, such as a future environmental hazard, damages every team.
3. The hurtbox accepts the damage type. A hurtbox without a `damageTypes` filter accepts every type.
4. `target:canTakeDamage()` is true. The player's invincibility frames hook in here.
5. A `hitOnce` hitbox hasn't already hit this target.
6. Nothing static blocks the line between attacker and target, if the hitbox requires line of sight.

Teams (`Damage.TEAMS`) decide who can hurt whom, and damage types (`Damage.TYPES`) only describe what kind of damage it is. A Vessel's `team` is set once; hitboxes default to their owner's team, and projectiles take their thrower's. That's why the same shuriken works for the player and for enemies.

Hitboxes come in three shapes:

- **Contact:** an NPC's permanent hitbox. It keeps hitting while it overlaps a hurtbox, and the target's invincibility frames space out the hits.
- **Melee:** a swing hitbox from `Melee.createSwingHitbox`. It stays active for the weapon's `swingDuration`, hits each target once, and is blocked by walls.
- **Projectile:** a hitbox around a `Projectile`, whose body is also a sensor, so it never pushes or bounces off other bodies. It hits each target once and usually removes itself on hit. Walls stop it through a separate static-geometry check.

Weapons are not Vessels. `WeaponRegistry.ranged` weapons spawn a `Projectile`, and `WeaponRegistry.melee` weapons are data turned into a swing hitbox. The player's melee weapon is `unarmed`, which stands in for every bodily strike (punch, kick, headbutt) since they share the same damage.

### State Stack & State Machine

Heavily inspired by GD50 (see Resources), most of the game logic is controlled via state objects. At the top level, the game uses a global `StateStack` defined in `main.lua` to control screen-level flow such as the start screen, play state, and menu overlay. Separately, every Vessel uses its own `StateMachine` for local behavior such as idle, walk, wander, chase, or return-home transitions.

The benefit of using a state stack is that a new state can be pushed on top while lower states continue to render without updating. This is what allows `MenuState` to pause gameplay while still drawing `PlayState` underneath the menu panel. When the menu is popped, the underlying play state resumes exactly where it left off.

Each state module defines a `STATE_NAME` constant and assigns that value to `self.stateName` on instances. Use `self.stateName` when a state instance refers to itself, such as subscribing to its own state-scoped input event. Use `OtherState.STATE_NAME` when transitioning or referring to another state, and use `SomeState.STATE_NAME` as the key when registering state factories in a `StateMachine`.

### Conventions

#### Syntax checks

After completing Lua changes, run `luac -p` on the changed Lua files to catch syntax errors before running the game or handing off work.

#### LuaLS documentation

Always use LuaLS [annotations](https://github.com/LuaLS/lua-language-server/wiki/Annotations) to document functions.

Try to re-use the same description for the same fields (i.e. every `update(dt)` function should re-use the exact same description for the `dt` field docstring) for cleanliness.

#### OOP-style inheritance

When making classes that should inherit from another class, follow this structure:

Parent classes:

```lua
local ParentClass = {}
ParentClass.__index = ParentClass

---@generic T : ParentClass
---@param subclass? T
---@return T
function ParentClass.new(def, subclass)
	local self = setmetatable({}, subclass or ParentClass)
	self.exampleParentProperty = def.exampleParentProperty
	return self
end

return ParentClass
```

Child classes:

```lua
local ParentClass = require("path.to.parent.class")

local ChildClass = {}
ChildClass.__index = ChildClass
setmetatable(ChildClass, { __index = ParentClass })

-- The rest of the functions go here...

function ChildClass.new(def) -- add subclass too if needed
	local self = ParentClass.new(def, ChildClass)
	self.exampleChildProperty = def.exampleChildProperty
	return self
end

return ChildClass
```

Aim to use inheritance sparingly; it is only warranted when the child class truly adds or encapsulates a lot of unique logic. You should not, for example, create a new subclass for every single type of entity or object in the game when it could be instantiated by passing properties and behavior into the parent type. For Vessels, that means a new scantling rather than a new subclass.

When a constructor accepts a `subclass` metatable and returns that subtype, document it with a constrained LuaLS generic such as `---@generic T : ParentClass`, `---@param subclass? T`, and `---@return T`. Constructors that do not accept `subclass` should return their concrete class directly.

#### Class function ordering

In general, I prefer to order class functions like so for consistency:

1. Unique functions belonging to the class.
2. `update(dt)`; keep update and draw always at the bottom right above the constructor
3. `draw()`
4. `new()`; the "constructor" always goes at the bottom of the class

#### Events

Events are handled by the `Herald` module. Herald has three main functions: `hearken` to subscribe, `decree` to emit, and `muster` to define a group of subscriptions that can later be cleaned up together.

In general, events should not be used to orchestrate game logic, rather they should pass data between components to trigger actions or provide information.

Use a `muster` when a single file owns several related subscriptions or needs deterministic cleanup during `exitState()`.

Event names, centrally registered in `events.lua`, should adhere to the following pattern: `<scope>:<action>`.

If you subscribe within a State, make sure you unsubscribe when the state exits. Otherwise subscriptions will accumulate every time the state is re-entered.

#### Input

All keyboard input is handled via `input.lua`. In the current runtime model, `love.keypressed` forwards into `Input:keyPressed(key)`, which records single-frame presses and then routes most gameplay actions through a state-scoped `Herald.decree` using the current top state on `GStateStack`.

This routing is important. It prevents actions like interaction, menu toggling, or pause toggling from firing in the wrong state. For example, player interaction should only be requested when `PlayState` is the active top state, not while a menu overlay is active. Reserve truly global behavior for truly global input, such as the debug toggle. Note that `escape` currently exits the game globally.

#### Drawing

Any time you wish to draw something and you need to change the graphics state, wrap the draw logic in the `safeDraw` utility. This protects global state like color, font, blend mode, and transforms from leaking into the rest of the draw pipeline.

```lua
Util.safeDraw(function()
	love.graphics.setColor(0, 0, 0, 0.7)
end)
```

## Resources

- [Challacade](https://www.youtube.com/@Challacade)
- [GD50](https://youtube.com/playlist?list=PLhQjrBD2T383Vx9-4vJYFsJbvZ_D17Qzh&si=jj8o_NLrpyr_ezwn)
