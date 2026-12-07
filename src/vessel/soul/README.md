# Soul Layout & Extension Guide

`Soul` is the `Vessel` branch for living, moving characters (the player, friendly NPCs, critters, enemies).

```text
src/vessel/soul/
  Soul.lua              -- abstract Vessel subclass (directional anims, facing, health, hurtbox, knockback, flash)
  soulFactory.lua       -- SoulScantling factory: soulFactory.define(spec) + scantling types
  soulRegistry.lua      -- explicit map spawn ID -> SoulScantling lookup
  scantlings/           -- declarative NPC/enemy data (anchor-relative specs)
    npcs.lua            -- shared NPC/enemy definitions (split into themed files like villagers.lua,
                        --   enemies.lua, critters.lua as the catalog grows)
  behaviors/            -- (future) reusable interaction/reaction helpers attached via soulFactory.define
                        --   (e.g. dialogue.lua, shop.lua)
  player/               -- input-driven Soul subclass + 8-directional animations & action states
    Player.lua
    states/
  npc/                  -- AI-driven Soul subclass + shared AI states
    Npc.lua
    states/
```

## Choosing Where New Behavior Belongs

| Complexity | Where it lives | Examples |
|---|---|---|
| **Standard NPC / enemy** | Data entry in `scantlings/` via `soulFactory.define(spec)` | Wandering villagers, hostile chasers, stationary quest givers |
| **Simple interaction** | `onInteract` / `tags` in `soulFactory.define`; extract to `behaviors/` once reused across multiple NPCs | Dialogue trigger, shopkeeper, signpost-style talker |
| **New AI / combat pattern** | State in `npc/states/` driven by `Npc`'s `StateMachine` | Ranged attacker, patrol path, flee state, windup telegraph |
| **Distinct lifecycle / controls** | Concrete `Soul` subclass with its own folder | `Player`, multi-part bosses, companion followers |

## Extension Notes

- **Hostility is data, not a subclass**: Peaceful NPCs omit `team`/`hitbox` and use `ai.type = "wander"` (or `ai = nil`); enemies add `team = Damage.TEAMS.ENEMY`, `hurtbox`, `hitbox`, `tags = { "soul", "hostile" }`, and `ai.type = "chase"`.
- **Pushable vs. pass-through bodies**: Souls default to `COLLISION_GROUP_PASS_THROUGH` (passing through the player and other pass-through Souls, like hostile contact enemies). Add `"pushable"` to `tags` (e.g. `tags = { "soul", "pushable" }`) to opt an NPC into solid body collision so the player can gently push it and wandering NPCs block each other.
- **Per-placement map data**: Forward per-spawn fields (e.g. `obj.properties`) into `SoulScantling.spawn(ctx, obj)` when placements need unique dialogue, facing, or patrol radii instead of duplicating registry entries.
