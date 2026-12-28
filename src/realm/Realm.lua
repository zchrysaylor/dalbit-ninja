local drawLayers = require("src.tilemap.drawLayers")
local Hanok = require("src.game.hanok.Hanok")

---@class TriggerBinding
---@field kind "husks"|"souls" Spawn list this record came from.
---@field record SpawnPointSpec Resolved spawn record (with stable uid).
---@field triggerId? string Parsed trigger id gating this record.
---@field vessel? Vessel Live spawned vessel when currently allowed.

---Active game world container for the current map, physics simulation, entities, combat,
---navigation, weather, and rendering. Owns map lifecycle (`enterMap`/`replaceMapData`/`destroyAll`)
---while persisting the player and Hanok across map loads.
---@class Realm
---@field bgColor number[] Background color of empty tiles (from `mapData.properties.bgColor` or black default).
---@field world love.World Box2D physics world (zero gravity, top-down).
---@field physics physics Physics instance wrapping `self.world`.
---@field combat Combat Hitbox/hurtbox resolver; `self.physics`'s begin/end contact listener.
---@field mapData MapData? Authoritative custom tilemap store.
---@field compiledMap CompiledMap? Latest output of `MapCompiler.compile(self.mapData)`.
---@field mapQuery MapQuery? Runtime spatial query facade combining `mapData`, `compiledMap`, and live platforms.
---@field savedMapSerialized string? Serialized `MapData` snapshot from last load or save (for dirty tracking).
---@field mapDirty boolean Cached dirty flag updated on map edits, undo/redo, load, and save.
---@field walls collider[] Static wall/barrier colliders for the current map.
---@field blockColliders collider[] Static z-ranged block colliders compiled from `self.mapData`.
---@field warps collider[] Warp-trigger colliders for the current map.
---@field touchedWarp WarpDestination? Destination of the warp already triggered; cleared once the player leaves it.
---@field souls Soul[] Souls spawned from the current map's soul layer.
---@field husks Husk[] Husks spawned from the current map's husk layer.
---@field projectiles Projectile[] Active projectiles in the current realm.
---@field player Player The player entity (persists across map loads).
---@field hanok Hanok The Hanok persists across map loads.
---@field weather? WeatherArea Active outdoor weather area from map.properties.weather.
---@field weatherClock number Elapsed seconds driving outdoor weather animation.
---@field tileRenderer TileRenderer Height-aware tile and Vessel renderer.
---@field navGraph NavGraph Lazy height-aware navigation graph for NPC pathfinding.
---@field editorGhost Vessel? Optional inert preview Vessel included in Pass 2 when editing.
---@field editorGhostAlpha number Opacity used for `editorGhost`.
---@field renderGroups RenderGroup[] Reused draw-group list passed to `TileRenderer:draw`.
---@field rangedTargetGroups Vessel[][] Reused candidate target list passed to `RangedAim.resolve`.
---@field heraldGroup HeraldMuster Realm-scoped event subscriptions.
---@field hitstopTimer number Seconds left of the post-hit freeze; the world does not advance meanwhile.
---@field sensorSystem SensorSystem Cell-grid trigger sensor system for the current map.
---@field calloutSystem CalloutSystem World-space proximity callout marker system.
---@field cutscene Cutscene Step-based cutscene sequencer owned by this Realm.
---@field triggerBindings TriggerBinding[] Trigger-gated husk/soul records and their live vessels.
---@field transientHusks Husk[] Runtime transient Husks tracked for oldest-first cap eviction.
---@field interactTarget table? Single resolved interaction target in front of the player.
---@field interactLabel string? Prompt label for `interactTarget`.
---@field dialogueOpener? fun(opts: table) Optional dialogue opener installed by PlayState.
---@field huskBehaviorCtx HuskBehaviorContext Cached behavior callback context shared by all Husks in this Realm.
local Realm = {}
Realm.__index = Realm

local DEFAULT_BG_COLOR = { 0, 0, 0, 1 }
local PRIORITY = drawLayers.PRIORITY

-- light camera kick for hits that freeze the realm (the player's own hurt shake is stronger)
local IMPACT_SHAKE_DURATION = 0.1
local IMPACT_SHAKE_INTENSITY = 1
local IMPACT_SHAKE_SPEED = 0.02
local MAX_TRANSIENT_HUSKS = 24
local STICKER_COMPILE_OPTS = {
    allowSticker = function(spec)
        return Triggers.allows(spec)
    end,
}

---Return the top-level trigger expression gating `record`, if any.
---@param record any
---@return string?
local function recordTriggerExpr(record)
    return type(record) == "table" and record.trigger or nil
end

---Return whether any sticker on `map` is gated by `triggerId`.
---@param map MapData
---@param triggerId string
---@return boolean
local function hasTriggeredSticker(map, triggerId)
    for i = 1, #map.stickers do
        local expr = recordTriggerExpr(map.stickers[i])
        if expr ~= nil and Triggers.parseCondition(expr) == triggerId then
            return true
        end
    end
    return false
end

---Keep the cutscene context pointing at this Realm's live `souls`, `husks`, and `mapQuery`.
---@param realm Realm
---@return nil
local function syncCutsceneActors(realm)
    if realm.cutscene and realm.cutscene.ctx then
        realm.cutscene.ctx.souls = realm.souls
        realm.cutscene.ctx.husks = realm.husks
        realm.cutscene.ctx.mapQuery = realm.mapQuery
    end
end

---Clear any `triggerBindings` entry pointing at `vessel`.
---@param realm Realm
---@param vessel Vessel
---@return nil
local function clearTriggerBindingVessel(realm, vessel)
    for i = 1, #realm.triggerBindings do
        local binding = realm.triggerBindings[i]
        if binding.vessel == vessel then
            binding.vessel = nil
        end
    end
end

---Drop removed husks from `realm.transientHusks` so the transient cap counts only live husks.
---@param realm Realm
---@return nil
local function pruneTransientHusks(realm)
    local live = {}
    for i = 1, #realm.transientHusks do
        local husk = realm.transientHusks[i]
        if not husk:isRemoved() then
            live[#live + 1] = husk
        end
    end
    realm.transientHusks = live
end

---Build the `SoulSpawnContext` passed to `SoulSpawner.spawn` for this Realm.
---@return SoulSpawnContext
function Realm:getSoulSpawnContext()
    return {
        physics = self.physics,
        player = self.player,
        navGraph = self.navGraph,
        openDialogue = function(opts)
            self:openDialogue(opts)
        end,
    }
end

---Return the cached `HuskBehaviorContext` shared by husk behaviors in this Realm.
---@return HuskBehaviorContext
function Realm:getHuskBehaviorContext()
    return self.huskBehaviorCtx
end

---Install the dialogue opener used by `Realm:openDialogue` (wired by `PlayState`).
---@param fn? fun(opts: table)
---@return nil
function Realm:setDialogueOpener(fn)
    self.dialogueOpener = fn
end

---Open a dialogue through the installed opener, or push a `DialogueState` directly.
---@param opts table Dialogue options (pages, speaker, portrait, onClose, etc.).
---@return nil
function Realm:openDialogue(opts)
    if self.dialogueOpener then
        self.dialogueOpener(opts)
    else
        GStateStack:push(DialogueState.new(opts))
    end
end

---Refresh a single Vessel's `supportId` against the active `MapQuery`.
---@param vessel? Vessel
---@return nil
function Realm:refreshVesselSupport(vessel)
    if not vessel or vessel:isRemoved() then
        return
    end
    if not self.mapQuery or vessel.elevation <= 0 then
        vessel.supportId = nil
        return
    end

    local col, row = self.mapQuery:worldToCell(vessel.x, vessel.y)
    local maxApex = Height.floorSteps(vessel.elevation + vessel.z)
    local apex, clusterId = self.mapQuery:surfaceAt(col, row, maxApex)
    if Height.toPixels(apex) == vessel.elevation then
        vessel.supportId = clusterId
    else
        vessel.supportId = nil
    end
end

---Recompute the cached `self.mapDirty` flag against `self.savedMapSerialized`.
---@return nil
function Realm:refreshMapDirty()
    if not self.mapData or not self.savedMapSerialized then
        self.mapDirty = false
        return
    end
    self.mapDirty = self.mapData:serialize() ~= self.savedMapSerialized
end

---Snapshot the current `MapData` as the clean baseline and clear `self.mapDirty`.
---@return nil
function Realm:markMapClean()
    if not self.mapData then
        self.savedMapSerialized = nil
        self.mapDirty = false
        return
    end
    self.savedMapSerialized = self.mapData:serialize()
    self.mapDirty = false
end

---Return true when the active custom `MapData` differs from the last loaded/saved snapshot.
---O(1) cached flag refreshed on commit, undo/redo, load, and save.
---@return boolean
function Realm:isMapDirty()
    return self.mapDirty
end

---Save the active custom `MapData` to `maps/<name>.lua` and reset the dirty snapshot on success.
---@return boolean ok
---@return string pathOrErr
function Realm:saveMap()
    assert(self.mapData, "Realm:saveMap requires a loaded MapData")
    local ok, pathOrErr = self.mapData:save()
    if ok then
        self:markMapClean()
    end
    return ok, pathOrErr
end

---Attach (or clear with `nil`) a translucent editor ghost Vessel rendered inside Pass 2.
---@param vessel? Vessel
---@param alpha? number Opacity in [0, 1] (defaults to 0.5).
---@return nil
function Realm:setEditorGhost(vessel, alpha)
    self.editorGhost = vessel
    self.editorGhostAlpha = alpha or 0.5
end

---Collect active runtime platform decks from live platform Husks (e.g. bridges) and walkableTop props.
---@return PlatformRecord[]
function Realm:collectPlatforms()
    local platforms = {}
    for i = 1, #self.husks do
        local husk = self.husks[i]
        local isTangible = husk:blocksSouls()
        if isTangible and husk.platform then
            local p = husk.platform
            local hx, hy = husk:getPosition()
            local elev = husk.elevation or 0
            platforms[#platforms + 1] = {
                left = hx - p.width / 2,
                right = hx + p.width / 2,
                top = hy - p.height / 2,
                bottom = hy + p.height / 2,
                elevation = elev,
                underside = elev - p.thickness,
                thickness = p.thickness,
                surfaceOnly = p.surfaceOnly,
                isSolidTop = false,
                owner = husk,
            }
        elseif isTangible and husk.walkableTop and husk.colliderWidth > 0 and husk.colliderHeight > 0 then
            local hx, hy = husk:getPosition()
            local baseElev = husk.elevation or 0
            local zHeight = husk.zHeight or 0
            platforms[#platforms + 1] = {
                left = hx - husk.colliderWidth / 2,
                right = hx + husk.colliderWidth / 2,
                top = hy - husk.colliderHeight / 2,
                bottom = hy + husk.colliderHeight / 2,
                elevation = baseElev + zHeight,
                underside = baseElev,
                thickness = zHeight,
                surfaceOnly = false,
                noStepUp = true,
                isSolidTop = true,
                owner = husk,
            }
        end
    end
    return platforms
end

---Return true when `husk` has a live dynamic (pushable) Box2D body.
---@param husk Husk
---@return boolean
local function isDynamicHusk(husk)
    local collider = husk.collider
    return collider ~= nil and not collider:isDestroyed() and collider.body:getType() == "dynamic"
end

---Spawn every record, resolving a stable `uid` when `map` is given (barriers have no identity).
local function spawnAll(spawner, context, records, map)
    local list = {}
    for _, record in ipairs(records) do
        local vessel = spawner.spawn(context, map and map:withUid(record) or record)
        if vessel then
            list[#list + 1] = vessel
        end
    end
    return list
end

---Spawn every record of `kind` that is currently allowed by its trigger condition, returning bindings
---for trigger-gated records so later trigger changes can spawn or despawn them.
---@param realm Realm
---@param kind "husks"|"souls"
---@param map MapData
---@return TriggerBinding[]
local function spawnTriggerKind(realm, kind, map)
    local bindings = {}
    local records = map.spawns[kind] or {}
    for i = 1, #records do
        local record = map:withUid(records[i])
        local expr = recordTriggerExpr(record)
        if expr ~= nil then
            local triggerId = Triggers.parseCondition(expr)
            if triggerId ~= nil then
                ---@type TriggerBinding
                local binding = {
                    kind = kind,
                    record = record,
                    triggerId = triggerId,
                    vessel = nil,
                }
                if Triggers.allows(record) then
                    local vessel = realm:spawnMapRecord(kind, record, true)
                    if vessel and not vessel:isRemoved() then
                        binding.vessel = vessel
                    end
                end
                bindings[#bindings + 1] = binding
            end
        else
            realm:spawnMapRecord(kind, record, true)
        end
    end
    return bindings
end

---Install a map's spawns, weather, and compiled geometry. Destroys existing map entities first
---and leaves player placement and camera reset to `enterMap`. Edits and undo use `refreshEdit`.
---@param map MapData
---@param opts? {markClean?: boolean}
---@return nil
function Realm:replaceMapData(map, opts)
    self:destroyAll()
    self.mapData = map
    self.bgColor = map.properties.bgColor or DEFAULT_BG_COLOR
    local spawns = map.spawns
    self.walls = spawnAll(WallSpawner, self.physics, spawns.barriers)
    self.warps = spawnAll(WarpSpawner, self.physics, spawns.warps, map)

    self.souls = {}
    self.husks = {}
    syncCutsceneActors(self)
    self.triggerBindings = {}
    local bindings = {}
    local function appendBindings(list)
        for i = 1, #list do
            bindings[#bindings + 1] = list[i]
        end
    end
    appendBindings(spawnTriggerKind(self, "souls", map))
    appendBindings(spawnTriggerKind(self, "husks", map))
    self.triggerBindings = bindings

    self.sensorSystem = SensorSystem.new(map.sensors, map)
    local markers = {}
    for i = 1, #map.markers do
        markers[i] = map:withUid(map.markers[i])
    end
    self.calloutSystem = CalloutSystem.new(markers)
    self.transientHusks = {}
    self.interactTarget = nil
    self.interactLabel = nil

    local mapW, mapH = map:getPixelDimensions()
    self.weather = map.properties.weather
        and {
            kind = map.properties.weather,
            x = 0,
            y = 0,
            w = mapW,
            h = mapH,
        }
    self.hanok:populate(self)
    self:rebuildMap()
    if opts and opts.markClean then
        self:markMapClean()
    end
end

local function refreshFooting(realm)
    Height.updateFooting(realm.player, realm.mapQuery)
    for _, soul in ipairs(realm.souls) do
        Height.updateFooting(soul, realm.mapQuery)
    end
    for _, projectile in ipairs(realm.projectiles) do
        ProjectileFlight.updateSurface(projectile, realm.mapQuery)
    end
end

---Refresh decks, the shadow mask, footing and navigation after a platform or walkableTop Husk changed.
---@return nil
function Realm:syncPlatforms()
    if not self.mapQuery then
        return
    end
    local decks = self:collectPlatforms()
    self.mapQuery:setPlatforms(decks)
    self.tileRenderer:rebuildSurfaceMask(decks)
    refreshFooting(self)
    self.navGraph:invalidate()
end

---Return whether `vessel` contributes a walkable deck to `collectPlatforms()`.
---@param vessel Vessel
---@return boolean
local function isDeckHusk(vessel)
    return vessel.platform ~= nil or vessel.walkableTop == true
end

---Register a Husk spawned during play, keeping `supportId`, platform decks, and `NavGraph` synced.
---@param husk Husk
---@return nil
function Realm:addHusk(husk)
    table.insert(self.husks, husk)
    self:refreshVesselSupport(husk)
    if isDeckHusk(husk) then
        self:syncPlatforms()
    end
    self.navGraph:markObstaclesChanged()
end

---Spawn a single map spawn record of `kind` using the current Realm contexts and register it.
---Pass `deferSync = true` during bulk spawns or trigger batches when the caller syncs platforms/nav once.
---@param kind "husks"|"souls"
---@param record SpawnPointSpec
---@param deferSync? boolean
---@return Vessel?
function Realm:spawnMapRecord(kind, record, deferSync)
    if kind == "souls" then
        local soul = SoulSpawner.spawn(self:getSoulSpawnContext(), record)
        if soul then
            table.insert(self.souls, soul)
            if self.mapQuery then
                Height.updateFooting(soul, self.mapQuery)
            end
        end
        return soul
    end

    local husk = HuskSpawner.spawn({
        physics = self.physics,
        behaviorCtx = self:getHuskBehaviorContext(),
    }, record)
    if husk then
        if deferSync then
            table.insert(self.husks, husk)
            self:refreshVesselSupport(husk)
        else
            self:addHusk(husk)
        end
    end
    return husk
end

---Spawn a runtime Husk (e.g. behavior cargo or an event request), with optional transient cap eviction.
---@param spec HuskMapObject Spawn spec (`id`, `x`, `y`, optional `props`).
---@param opts? {transient?: boolean}
---@return Husk?
function Realm:spawnRuntimeHusk(spec, opts)
    if type(spec) ~= "table" then
        return nil
    end
    opts = opts or {}

    if opts.transient then
        pruneTransientHusks(self)
        while #self.transientHusks >= MAX_TRANSIENT_HUSKS do
            local oldest = table.remove(self.transientHusks, 1)
            if oldest and not oldest:isRemoved() then
                oldest:markForRemoval()
            end
        end
    end

    local husk = HuskSpawner.spawn({
        physics = self.physics,
        behaviorCtx = self:getHuskBehaviorContext(),
    }, spec)
    if not husk then
        return nil
    end
    self:addHusk(husk)
    if opts.transient and not husk:isRemoved() then
        self.transientHusks[#self.transientHusks + 1] = husk
    end
    return husk
end

---React to a trigger change: spawn/despawn gated records, notify husks, and refresh gated stickers.
---@param triggerId string
---@param value boolean
---@return nil
function Realm:onTriggerChanged(triggerId, value)
    local map = self.mapData
    if not map then
        return
    end

    local deckChanged = false
    local obstacleChanged = false
    for i = 1, #self.triggerBindings do
        local binding = self.triggerBindings[i]
        if binding.triggerId == triggerId then
            if binding.vessel and binding.vessel:isRemoved() then
                binding.vessel = nil
            end
            local allowed = Triggers.allows(binding.record)
            if allowed and binding.vessel == nil then
                local vessel = self:spawnMapRecord(binding.kind, binding.record, true)
                if vessel and not vessel:isRemoved() then
                    binding.vessel = vessel
                    if binding.kind == "husks" then
                        if isDeckHusk(vessel) then
                            deckChanged = true
                        else
                            obstacleChanged = true
                        end
                    end
                end
            elseif not allowed and binding.vessel ~= nil then
                local vessel = binding.vessel
                binding.vessel = nil
                if vessel and not vessel:isRemoved() then
                    vessel:markForRemoval()
                    if binding.kind == "husks" then
                        if isDeckHusk(vessel) then
                            deckChanged = true
                        else
                            obstacleChanged = true
                        end
                    end
                end
            end
        end
    end

    for i = 1, #self.husks do
        local husk = self.husks[i]
        if not husk:isRemoved() and husk.onTriggerChanged then
            husk:onTriggerChanged(triggerId, value)
        end
    end

    if hasTriggeredSticker(map, triggerId) and self.compiledMap then
        MapCompiler.refreshOverlay(map, self.compiledMap, "sticker", STICKER_COMPILE_OPTS)
        self.tileRenderer:refreshOverlay("sticker")
    end

    if deckChanged and self.mapQuery then
        self:syncPlatforms()
    elseif deckChanged or obstacleChanged then
        self.navGraph:markObstaclesChanged()
    end
end

---Apply the same invalidation rules to an editor stroke, its undo, and its redo.
---@param tool EditorTool
---@return nil
function Realm:refreshEdit(tool)
    if tool == "block" then
        self:rebuildMap()
        return
    end

    local map = assert(self.mapData, "Realm:refreshEdit requires active mapData")
    local mapQuery = assert(self.mapQuery, "Realm:refreshEdit requires active mapQuery")
    mapQuery.mapData = map
    if tool == "terrain" or tool == "sticker" then
        local overlayTool = tool == "terrain" and "terrain" or "sticker"
        MapCompiler.refreshOverlay(
            map,
            assert(self.compiledMap, "Realm:refreshEdit requires compiledMap"),
            overlayTool,
            STICKER_COMPILE_OPTS
        )
        self.tileRenderer:refreshOverlay(overlayTool)
    elseif tool == "soul" then
        SoulSpawner.destroyAll(self.souls)
        self.souls = {}
        self.interactTarget = nil
        self.interactLabel = nil
        syncCutsceneActors(self)
        local bindings = {}
        for i = 1, #self.triggerBindings do
            local binding = self.triggerBindings[i]
            if binding.kind ~= "souls" then
                bindings[#bindings + 1] = binding
            end
        end
        for _, binding in ipairs(spawnTriggerKind(self, "souls", map)) do
            bindings[#bindings + 1] = binding
        end
        self.triggerBindings = bindings
    elseif tool == "husk" then
        HuskSpawner.destroyAll(self.husks)
        self.husks = {}
        self.transientHusks = {}
        self.interactTarget = nil
        self.interactLabel = nil
        syncCutsceneActors(self)
        local bindings = {}
        for i = 1, #self.triggerBindings do
            local binding = self.triggerBindings[i]
            if binding.kind ~= "husks" then
                bindings[#bindings + 1] = binding
            end
        end
        for _, binding in ipairs(spawnTriggerKind(self, "husks", map)) do
            bindings[#bindings + 1] = binding
        end
        self.triggerBindings = bindings
        self.hanok:populate(self)
        for _, husk in ipairs(self.husks) do
            self:refreshVesselSupport(husk)
        end
        self.navGraph:bind(mapQuery, self.husks)
        self:syncPlatforms()
    end
    self:refreshMapDirty()
end

---Compile `self.mapData`, build `self.mapQuery`, rebuild z-ranged block colliders and static render batches,
---lift any enclosed actors onto new blocks, and refresh footing and `supportId` for every live Vessel.
---@return nil
function Realm:rebuildMap()
    assert(self.mapData, "Realm:rebuildMap requires a loaded MapData")

    local compiled = MapCompiler.compile(self.mapData, STICKER_COMPILE_OPTS)
    self.compiledMap = compiled

    WallSpawner.destroyAll(self.blockColliders)
    self.blockColliders = {}
    for i = 1, #compiled.colliders do
        self.blockColliders[i] = WallSpawner.spawnBlock(self.physics, compiled.colliders[i])
    end

    local platforms = self:collectPlatforms()
    self.mapQuery = MapQuery.new(self.mapData, compiled, platforms)
    syncCutsceneActors(self)
    self.navGraph:bind(self.mapQuery, self.husks)
    self.tileRenderer:build(compiled, self.mapData.groundBlock, platforms)

    Height.liftEnclosedVessel(self.player, self.mapQuery)
    for _, soul in ipairs(self.souls) do
        Height.liftEnclosedVessel(soul, self.mapQuery)
    end
    for _, husk in ipairs(self.husks) do
        self:refreshVesselSupport(husk)
    end
    refreshFooting(self)
    self:refreshMapDirty()
end

---Load a custom `MapData` room by name, destroying existing map entities first.
---Spawns barriers, warps, souls, and husks from the map definition, compiles geometry/colliders,
---and positions the player at `(destX, destY, destApex)` or `mapData.defaultSpawn`.
---Passing `destX, destY` without `destApex` spawns at height 0 even on plateaus.
---@param mapName string Filename stem under maps/ (e.g. "map-start", "map-tent", "test-plateau")
---@param destX? number Player spawn X in pixels (optional)
---@param destY? number Player spawn Y in pixels (optional)
---@param destApex? integer Player spawn surface height in `TILE_Z` steps (optional)
---@param facing? SpawnFacing Optional player arrival facing direction.
---@return nil
function Realm:loadMap(mapName, destX, destY, destApex, facing)
    self:enterMap(MapData.load(mapName), destX, destY, destApex, facing)
end

---Install an authored map or a generated deck through the same physics and camera reset.
---Passing `destX, destY` without `destApex` spawns at height 0 even on plateaus.
---@param map MapData
---@param destX? number
---@param destY? number
---@param destApex? integer
---@param facing? SpawnFacing Optional player arrival facing direction.
---@return nil
function Realm:enterMap(map, destX, destY, destApex, facing)
    if self.cutscene then
        self.cutscene:cancel()
    end
    local spawnX = destX or map.defaultSpawn.x
    local spawnY = destY or map.defaultSpawn.y
    local spawnApex = destApex or ((destX and destY) and 0 or (map.defaultSpawn.apex or 0))
    self.player:resetForMap(spawnX, spawnY, Height.toPixels(spawnApex), facing)

    self:replaceMapData(map, { markClean = not map.properties.hanok })
    Lens.snapTo(self.player, self.mapQuery, self.hanok:getCameraFocus(self.player))

    Audio.playMusic(map.properties.music)
    Herald.decree(Events.REALM_MAP_ENTERED, self.mapData, self.player)
end

---Resolve `warp` against its destination map's named spawn or coordinates, then enter that map.
---@param warp WarpDestination Warp destination record.
---@return nil
function Realm:loadWarp(warp)
    assert(warp and warp.mapName, "Realm:loadWarp requires a destination map")
    local targetMap = MapData.load(warp.mapName)
    local dest = WorldGraph.resolveDestination(warp, targetMap)
    self:enterMap(targetMap, dest.x, dest.y, dest.apex, dest.facing)
end

---Destroy and remove souls marked pending removal.
---@return nil
function Realm:flushRemovedSouls()
    for i = #self.souls, 1, -1 do
        local soul = self.souls[i]
        if soul.pendingRemoval then
            clearTriggerBindingVessel(self, soul)
            if self.interactTarget == soul then
                self.interactTarget = nil
                self.interactLabel = nil
            end
            soul:destroy()
            table.remove(self.souls, i)
        end
    end
end

---Destroy and remove husks marked pending removal, freeing the decks and nav nodes they held.
---@return nil
function Realm:flushRemovedHusks()
    local removed, removedDeck = false, false
    for i = #self.husks, 1, -1 do
        local husk = self.husks[i]
        if husk.pendingRemoval then
            removed = true
            removedDeck = removedDeck or isDeckHusk(husk)
            clearTriggerBindingVessel(self, husk)
            if self.interactTarget == husk then
                self.interactTarget = nil
                self.interactLabel = nil
            end
            husk:destroy()
            table.remove(self.husks, i)
        end
    end
    if removed then
        pruneTransientHusks(self)
    end
    if removedDeck then
        self:syncPlatforms()
    elseif removed then
        self.navGraph:markObstaclesChanged()
    end
end

---Resolve a ranged aim target against this Realm's `mapQuery` and live damageable entities.
---@param shooter Vessel
---@param mouseX number Aim X in visual world coordinates.
---@param mouseY number Aim Y in visual world coordinates.
---@param launchOffsetZ number
---@param fallbackDirX number
---@param fallbackDirY number
---@return RangedAimTarget
function Realm:resolveRangedAim(shooter, mouseX, mouseY, launchOffsetZ, fallbackDirX, fallbackDirY)
    local groups = self.rangedTargetGroups
    groups[1] = self.souls
    groups[2] = self.husks
    return RangedAim.resolve(shooter, mouseX, mouseY, self.mapQuery, groups, launchOffsetZ, fallbackDirX, fallbackDirY)
end

---Spawn and register a projectile in this realm.
---@param projectileDef ProjectileSpawnDef
---@return nil
function Realm:fireProjectile(projectileDef)
    local spawnedProjectile = ProjectileSpawner.spawn(self.physics, projectileDef, self.mapQuery)
    if spawnedProjectile then
        ProjectileFlight.updateSurface(spawnedProjectile, self.mapQuery)
        table.insert(self.projectiles, spawnedProjectile)
    end
end

---Destroy and remove projectiles marked pending removal.
---@return nil
function Realm:flushRemovedProjectiles()
    for i = #self.projectiles, 1, -1 do
        local projectile = self.projectiles[i]
        if projectile.pendingRemoval then
            projectile:destroy()
            table.remove(self.projectiles, i)
        end
    end
end

---Trigger a map transition event when the player enters a warp.
---Staying on the warp (e.g. after cancelling the unsaved-map prompt) does not trigger it again.
---@return nil
function Realm:checkWarps()
    local warp = WarpSpawner.check(self.player, self.warps, function(expr)
        return Triggers.allows({ trigger = expr })
    end)
    if warp == self.touchedWarp then
        return
    end

    self.touchedWarp = warp
    if warp then
        Herald.decree(Events.REALM_WARP_TRIGGERED, warp)
    end
end

---Update the single interaction target resolved in front of the player.
---Cleared during cutscenes, inside the Hanok interior, or near a Hanok interaction point.
---@return nil
function Realm:updateInteraction()
    if (self.cutscene and self.cutscene:isActive()) or self.hanok:isInterior() or self.hanok:nearby(self.player) then
        self.interactTarget = nil
        self.interactLabel = nil
        return
    end

    self.interactTarget, self.interactLabel = InteractionResolver.resolve(self.player, self.world, self.interactTarget)
end

---React to a landed hit: impactful hits (non-zero hitstop) freeze the realm and kick the camera.
---Overlapping hits keep the longest freeze rather than stacking.
---@param hit DamageHit
---@return nil
function Realm:onHitLanded(hit)
    if hit.hitstopDuration <= 0 then
        return
    end

    self.hitstopTimer = math.max(self.hitstopTimer, hit.hitstopDuration)
    Lens.shake(IMPACT_SHAKE_DURATION, IMPACT_SHAKE_INTENSITY, IMPACT_SHAKE_SPEED)
end

---Advance world tweens, camera follow, entities, physics, and warp handling.
---During hitstop only the camera shake advances, so the frame of impact holds on screen.
---@param dt number Delta time in seconds
---@return nil
function Realm:update(dt)
    if self.hitstopTimer > 0 then
        self.hitstopTimer = math.max(0, self.hitstopTimer - dt)
        Lens.update(dt)
        return
    end

    GWorldFlux:update(dt) -- before caching mapQuery: a tween callback may load another map
    self.cutscene:update(dt) -- also before caching mapQuery: a cutscene callback may load another map

    local mapQuery = self.mapQuery
    if not mapQuery then
        return
    end
    self.navGraph:beginTick()

    self.player:update(dt)
    Height.updateVertical(self.player, dt, mapQuery)

    for _, soul in pairs(self.souls) do
        soul:capturePreviousPosition()
        soul:update(dt)
        Height.updateVertical(soul, dt, mapQuery)
    end

    for _, husk in pairs(self.husks) do
        husk:update(dt)
        if isDynamicHusk(husk) then
            Height.updateVertical(husk, dt, mapQuery)
        end
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:update(dt)
    end

    -- Steps the world and applies deferred top-bounce rebounds before footing so bounced actors stay airborne.
    self.physics:update(dt)

    self.player:syncPosition()
    Height.updateFooting(self.player, mapQuery)
    self.player.surfaceTracker:update(self.player, mapQuery, dt)
    self.player:postPhysicsUpdate(dt)

    for _, soul in pairs(self.souls) do
        soul:syncPosition()
        Height.updateFooting(soul, mapQuery)
        soul.surfaceTracker:update(soul, mapQuery, dt)
        soul:postPhysicsUpdate(dt)
    end

    for _, husk in pairs(self.husks) do
        if isDynamicHusk(husk) then
            husk:syncPosition()
            Height.updateFooting(husk, mapQuery)
        end
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:advance(mapQuery)
    end

    -- Resolve overlaps after position sync so knockback uses current positions (see `Projectile:advance`).
    self.combat:resolve()

    for _, projectile in pairs(self.projectiles) do
        projectile:postPhysicsUpdate(dt)
    end

    if self.sensorSystem then
        self.sensorSystem:update(self.player)
    end
    if self.calloutSystem then
        self.calloutSystem:update(self.player, dt)
    end
    self:updateInteraction()

    Lens.follow(self.player, mapQuery, dt, self.hanok:getCameraFocus(self.player))
    Lens.update(dt)

    if not self.cutscene:isActive() then
        self:checkWarps()
    end
    if self.weather then
        self.weatherClock = self.weatherClock + dt
    end
    self.hanok:update(self, dt)

    self:flushRemovedSouls()
    self:flushRemovedHusks()
    self:flushRemovedProjectiles()
end

---Render the current map layers, Y-sorted vessels, and optional debug overlays.
---Wrapped inside Lens:attach/detach to clip to the virtual viewport.
---@return nil
function Realm:draw()
    love.graphics.clear(self.bgColor)
    Lens.attach(0, 0, View.getWidth(), View.getHeight(), true)

    if self.mapQuery then
        local groups = self.renderGroups
        groups[1].vessel = self.player
        groups[2].vessels = self.husks
        groups[3].vessels = self.souls
        groups[4].vessels = self.projectiles
        if self.editorGhost then
            groups[5] = groups[5] or { priority = PRIORITY.PREVIEW }
            groups[5].vessel = self.editorGhost
            groups[5].alpha = self.editorGhostAlpha
        else
            groups[5] = nil
        end

        local minX, minY, maxX, maxY = Lens.getVisibleBounds()
        self.tileRenderer:draw(groups, self.mapQuery, minX, minY, maxX, maxY)
        if self.weather then
            Weather.draw(self.weather, self.weatherClock)
        end
        self.hanok:drawOverlays(self.player)
        if self.calloutSystem then
            self.calloutSystem:draw()
        end

        if Debug.showColliders then
            Debug.drawAll(self.world, 0.7)
            local entries, count = self.tileRenderer:getMergedEntries()
            Debug.drawSortInspector(entries, count, 0.9)
            if self.sensorSystem then
                self.sensorSystem:drawDebug()
            end
        end
    end

    Lens.detach()
end

---Draw the world-anchored interaction prompt badge when a target is resolved outside a cutscene.
---@return nil
function Realm:drawHudPrompt()
    local target = self.interactTarget
    if
        target
        and not (target.isRemoved and target:isRemoved())
        and not self.hanok:isInterior()
        and not self.hanok:nearby(self.player)
        and not (self.cutscene and self.cutscene:isActive())
    then
        InteractionResolver.drawPrompt(target, self.interactLabel)
    end
end

---Destroy all map-scoped entities (walls, warps, souls, husks, projectiles), drop world tweens, and reset
---map references.
---@return nil
function Realm:destroyAll()
    if self.cutscene then
        self.cutscene:cancel()
    end
    -- swap rather than drain: a tween callback may load a map while the old group is still iterating
    GWorldFlux = Flux.group()
    self.physics:clearTemporaryIgnores()
    self.weather = nil
    self.hanok:detach()
    WallSpawner.destroyAll(self.walls)
    self.walls = {}

    WallSpawner.destroyAll(self.blockColliders)
    self.blockColliders = {}

    WarpSpawner.destroyAll(self.warps)
    self.warps = {}
    self.touchedWarp = nil

    SoulSpawner.destroyAll(self.souls)
    self.souls = {}

    HuskSpawner.destroyAll(self.husks)
    self.husks = {}

    ProjectileSpawner.destroyAll(self.projectiles)
    self.projectiles = {}

    syncCutsceneActors(self)
    if self.sensorSystem then
        self.sensorSystem:clear()
        self.sensorSystem.mapData = nil
    else
        self.sensorSystem = SensorSystem.new({}, nil)
    end
    self.calloutSystem = CalloutSystem.new({})
    self.triggerBindings = {}
    self.transientHusks = {}
    self.interactTarget = nil
    self.interactLabel = nil

    self.tileRenderer:clear()
    self.navGraph:bind(nil, nil)
    self.mapData = nil
    self.compiledMap = nil
    self.mapQuery = nil
    syncCutsceneActors(self)
    self.savedMapSerialized = nil
    self.mapDirty = false
    self.editorGhost = nil
    self.hitstopTimer = 0
end

---Destroy realm-owned entities and event subscriptions.
---@return nil
function Realm:destroy()
    self:destroyAll()

    if self.heraldGroup then
        self.heraldGroup:unhearkenAll()
        self.heraldGroup = nil
    end

    self.player:destroy()
end

---Create a new Realm
---@return Realm
function Realm.new()
    local self = setmetatable({}, Realm)
    self.bgColor = DEFAULT_BG_COLOR
    self.hanok = Hanok.new()
    self.weatherClock = 0

    self.world = love.physics.newWorld(0, 0)
    self.physics = Physics.new(self.world)
    self.combat = Combat.new(self.physics)

    self.mapData = nil
    self.compiledMap = nil
    self.mapQuery = nil
    self.savedMapSerialized = nil
    self.mapDirty = false
    self.walls = {}
    self.blockColliders = {}
    self.warps = {}
    self.souls = {}
    self.husks = {}
    self.projectiles = {}
    self.tileRenderer = TileRenderer.new()
    self.navGraph = NavGraph.new()
    self.sensorSystem = SensorSystem.new({}, nil)
    self.calloutSystem = CalloutSystem.new({})
    self.triggerBindings = {}
    self.transientHusks = {}
    self.interactTarget = nil
    self.interactLabel = nil
    self.dialogueOpener = nil
    self.editorGhost = nil
    self.editorGhostAlpha = 0.5
    self.renderGroups = {
        { vessel = nil, priority = PRIORITY.VESSEL },
        { vessels = nil, priority = PRIORITY.HUSK },
        { vessels = nil, priority = PRIORITY.VESSEL },
        { vessels = nil, priority = PRIORITY.VESSEL },
    }
    self.rangedTargetGroups = { self.souls, self.husks }
    self.hitstopTimer = 0

    self.heraldGroup = Herald.muster()
    self.heraldGroup:hearken(Events.REALM_HIT_LANDED, function(hit)
        self:onHitLanded(hit)
    end)
    self.heraldGroup:hearken(Events.REALM_FIRE_PROJECTILE, function(projectileDef)
        self:fireProjectile(projectileDef)
    end)
    self.heraldGroup:hearken(Events.REALM_TRIGGER_CHANGED, function(triggerId, value)
        self:onTriggerChanged(triggerId, value)
    end)

    self.huskBehaviorCtx = {
        physics = self.physics,
        getPlayer = function()
            return self.player
        end,
        getTrigger = Triggers.isSet,
        setTrigger = Triggers.set,
        spawnHusk = function(spec, opts)
            return self:spawnRuntimeHusk(spec, opts)
        end,
        collectItem = function(_, itemId, count, unlock)
            if type(itemId) ~= "string" or itemId == "" then
                return
            end
            local amount = type(count) == "number" and count or 1
            local previous = Save.getState("items", itemId)
            local nextCount = (type(previous) == "number" and previous or 0) + amount
            Save.setState("items", itemId, nextCount)
            if type(unlock) == "string" and unlock ~= "" then
                Save.setState("items", unlock, true)
            elseif unlock == true then
                Save.setState("items", itemId .. "_unlocked", true)
            end
        end,
        reachCheckpoint = function(husk)
            Herald.decree(Events.REALM_CHECKPOINT_REACHED, husk)
        end,
        openDialogue = function(opts)
            self:openDialogue(opts)
        end,
    }

    self.player = Player.new({
        x = 152,
        y = 136,
        width = Player.SPRITE.width,
        height = Player.SPRITE.height,
        colliderWidth = 10,
        colliderHeight = 8,
        speed = 50,
        spriteSheet = GArt["sprite-player"],
        physics = self.physics,
        hurtbox = {
            radius = 5,
            offsetY = Player.CHEST_OFFSET_Y,
        },
        shadow = {
            sprite = GArt["shadow-medium"],
            offsetY = 3,
        },
        aimResolver = function(shooter, mouseX, mouseY, launchOffsetZ, fallbackDirX, fallbackDirY)
            return self:resolveRangedAim(shooter, mouseX, mouseY, launchOffsetZ, fallbackDirX, fallbackDirY)
        end,
    })

    self.cutscene = Cutscene.new({
        player = self.player,
        souls = self.souls,
        husks = self.husks,
        openDialogue = function(opts)
            self:openDialogue(opts)
        end,
        setTrigger = Triggers.set,
    })

    return self
end

return Realm
