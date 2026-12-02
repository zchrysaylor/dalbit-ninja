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
love . --scenario combat                 # Agent playtest of a change; exits 1 on a failed check or error
zip -r game.love . -x "*.git*" "*.DS_Store" "*.aseprite" "AGENTS.md" "dev/*"  # Distributable
```

Always run `luac -p` on changed Lua files after edits are complete to catch syntax errors before
handing work back.

### Dev scenarios

Dev scenarios are a tool for you, the agent, to verify your own changes: they let you play the real
game, see screenshots, and read what happened, which you otherwise can't do. They are not a test suite
for the human to maintain or run; keeping them working is your job, as part of the change that
affects them. The human playtests by hand and judges feel; scenarios catch broken behavior and visuals.

Do not write unit tests or test frameworks. Verify behavior with dev scenarios instead: end-to-end
scripts that play the real game (input routing, physics, drawing) and check what a player would notice.

- After gameplay, combat, input, or rendering changes, run the relevant scenario and look at its
  screenshots, not just the PASS lines.
- Tracked scenarios (`dev/scenarios/*.lua`) are a small curated set, one per feature area. Extend
  the matching one when a change adds or changes player-visible behavior. Create a new file only
  for a new feature area, and mention it in your summary.
- Check what a player would notice, with loose bounds (`knockback > 4px`), not internals or exact
  tuning values. Don't write scenarios for pure refactors (run the existing ones), tuning-only
  changes, helper math, or constants.
- When behavior changes on purpose, update the affected check and say why. Never loosen a check
  just to make it pass.
- Use `dev/scenarios/scratch/` (gitignored, run with `--scenario scratch/<name>`) for probes and
  bug repros. Keep only what earns a place in a tracked scenario.

`love . --scenario <name>` runs `dev/scenarios/<name>.lua` through `dev/scenario.lua` (normal runs never
load it). It opens a small window, fixes the random seed, loads the empty
`maps/test-arena.lua`, and steps the real game at a fixed 1/60s. Scripts drive input through `Input`
(`s.press` / `s.release` / `s.tap` with a key string or mouse button, `s.aim` for the cursor in world space, `s.aimScreen`
for screen-space UI like the menu), set up
with `s.spawn(name, { x, y, ai = false })` and `s.place`, advance with `s.wait` / `s.waitUntil` /
`s.waitForEvent`, and check with `s.expect`, which prints `PASS`/`FAIL`. Prefer waiting on conditions or
events over fixed frame counts so checks survive timing retunes. `s.events(name)` returns logged Herald
events for event-level checks. Outputs go to `dev/out/<scenario>/` (gitignored): `s.screenshot(name)`
writes `<name>.png`, and `log.txt` records every Herald event, routed state input, and Vessel state change by frame (read it
when a check fails). Scripted input reaches the game only through `Input.setVirtualDown`,
`Input.setVirtualMousePosition`, and `Lens.setVirtualMouseWorldPosition`; keep those seams empty in normal runs.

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
│   │   ├── shaders.lua          # GShaders (whiteout hit flash)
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
│   ├── ui/                      # reusable menu controller and widget handlers
│   │   ├── MenuView.lua
│   │   └── widgets.lua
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
├── dev/                         # dev-only tooling: scenario.lua runner + scenarios/
├── lib/                         # Third-party; do not modify
├── art/
│   ├── apollo.gpl               # preferred color palette
│   ├── sprites/                 # characters, props, projectiles (sheets + .aseprite sources)
│   ├── tiles/                   # tilesets referenced by maps/*.tmx and their exported .lua
│   └── ui/wood/                 # menu theme pieces; deps.lua's UI_ART_DIR picks the folder
├── fonts/
└── maps/                        # includes test-arena.lua (empty arena for dev scenarios)
```

Entity states live next to the class that owns them (`<kind>/states/`), not under `src/state/`.
A subclass gets its own folder only when it has its own states (`soul/player/`, `soul/npc/`).

## Art Assets

Draw and edit art in Aseprite through the aseprite MCP.

### Where files go

Art is grouped by type under `art/`:

- `art/sprites/`: anything a Vessel or weapon draws (characters, props, projectiles).
- `art/tiles/`: tilesets used by the Tiled maps.
- `art/ui/<theme>/`: UI theme pieces, one folder per theme. `UI_ART_DIR` in `src/deps.lua` picks the
  folder, so a reskin is a new folder with the same file names plus a one-line change.

File names are lowercase kebab-case and drop anything the folder already says
(`ui/wood/button-hover.png`, not `ninja-theme-wood-button-hover.png`). State variants are suffixes:
`-hover`, `-pressed`, `-disabled`.

### Aseprite sources

- Every asset you create or edit has `<name>.aseprite` next to `<name>.png`, with the same base name.
  Commit both.
- Edit the `.aseprite`, then re-export over the PNG. Never edit only the PNG; the source would go stale.
- PNG-only assets (from third-party packs) stay PNG-only until first edited. Then create a canvas of
  the same size, import the PNG into it, save it as `<name>.aseprite` beside the PNG, and work from
  that.
- The game loads only PNGs. The distributable `zip` excludes `*.aseprite`.
- Sprite sheets keep the frame grid the code slices them with: the frame size each scantling (or
  `Realm`, for the player) passes in, and the rows and columns `createAnimations` reads. Change a
  sheet's frame size or layout only together with that code.

### Palette

New and edited art uses only the Apollo palette, `art/apollo.gpl`:

- Set it on every `.aseprite` file (`set_palette`).
- After each pass, check `get_color_stats` for colors outside the palette.
- When recoloring existing art, map each color to its nearest Apollo color by perceived difference
  (OKLab, not raw RGB). If two colors in one image would land on the same Apollo color, give one the
  next-nearest so the image keeps its contrast.
- Colors drawn in code (`GTheme.colors`) also come from Apollo; note each one's hex in a comment.

### Wiring and checking

- Load new images into `GArt` in `src/deps.lua`. UI pieces load through `UI_ART_DIR`.
- Maps reference tilesets by relative path. Moving or renaming a tileset means updating both the
  map's `.tmx` and its exported `.lua`.
- After an art change, run the scenario that draws it (`menu` for UI, `combat` for the player and
  enemies) and look at the screenshots.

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

Each class links to its parent through a separate metatable: `setmetatable(Child, { __index = Parent })`.

`BaseState` subclasses pass their metatable to the base constructor via a `subclass` parameter:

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

#### Vessel construction (init / new split)

`Vessel` subclasses use two-phase construction so overridable hooks never run on a half-built object
(the Lua equivalent of Java's "don't call overridable methods from a constructor"):

1. `Vessel.new(def, Class)` is the only allocator. It asserts `Class` is a concrete subclass that
   defines `INITIAL_STATE`, then runs `self:init(def)` -> `self:createAnimations()` ->
   `self:createStateMachine()` -> `self:changeState(self.INITIAL_STATE)`.
2. Every class defines `Class:init(def)`, which calls its parent's `init` **first**
   (`Soul.init(self, def)`), then assigns its own fields. `init` only assigns state: it never enters a
   state, builds animations or the state machine, or calls `Vessel.new`. Adjust parent defaults by
   editing a shallow copy of `def` before the parent `init` call, not by overwriting fields afterwards.
   Exception: a leaf class's `init` (one nothing subclasses, like `Player`) may call its own methods if
   they only read fields already set.
3. Hooks (`createAnimations`, `createStateMachine`, and the initial state's `enterState`) run after
   the full `init` chain, so they may read any instance field.
4. Concrete classes set `Class.INITIAL_STATE = SomeState.STATE_NAME` (it is inherited through `__index`,
   so `Projectile` uses `Husk`'s) and expose a thin `Class.new(def)` that returns
   `Vessel.new(def, Class)`. Abstract classes (`Vessel`, `Soul`) define `init` but no `new`.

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

`Soul` and `Husk` inherit from `Vessel` and expose the physics body as `self.collider`. `Husk` is concrete
and subclassable; `Vessel` and `Soul` are abstract.

### Require Conventions

- Shared systems are loaded in `src/deps.lua` as globals
- File-local dependencies use `require` at the top: `require("src.state.game.PlayState")`
- Load order in `deps.lua` matters: `View` should be available before modules that size UI/overlays from the current window, `Debug` depends on `Herald`/`Events`, `Transition` depends on `Flux`/`Util`, and entity state modules load before Vessel classes (which read `STATE_NAME` for `INITIAL_STATE`)

### Type Annotations

Use LuaLS annotations (`---@`) on public modules, classes, methods, aliases, and important fields. If a constructor accepts a `subclass` or `class` metatable, annotate with a constrained generic (`---@generic T : BaseState`).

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
- `BaseState` lifecycle hooks: `enterState(opts)`, `exitState()`, `handleInput(action, phase)`, `update(dt)`, `postPhysicsUpdate(dt)`, `draw()`
- Every state module defines `STATE_NAME`. Use `self.stateName` when a state instance refers to itself
  (for example `GStateStack:isTop(self.stateName)`), use `OtherState.STATE_NAME` when transitioning or
  registering another state, and use `SomeState.STATE_NAME` for `StateMachine` table keys.
- On entity state transitions: `exitState() -> factory() -> enterState(opts)`. Add `return` after `changeState(...)` unless follow-up is needed.

### Input

Centralized in `src/engine/input.lua`. Stacked game states declare an `inputContext` (`Input.CONTEXT.GAMEPLAY`
or `Input.CONTEXT.UI`) and override `handleInput(action, phase)`. `Input` resolves physical keys and mouse
buttons through the top state's context bindings and dispatches directly via `GStateStack:handleInput(action, phase)`.
Bound inputs send both `Input.PHASE.PRESSED` and `Input.PHASE.RELEASED`, so press-only handlers must ignore
`RELEASED`. Use `Input.isActionDown(action, context?)` to recover from a release that was routed to another state.

`KEY_MENU` (Escape) opens `MenuState` (resume, settings, controls, quit) from play and the title
screen. UI states use `Input.CONTEXT.UI` (`NAVIGATE_*` via WASD and arrows, `CONFIRM` via Enter,
`BACK` via Escape, and `CLICK` via left mouse button). Reusable menu layout, focus navigation, and
widgets live in `src/ui/MenuView.lua` and `src/ui/widgets.lua`. Screen-space UI reads the cursor from
`Input.getMousePosition()` so scripted input reaches it, and draws at the world's pixel size (integer
`View.getScale()`) with `GTheme`'s panels, buttons, slider knobs, and arrows.

Attacks aim at the cursor: left click is `PRIMARY_ATTACK`, Command (`lgui`/`rgui`) is `SECONDARY_ATTACK`. The player's
`inventory.slots` maps each attack action to a weapon name. Melee swings on press; ranged fires on release
toward the cursor (a quick tap throws, holding past `AIM_HOLD_THRESHOLD` shows the aim first).
Attacks run as player states (`PlayerMeleeState`, `PlayerThrowState`). Only states with
`ACCEPTS_ACTIONS = true` (idle, walk) start them immediately; otherwise `Player:requestAction` buffers the
latest attack for `ACTION_BUFFER_DURATION`, and those states replay it via `performBufferedAction()`.
During attack states, movement is `Player:steerDuringAction`: a decaying impulse (lunge/recoil) plus
half-speed steering, so the player keeps partial control instead of being locked.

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

- Every concrete Vessel class registers its states in `createStateMachine` and declares `INITIAL_STATE`;
  `Vessel.new` enters it after construction (see "Vessel construction" above).
- `Soul` tracks `previousX/Y` for post-physics blocked-movement checks.

### Combat

- Damage uses native Box2D sensors. A `Hitbox` (deals damage) and a `HurtBox` (receives it) are
  massless circle sensor fixtures on their owner's body.
- `Combat` (one per Realm) records hitbox/hurtbox overlaps from `beginContact`/`endContact` during the
  physics step and applies hits in `Combat:resolve()` after it. Never modify the world inside a callback.
- A hit lands when: owner and target are active, target is not the owner or `hitbox.ignore`, teams differ
  (a team-less hitbox hits everyone), the hurtbox accepts the damage type, `target:canTakeDamage()`,
  `attacker:canDealDamage()` (stunned Npcs deal no contact damage), the hit-once rule allows it, and
  line of sight is clear when required.
- Hit feel lives in the damage source: `stunDuration` (Npcs enter `NpcHurtState`, suspending AI so
  knockback plays out, then stop dead and chase or idle) and `hitstopDuration`. After each hit `Combat`
  decrees `Events.REALM_HIT_LANDED`; `Realm` freezes for the hitstop (only `Lens.update` runs) and adds a
  light shake. Every `Soul:hurt` flashes the sprite white via `Soul:flash` / `GShaders.whiteout`.
- Teams (`Damage.TEAMS`) decide allegiance and live on the Vessel (`team`); hitboxes default to their
  owner's team, and projectiles inherit their thrower's. Damage types (`Damage.TYPES`) describe the kind
  of damage only; hurtboxes may filter by type via `damageTypes`.
- Contact hitboxes hit repeatedly while overlapping (gated by the target's i-frames). Melee swing and
  projectile hitboxes use `hitOnce`.
- Weapons are not Vessels. `WeaponRegistry.ranged` weapons spawn a `Projectile` (sensor body + hitbox);
  `WeaponRegistry.melee` weapons are data turned into a swing hitbox by `Melee.createSwingHitbox`, active
  for `swingDuration` after the windup. Melee hitboxes are convex slash-arc sensors (`shapes.arc`, max 8
  Box2D vertices, spread <= pi). The player's melee is the `unarmed` weapon. Timing and movement (windup, lunge, recovery, recoil) are weapon data.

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
Theme colors follow the art palette rules in "Art Assets".

### Third-Party Libraries

See `lib/` and `src/deps.lua`. Do not modify files under `lib/` unless asked.
