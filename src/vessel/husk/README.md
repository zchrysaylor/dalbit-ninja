# Husk Layout & Extension Guide

`Husk` is the `Vessel` branch for non-living world objects (props, furniture, structures, pickups, projectiles).

```text
src/vessel/husk/
  Husk.lua              -- concrete Vessel subclass (static body, optional anim, StateMachine, interact())
  Projectile.lua        -- dynamic Husk subclass (lifetime, z-height hitbox, wall stops)
  huskFactory.lua       -- HuskScantling factory: huskFactory.define(spec) + scantling types
  huskRegistry.lua      -- explicit map spawn ID -> HuskScantling lookup
  scantlings/           -- declarative prop data (anchor-relative specs)
    props.lua           -- shared prop definitions (split into themed files like camp.lua,
                        --   furniture.lua, containers.lua as the catalog grows)
  behaviors/            -- (future) reusable reaction helpers attached via huskFactory.define
                        --   (e.g. openable.lua, breakable.lua, rustle.lua)
  states/               -- timed/stateful Husk behaviors using Husk's StateMachine
    HuskIdleState.lua   -- (future: HuskBreakState.lua, HuskRustleState.lua, ...)
```

## Choosing Where New Behavior Belongs

| Complexity | Where it lives | Examples |
|---|---|---|
| **Static prop** | Data entry in `scantlings/` via `huskFactory.define(spec)` | Tent, boulders, logs, stumps, furniture |
| **Simple reaction** | `animOpts` / `tags` / `onInteract` in `huskFactory.define`; extract to `behaviors/` once reused across multiple props | Opening a chest, reading a sign, toggling a lamp |
| **Timed / stateful reaction** | State in `states/` driven by `Husk`'s `StateMachine` | Break animation -> removal, timed leaf rustle, sliding door |
| **Distinct lifecycle / physics** | Concrete `Husk` subclass | `Projectile`, thrown bombs, pushable blocks, loot drops |

## Extension Notes

- **Hittable Husks**: `Combat` damages targets with a `HurtBox` and `hurt()`; move optional `HurtBox` setup down from `Soul` to `Vessel` (or opt-in on `Husk`) before adding breakable props or sword-rustling foliage.
- **Per-placement map data**: Forward per-spawn fields (e.g. `obj.properties`) into `HuskScantling.spawn(ctx, obj)` when placements need distinct loot, dialogue, or variants instead of adding near-duplicate registry entries.
