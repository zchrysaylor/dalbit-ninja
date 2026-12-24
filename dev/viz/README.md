# Exploring Dalbit in Neovim

From the project root, run `:luafile dev/viz/init.lua` in Neovim. For a clean session, run `nvim --clean '+luafile dev/viz/init.lua'`. The viewer opens its own tab and uses Neovim's Lua Tree-sitter parser. It reads the game as text — it never loads LÖVE or changes your configuration.

For a session-only shortcut, run `:command DalbitViz luafile dev/viz/init.lua` once from the project root, then use `:DalbitViz`.

Use normal motions and `/` to find a row. **Enter** follows a page or destination and opens the source on a leaf. **p** previews the exact line while keeping focus on the map. **gd** previews a related definition (helper, guard predicate, or logged call site) when known, falling back to the line itself. Use **Ctrl-W w** to move between windows. **-** goes back, **R** rebuilds the index including modified buffers, and **q** closes the viewer from the map.

## What the map shows

- **State machines (`Npc`, `Player`, `Husk`):** Each state lists its outgoing transitions with a solid arrow (`→`) for direct `changeState` calls and a dashed arrow (`⇢`) for helpers and action requests. Conditions include the full chain of enclosing branches and preceding early-return guards.
- **Recorded run counts:** `dev/scenario.lua` logs the Lua call-site chain (`@ path:line < caller:line`) on every `Vessel.changeState`. Matching call sites display gameplay hit counts (`×N`) or `never seen` right next to each arrow. Scenario-forced transitions from `dev/` are separated into their own **Scenario-forced** section so test setup never inflates gameplay counts. Logs older than source files (or modified open buffers) are flagged as **stale**.
- **Interrupts vs. helpers:** External triggers that can interrupt an active state (such as `Npc:hurt`, `Npc:nudge`, `Player:hurt`, `Player:pressWeaponSlot`, `Player:releaseWeaponSlot`) appear under **From any state** (`any state → hurt`, etc.), while internal helpers called by states appear under **Helpers**. Dynamic action requests (`performBufferedAction`, `requestAction`) resolve their concrete targets (`melee / throw`) from their callers.
- **Frame (`Realm:update`):** Walks the update body as structured control flow, showing the `if hitstopTimer > 0` early-return gate before normal frame execution and grouping per-entity `for` loops with indented bodies.
- **Game stack, Herald, Vessel family, Saved runs:** Cross-cutting views for `GStateStack`, `Herald` emitters/listeners, `Vessel` inheritance and construction hooks, and per-scenario logs under `dev/out/*/log.txt` (where `gd` jumps to the logged transition call site).

## Files

- [init.lua](init.lua): Neovim scratch-buffer UI, highlights, preview splits, and keymaps.
- [index.lua](index.lua): Tree-sitter Lua indexer (conditions, early returns, control-flow steps, registrations, events) and scenario log parser with staleness checks.
- [pages.lua](pages.lua): View builder that joins the static index with recorded call-site counts.

## Refreshing counts

Run `./dev/playtest` (or `love . --scenario <name>`) to refresh `dev/out/*/log.txt` with up-to-date call-site traces, then press **R** in the viewer.
