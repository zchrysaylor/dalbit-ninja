local props = require("src.vessel.husk.scantlings.props")

---Map spawn ID -> Husk scantling (see `huskFactory.lua` for type definitions and anchor conventions).
---@class HuskRegistry : TagRegistry
---@field [string] HuskScantling
local registry = {
    pointChest = props.littleChest,
    pointPottedPlant = props.pottedPlant,
    pointTent = props.tent,
    pointBoulderLarge = props.boulderLarge,
    pointRoastingSpit = props.roastingSpit,
    pointCampfirePit = props.campfirePit,
    pointMossyLog = props.mossyLog,
    pointCampLog = props.campLog,
    pointNotchedStump = props.notchedStump,
    pointLargeStump = props.largeStump,
    pointCampTub = props.campTub,
    pointLogStool = props.logStool,
    pointChoppingStump = props.choppingStump,
    pointSupplySack = props.supplySack,
    pointBoots = props.boots,
    pointWoodBridgeH = props.woodBridgeH,
    pointWoodBridgeV = props.woodBridgeV,
    pointClayPot = props.clayPot,
    pointAmberOrb = props.amberOrb,
    pointWoodenSign = props.woodenSign,
    pointLever = props.lever,
    pointShrine = props.shrine,
    pointFloorSpike = props.floorSpike,
}

require("src.vessel.husk.scantlings.scenery").register(registry)
return Tag.attach(registry)
