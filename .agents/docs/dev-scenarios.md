# Dev Scenarios

Dev scenarios are an agent verification tool: end-to-end scripts that play the real game (input routing, physics, drawing), capture screenshots, and log events so you can verify your own changes. They are not a human-maintained test suite; keeping them working is part of any change that affects them.

## Policy

- Do not write unit tests or test frameworks. Verify behavior with dev scenarios instead.
- After changes that affect gameplay, combat, input, rendering, or a game-loaded asset, run the relevant scenario (`combat` for player/enemies/combat, `ysort` for depth sorting/off-grid props, `menu` for UI) and inspect its screenshots in `dev/out/<scenario>/`, not just the `PASS` lines. Skip scenarios for drafts, reference sheets, or other files the game does not load.
- Tracked scenarios (`dev/scenarios/*.lua`) are a small curated set, one per feature area. Extend the matching one when adding or changing player-visible behavior. Create a new file only for a new feature area, and mention it in your summary.
- Check what a player would notice using loose bounds (e.g. `knockback > 4px`), not internals or exact tuning values. Do not write new scenarios for pure refactors (run the existing ones), tuning-only changes, helper math, or constants.
- When behavior changes on purpose, update the affected check and explain why. Never loosen a check just to make it pass.
- Use `dev/scenarios/scratch/` (gitignored, run with `love . --scenario scratch/<name>`) for probes and bug repros. Keep only what earns a place in a tracked scenario.

## Runner & API

`love . --scenario <name>` runs `dev/scenarios/<name>.lua` through `dev/scenario.lua` (normal runs never load it). It opens a small window, fixes the random seed, loads the empty `maps/test-arena.lua`, and steps the real game at a fixed `1/60s`.

- **Input**: `s.press` / `s.release` / `s.tap` (key string or mouse button), `s.aim` (cursor in world space), `s.aimScreen` (cursor in screen space for UI/menus).
- **Setup**: `s.spawn(name, { x, y, ai = false })`, `s.spawnHusk(name, { x, y })`, `s.place`.
- **Stepping**: `s.wait`, `s.waitUntil`, `s.waitForEvent`. Prefer waiting on conditions or events over fixed frame counts so checks survive timing retunes.
- **Checks & events**: `s.expect` prints `PASS`/`FAIL` (the process exits `1` on any failure or error); `s.events(name)` returns logged `Herald` events.
- **Outputs (`dev/out/<scenario>/`, gitignored)**: `s.screenshot(name)` writes `<name>.png`; `log.txt` records every `Herald` event, routed state input, and `Vessel` state change by frame — read it when a check fails.
- **Virtual input seams**: Scripted input reaches the game only through `Input.setVirtualDown`, `Input.setVirtualMousePosition`, and `Lens.setVirtualMouseWorldPosition`. Keep those seams empty in normal runs.
