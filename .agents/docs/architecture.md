# Architecture & UI

## Directory Roles

- `src/deps.lua`, `src/constants.lua`, `src/util.lua` — global dependency loader, shared constants, utility helpers
- `src/engine/` — core systems (`collision`, `input`, `lens`, `view`, `herald`, `events`, `physics`, `height`, `shapes`, `serialize`, `dbg`, `transition`)
- `src/combat/` — per-Realm `Combat` resolver, `Hitbox`/`HurtBox`, `damage`, `melee`, `weaponRegistry`, `weapons/`
- `src/graphics/` — `surfaceMask` (GPU 1px surface-height/cluster mask), `spriteCompose` (multi-tile prop composition), `nineSlice`, `shaders` (`GShaders`: whiteout hit flash, surface-mask encoder, shadow mask with overhang projection), `theme` (`GTheme`)
- `src/realm/` — `Realm`, custom tilemap pipeline (`MapData`, `MapQuery`, `tileAtlas`/`tileAtlasDefs`, `tileRules`, `drawLayers`, `mapGeometry`, `mapTileBuilder`, `mapCompiler`, `DepthSorter`, `shadowProjection`, `TileRenderer`, `NavGraph`), map spawners (`SoulSpawner`, `HuskSpawner`, `WallSpawner`, `WarpSpawner`, `ProjectileSpawner`), `mapTransitions`
- `src/state/` — generic state machinery (`BaseState`, `StateMachine`, `StateStack`) and screen states (`src/state/game/`, with per-tool editor modules under `src/state/game/editor/`) only
- `src/ui/` — reusable menu controller (`MenuView`) and widget handlers (`widgets`)
- `src/vessel/` — `Vessel`, `soul/` (`Soul`, `soulFactory`, `soulRegistry`, `scantlings/`, `player/`, `npc/`), `husk/` (`Husk`, `Projectile`, `huskFactory`, `huskRegistry`, `scantlings/`, `states/`)

Entity states live next to the class that owns them (`<kind>/states/`), not under `src/state/`. A subclass gets its own folder only when it has its own states (`soul/player/`, `soul/npc/`).

## Globals

All globals are registered in `src/deps.lua`; read it to see the current set.

## Game State Model

- `StateStack` handles game/screen layering (only the top state updates; all states draw bottom-to-top).
- `StateMachine` handles entity-local behavior (stores factory functions, not instances).
- `BaseState` lifecycle hooks: `enterState(opts)`, `exitState()`, `handleInput(action, phase)`, `update(dt)`, `postPhysicsUpdate(dt)`, `draw()`.
- Every state module defines `STATE_NAME`. Use `self.stateName` when a state instance refers to itself (e.g. `GStateStack:isTop(self.stateName)`), `OtherState.STATE_NAME` when transitioning or registering another state, and `SomeState.STATE_NAME` for `StateMachine` keys.
- Entity state transitions run `exitState() -> factory() -> enterState(opts)`. Add `return` after `changeState(...)` unless follow-up is needed.

## Input & Menus

- Centralized in `src/engine/input.lua`. Stacked game states declare `inputContext` (`Input.CONTEXT.GAMEPLAY`, `Input.CONTEXT.UI`, or `Input.CONTEXT.EDITOR`) and override `handleInput(action, phase)`.
- `Input` resolves physical keys and mouse buttons through the top state's context bindings and dispatches directly via `GStateStack:handleInput(action, phase)`.
- Every bound input sends both `Input.PHASE.PRESSED` and `Input.PHASE.RELEASED`, so press-only handlers must ignore `RELEASED`. Use `Input.isActionDown(action, context?)` to recover from a release routed to another state.
- `KEY_MENU` (Escape) opens `MenuState` from play and the title screen. UI states use `Input.CONTEXT.UI` (`NAVIGATE_*` via WASD/arrows, `CONFIRM` via Enter, `BACK` via Escape, `CLICK` via left mouse button).
- Reusable menu layout, focus navigation, and widgets live in `src/ui/MenuView.lua` and `src/ui/widgets.lua`.
- Screen-space UI reads the cursor from `Input.getMousePosition()` (so scripted scenario input reaches it) and draws at the world's pixel size (integer `View.getScale()`) with `GTheme`'s panels, buttons, slider knobs, and arrows.

## Events (`Herald`)

- `Herald.hearken(name, cb)` subscribes; `Herald.decree(name, ...)` dispatches synchronously.
- Returning `false` from a handler stops propagation.
- `Herald.muster()` groups subscriptions for bulk cleanup via `unhearkenAll()`.
- Event names are defined in `src/engine/events.lua`.
- **When to use**: Reserve `Herald` for decoupled cross-system broadcasts where the emitter should not own or know about its listeners (e.g. `Combat` -> `Realm`, `Player` -> `Realm`, `Realm` -> `PlayState`, global `Input` -> `Debug`). Do not use `Herald` for owned/local UI interactions (use callbacks like `MenuView`'s `onSelect`/`onChange`/`onClose`), for input routing (`Input` dispatches directly to `GStateStack:handleInput`), or just to observe actions in `dev/` scenarios (`dev/scenario.lua` already logs `StateStack:handleInput` and inspects state directly).

## Rendering, Camera, Scaling & Theme

```text
love.draw()
  GStateStack:draw()          -- all states bottom-to-top
    StartState / PlayState
      PlayState -> Realm:draw() -> Lens.attach / detach
        TileRenderer:
          Pass 1: flat height-0 ground fill, flat ground layer, ground dual-grid terrain, ground stickers
          Pass 2: merged Y-sorted stream (elevated caps/walls/terrain/stickers, platforms, Vessels, masked & projected shadows, overhangs)
          Pass 3: flat overhead layer
        Debug.drawAll() + Debug.drawSortInspector() -- when Debug.showColliders
      Transition.draw()       -- fade overlay drawn after state content
    EditorState:draw()        -- if stacked (Tab in DEV_MODE)
    MenuState:draw()          -- if stacked
  Debug.drawFPS() / Debug.drawMenu()  -- when enabled
```

- Scope temporary graphics state changes with `Util.safeDraw(fn)`.
- **Height-Aware Tile & Vessel Rendering (`TileRenderer` + `SurfaceMask`)**: `Realm` owns a `TileRenderer` (`src/realm/TileRenderer.lua`) that pre-sorts compiled static tiles into `SpriteBatch`es (submitted via `setDrawRange` runs) and merges them each frame with live Vessels, shadows, overhangs, and platform decks using support bumps, cliff column rules, platform ordering, and pairwise occlusion with `coverTile` veto. Dynamic shadows bind `GShaders.shadowMask` against `SurfaceMask` so shadows clip cleanly at cliff ledges, cross cliff-to-bridge seams, and project overhang drop-shadows onto lower surfaces.
- **Camera (`Lens`)**: Owns the single shared HUMP camera instance (do not create others) and zooms by `View.getScale()`. `Realm:update()` follows `(player.x, player.y - player.elevation)` after physics/state updates (ignoring `z`), `Realm:loadMap()` calls `Lens.snapTo(...)` to avoid map-load easing, and `Realm:draw()` wraps world rendering in `Lens.attach/detach`.
- **Window scaling (`View`)**: `main.lua` opens a resizable window. Size screen-space UI and overlays from `View.getWidth()`, `View.getHeight()`, and `View.getScale()`.
- **UI Theme (`GTheme`)**: Built in `src/graphics/theme.lua` from `GArt` and `GFonts`. Extend `GTheme` instead of hardcoding panel, font, or color choices in individual states. Theme colors come from the Apollo palette (see [art-assets.md](art-assets.md)).
