I looked at the current Rex build and your setup, and came up with some ideas.

## What Rex can do now

You're on server/CLI `0.1.0-preview.25`, and Mac `preview.36` shipped today. These are the parts that matter for a Love2D workflow:

| Capability | Why it matters here |
|---|---|
| Lua actions plus `rex.ui.pick` / `rex.ui.input` | Game commands can go in the command palette, like your tyrannosession and daegan actions |
| `rex.on("terminal.child_exited" / "program_status_changed")` | Rex can react when the game crashes or exits |
| **Program Status, OSC 7501** (`working` / `error` / `blocked` + `msg`) | The game can make its tab show a spinner or an error badge, with the error text attached |
| **Kitty graphics** in panes, now compressed to remote clients | A pane can show actual game frames |
| Floating layers (`session.new_layer`), Quick Terminal (experimental) | Overlays, even over a full-screen game |
| `terminal.ports`, `rex send-key`, `rex capture` | Find the game's debug port, restart it, and read its output |
| Rex iOS / remote hosts / tailnet | Watch or drive the game from your phone |

One limit: **a pane can't embed the native Love window.** Someone requested a browser block type and it was deferred. The workaround is to stream frames into a pane with Kitty graphics (idea 3).

## Ideas

Most of them depend on one small dev-only module in the game, `src/engine/devlink.lua`. It would load only with `love . --dev`, run a non-blocking LuaSocket server on localhost (LuaSocket ships with Love), and accept line-based commands. A Rex plugin, say `~/.config/rex/dojo-rex.lua`, would talk to it.

**1. Dojo layout (one keybind)**
`ctrl+b>g` opens a tab with your editor or pi, the game runner, a log pane, and a REPL. The runner pane emits OSC 7501: `working` while the game runs, `error` with the Lua error as `msg` on a crash, `done` on a clean exit. You'd see crashes on the tab header from any session.

**2. Crash catcher**
A dev `love.errorhandler` emits OSC 7501 `error` and writes the traceback to a file. A `rex.on("terminal.program_status_changed")` handler then opens a floating layer showing the traceback, plus a `rex.ui.pick` of the stack frames. Picking a frame opens `nvim +LINE file`. Another option is to send the trace straight to a pi pane, the way daegan does: "fix this crash".

**3. Game mirror pane (Kitty frames)**
Your game renders at GBA resolution, so each frame is a tiny PNG. Devlink can render to a native-resolution canvas, encode it as PNG, wrap it in a Kitty APC sequence that reuses one image ID, and push it over a socket. The viewer pane only needs to run `nc localhost 7777`. You'd get a live mirror at about 10–15 fps that you can split beside the editor, or watch from Rex iOS while away from your desk.

**4. Live REPL into the running game**
A pane connects to devlink and evaluates Lua inside the game, e.g. `realm.player.health = 99` or `Herald.decree(Events.GAME_DEBUG_COLLIDERS)`.

**5. Command palette game controls**
Rex actions would send devlink commands:
- **Dalbit: Warp…** picks a map from `maps/*.lua` and calls `Realm:loadMap`.
- **Dalbit: Spawn…** picks a scantling from `SoulRegistry` / `HuskRegistry` and spawns it at the player.
- **Dalbit: Toggle colliders / debug menu** fires the existing `Events.GAME_DEBUG_*`.

You could bind these to Rex keys so you never have to focus the game window.

**6. Herald tap**
Herald already carries all cross-system traffic, so wrapping `Herald.decree` in dev mode would stream every event as a JSON line to a log pane: `SOUL_HIT {target=npc_3, dmg=2}`. Piping it through `jq` or `fzf` gives you a filterable view of combat and state transitions.

**7. Save-to-reload loop**
On a save in `src/` or a Tiled export in `maps/`, the loop runs `luac -p` first. If that fails, the tab shows `error` and the game stays up. If it passes, it restarts `love` in the runner pane using `rex send-key ctrl+c` and a resend. For map-only changes it reloads the current map at the player's position, without restarting.

**8. Agent playtesting**
This combines ideas 3, 4 and 6 for pi. The agent sends scripted input through devlink, reads the Herald log with `rex capture`, and saves a frame to disk to look at it. That gives an agent a way to check its own gameplay changes. A Daegan-style action could run "make the change, playtest it, report back".

**9. Phone as controller**
A controller pane reads keys in raw mode and forwards them to devlink, so you could play the game from Rex iOS against the mirror in idea 3. I'm not sure how well this works yet: it needs key-release events, which depends on Rex passing through the Kitty keyboard protocol.

**10. Perf pane**
FPS, dt, Box2D body count and `collectgarbage("count")` as live sparklines. Unfocused, the same pane could report progress during map loads.

## Caveats
- Kitty images are capped at about 10 MB per pane and old ones get evicted. Tiny GBA frames are fine; full-window frames would not be.
- There's an open bug where Clear Terminal leaves Kitty images on screen.
- Your config's `AGENTS.md` says no tests for the plugins, and I'd follow that.

## Suggested first slice
Devlink (REPL plus commands) → Dojo layout → crash catcher with OSC 7501 → palette Warp/Spawn. That's a small amount of code for a lot of daily benefit, and it sets up the mirror and agent playtesting later.

Want me to build that first slice, or start with the mirror pane because it's the flashiest?
