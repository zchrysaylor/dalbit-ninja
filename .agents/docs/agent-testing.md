# Testing Dalbit Ninja with agents

Start with the player action that could break. Assert what the game should do, capture the moment the player would see it, then inspect the image. Keep the smallest test that catches the bug.

```sh
./dev/check                          # Formatting, lints, types, art and unit tests
./dev/playtest movement menu --sheet # Selected scenarios and labeled contact sheets
./dev/playtest                       # All top-level scenarios
```

## 1. Capture the exact frame under test

Put `s.screenshot("held")` **before** the release, as `hold-aim` does in [combat](../../dev/scenarios/combat.lua). It draws the full state stack and writes the PNG immediately, even on the last line of a script. It preserves graphics state and advances zero ticks. Use `s.wait()` only when the game should advance. In [menu](../../dev/scenarios/menu.lua), `camp-prompt` and `main` show the world before and after pressing Escape on the same frame. Check that the Hanok prompt disappears under the menu.

Identical runs should produce identical images. The [scenario runner](../../dev/scenario.lua) fixes the seed and uses the same clock for simulation, camera smoothing and the FPS display. It ignores physical input while scripted actions go through `Input`. On macOS, automated runs suppress window activation. Set `LOVE_NO_FOCUS=0` to opt out.

## 2. Trust the exit status and the current run's log

Handwritten scenario lists can miss additions, and piping a loop through `tail` can hide failures. [Playtest](../../dev/playtest) discovers top-level scripts in [dev/scenarios](../../dev/scenarios/) and skips `scratch/` and `visual/` scripts unless named. Each runs in a separate LÖVE process. Defaults are eight workers and 45 seconds per scenario. To run several scenarios, name them all in one `./dev/playtest` command instead of looping over `love .`. Use `./dev/playtest -j 1 -t 90 hanok` to adjust them. `combat`, `movement`, and `navigation` run a second time at 30 Hz (writing outputs to `dev/out/<name>@30hz/`) unless you pass `--hz`. Unknown names, failed checks, crashes, timeouts and missing completion all fail the command.

Read `dev/out/<name>/log.txt` first. **Use its `shot` entries as the list of current images.** Old PNGs stay in the directory after a scenario stops capturing them. The fresh log records frame numbers, presses and releases including held directions, aim points, state changes and events. A failed `s.expect` includes the active state, map, player coordinates and height. The batch runner also saves stdout and stderr in `output.log`.

## 3. Investigate small visual changes with a disposable probe

Some bugs last one frame or show only at one offset. This probe checks the first horizontal frame after walking up. Run it from the project root and open `dev/out/stdin/sheet.png`. The player should face front without restarting the stride.

```sh
love . --scenario - --hz 60 --sheet <<'LUA'
return function(s)
    local anim = s.player().animations
    s.press(KEY_UP)
    s.wait(12)
    local elapsed = anim.current.timer
    s.screenshot("up", { focus = s.player(), scale = 3 })
    s.release(KEY_UP)
    s.press(KEY_RIGHT)
    s.wait()
    s.expect(anim.current == anim.front.walk and anim.current.timer > elapsed, "turn preserves stride")
    s.screenshot("first-right", { focus = s.player(), scale = 3 })
    s.release(KEY_RIGHT)
end
LUA
```

- `--sheet` labels images in capture order. Omit `focus` for the whole frame. Add `cursor = true` to mark a world aim or screen hover.
- `--hz` defaults to 60 and must be at least 30, because `love.update` clamps longer steps. Compare rates with `s.waitSeconds(0.5)` or `s.waitUntil(predicate, maxFrames)`. A fixed frame count changes the duration at other rates. Inspect `s.frame()`, `s.hz()` and `s.dt()` when diagnosing timing.
- Use `s.skip(frames)` instead of `s.wait(frames)` to get through a long simulation quickly. It runs every update but draws only the last frame. Keep `s.wait` when the code under test does its work while drawing, such as depth sorting.
- Use `s.aimAt(vessel)` for the visible sprite and `s.aim(x, y)` for a ground point. Use `s.place(vessel, x, y, elevation)` to reset height and footing.
- Use `s.spawn(name, opts)` and `s.spawnHusk(name, opts)` to add actors, `s.waitForEvent(name, maxFrames)` to stop on a `Herald` event, and `s.gamepadAxis(axis, value)` for analog sticks.
- For pixel checks without overlays, pair `s.captureRealm()` with `s.worldToPixel(x, y)` as in [terrain](../../dev/scenarios/terrain.lua). Use a full screenshot to check what the player sees.

## 4. Keep one regression per failure mode

Choose the smallest place that can reproduce the failure.

| What could break | Where to test it |
| --- | --- |
| A rule or data invariant | [Unit tests](../../dev/tests/). The [Hanok tests](../../dev/tests/hanok.lua) already load all four landing maps. |
| A sequence of player actions | Extend an existing scenario. [Hanok](../../dev/scenarios/hanok.lua) travels from camp to shrine. [Menu](../../dev/scenarios/menu.lua) uses `s.resetToTitle()`, goes through Back and the fade into play, then checks the HUD under both menu and editor. Reacquire `s.realm()` and `s.player()` after the transition. |
| A possible issue across many poses, routes or rates | Start with stdin. Once a probe reproduces a bug, keep the shortest failing case and inspect its screenshots after the fix. |

For changes to the harness, run `./dev/check` and the full suite. Repeat `./dev/playtest --sheet` and compare the indexed images from identical runs. Exercise a failing check and a timeout in temporary scenarios to verify that failures still reach the caller.
