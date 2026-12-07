local props = require("src.vessel.husk.scantlings.props")

---Tiled object name -> Husk scantling (see `huskFactory.lua` for type definitions and anchor conventions).
---@type table<string, HuskScantling>
return {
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
}
