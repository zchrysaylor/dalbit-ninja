# Engineering Backlog

A living checklist of engine, application, and authoring-tool work to complete before shifting full-time into world design, map building, story, and art.

> **Guiding principle:** Keep Dalbit Ninja's existing strengths intact—decoupled `(x, y)` + `elevation + z` height model, GPU `SurfaceMask` + overhang shadows, Box2D Z-aware raycasts, hitstop, 3D downhill ranged aiming, `GStateStack`, `Herald`, declarative scantlings, and 64-step editor undo/redo. Extend them cleanly rather than rebuilding.

---

## Phase 1 — Core Bugfixes & Data Contracts

*Lock these down first so authored maps never need painful retrofits.*

### [x] 1.1 Stable Entity Instance IDs (`uid`) & Per-Instance Props
- **What it is:** Preserving a unique `uid` and an optional per-instance `props` table on map spawns (`husks`, `souls`), stickers, warps, and triggers across `MapData` serialization, `EditorState` placement/editing, and runtime factories (`huskFactory.lua`, `soulFactory.lua`). Currently [MapData.lua](src/tilemap/MapData.lua) (`addSpawn`) strips new placements down to `{ id, x, y, apex }`, and [huskFactory.lua](src/vessel/husk/huskFactory.lua) does not forward `uid` or instance overrides onto spawned entities.
- **Why it matters:** Every persistent chest, flipped lever, unlocked door, defeated unique enemy, or cutscene reference needs a stable identity that survives map edits, transitions, and save/reloads. Retrofitting IDs onto dozens of hand-built maps later is tedious and error-prone.
- **Initial approach:** Add optional `uid` (auto-generated on editor placement as `<map>_<kind>_<counter>` or deterministic fallback `<map>.<id>.<x>.<y>`) and `props` table to `SpawnPointSpec` in `MapData.lua`, preserve them through `copySpawnsSection` and `addSpawn`, forward `obj.uid` + `obj.props` onto `Vessel.uid` / `Vessel.instanceProps`, and strip any prop values matching scantling defaults on save so maps stay compact.

### [x] 1.2 Projectile Cover Tunneling & Low-Hz Reversed Knockback
- **What it is:** Two rate-dependent bugs in [Projectile.lua](src/vessel/husk/Projectile.lua) and [Combat.lua](src/combat/Combat.lua):
  1. `Projectile:checkStaticHits()` runs *after* `Combat:resolve()` and only queries a circle at the post-step `(x, y)`, so fast shurikens at 30–60 Hz can skip thin cover (e.g. a flower pot) and hit targets behind it.
  2. `Combat:applyHit()` derives knockback direction from `attacker:getPosition()` (the projectile's post-step center). At 30 Hz a shuriken can fly past a target's center in one step, pulling the target *toward* the shooter.
- **Why it matters:** Projectile combat should behave identically regardless of monitor refresh rate or frame dips, and cover should reliably block throws.
- **Initial approach:** No full fixed-timestep rewrite needed to fix these: (1) add a swept raycast/segment check from `(prevX, prevY)` to `(x, y)` against static cover *before* `Combat:resolve()` (stopping the projectile at the first hit), (2) pass explicit flight direction `(dirX, dirY)` on projectile `DamageHit`s so `Soul:applyKnockback` pushes along travel direction rather than from post-step position, and (3) clamp `dt` in [main.lua](main.lua) (e.g. `math.min(dt, 1 / 30)`). Add a multi-Hz scenario check (`30`/`60`/`120` Hz) to lock it down.

### [x] 1.3 Map Transition, Warp Elevation & State-Reset Hygiene
- **What it is:** Four small transition bugs across [WarpSpawner.lua](src/realm/spawners/WarpSpawner.lua), [PlayState.lua](src/state/game/PlayState.lua), [Player.lua](src/vessel/soul/player/Player.lua), and [Realm.lua](src/realm/Realm.lua):
  1. `WarpSpawner.check()` never checks vertical/elevation overlap (`apex`), so ground warps can trigger from overhead bridges or ledges.
  2. `PlayState` calls `loadMap(warp.mapName, warp.destX, warp.destY)` without forwarding `warp.destApex`, forcing destination height to `0`.
  3. `Player:resetForMap()` does not clear `bufferedAction`, `aim`, `impulseX/Y`, or `stunTimer`, allowing a queued attack to fire inside the next map or Hanok.
  4. Leaving a dirty map via warp or Hanok silently discards unsaved editor edits.
- **Why it matters:** Multi-elevation rooms and frequent editor↔playtest iteration will constantly trip over these until fixed.
- **Initial approach:** Check `Height.vesselsOverlapZ` (or `apex` tolerance) in `WarpSpawner.check()`, plumb `destApex` through `mapTransitions.lua` / `PlayState` / `Realm:loadMap`, clear all transient input/combat fields inside `Player:resetForMap()`, and add a dirty-map guard before `loadMap` in dev/editor sessions (prompting Save / Discard / Cancel).

### [x] 1.4 Pause Clock Separation (`Flux` Tweens)
- **What it is:** `Flux.update(dt)` runs unconditionally at the top of `love.update(dt)` in [main.lua](main.lua), even while `MenuState` or `EditorState` is pushed on top of `PlayState`.
- **Why it matters:** Any world/combat/cutscene tween running through global `Flux` keeps advancing while the game is paused, causing desynced timers or animations when resuming.
- **Initial approach:** Split tweens into two `Flux.group()` instances: `GWorldFlux` (ticked only inside `PlayState:update(dt)` and frozen during hitstop/pause) and `GUiFlux` (ticked in `main.lua` for menu/transition animations).

### [x] 1.5 Runtime `NavGraph` Invalidation & NPC Navigation Polish
- **What it is:** [NavGraph.lua](src/realm/NavGraph.lua) is bound on map load/edit, but `NavGraph:invalidate()` has zero runtime call sites—so destroyed crates, opened doors, or toggled bridges leave stale paths. Additionally, `isWalkableLine` casts a single centerline ray (no collider-radius sweep), paths follow raw cell centers (no string-pulling), `NpcChaseState` has no stuck recovery, and unreachable goals return `nil` instead of a closest partial path.
- **Why it matters:** Once destructible props, switches/doors, and multi-elevation encounters exist, NPCs will walk into closed doors, stall around broken crates, or drop aggro awkwardly at ledges.
- **Initial approach:** Track a `revision` counter on `NavGraph` so NPCs detect rebuilds without pub/sub boilerplate; call `invalidate()` (or update resting-obstacle occupancy) when solid husks spawn/move/break/toggle; upgrade `isWalkableLine` to 3 parallel rays (`center ± radius`) + greedy string-pulling on same-height walk segments; return best-effort closest node when unreachable; and add a short expiring stuck-node blacklist in `NpcChaseState`.

---

## Phase 2 — Application & Engine Plumbing

*Foundational app systems that make Dalbit Ninja feel like a complete, self-contained game.*

### [x] 2.1 Persistent Settings & Versioned Save System
- **What it is:** Currently nothing persists across launches except `MapData:save()`. Volume, fullscreen, VSync, and `showFPS` reset every restart, and gameplay has no save slots, checkpoints, inventory, or world-state storage.
- **Why it matters:** Required for real player progression, persistent chests/switches/triggers, and basic desktop-app expectations.
- **Initial approach:** Start small with two separate modules under `src/engine/` (reusing `MapData:save`'s atomic temp-file-rename pattern via `love.filesystem` and `serialize.lua` or vendored JSON):
  - `Settings`: diff-only persistence (`diff(current, defaults)`) so future default changes flow cleanly to existing players; guard programmatic `love.window.setMode` calls so fullscreen toggles don't overwrite saved window size.
  - `Save`: versioned slot format (`format = 1` + sequential `migrations` table, refusing newer formats) storing checkpoint (`map`, `x`, `y`, `apex`), player stats/inventory, and generic `states` buckets (`chests`, `levers`, `triggers`, `visited`, `defeated`) keyed by entity `uid`.

### [x] 2.2 Audio Engine Upgrade (Pooling, Buses, Streaming Music, Pitch)
- **What it is:** [audio.lua](src/engine/audio.lua) is currently 28 lines caching one static `Source` per path, so replaying an SFX cuts off the previous voice. There are no volume channels, streaming music support, pitch randomization, or UI cues.
- **Why it matters:** Combat, footsteps, destructibles, menus, and ambient music all overlap continuously; single-source playback breaks immediately as soon as you add real sound design.
- **Initial approach:** Expand `src/engine/audio.lua` with: (1) per-sound voice pool via `template:clone()` capped at `maxVoices` (e.g. 8, stealing oldest), (2) named volume buses (`master`, `sfx`, `music`, `ambience`, `ui`) synced live to `Settings`, (3) `pitch` + `pitchVariance` randomization (also closes the combat hit-sound TODO), (4) looping handle return + `stopAll(bus?)`, and (5) streaming music track player with clean fade-out/swap on map transitions. Skip 3D positional attenuation unless needed later.

### [x] 2.3 Configurable Input, Rebinding, Controller Support & Live Prompts
- **What it is:** Keybinds are hardcoded globals in [constants.lua](src/constants.lua), `t.modules.joystick = false` in [conf.lua](conf.lua), arrow keys don't move the player (menus only), throw defaults to Command (`lgui`/`rgui`), the Controls menu is read-only, and on-screen prompts hardcode key strings.
- **Why it matters:** Players expect remappable keys and gamepad support, and any tutorial/callout/interaction prompt should automatically display the player's actual binding (and active device: KBM vs. controller).
- **Initial approach:** Keep `src/engine/input.lua`'s strong `GAMEPLAY`/`UI`/`EDITOR` context stack and virtual test hooks. Move bindings into a defaults table + diff-persisted user override table in `Settings`, clean up default bindings (add arrow movement option, move throw off Command), enable joystick in `conf.lua` with automatic KBM↔gamepad device detection, add a binding-capture modal in `MenuState`, and add a tiny `Input.getPromptLabel(action)` helper (supporting `{{input:action}}` tokens in dialogue/UI strings).

### [x] 2.4 Named Timers, Cooldowns & Multi-Action / Jump Buffering
- **What it is:** `Player` currently manages timers as ad-hoc float fields (flagged as a TODO in [Player.lua:617](src/vessel/soul/player/Player.lua#L617)), buffers only a single melee/throw action (`bufferedAction`), drops jumps pressed a few frames before landing, and has no coyote time.
- **Why it matters:** Adding dodge, dash, combos, invulnerability classes, and status timers with ad-hoc float fields becomes brittle fast, and jump buffering + coyote time make 2.5D platforming dramatically more forgiving and responsive.
- **Initial approach:** Add a lightweight `Timer` / cooldown utility under `src/engine/` (supporting named countdowns, `onTrigger`, `onFinish`, and cooldown queries), upgrade `Player`'s buffer to a small keyed buffer with context-sensitive TTLs (including airborne jump buffering for ~`0.12s` before landing), and add a short coyote-time grace window (~`0.08–0.10s`) when walking off ledges.

---

## Phase 3 — World Interactivity & Storytelling Systems

*The primitives that let you build adventures, puzzles, and stories purely in data and the editor.*

### [ ] 3.1 Trigger, Spatial Sensor & Conditional-Spawn System
- **What it is:** No generic way to connect world events (e.g., flip a lever or step into a room → raise a bridge, open a gate, spawn an ambush, reveal a hidden path, or show a one-time callout).
- **Why it matters:** Without triggers and sensors, every puzzle or scripted encounter requires custom one-off Lua code instead of declarative map wiring.
- **Initial approach:** Store persistent trigger booleans in `Save` (`triggers[uid]`), add a `MapData.sensors` / `MapData.markers` layer (elevation-aware trigger rectangles with `uid`, `trigger`, `once`, plus proximity `callout` markers with `startRadius`/`exitRadius` hysteresis), and support `requireTrigger` (and optional inverted `!trigger`) on spawned husks, souls, stickers, and bridges. Broadcast `Events.REALM_TRIGGER_CHANGED` via `Herald` so listening entities react immediately and trigger `NavGraph:invalidate()` when solidity changes.

### [ ] 3.2 Composable Prop Behaviors (on `Husk`)
- **What it is:** `Husk` currently supports only a single `onInteract` callback ([props.lua](src/vessel/husk/scantlings/props.lua) already has a `TODO` on `littleChest` for reusable `behaviors/`). There are no destructibles, loot drops, collectibles, switches/levers, traps, checkpoints, or managed fire effects.
- **Why it matters:** Composable behaviors let you assemble chests, pots, barrels, switches, campfires, spikes, cuttable grass, and shrines purely through scantling declarations and per-instance map `props`.
- **Initial approach:** Add a `src/vessel/husk/behaviors/` folder and allow `HuskScantlingSpec.behaviors = { ... }` to attach small, orthogonal behavior tables (`onInit`, `onUpdate`, `onInteract`, `onHurt`, `onDestroy`) to any `Husk`. Start with the high-leverage set:
  - `container` (reads/writes `Save` chest bucket by `uid`, swaps frame, spawns cargo)
  - `damageable` (attaches `HurtBox`, HP, chip/break debris burst + optional cargo)
  - `collectible` (short `"ghost"` spawn window so burst drops don't jam, hover bob, magnet pull to player, calls `Save.unlock` / inventory add)
  - `switch` / `lever` (persists state by `uid`, toggles linked trigger)
  - `hazard` / `floorTrap` (trigger sensor + recurring/timed strike hitbox)
  - `checkpoint` (hysteresis proximity radius + saves checkpoint)
  - `cuttable` (optional foliage slicing on melee overlap)
  - `carry` (optional pick-up/carry/drop if puzzle props need it)

### [ ] 3.3 Single-Target Interaction Prompt, Dialogue & Cutscene Runtime
- **What it is:** `Player:interact()` currently invokes `interact()` on *every* overlapping interactable in a forward circle with zero on-screen affordance (two adjacent chests both open on one press). There is no reusable dialogue box/bubble or cutscene sequencer (only bespoke Hanok modal panels and a registered `"dialogue"` font).
- **Why it matters:** You need a clean, safe way to talk to NPCs, read signs, inspect objects, and run simple story beats (camera pan to an opening door, NPC walk-up, short conversations) purely from data.
- **Initial approach:**
  - **Interaction arbitration:** Continuously track the single closest valid interactable (matching elevation/LOS, reusing Hanok's scoring idea) and render a world-space prompt badge with `Input.getPromptLabel("interact")`.
  - **Dialogue:** Push a lightweight `DialogueState` (or overlay controller) with paginated typewriter text, speaker name/portrait support, advance/skip on confirm, and safe gameplay pause/invulnerability during dialogue (plus a brief post-close grace window so nearby enemies can't cheap-shot the player on frame 1 after closing).
  - **Cutscene:** Build a small step-based `Cutscene` runner supporting `lockPlayer`, `moveActor`, `dialogue`, `panCamera` (with `delay`/`hold`/target/rollback-safe `onCancel`), `setTrigger`, and clean camera-smoother restoration on exit or abort.

### [ ] 3.4 Gameplay Terrain Fields (Water, Fluids, Hazards) & Surface Physics
- **What it is:** Dual-grid terrain (`src/tilemap/terrain.lua`) currently paints visual tiles only (`dirt`, `dirtDark`, `sand`). There is no spatial-hashed gameplay field layer for water/wading/deep liquids, ice, mud, or floor hazards (also tracked in `TODO.md`).
- **Why it matters:** Bridges, rivers, ponds, shrines, and environmental hazards are core to top-down adventure level design—and Moonshire's mask-driven field generation guarantees visual shorelines and collision/wading fields never drift out of sync.
- **Initial approach:** Derive spatial-hashed field shapes directly from the dual-grid 4-bit corner masks in `MapCompiler` (e.g. `water`, `deepWater`, `ice`, `hazard`). Implement Moonshire's `coversTerrain` rule in `MapQuery`: if a higher bridge/platform covers `(x, y)` below the actor's elevation, suppress lower fluid/hazard fields underneath. Add simple surface movement profiles (`ground`, `air`, `water`, `ice`) on `Soul`/`Vessel` plus deep-water immersion depth (shrinking collider `zHeight` and clipping drawn feet via shader).

### [ ] 3.5 Multi-Map World Graph & Named Spawn Markers
- **What it is:** Map links live in a 2-entry table in [mapTransitions.lua](src/realm/mapTransitions.lua) using raw pixel destinations. There is no named spawn-point system, visited-map tracker, or world-connection manifest.
- **Why it matters:** Raw pixel coordinates break whenever you shift a doorway by two tiles in the editor, and world progression/maps need to know which rooms exist and have been visited.
- **Initial approach:** Add named `spawnPoints` (`{ id = "from_tent", x, y, apex, facing }`) inside each map's `MapData`, let warps target `(destMap, destSpawnId)` with validation at load time, and track `visitedMaps` in `Save`. Keep Hanok's bespoke star-map/berth system as-is and let it reference the same map metadata where helpful.

---

## Phase 4 — Character Lifecycle, Combat Feel & Optional Visual Engine

*Finish the player/combat loop and any rendering capabilities your world design calls for.*

### [ ] 4.1 Finite Health, Death/Respawn Lifecycle & Core Gameplay HUD
- **What it is:** `Player.lua:767` sets `health = math.huge`; `Player:hurt` never checks `isDead()`; `Soul:hurt` calls `markForRemoval()` immediately with no death sequence; and `PlayState` renders no general gameplay HUD (only Hanok tags).
- **Why it matters:** Without finite HP, a clean death/respawn flow, and a HUD showing health/equipment, combat stakes and progression can't be tested or played for real.
- **Initial approach:** Restore finite player HP, add a terminal `PlayerDeadState` (locks all input/interactions/warps, plays brief knockback/collapse sequence, fades via `Transition`, respawns player at last checkpoint with full HP and clean state reset), add a brief enemy death effect/burst on lethal hits (`TODO.md`), and build a minimal Apollo-themed HUD in `PlayState` (health hearts/pips, equipped melee/ranged slots, active interaction prompt).

### [ ] 4.2 Movement Verbs & Combat Depth
- **What it is:** `Player` currently has 5 states (`idle`, `walk`, `hurt`, `melee`, `throw`), a single melee swing alternating sweep direction, blind constant windup lunge, no dodge/dash (even though `"phasing"` already exists in [physicsIgnore.lua](src/engine/physicsIgnore.lua)), no melee recoil/wall clanks, no recurring/radial hitboxes for area hazards, and `Soul:applyKnockback` overwrites velocity instead of raising momentum.
- **Why it matters:** Locking in the core movement & combat verbs *before* designing levels ensures jump distances, dash gaps, enemy HP, and arena sizes are tuned to the real moveset.
- **Initial approach:** Implement only the verbs that fit Dalbit Ninja's feel—recommended core set:
  - **Dodge / Dash state** consuming `"phasing"` tag + separate `"dodge"` vs `"damage"` invulnerability class.
  - **Directional knockback floor** (`raiseMomentum` projection so weak overlapping hits never cancel strong knockback).
  - **Declarative melee combo chains** (`steps = { ... }` + `comboWindow`), **single-tick attacker recoil**, and **wall-contact clank** (`world:queryBoundingBox` / raycast contact spark + SFX, already in `TODO.md`).
  - **Recurring & radial hitboxes** (`repeatInterval` per-target cooldowns + radial push direction) so fire, traps, and slams work cleanly inside `Combat`.
  - *(Optional if your world uses them)*: ladder climbing (wall stickers + `PlayerClimbState`), enemy stomp rebound (extending `Height.tryTopBounce`), crouch/sprint, air juggle/loft.

### [ ] 4.3 Dynamic Lighting, Palette Swapping & Screen Transitions *(As Needed for World Design)*
- **What it is:** [shaders.lua](src/engine/shaders.lua) currently has only `whiteout`, `surfaceMaskEncode`, and `shadowMask`; [transition.lua](src/engine/transition.lua) has black `fade` only.
- **Why it matters:** If your world has caves, night scenes, torches, customizable ninja/NPC palettes (`TODO.md`), or water immersion, adding these shader hooks once prevents art workarounds later.
- **Initial approach:** Add a small composable shader module or dedicated shaders for: (1) runtime color-swap (`colorReplace` up to 8–16 palette pairs), (2) immersion bottom-clip for water wading, (3) optional point-light + darkness vignette overlay (using Moonshire's additive-then-tinted formula so lights brighten without darkening saturated sprites), and (4) `wipe` / stencil `iris` variants in `transition.lua`.

---

## Phase 5 — In-Game Map Editor UI & Robustness Overhaul

*Dedicated focus area: you already have solid editing plumbing—now make it genuinely nice to look at, fast to navigate, and capable of authoring entire maps without hand-editing Lua.*

### Current Baseline ([EditorState.lua](src/state/game/EditorState.lua))
- **Works today:** `F5` atomically saves deterministic Lua to `maps/<name>.lua` with a `*` dirty flag; 5 tools (`block`, `terrain`, `sticker`, `husk`, `soul`); 64-step coalesced undo/redo; surface-height eyedropper (`P`, incl. wall faces); floating toggle (`F`); brush size & `zSpan`; live autotile previews; Y-sorted real inert spawn ghosts; free-pan camera (`WASD`).
- **Missing / rough today:** Only a 2-line keyboard-shortcut HUD bar; blind `[`/`]` item cycling with zero visual thumbnails; no select/move/inspect tool for existing entities; cannot author warps, spawn points, barriers, sensors/triggers, markers, wall stickers, or map properties; no map switcher / create-new-map; no unsaved-changes confirmation when playtesting into a warp.

### [ ] 5.1 Reusable UI Primitives (Shared by Editor & Game Screens)
- **What it is:** [MenuView.lua](src/ui/MenuView.lua) currently only renders centered 1D rows (`button`, `slider`, `choice`, `info`). Both a clean Map Editor UI and future game screens (Inventory, Keybinds, Settings, Debug panel) need richer reusable widgets.
- **Why it matters:** Building a small, cohesive widget kit once in `src/ui/` styled with your existing Apollo `NineSlice` Paper/Hologram themes avoids one-off coordinate math and keeps editor and game UI crisp and consistent.
- **Initial approach:** Add lightweight composable containers/widgets under `src/ui/`: anchored side/bottom panels (with mouse hit-testing that blocks world clicks underneath), scrollable thumbnail/icon grids, clickable toolbars with tooltips, dropdowns/popouts, toggle pills, and simple text/number input fields.

### [ ] 5.2 Editor Visual UI & Ergonomics
- **What it is:** Replacing the 2-line hotkey bar and blind `[`/`]` cycling with a clean, visual, mouse-friendly editor chrome (keeping every keyboard shortcut working as a fast path).
- **Why it matters:** When you spend dozens of hours building maps, fighting a debug text bar kills creative flow.
- **Initial approach:** Wait for your specific UI layout ideas before locking down the design—default starting blueprint to iterate on:
  - Compact top/left **tool dock** (clickable icons + hotkey badges + undo/redo/save/playtest buttons + clear dirty indicator).
  - Collapsible **visual asset drawer** (scrollable thumbnail grid for materials, terrain, stickers, husks, souls—rendered from real sprites/tilesets, filterable by tag/category).
  - Compact **context bar** for active tool options (working `apex` stepper + eyedropper, brush size, `zSpan`, floating toggle, erase toggle, grid toggle, flip X/Y).
  - **Map switcher & New Map dialog** + **Map Properties drawer** (weather, music, `groundBlock`, dimensions, `defaultSpawn`).

### [ ] 5.3 Selection, Move, Entity Inspector & Full Authoring Coverage
- **What it is:** Adding the missing editing operations so you never have to drop into a text editor to finish a map.
- **Why it matters:** Once triggers, chests, NPCs, warps, and barriers exist, you need to wire them together visually in-place.
- **Initial approach:**
  - Add a **Select / Inspect tool** (click any placed husk, soul, warp, sensor, or marker to highlight it, drag-move it, delete it cleanly, or edit its `uid` and `props` in a side inspector—e.g. chest loot, linked trigger UID, facing, dialogue ID, warp destination).
  - Add editor tools/layers for **Warps & Spawn Points**, **Barriers**, **Trigger Sensors & Callout Markers**, and **Wall-Mounted Stickers** (with flip toggles).
  - Add **unsaved-changes protection** (prompting Save / Discard / Cancel before switching maps or when warping away during playtest) and a quick **Map Validation** pass on save (flagging broken warp targets, duplicate `uid`s, or missing scantling IDs).

---

## Engineering Exit Gate ("Done Enough for Full-Time Game Design")

Once every box below can be built on **one ugly temporary test map** using *only* the in-game editor and declarative scantlings—with **zero edits to shared engine code**—the engineering phase is done:

- [ ] A **persistent lever/switch** wired to a **door or bridge** (triggers + `uid` + runtime `NavGraph` invalidation).
- [ ] A **destructible prop** dropping a **collectible** + a **persistent chest** (composable behaviors + save bucket).
- [ ] A **friendly NPC** with **paginated dialogue** and a short **camera pan/cutscene** (single-target prompt + safe input lock).
- [ ] A **hostile enemy** that can **kill the player** (clean checkpoint respawn) and **be killed** reliably with melee and shurikens across cover and frame rates.
- [ ] **Water + a bridge + multiple elevations** (mask-driven terrain fields + `coversTerrain` occlusion).
- [ ] A **checkpoint** and an **elevation-aware warp** to a second map (clean input reset, unsaved-editor guard, full state preserved across save → quit → relaunch).
