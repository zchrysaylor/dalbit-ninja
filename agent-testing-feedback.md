## How I tested in this thread

There was no test setup in the repo, so I improvised:

1. **Static checks:** `luac -p` on every changed file, plus one LuaLS command-line run for type errors.
2. **Box2D probes:** tiny standalone LÖVE programs in `/tmp`, used to confirm engine behavior before relying on it. For example, whether sensors detect other sensors, and whether `endContact` fires when a body is deactivated.
3. **Throwaway harnesses:** a `/tmp` folder with symlinks to `src/`, `lib/`, `art/`, `fonts/`, `maps/` and `conf.lua`, plus my own `main.lua`. It loaded `src.deps`, pushed a `PlayState`, and ran a coroutine script at a fixed 1/60 step. The script teleported entities, called methods like `p:meleeAttack()` directly, and printed `PASS`/`FAIL` lines to stdout before quitting. I deleted each harness afterwards.

This caught real bugs, most notably enemy shurikens bouncing off the player's body. But it had clear gaps:

- **I couldn't see anything.** Every check was a number, such as health or an overlap count. Sprite flashes, swing arcs, draw order and camera behavior went unchecked.
- **I skipped input.** Calling player methods directly bypassed `Input` → Herald → state routing, which is where press/release bugs would hide.
- **I didn't know the map.** A melee line-of-sight test failed because of a map wall at x=240 that I didn't know existed. I spent several runs on that before removing all walls to get an empty arena.
- **Setup hacks:** I froze NPC AI by setting `npc.ai = nil` and timed checks by frame count. Nothing was seeded, so AI runs weren't repeatable.
- **Starting over each time:** every run rebuilt the same helpers (spawn, place, reset). And a real window opened on your screen each time, possibly taking focus.

## What would make it easier

In order of value to me:

1. **A scenario runner kept in the repo**, something like `love . --scenario combat` running `dev/scenarios/combat.lua`. It would have a small API: `spawn`, `place`, `press(action)` and `release(action)` going through `Input`, `aim(x, y)`, `wait(frames)`, `expect(...)`, and a fixed random seed. It would load only with the flag, so the game itself is untouched. It would mostly be the harness I kept rewriting, kept in one place.
2. **Screenshots I can read.** `love.graphics.captureScreenshot` saved as a PNG, scaled up with nearest-neighbor. My read tool can open images, so this closes the biggest gap: I could actually look at a hit flash or a swing arc.
3. **A Herald event log.** Every `Herald.decree` written to stdout as a line of JSON when running in dev mode. I could check "`REALM_HIT_LANDED` fired once, with team `player`" instead of inferring it from health values.
4. **Empty test maps**, for example `maps/test-arena.lua`. That avoids the wall surprise without deleting walls by hand.

Fully headless runs aren't realistic, because `deps.lua` loads images and fonts, which need a graphics context. A small window is probably fine.

## Would `rex-ideas.md` help?

Partly. The most useful ideas for me are the ones about *data*, not the ones that show something to you:

- **#6 Herald tap and #8 agent playtesting:** yes. They're the same as items 1 and 3 above.
- **#4 REPL and #5 devlink commands:** helpful in a different situation. When you're running the game and hit a bug, I could inspect the live state instead of trying to reproduce it.
- **#3 Kitty mirror pane:** good for you, not for me. `rex capture` returns text, so I can't see Kitty frames. A PNG file works better for me.
- **#2 crash catcher, #7 reload loop, #9 controller, #10 perf pane:** workflow improvements for you. When I launch the game myself, I already get tracebacks on stdout.

So I'd build the scenario runner first, inside the repo and without any Rex dependency. Structure it as a small command layer (spawn, warp, press, screenshot, event log) with two ways to drive it: scenario files now, and later a devlink socket that Rex actions and the REPL reuse. That way the first slice in `rex-ideas.md` becomes a thin layer on code that already exists.

One catch: `AGENTS.md` says not to write tests unless asked. I'd treat this as a dev tool rather than a test suite, but it's your call. Want me to build it?
