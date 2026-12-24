local drawLayers = require("src.tilemap.drawLayers")
local Hanok = require("src.game.hanok.Hanok")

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
local Realm = {}
Realm.__index = Realm

local DEFAULT_BG_COLOR = { 0, 0, 0, 1 }
local PRIORITY = drawLayers.PRIORITY

-- light camera kick for hits that freeze the realm (the player's own hurt shake is stronger)
local IMPACT_SHAKE_DURATION = 0.1
local IMPACT_SHAKE_INTENSITY = 1
local IMPACT_SHAKE_SPEED = 0.02

---Build the `SoulSpawnContext` passed to `SoulSpawner.spawn` for this Realm.
---@return SoulSpawnContext
function Realm:getSoulSpawnContext()
    return {
        physics = self.physics,
        player = self.player,
        navGraph = self.navGraph,
    }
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

---Return whether live platform/walkableTop Husks differ from `platforms` (zero-allocation per-tick check).
---@param platforms PlatformRecord[]
---@return boolean
function Realm:platformsChanged(platforms)
    local index = 0
    for i = 1, #self.husks do
        local husk = self.husks[i]
        local isTangible = husk:blocksSouls()
        if isTangible and husk.platform then
            index = index + 1
            local p = platforms[index]
            local def = husk.platform
            local hx, hy = husk:getPosition()
            local elev = husk.elevation or 0
            if
                not p
                or p.owner ~= husk
                or p.left ~= hx - def.width / 2
                or p.right ~= hx + def.width / 2
                or p.top ~= hy - def.height / 2
                or p.bottom ~= hy + def.height / 2
                or p.elevation ~= elev
                or p.underside ~= elev - def.thickness
            then
                return true
            end
        elseif isTangible and husk.walkableTop and husk.colliderWidth > 0 and husk.colliderHeight > 0 then
            index = index + 1
            local p = platforms[index]
            local hx, hy = husk:getPosition()
            local baseElev = husk.elevation or 0
            local zHeight = husk.zHeight or 0
            if
                not p
                or p.owner ~= husk
                or p.left ~= hx - husk.colliderWidth / 2
                or p.right ~= hx + husk.colliderWidth / 2
                or p.top ~= hy - husk.colliderHeight / 2
                or p.bottom ~= hy + husk.colliderHeight / 2
                or p.elevation ~= baseElev + zHeight
                or p.underside ~= baseElev
            then
                return true
            end
        end
    end
    return index ~= #platforms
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

---Install a map's spawns, weather, and compiled geometry. Edits and undo use `refreshEdit`.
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
    self.souls = spawnAll(SoulSpawner, self:getSoulSpawnContext(), spawns.souls, map)
    self.husks = spawnAll(HuskSpawner, self.physics, spawns.husks, map)
    self.weather = map.properties.weather
        and {
            kind = map.properties.weather,
            x = 0,
            y = 0,
            w = map.width * map.tileWidth,
            h = map.height * map.tileHeight,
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

---Bring decks and navigation up to date with Husks that spawned, moved, toggled or broke during play,
---then drop removed Husks. Cheap when nothing changed, so it runs every tick.
---@return nil
function Realm:refreshHuskGeometry()
    if self.mapQuery then
        local navChanged = self.navGraph:trackObstacles()
        if self:platformsChanged(self.mapQuery:getPlatforms()) then
            local decks = self:collectPlatforms()
            self.mapQuery:setPlatforms(decks)
            self.tileRenderer:rebuildSurfaceMask(decks)
            refreshFooting(self)
            navChanged = true
        end
        if navChanged then
            self.navGraph:invalidate()
        end
    end
    self:flushRemovedHusks()
end

---Apply the same invalidation rules to an editor stroke, its undo, and its redo.
---@param tool EditorTool
---@return nil
function Realm:refreshEdit(tool)
    if tool == "block" then
        self:rebuildMap()
        return
    end

    local map = self.mapData
    self.mapQuery.mapData = map
    if tool == "terrain" or tool == "sticker" then
        MapCompiler.refreshOverlay(map, self.compiledMap, tool)
        self.tileRenderer:refreshOverlay(tool)
    elseif tool == "soul" then
        SoulSpawner.destroyAll(self.souls)
        self.souls = spawnAll(SoulSpawner, self:getSoulSpawnContext(), map.spawns.souls, map)
        for _, soul in ipairs(self.souls) do
            Height.updateFooting(soul, self.mapQuery)
        end
    elseif tool == "husk" then
        HuskSpawner.destroyAll(self.husks)
        self.husks = spawnAll(HuskSpawner, self.physics, map.spawns.husks, map)
        self.hanok:populate(self)
        for _, husk in ipairs(self.husks) do
            self:refreshVesselSupport(husk)
        end
        self.navGraph:bind(self.mapQuery, self.husks)
        local decks = self:collectPlatforms()
        if #decks > 0 or #self.mapQuery:getPlatforms() > 0 then
            self.mapQuery:setPlatforms(decks)
            self.tileRenderer:rebuildSurfaceMask(decks)
            refreshFooting(self)
        end
    end
    self:refreshMapDirty()
end

---Compile `self.mapData`, build `self.mapQuery`, rebuild z-ranged block colliders and static render batches,
---lift any enclosed actors onto new blocks, and refresh footing and `supportId` for every live Vessel.
---@return nil
function Realm:rebuildMap()
    assert(self.mapData, "Realm:rebuildMap requires a loaded MapData")

    local compiled = MapCompiler.compile(self.mapData)
    self.compiledMap = compiled

    WallSpawner.destroyAll(self.blockColliders)
    self.blockColliders = {}
    for i = 1, #compiled.colliders do
        self.blockColliders[i] = WallSpawner.spawnBlock(self.physics, compiled.colliders[i])
    end

    local platforms = self:collectPlatforms()
    self.mapQuery = MapQuery.new(self.mapData, compiled, platforms)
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
---@param mapName string Filename stem under maps/ (e.g. "map-start", "map-tent", "test-plateau")
---@param destX? number Player spawn X in pixels (optional)
---@param destY? number Player spawn Y in pixels (optional)
---@param destApex? integer Player spawn surface height in `TILE_Z` steps (optional)
---@return nil
function Realm:loadMap(mapName, destX, destY, destApex)
    self:enterMap(MapData.load(mapName), destX, destY, destApex)
end

---Install an authored map or a generated deck through the same physics and camera reset.
---@param map MapData
---@param destX? number
---@param destY? number
---@param destApex? integer
---@return nil
function Realm:enterMap(map, destX, destY, destApex)
    local spawnX = destX or map.defaultSpawn.x
    local spawnY = destY or map.defaultSpawn.y
    local spawnApex = destApex or ((destX and destY) and 0 or (map.defaultSpawn.apex or 0))
    self.player:resetForMap(spawnX, spawnY, Height.toPixels(spawnApex))

    self:replaceMapData(map, { markClean = not map.properties.hanok })
    Lens.snapTo(self.player, self.mapQuery, self.hanok:getCameraFocus(self.player))
end

---Destroy and remove souls marked pending removal.
---@return nil
function Realm:flushRemovedSouls()
    for i = #self.souls, 1, -1 do
        local soul = self.souls[i]
        if soul.pendingRemoval then
            soul:destroy()
            table.remove(self.souls, i)
        end
    end
end

---Destroy and remove husks marked pending removal.
---@return nil
function Realm:flushRemovedHusks()
    for i = #self.husks, 1, -1 do
        local husk = self.husks[i]
        if husk.pendingRemoval then
            if self.navGraph and self.navGraph.obstacles then
                self.navGraph.obstacles[husk] = nil
            end
            husk:destroy()
            table.remove(self.husks, i)
        end
    end
end

---Resolve a ranged aim target against this Realm's `mapQuery` and live damageable entities.
---@param shooter Vessel
---@param mouseX number
---@param mouseY number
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
    local warp = WarpSpawner.check(self.player, self.warps)
    if warp == self.touchedWarp then
        return
    end

    self.touchedWarp = warp
    if warp then
        Herald.decree(Events.REALM_WARP_TRIGGERED, warp)
    end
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

    local mapQuery = self.mapQuery

    self.player:update(dt)
    self.player:updateDamageTimers(dt)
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
    self.player:postPhysicsUpdate(dt)

    for _, soul in pairs(self.souls) do
        soul:syncPosition()
        Height.updateFooting(soul, mapQuery)
        soul:postPhysicsUpdate(dt)
    end

    for _, husk in pairs(self.husks) do
        husk:syncPosition()
        if isDynamicHusk(husk) then
            Height.updateFooting(husk, mapQuery)
        end
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:advance(mapQuery)
    end

    -- Apply hitbox/hurtbox overlaps recorded during the physics step, after positions are synced
    -- so knockback uses current positions. Projectiles stopped by cover outlive the impact
    -- by one step, so a shuriken that reaches an enemy and then a wall in the same step still lands its hit.
    self.combat:resolve()

    for _, projectile in pairs(self.projectiles) do
        projectile:postPhysicsUpdate(dt)
    end

    Lens.follow(self.player, mapQuery, dt, self.hanok:getCameraFocus(self.player))
    Lens.update(dt)

    self:checkWarps()
    if self.weather then
        self.weatherClock = self.weatherClock + dt
    end
    self.hanok:update(self, dt)

    self:refreshHuskGeometry()
    self:flushRemovedSouls()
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

        if Debug.showColliders then
            Debug.drawAll(self.world, 0.7)
            local entries, count = self.tileRenderer:getMergedEntries()
            Debug.drawSortInspector(entries, count, 0.9)
        end
    end

    Lens.detach()
end

---Destroy all map-scoped entities (walls, warps, souls, husks, projectiles), drop world tweens, and reset
---map references.
---@return nil
function Realm:destroyAll()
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

    self.tileRenderer:clear()
    self.navGraph:bind(nil, nil)
    self.mapData = nil
    self.compiledMap = nil
    self.mapQuery = nil
    self.savedMapSerialized = nil
    self.mapDirty = false
    self.editorGhost = nil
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

    return self
end

return Realm
