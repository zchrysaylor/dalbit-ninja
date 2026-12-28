--- Centralized dependency loader. Required once from main.lua.
--- Loads all third-party libraries, game modules, and assets into globals so
--- consuming files never need to require them individually.

-- animation library
-- https://github.com/kikito/anim8
Anim8 = require("lib.anim8.anim8")

-- tween library
-- https://github.com/rxi/flux
Flux = require("lib.flux.flux")
-- gameplay tweens: ticked by Realm:update, frozen by menus, the editor, transitions, and hitstop
GWorldFlux = Flux.group()
-- menu and transition tweens: ticked every frame in love.update
GUiFlux = Flux.group()

require("src.constants")
Util = require("src.util")

Timers = require("src.engine.timers")
Storage = require("src.engine.storage")
Audio = require("src.engine.audio")
Collision = require("src.engine.collision")
Events = require("src.engine.events")
Input = require("src.engine.input")
Lens = require("src.engine.lens")
View = require("src.engine.view")
Fonts = require("src.engine.fonts")
Physics = require("src.engine.physics")
Height = require("src.engine.height")
Herald = require("src.engine.herald")
Tag = require("src.engine.tag")
Debug = require("src.engine.dbg") -- depends on Herald & Events; must be loaded after
Settings = require("src.engine.settings") -- depends on Input; must be loaded after
Save = require("src.engine.save")
Transition = require("src.engine.transition")
Weather = require("src.engine.weather")

NineSlice = require("src.ui.NineSlice")
MenuView = require("src.ui.MenuView")

RangedAim = require("src.combat.rangedAim")
ProjectileFlight = require("src.combat.projectileFlight")
Damage = require("src.combat.damage")
Hitbox = require("src.combat.Hitbox")
HurtBox = require("src.combat.HurtBox")
Combat = require("src.combat.Combat")
Melee = require("src.combat.melee")
WeaponRegistry = require("src.combat.weaponRegistry") -- weapon data reads Damage.TYPES; must be loaded after

SurfaceProfile = require("src.vessel.surfaceProfile")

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

Vessel = require("src.vessel.Vessel")
Soul = require("src.vessel.soul.Soul")
Player = require("src.vessel.soul.player.Player")
Npc = require("src.vessel.soul.npc.Npc")
Husk = require("src.vessel.husk.Husk")
Projectile = require("src.vessel.husk.Projectile")
SoulRegistry = require("src.vessel.soul.soulRegistry")
HuskRegistry = require("src.vessel.husk.huskRegistry")

MapData = require("src.tilemap.MapData")
MapData.setDefaultPropsLookup(function(kind, id)
    local registry = kind == "husks" and HuskRegistry or SoulRegistry
    local scantling = registry and rawget(registry, id)
    return scantling and scantling.props or nil
end)
MapQuery = require("src.tilemap.MapQuery")
TileAtlas = require("src.tilemap.TileAtlas")
MapCompiler = require("src.tilemap.MapCompiler")
TileRenderer = require("src.tilemap.render.TileRenderer")

MapTransitions = require("src.realm.mapTransitions")
Triggers = require("src.realm.triggers")
SensorSystem = require("src.realm.SensorSystem")
CalloutSystem = require("src.realm.CalloutSystem")
WorldGraph = require("src.realm.worldGraph")

InteractionResolver = require("src.story.InteractionResolver")
Dialogue = require("src.story.Dialogue")
Cutscene = require("src.story.Cutscene")

NavGraph = require("src.realm.NavGraph")
Realm = require("src.realm.Realm")
WallSpawner = require("src.realm.spawners.WallSpawner")
WarpSpawner = require("src.realm.spawners.WarpSpawner")
SoulSpawner = require("src.realm.spawners.SoulSpawner")
HuskSpawner = require("src.realm.spawners.HuskSpawner")
ProjectileSpawner = require("src.realm.spawners.ProjectileSpawner")

StateStack = require("src.state.StateStack")
StateMachine = require("src.state.StateMachine")
StartState = require("src.state.game.StartState")
PlayState = require("src.state.game.PlayState")
MenuState = require("src.state.game.MenuState")
UnsavedMapState = require("src.state.game.UnsavedMapState")
EditorState = require("src.state.game.EditorState")
HanokState = require("src.state.game.HanokState")
DialogueState = require("src.state.game.DialogueState")

---@type table<string, love.Image> Global image table.
GArt = {
    ["ninja-chest-little-blue-closed"] = love.graphics.newImage(
        "art/sprites/objects/ninja-chest-little-blue-closed.png"
    ),
    ["ninja-chest-little-blue-open"] = love.graphics.newImage("art/sprites/objects/ninja-chest-little-blue-open.png"),
    ["potted-plant"] = love.graphics.newImage("art/sprites/potted-plant.png"),
    ["ninja-tent"] = love.graphics.newImage("art/sprites/objects/ninja-tent.png"),
    ["ninja-tent-overhang"] = love.graphics.newImage("art/sprites/objects/ninja-tent-overhang.png"),
    ["ninja-boulder-large"] = love.graphics.newImage("art/sprites/objects/ninja-boulder-large.png"),
    ["ninja-roasting-spit"] = love.graphics.newImage("art/sprites/objects/ninja-roasting-spit.png"),
    ["ninja-campfire-pit"] = love.graphics.newImage("art/sprites/objects/ninja-campfire-pit.png"),
    ["ninja-mossy-log"] = love.graphics.newImage("art/sprites/objects/ninja-mossy-log.png"),
    ["ninja-camp-log"] = love.graphics.newImage("art/sprites/objects/ninja-camp-log.png"),
    ["ninja-notched-stump"] = love.graphics.newImage("art/sprites/objects/ninja-notched-stump.png"),
    ["ninja-large-stump"] = love.graphics.newImage("art/sprites/objects/ninja-large-stump.png"),
    ["ninja-camp-tub"] = love.graphics.newImage("art/sprites/objects/ninja-camp-tub.png"),
    ["ninja-log-stool"] = love.graphics.newImage("art/sprites/objects/ninja-log-stool.png"),
    ["ninja-chopping-stump"] = love.graphics.newImage("art/sprites/objects/ninja-chopping-stump.png"),
    ["ninja-supply-sack"] = love.graphics.newImage("art/sprites/objects/ninja-supply-sack.png"),
    ["ninja-boots"] = love.graphics.newImage("art/sprites/objects/ninja-boots.png"),
    ["shadow-small"] = love.graphics.newImage("art/sprites/shadow-small.png"),
    ["shadow-medium"] = love.graphics.newImage("art/sprites/shadow-medium.png"),
    ["shadow-large"] = love.graphics.newImage("art/sprites/shadow-large.png"),
    ["shadow-xlarge"] = love.graphics.newImage("art/sprites/shadow-xlarge.png"),
    ["shadow-box-small"] = love.graphics.newImage("art/sprites/shadow-box-small.png"),
    ["shadow-box-medium"] = love.graphics.newImage("art/sprites/shadow-box-medium.png"),
    ["shadow-box-large"] = love.graphics.newImage("art/sprites/shadow-box-large.png"),
    ["shadow-wide-small"] = love.graphics.newImage("art/sprites/shadow-wide-small.png"),
    ["shadow-wide-medium"] = love.graphics.newImage("art/sprites/shadow-wide-medium.png"),
    ["shadow-wide-large"] = love.graphics.newImage("art/sprites/shadow-wide-large.png"),
    ["shadow-wide-xlarge"] = love.graphics.newImage("art/sprites/shadow-wide-xlarge.png"),
    ["sprite-camo-red"] = love.graphics.newImage("art/sprites/camo-red.png"),
    ["sprite-ninja-mage-black"] = love.graphics.newImage("art/sprites/ninja-mage-black.png"),
    ["sprite-player"] = love.graphics.newImage("art/sprites/player-v2.png"),
    ["shuriken"] = love.graphics.newImage("art/sprites/shuriken.png"),
    ["tiles-field"] = love.graphics.newImage("art/tiles/field.png"),
    ["tiles-relief"] = TileAtlas.loadRelief(),
    ["tiles-floor"] = love.graphics.newImage("art/tiles/floor.png"),
    ["tiles-nature"] = love.graphics.newImage("art/tiles/nature.png"),
    ["tiles-camp"] = love.graphics.newImage("art/tiles/camp.png"),
    ["tiles-floor-detail"] = love.graphics.newImage("art/tiles/floor-detail.png"),
    ["joseon-giwa-courtyard"] = love.graphics.newImage("art/tiles/giwa/joseon-giwa-courtyard.png"),
    ["joseon-giwa-exteriors"] = love.graphics.newImage("art/tiles/giwa/joseon-giwa-exteriors.png"),
    ["joseon-giwa-exteriors-soft"] = love.graphics.newImage("art/tiles/giwa/joseon-giwa-exteriors-soft.png"),
    ["joseon-giwa-interiors"] = love.graphics.newImage("art/tiles/giwa/joseon-giwa-interiors.png"),
    ["joseon-giwa-interior-kit"] = love.graphics.newImage("art/tiles/giwa/joseon-giwa-interior-kit.png"),
    ["joseon-exteriors"] = love.graphics.newImage("art/tiles/joseon/joseon-exteriors.png"),
    ["joseon-furniture"] = love.graphics.newImage("art/tiles/joseon/joseon-furniture.png"),
    ["joseon-landmarks"] = love.graphics.newImage("art/tiles/joseon/joseon-landmarks.png"),
    ["joseon-props"] = love.graphics.newImage("art/tiles/joseon/joseon-props.png"),
    ["joseon-rooms"] = love.graphics.newImage("art/tiles/joseon/joseon-rooms.png"),
    ["joseon-town"] = love.graphics.newImage("art/tiles/joseon/joseon-town.png"),
    ["joseon-equipment"] = love.graphics.newImage("art/sprites/joseon/joseon-equipment.png"),
    ["joseon-items"] = love.graphics.newImage("art/sprites/joseon/joseon-items.png"),
    ["joseon-weapons"] = love.graphics.newImage("art/sprites/joseon/joseon-weapons.png"),
}

---Load `art/ui/<theme>/<name>.png` files into `GArt["ui-<theme>-<name>"]`.
---@param theme string Theme folder under art/ui/.
---@param names string[] PNG basenames without extension.
local function uiArt(theme, names)
    for _, name in ipairs(names) do
        GArt["ui-" .. theme .. "-" .. name] = love.graphics.newImage("art/ui/" .. theme .. "/" .. name .. ".png")
    end
end
uiArt("paper", {
    "panel",
    "panel-interior",
    "banner",
    "button",
    "button-hover",
    "button-pressed",
    "button-disabled",
    "slider-bar",
    "slider-fill",
    "slider",
    "slider-hover",
    "slider-disabled",
    "arrow-left",
    "arrow-left-hover",
    "arrow-right",
    "arrow-right-hover",
})
uiArt("hologram", {
    "panel",
    "panel-inner",
    "slot",
    "slot-selected",
    "slot-pressed",
    "tab",
    "tab-selected",
    "tag",
    "fillbar-track",
    "fillbar-fill",
    "close",
    "arrow-left",
    "arrow-right",
    "reticle",
})

local function hanokArt(dir, names)
    for _, name in ipairs(names) do
        GArt["hanok-" .. name] = love.graphics.newImage("art/" .. dir .. name .. ".png")
    end
end
hanokArt("tiles/hanok-", { "shaft", "tower", "grounds", "library", "landings" })
hanokArt("tiles/joseon-hanok-", { "bridge", "lofts" })
hanokArt("sprites/hanok/", { "disguises", "console", "altars", "relay", "fittings", "motes", "scanner", "landmarks" })
hanokArt("ui/hanok/", { "controls", "seals" })
GArt["hanok-models"] = love.graphics.newImage("art/sprites/hanok/shell-models.png")
GArt["hanok-seal"] = love.graphics.newImage("art/sprites/hanok/door-seal.png")
GArt["hanok-trim"] = love.graphics.newImage("art/tiles/joseon-hanok.png")
GArt["hanok-rings"] = love.graphics.newImage("art/ui/hanok/coordinate-rings.png")
GArt["hanok-stand"] = love.graphics.newImage("art/ui/hanok/console-stand.png")
GArt["hanok-garden"] = love.graphics.newImage("art/ui/hanok/disguise-garden.png")
GArt["hanok-chart"] = love.graphics.newImage("art/ui/hanok/astral-map.png")

local OPENMONO_REGULAR = "fonts/openmono-kinky/OpenMonoKinky-Regular.ttf"
-- Only draws letters, digits and basic punctuation; other characters come from the fallback.
local KOREAN_CALLIGRAPHY = "fonts/korean-calligraphy/Korean_Calligraphy.ttf"

Fonts.register("title", { path = KOREAN_CALLIGRAPHY, fallback = OPENMONO_REGULAR, baseSize = 11 })
Fonts.register("body", { path = KOREAN_CALLIGRAPHY, fallback = OPENMONO_REGULAR, baseSize = 7.25 })
Fonts.register("dialogue", { path = KOREAN_CALLIGRAPHY, fallback = OPENMONO_REGULAR, baseSize = 8.5 })
Fonts.register("small", { path = KOREAN_CALLIGRAPHY, fallback = OPENMONO_REGULAR, baseSize = 6 })
Fonts.register("debug", { path = OPENMONO_REGULAR, baseSize = 4.5 })
Fonts.register("startTitle", { path = "fonts/ninja-font.ttf", baseSize = 44, pixel = true, lineHeight = 0.7 })
Fonts.register("startPrompt", { path = KOREAN_CALLIGRAPHY, fallback = OPENMONO_REGULAR, baseSize = 8.5 })
Fonts.rebuild(View.getScale())

GTheme = require("src.ui.theme")
GShaders = require("src.engine.shaders")
Weather.configure(GArt["hanok-motes"], 16, {
    rain = { first = 17, count = 40, speed = 110, drift = -25 },
    petals = { first = 9, count = 14, speed = 12, drift = 6, sway = true },
    snow = { first = 13, count = 30, speed = 18, drift = 3 },
    stars = { first = 25, count = 23, speed = -3, drift = 0 },
    butterflies = { first = 29, count = 8, speed = -9, drift = 16, sway = true, fps = 11 },
    ripples = { first = 21, count = 10, speed = 0, drift = 2 },
})
TileAtlas.init()
require("src.vessel.husk.scantlings.scenery").loadArt(GArt)
require("src.vessel.husk.scantlings.props").loadArt(GArt)
