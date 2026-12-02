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
MenuView = require("src.ui.MenuView")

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

-- UI theme art; point at another folder under art/ui/ to reskin every menu
local UI_ART_DIR = "art/ui/wood/"

---@type table<string, love.Image> Global image table.
GArt = {
    ["chest-little-blue"] = love.graphics.newImage("art/sprites/chest-little-blue.png"),
    ["sprite-camo-red"] = love.graphics.newImage("art/sprites/camo-red.png"),
    ["sprite-player"] = love.graphics.newImage("art/sprites/player.png"),
    ["shuriken"] = love.graphics.newImage("art/sprites/shuriken.png"),
    ["ui-panel"] = love.graphics.newImage(UI_ART_DIR .. "panel.png"),
    ["ui-panel-interior"] = love.graphics.newImage(UI_ART_DIR .. "panel-interior.png"),
    ["ui-button"] = love.graphics.newImage(UI_ART_DIR .. "button.png"),
    ["ui-button-hover"] = love.graphics.newImage(UI_ART_DIR .. "button-hover.png"),
    ["ui-button-pressed"] = love.graphics.newImage(UI_ART_DIR .. "button-pressed.png"),
    ["ui-button-disabled"] = love.graphics.newImage(UI_ART_DIR .. "button-disabled.png"),
    ["ui-slider"] = love.graphics.newImage(UI_ART_DIR .. "slider.png"),
    ["ui-slider-hover"] = love.graphics.newImage(UI_ART_DIR .. "slider-hover.png"),
    ["ui-slider-disabled"] = love.graphics.newImage(UI_ART_DIR .. "slider-disabled.png"),
    ["ui-arrow-left"] = love.graphics.newImage(UI_ART_DIR .. "arrow-left.png"),
    ["ui-arrow-left-hover"] = love.graphics.newImage(UI_ART_DIR .. "arrow-left-hover.png"),
    ["ui-arrow-right"] = love.graphics.newImage(UI_ART_DIR .. "arrow-right.png"),
    ["ui-arrow-right-hover"] = love.graphics.newImage(UI_ART_DIR .. "arrow-right-hover.png"),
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
    -- drawn at world pixel scale by menus; at 7px with mono hinting every glyph is pixel-crisp
    -- (6px capitals; 8 and 9 render uneven strokes)
    ["sproutlandsUi"] = love.graphics.newFont("fonts/sproutlands.ttf", 7, "mono"),
}

GTheme = require("src.graphics.theme")
GShaders = require("src.graphics.shaders")
