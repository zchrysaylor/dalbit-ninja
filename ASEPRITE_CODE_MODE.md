# Should we build a code mode for the Aseprite MCP?

Status: undecided, not started. Written 2026-12-25.

**Recommendation: not yet.** Use `apply_ops` for a week or two, then check whether agents still make long read, decide, edit chains. If they do, add a sandboxed Lua `run_script` tool next to `apply_ops`, built on the same staging code. Don't wrap the existing tools in a generic code mode.

## Background

Each normal Aseprite MCP tool call starts its own Aseprite process, which takes about 0.1s. `apply_ops` runs a list of edits in one process instead. Measured on an M4 Mac:

| Job | One call per edit | One `apply_ops` call |
| --- | --- | --- |
| Draw 1,600 rectangles | about 152s (estimated from 20 calls) | 0.2s |
| Recolor a copy of all 208 art files | not measured | 7.5s |

The speedup comes from launching Aseprite once, not from how the edits are written. A code mode that lets an agent write `for ... do draw_rectangle(...)` but still launches Aseprite for each edit would be about as slow as separate calls.

## Options

| | `apply_ops` (today) | Generic code mode over the tools | Lua code mode inside Aseprite |
| --- | --- | --- | --- |
| Aseprite launches | one per batch | one per edit | one per script |
| Loops and calculated positions | limited: values must be listed out | yes | yes |
| Read pixels, then decide what to edit | no, needs separate calls | yes, but slow | yes, and fast |
| Failed edits leave files untouched | yes | no | yes, if it reuses the `apply_ops` staging |
| Safety | allowlisted tools, checked arguments | same tools | needs a real sandbox |

## What code mode would add

Jobs where each edit depends on what is already in the sprite, or on a calculation:

- For every frame, find the lowest opaque pixel and shift the cel to the ground line.
- Generate a pattern from a formula instead of listing every position.

Today these take several calls: read, decide, then edit.

## What it would need

`run_lua_script` is already a rough version, but it runs whatever Lua it is given and is blocked for Claude and Antigravity. A version worth having needs:

1. **A sandbox.** Scripts get only approved drawing and reading functions, with no file or shell access. This is the hard part, because Aseprite's own `app` API can open and save files.
2. **The existing tools as Lua functions,** so agents don't rewrite drawing code and its bugs.
3. **The `apply_ops` staging.** Work on copies, then replace the originals only if everything succeeds.

`apply_ops` should stay either way. It is the simpler and safer choice for plain edits.

## When to decide

Look through agent history after a week or two of using `apply_ops`.

- **Build it if** agents often alternate between reading pixels and editing the same sprite, or send very long `apply_ops` lists that a short loop could replace.
- **Skip it if** most Aseprite work is already single edits or `apply_ops` batches.

## Where the code is

`apply_ops` lives outside this repo, in the local clone at `~/.local/share/aseprite-mcp`:

- `aseprite_mcp/tools/batch.py`: the allowlist, staging and commit steps
- `aseprite_mcp/core/commands.py`: launching Aseprite, and timeouts
- `tests/test_batch.py`: tests

The clone tracks someone else's project, and these changes were uncommitted when this was written. Commit them to a local branch before building on them.
