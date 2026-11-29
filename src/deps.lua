--- Centralized dependency loader. Required once from main.lua.
--- Loads all third-party libraries, game modules, and assets into globals so
--- consuming files never need to require them individually.

-- animation library
-- https://github.com/kikito/anim8
Anim8 = require("lib.anim8.anim8")

-- camera library
-- https://github.com/vrld/hump
HumpCamera = require("lib.hump.camera")

-- tween library
-- https://github.com/rxi/flux
Flux = require("lib.flux.flux")

-- Simple Tiled Implementation map library
-- https://github.com/karai17/Simple-Tiled-Implementation
Tiled = require("lib.sti.init")

require("src.constants")
Util = require("src.util")

-- engine-related requires
Collision = require("src.engine.collision")
Events = require("src.engine.events")
Input = require("src.engine.input")
Lens = require("src.engine.lens")
View = require("src.engine.view")
Physics = require("src.engine.physics")
Herald = require("src.engine.herald")
Debug = require("src.engine.dbg") -- depends on Herald & Events; must be loaded after
Transition = require("src.engine.transition") -- depends on Herald & Events; must be loaded after

-- user interface-related requires
NineSlice = require("src.graphics.nineSlice")

-- combat-related requires
Damage = require("src.combat.damage")
Hitbox = require("src.combat.Hitbox")
HurtBox = require("src.combat.HurtBox")
Combat = require("src.combat.Combat")
Melee = require("src.combat.melee")
WeaponRegistry = require("src.combat.weaponRegistry") -- weapon data reads Damage.TYPES; must be loaded after

-- vessel state requires: before vessel classes, which read STATE_NAME for INITIAL_STATE at load time
PlayerIdleState = require("src.vessel.soul.player.states.PlayerIdleState")
PlayerWalkState = require("src.vessel.soul.player.states.PlayerWalkState")
PlayerHurtState = require("src.vessel.soul.player.states.PlayerHurtState")
PlayerMeleeState = require("src.vessel.soul.player.states.PlayerMeleeState")
PlayerThrowState = require("src.vessel.soul.player.states.PlayerThrowState")
NpcIdleState = require("src.vessel.soul.npc.states.NpcIdleState")
NpcWanderState = require("src.vessel.soul.npc.states.NpcWanderState")
NpcChaseState = require("src.vessel.soul.npc.states.NpcChaseState")
NpcReturnState = require("src.vessel.soul.npc.states.NpcReturnState")
NpcHurtState = require("src.vessel.soul.npc.states.NpcHurtState")
HuskIdleState = require("src.vessel.husk.states.HuskIdleState")

-- vessel-related requires
Vessel = require("src.vessel.Vessel")
Soul = require("src.vessel.soul.Soul")
Player = require("src.vessel.soul.player.Player")
Npc = require("src.vessel.soul.npc.Npc")
Husk = require("src.vessel.husk.Husk")
Projectile = require("src.vessel.husk.Projectile")
SoulRegistry = require("src.vessel.soul.soulRegistry")
HuskRegistry = require("src.vessel.husk.huskRegistry")

-- realm-related requires
Realm = require("src.realm.Realm")
MapTransitions = require("src.realm.mapTransitions")
WallSpawner = require("src.realm.WallSpawner")
WarpSpawner = require("src.realm.WarpSpawner")
SoulSpawner = require("src.realm.SoulSpawner")
HuskSpawner = require("src.realm.HuskSpawner")
ProjectileSpawner = require("src.realm.ProjectileSpawner")

-- state machine-related requires
StateStack = require("src.state.StateStack")
StateMachine = require("src.state.StateMachine")
StartState = require("src.state.game.StartState")
PlayState = require("src.state.game.PlayState")
MenuState = require("src.state.game.MenuState")

---@type table<string, love.Image> Global image table.
GArt = {
    ["chest-little-blue"] = love.graphics.newImage("art/husk-chest-little-blue.png"),
    ["sprite-camo-red"] = love.graphics.newImage("art/sprite-camo-red.png"),
    ["sprite-player"] = love.graphics.newImage("art/sprite-player.png"),
    ["panel-wood"] = love.graphics.newImage("art/ninja-theme-wood-panel.png"),
    ["panel-wood-interior"] = love.graphics.newImage("art/ninja-theme-wood-panel-interior.png"),
    ["shuriken"] = love.graphics.newImage("art/Shuriken.png"),
}

---@type table<string, love.Font> Global font table.
GFonts = {
    ["debug"] = love.graphics.newFont("fonts/sproutlands.ttf", 24),
    ["ninjaLarge"] = love.graphics.newFont("fonts/ninja-font.ttf", 36),
    ["ninjaMedium"] = love.graphics.newFont("fonts/ninja-font.ttf", 16),
    ["ninjaSmall"] = love.graphics.newFont("fonts/ninja-font.ttf", 8),
    ["startTitle"] = love.graphics.newFont("fonts/ninja-font.ttf", 220),
    ["startPrompt"] = love.graphics.newFont("fonts/ninja-font.ttf", 20 * 2),
    ["sproutlandsLarge"] = love.graphics.newFont("fonts/sproutlands.ttf", 36),
    ["sproutlandsMedium"] = love.graphics.newFont("fonts/sproutlands.ttf", 20),
    ["sproutlandsSmall"] = love.graphics.newFont("fonts/sproutlands.ttf", 12),
}

GTheme = require("src.graphics.theme")
GShaders = require("src.graphics.shaders")
