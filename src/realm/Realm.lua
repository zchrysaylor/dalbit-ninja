local drawLayers = require("src.realm.drawLayers")

---@class Realm
---@field bgColor number[] Background color of empty tiles (from `mapData.properties.bgColor` or black default).
---@field world love.World Box2D physics world (zero gravity, top-down).
---@field physics physics Physics instance wrapping `self.world`.
---@field combat Combat Hitbox/hurtbox resolver; owns `self.world`'s contact callbacks.
---@field mapData MapData? Authoritative custom tilemap store.
---@field compiledMap CompiledMap? Latest output of `MapCompiler.compile(self.mapData)`.
---@field mapQuery MapQuery? Runtime spatial query facade combining `mapData`, `compiledMap`, and live platforms.
---@field savedMapSerialized string? Serialized `MapData` snapshot from last load or save (for dirty tracking).
---@field mapDirty boolean Cached dirty flag updated on map edits, undo/redo, load, and save.
---@field walls collider[] Static wall/barrier colliders for the current map.
---@field blockColliders collider[] Static z-ranged block colliders compiled from `self.mapData`.
---@field warps collider[] Warp-trigger colliders for the current map.
---@field souls Soul[] Souls spawned from the current map's soul layer.
---@field husks Husk[] Husks spawned from the current map's husk layer.
---@field projectiles Projectile[] Active projectiles in the current realm.
---@field player Player The player entity (persists across map loads).
---@field tileRenderer TileRenderer Height-aware tile and Vessel renderer.
---@field navGraph NavGraph Lazy height-aware navigation graph for NPC pathfinding.
---@field editorGhost Vessel? Optional inert preview Vessel included in Pass 2 when editing.
---@field editorGhostAlpha number Opacity used for `editorGhost`.
---@field renderGroups RenderGroup[] Reused draw-group list passed to `TileRenderer:draw`.
---@field rangedTargetGroups Vessel[][] Reused candidate target list passed to `Height.resolveRangedAim`.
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

---Return true when two authored spawn point arrays have identical `(id, x, y, apex)` entries.
---@param a SpawnPointSpec[]?
---@param b SpawnPointSpec[]?
---@return boolean
local function spawnPointListsEqual(a, b)
    local lenA = a and #a or 0
    local lenB = b and #b or 0
    if lenA ~= lenB then
        return false
    end
    for i = 1, lenA do
        local ea, eb = a[i], b[i]
        if ea.id ~= eb.id or ea.x ~= eb.x or ea.y ~= eb.y or (ea.apex or 0) ~= (eb.apex or 0) then
            return false
        end
    end
    return true
end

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

---Collect active runtime platform decks from live platform Husks (e.g. bridges).
---@return PlatformRecord[]
function Realm:collectPlatforms()
    local platforms = {}
    for i = 1, #self.husks do
        local husk = self.husks[i]
        if husk and not husk:isRemoved() and husk.platform then
            local p = husk.platform
            local elev = husk.elevation or 0
            platforms[#platforms + 1] = {
                left = husk.x - p.width / 2,
                right = husk.x + p.width / 2,
                top = husk.y - p.height / 2,
                bottom = husk.y + p.height / 2,
                elevation = elev,
                underside = elev - p.thickness,
                thickness = p.thickness,
                surfaceOnly = p.surfaceOnly,
                owner = husk,
            }
        end
    end
    return platforms
end

---Sync active platform decks onto `self.mapQuery`, rebind `self.navGraph`,
---and optionally refresh `SurfaceMask` without recompiling static map tiles.
---@param rebuildMask boolean
---@return PlatformRecord[] platforms
function Realm:syncPlatforms(rebuildMask)
    local platforms = self:collectPlatforms()
    if self.mapQuery then
        self.mapQuery:setPlatforms(platforms)
    end
    self.navGraph:bind(self.mapQuery, self.husks)
    if rebuildMask and self.tileRenderer then
        self.tileRenderer:rebuildSurfaceMask(platforms)
    end
    return platforms
end

---Rebuild live husks and souls from `self.mapData.spawns` so live entities stay in sync with authored records.
---@param rebuildMask? boolean Rebuild `SurfaceMask` immediately (defaults to true; pass false when `rebuildMap` follows).
---@return nil
function Realm:syncSpawnsFromMapData(rebuildMask)
    assert(self.mapData, "Realm:syncSpawnsFromMapData requires a loaded MapData")

    SoulSpawner.destroyAll(self.souls)
    self.souls = {}
    HuskSpawner.destroyAll(self.husks)
    self.husks = {}

    local spawns = self.mapData.spawns
    local soulCtx = self:getSoulSpawnContext()
    for i = 1, #spawns.souls do
        local soul = SoulSpawner.spawn(soulCtx, spawns.souls[i])
        if soul then
            self.souls[#self.souls + 1] = soul
        end
    end
    for i = 1, #spawns.husks do
        local husk = HuskSpawner.spawn(self.physics, spawns.husks[i])
        if husk then
            self.husks[#self.husks + 1] = husk
        end
    end

    self:syncPlatforms(rebuildMask ~= false)

    for i = 1, #self.husks do
        self:refreshVesselSupport(self.husks[i])
    end
    for i = 1, #self.souls do
        self:refreshVesselSupport(self.souls[i])
    end

    self:refreshMapDirty()
end

---Replace `self.mapData` (e.g. from editor undo/redo or scenario setup), re-sync authored spawns only
---when spawn records actually changed, and rebuild compiled geometry/batches once.
---@param newMapData MapData
---@param opts? {markClean?: boolean}
---@return nil
function Realm:replaceMapData(newMapData, opts)
    local prevMap = self.mapData
    local spawnsChanged = not prevMap
        or not spawnPointListsEqual(prevMap.spawns.husks, newMapData.spawns.husks)
        or not spawnPointListsEqual(prevMap.spawns.souls, newMapData.spawns.souls)

    self.mapData = newMapData
    self.bgColor = (newMapData.properties and newMapData.properties.bgColor) or DEFAULT_BG_COLOR

    if spawnsChanged then
        self:syncSpawnsFromMapData(false)
    end
    self:rebuildMap()

    if opts and opts.markClean then
        self:markMapClean()
    end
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
    Height.updateFooting(self.player, self.mapQuery)
    for i = 1, #self.souls do
        Height.liftEnclosedVessel(self.souls[i], self.mapQuery)
        Height.updateFooting(self.souls[i], self.mapQuery)
    end
    for i = 1, #self.husks do
        self:refreshVesselSupport(self.husks[i])
    end
    for i = 1, #self.projectiles do
        Height.updateProjectileSurface(self.projectiles[i], self.mapQuery)
    end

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
    self:destroyAll()

    -- TODO: capture loaded map for save state
    -- loadedMap = mapName

    self.mapData = MapData.load(mapName)
    self.bgColor = (self.mapData.properties and self.mapData.properties.bgColor) or DEFAULT_BG_COLOR

    local spawns = self.mapData.spawns
    for i = 1, #spawns.barriers do
        self.walls[#self.walls + 1] = WallSpawner.spawn(self.physics, spawns.barriers[i])
    end
    for i = 1, #spawns.warps do
        self.warps[#self.warps + 1] = WarpSpawner.spawn(self.physics, spawns.warps[i])
    end
    local soulCtx = self:getSoulSpawnContext()
    for i = 1, #spawns.souls do
        local soul = SoulSpawner.spawn(soulCtx, spawns.souls[i])
        if soul then
            self.souls[#self.souls + 1] = soul
        end
    end
    for i = 1, #spawns.husks do
        local husk = HuskSpawner.spawn(self.physics, spawns.husks[i])
        if husk then
            self.husks[#self.husks + 1] = husk
        end
    end

    local spawnX = destX or self.mapData.defaultSpawn.x
    local spawnY = destY or self.mapData.defaultSpawn.y
    local spawnApex = destApex or ((destX and destY) and 0 or (self.mapData.defaultSpawn.apex or 0))
    self.player:setPosition(spawnX, spawnY)
    self.player:syncPosition()
    self.player.elevation = Height.toPixels(spawnApex)
    self.player.z = 0
    self.player.vz = 0
    self.player.isAirborne = false
    self.player.supportId = nil
    self.player.supportPlatform = nil
    self.player:setLinearVelocity(0, 0)
    self.player:changeState(PlayerIdleState.STATE_NAME)

    self:rebuildMap()
    self:markMapClean()
    Lens.snapTo(self.player, self.mapQuery)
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
    return Height.resolveRangedAim(
        shooter,
        mouseX,
        mouseY,
        self.mapQuery,
        groups,
        launchOffsetZ,
        fallbackDirX,
        fallbackDirY
    )
end

---Spawn and register a projectile in this realm.
---@param projectileDef ProjectileSpawnDef
---@return nil
function Realm:fireProjectile(projectileDef)
    local spawnedProjectile = ProjectileSpawner.spawn(self.physics, projectileDef, self.mapQuery)
    if spawnedProjectile then
        Height.updateProjectileSurface(spawnedProjectile, self.mapQuery)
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

---Check all warp colliders and trigger a map transition event when needed.
---@return nil
function Realm:checkWarps()
    local triggeredWarp = WarpSpawner.check(self.player.collider, self.warps)
    if triggeredWarp then
        Herald.decree(Events.REALM_WARP_TRIGGERED, triggeredWarp)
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

---Advance camera follow, entities, physics, and warp handling.
---During hitstop only the camera shake advances, so the frame of impact holds on screen.
---@param dt number Delta time in seconds
---@return nil
function Realm:update(dt)
    if self.hitstopTimer > 0 then
        self.hitstopTimer = math.max(0, self.hitstopTimer - dt)
        Lens.update(dt)
        return
    end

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
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:update(dt)
    end

    self.world:update(dt)

    self.player:syncPosition()
    Height.updateFooting(self.player, mapQuery)

    for _, soul in pairs(self.souls) do
        soul:syncPosition()
        Height.updateFooting(soul, mapQuery)
        soul:postPhysicsUpdate(dt)
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:syncPosition()
        Height.updateProjectileSurface(projectile, mapQuery)
    end

    -- Apply hitbox/hurtbox overlaps recorded during the physics step, after positions are synced
    -- so knockback uses current positions. Runs before projectile wall checks so a shuriken that
    -- reaches an enemy and a wall in the same step still lands its hit.
    self.combat:resolve()

    for _, projectile in pairs(self.projectiles) do
        projectile:postPhysicsUpdate(dt)
    end

    Lens.follow(self.player, mapQuery, dt)
    Lens.update(dt)

    self:checkWarps()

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

        if Debug.showColliders then
            Debug.drawAll(self.world, 0.7)
            local entries, count = self.tileRenderer:getMergedEntries()
            Debug.drawSortInspector(entries, count, 0.9)
        end
    end

    Lens.detach()
end

---Destroy all map-scoped entities (walls, warps, souls, husks, projectiles) and reset map references.
---@return nil
function Realm:destroyAll()
    WallSpawner.destroyAll(self.walls)
    self.walls = {}

    WallSpawner.destroyAll(self.blockColliders)
    self.blockColliders = {}

    WarpSpawner.destroyAll(self.warps)
    self.warps = {}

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

    self.world = love.physics.newWorld(0, 0)
    self.physics = Physics.new(self.world)
    self.combat = Combat.new(self.world)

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
        width = 16,
        height = 17,
        colliderWidth = 10,
        colliderHeight = 8,
        originX = 8,
        originY = 13,
        speed = 80,
        spriteSheet = GArt["sprite-player"],
        physics = self.physics,
        group = COLLISION_GROUP_PASS_THROUGH,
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
