# AGENTS.md

Dalbit Ninja is a LOVE 2D 11.5 (Lua) GBA-inspired top-down game using Box2D physics (`love.physics`), scaled low-res camera framing (`View`/`Lens`), stack-based game states, per-entity state machines, and `Herald` events.

No package manager is used (no LuaRocks). Third-party libraries are vendored under `lib/` — do not modify `lib/` unless asked — and shared modules/assets are loaded as globals in [src/deps.lua](src/deps.lua).

## Commands

```bash
love .                                                                                     # Run from project root
love . 2>&1 | tee debug.log                                                                # Run with console output
luac -p path/to/file.lua                                                                   # Check Lua syntax
love . --scenario combat                                                                   # Agent playtest; exits 1 on failure/error
zip -r game.love . -x "*.git*" "*.DS_Store" "*.aseprite" "AGENTS.md" ".agents/*" "dev/*"   # Distributable
```

## Universal Rules

- Always run `luac -p` on every changed Lua file before handing work back.
- Do not write unit tests or test frameworks. When a change affects runtime behavior or a game-loaded asset, run the relevant dev scenario (`love . --scenario <name>`) and inspect its screenshots in `dev/out/<scenario>/`; do not launch the game for drafts, reference sheets, docs, or other unloaded files (verify those files directly).
- Follow [.editorconfig](.editorconfig) for Lua formatting (4 spaces, double quotes, 120-char max line length).
- Entity states live next to the class that owns them (`<kind>/states/`), not under `src/state/`.

## Detailed Docs

Read only the guide(s) relevant to your task:

- [Dev Scenarios](.agents/docs/dev-scenarios.md) — Writing, running, and debugging scripted playtests (`dev/scenarios/`) and virtual input seams.
- [Lua Conventions](.agents/docs/lua-conventions.md) — Naming, class/metatable & `BaseState` inheritance, two-phase `Vessel` construction, `require`/`deps.lua` load order, error handling, and LuaLS annotations.
- [Architecture & UI](.agents/docs/architecture.md) — Directory layout, `StateStack`/`StateMachine` lifecycle, `Input` contexts, menus/widgets, `Herald` events, rendering pipeline, camera (`Lens`), scaling (`View`), and theme (`GTheme`).
- [Gameplay Systems](.agents/docs/gameplay-systems.md) — `Realm`/maps/scantlings, entity hierarchy, Box2D physics & collision categories, and combat (`Combat`, `Hitbox`/`HurtBox`, weapons, attack buffering).
- [Art Assets](.agents/docs/art-assets.md) — Aseprite MCP workflow, `art/` layout & naming, `.aseprite` sources, Apollo palette (`art/apollo.gpl`) & OKLab recoloring, sprite sheet grids, and wiring.
