# Lua Conventions

Formatting follows [.editorconfig](../../.editorconfig) (4 spaces, double quotes, 120-char max line length). Preserve surrounding method casing in files you edit rather than renaming for consistency.

## Naming Conventions

| Type | Convention | Example |
|------|------------|---------|
| In-game OOP classes | PascalCase | `Player`, `Soul`, `Realm`, `StateStack`, `MenuView` |
| Library/utility module files & locals | camelCase | `collision.lua`, `physics.lua`, `nineSlice.lua`, `widgets.lua` |
| Global systems & classes (`deps.lua`) | PascalCase | `Input`, `Lens`, `Physics`, `NineSlice`, `Realm` |
| Global asset & runtime tables | G-prefix PascalCase | `GArt`, `GFonts`, `GTheme`, `GShaders`, `GStateStack` |
| Constants | SCREAMING_SNAKE_CASE | `WINDOW_WIDTH`, `KEY_MENU` |
| Local variables | camelCase | `dirX`, `idleTimer` |
| Instance methods | colon-syntax | `self:changeState()` |
| Utility functions | dot-syntax | `Collision.queryCircleArea()` |

Treat anything under `src/engine/` and library-style helpers like `src/graphics/nineSlice.lua` or `src/ui/widgets.lua` as modules (like Python or third-party libraries) rather than in-game OOP classes: keep their filenames, local tables, and internal helper types (`physics`, `collider`) `camelCase`, even when they expose `.new()` constructors. Reserve `PascalCase` filenames and class locals for in-game OOP classes (`Player`, `Npc`, `Realm`, `Hitbox`, `MenuView`, etc.) and `deps.lua` globals.

## Classes & Inheritance

Classes use raw metatables, and subclasses link to their parent through a separate metatable (`setmetatable(Child, { __index = Parent })`):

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

`BaseState` subclasses pass their metatable to `BaseState.new`:

```lua
local BaseState = require("src.state.BaseState")
local PlayerIdleState = {}
PlayerIdleState.__index = PlayerIdleState
setmetatable(PlayerIdleState, { __index = BaseState })

function PlayerIdleState.new(player)
    local self = BaseState.new(PlayerIdleState)
    self.player = player
    return self
end
```

### Two-Phase `Vessel` Construction (`init` / `new` split)

`Vessel` subclasses use two-phase construction so overridable hooks never run on a half-built object:

1. `Vessel.new(def, Class)` is the only allocator. It asserts `Class` is a concrete subclass defining `INITIAL_STATE`, then runs `self:init(def)` -> `self:createAnimations()` -> `self:createStateMachine()` -> `self:changeState(self.INITIAL_STATE)`.
2. Every class defines `Class:init(def)`, calling its parent's `init` **first** (`Soul.init(self, def)`), then assigning its own fields. `init` only assigns state: never enter a state, build animations/state machines, or call `Vessel.new`. Adjust parent defaults by editing a shallow copy of `def` before the parent `init` call rather than overwriting fields afterwards. Exception: a leaf class's `init` (like `Player`) may call its own methods if they only read already-set fields.
3. Hooks (`createAnimations`, `createStateMachine`, and initial state `enterState`) run after the full `init` chain, so they may read any instance field.
4. Concrete classes set `Class.INITIAL_STATE = SomeState.STATE_NAME` (inherited through `__index`, so `Projectile` uses `Husk`'s) and expose a thin `Class.new(def)` returning `Vessel.new(def, Class)`. Abstract classes (`Vessel`, `Soul`) define `init` but no `new`. `Husk` is concrete and subclassable.

```lua
local Soul = require("src.vessel.soul.Soul")
local Vessel = require("src.vessel.Vessel")
local Player = {}
Player.__index = Player
setmetatable(Player, { __index = Soul })

Player.INITIAL_STATE = PlayerIdleState.STATE_NAME

function Player:init(def)
    local soulDef = Util.shallowCopy(def)
    soulDef.health = def.health or 4 -- override the parent default before Soul.init
    Soul.init(self, soulDef)
    self.stunTimer = 0
end

function Player.new(def)
    return Vessel.new(def, Player)
end
```

## `require` & `src/deps.lua` Load Order

- Shared systems, classes, and assets are loaded as globals in `src/deps.lua`. Use those globals directly at runtime instead of re-requiring them.
- Locally `require` at the top of a file only for parent classes (`BaseState`, `Vessel`, `Soul`, `Husk`) and internal modules not registered as globals (`widgets`, `shapes`, scantlings, weapons).
- Respect load-order dependencies in `src/deps.lua` (see inline comments): `Debug` loads after `Herald`/`Events`, `WeaponRegistry` loads after `Damage`, and entity state modules load before `Vessel` classes (which read `STATE_NAME` for `INITIAL_STATE` at load time).

## LuaLS Type Annotations

Annotate public modules, classes, methods, table-shaped data, and non-trivial fields with `---@`; use primitive types directly instead of single-primitive aliases. Follow [.agents/skills/luals-annotations/SKILL.md](../skills/luals-annotations/SKILL.md) as the single source of truth for descriptors, inheritance annotations, generics, and `opts` typing.

## Error Handling

- Use `assert()` for invariants and `or` defaults for optional fields.
- Avoid `pcall`/`xpcall` in game runtime code.
