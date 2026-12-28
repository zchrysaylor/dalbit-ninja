# AGENTS.md

Dalbit Ninja is a LÖVE 11.5 (Lua) top-down (3/4ths view) game. No LuaRocks; vendored libs live in `lib/` (do not edit `lib/` unless asked), and shared globals register in [src/deps.lua](src/deps.lua).

## Commands

```bash
./dev/check                                # Format, lints, LuaLS typecheck, art check, unit tests
./dev/playtest [name ...]                  # Run top-level scenarios (or subset) with concurrency & timeout
love . --scenario <name> [--hz N] [--sheet] # Single scenario (`-` reads stdin to dev/out/stdin/)
love .                                     # Run game
```

Run several scenarios with one `./dev/playtest a b c`, not a shell loop over `love .`. Advance long simulations with `s.skip(frames)`. Wrap one-off LÖVE projects outside this harness in `timeout 60`, because the LÖVE error screen never exits.

See [.agents/docs/agent-testing.md](.agents/docs/agent-testing.md) for a runnable stdin probe, screenshot options and how to read the current run's log.

## Guidelines

- `GStateStack` draws all stacked states bottom-to-top while only the top updates (`PlayState:draw()` still runs underneath `MenuState` and `EditorState`).
- Prefer adding a declarative scantling (`scantlings/`) over subclassing a `Vessel`.
- Reserve `Herald` (`src/engine/events.lua`) for decoupled cross-system broadcasts; use direct callbacks for owned UI (`MenuView`).
- Tween gameplay with `GWorldFlux:to` (frozen by pause, transitions, and hitstop; dropped on map load) and UI with `GUiFlux:to`.
- Use `Timers` for named multi-timer entities cleared together; use plain floats for single state-private timers.
- Extend `GTheme.colors` with semantic Apollo-palette keys rather than reusing unrelated theme entries (like slider colors for HUDs).
- For runtime or game-loaded asset changes, run the matching `love . --scenario <name>` and inspect screenshots in `dev/out/<scenario>/`; skip launching LÖVE for drafts or unloaded files.
- Author art through the Aseprite MCP using `art/apollo-joseon-64.gpl` (64-color Apollo + Joseon palette, used by Joseon/giwa assets and UI theme) or `art/apollo.gpl` (46-color base Apollo palette, used by Hanok art), with OKLab perceptual mapping when recoloring. Send about five or more edits, or the same edit to several files, as one `apply_ops` call.
- Start art file names with `joseon-` (Joseon-era) or `ninja-` (Ninja Adventure pack); leave other custom art unprefixed. After adding, changing or renaming art, push it to the gallery and tag it: see [sprite-gallery](.agents/skills/sprite-gallery/SKILL.md).
