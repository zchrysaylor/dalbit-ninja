---@class Realm
---@field bgColor number[] the background color of all empty tiles
---@field world love.World Box2D physics world (zero gravity, top-down)
---@field physics physics Physics instance wrapping self.world
---@field combat Combat Hitbox/hurtbox resolver; owns self.world's contact callbacks
---@field map MapData? Active custom tilemap (alias of `mapData` for camera clamping)
---@field mapData MapData? Authoritative custom tilemap store
---@field compiledMap CompiledMap? Latest output of `MapCompiler.compile(self.mapData)`
---@field savedMapSerialized string? Serialized `MapData` snapshot from last load or save (for dirty tracking)
---@field walls collider[] Static wall/barrier colliders for the current map
---@field blockColliders collider[] Static z-ranged block colliders compiled from `self.mapData`
---@field warps collider[] Warp-trigger colliders for the current map
---@field souls Soul[] Souls spawned from the current map's soul layer
---@field husks Husk[] Husks spawned from the current map's husk layer
---@field projectiles Projectile[] Active projectiles in the current realm
---@field player Player The player entity (persists across map loads)
---@field tileRenderer TileRenderer Height-aware tile and Vessel renderer
---@field navGraph NavGraph Lazy height-aware navigation graph for NPC pathfinding
---@field heraldGroup HeraldMuster Realm-scoped event subscriptions.
---@field hitstopTimer number Seconds left of the post-hit freeze; the world does not advance meanwhile.
local Realm = {}
Realm.__index = Realm

-- light camera kick for hits that freeze the realm (the player's own hurt shake is stronger)
local IMPACT_SHAKE_DURATION = 0.1
local IMPACT_SHAKE_INTENSITY = 1
local IMPACT_SHAKE_SPEED = 0.02

---Refresh a single Vessel's `supportId` against the currently compiled custom map.
---@param vessel? Vessel
---@return nil
function Realm:refreshVesselSupport(vessel)
    if not vessel or vessel:isRemoved() then
        return
    end
    if not self.mapData or vessel.elevation <= 0 then
        vessel.supportId = nil
        return
    end

    local col, row = self.mapData:worldToCell(vessel.x, vessel.y)
    local maxApex = math.floor((vessel.elevation + vessel.z) / TILE_Z)
    local apex, clusterId = self.mapData:surfaceAt(col, row, maxApex)
    if apex * TILE_Z == vessel.elevation then
        vessel.supportId = clusterId
    else
        vessel.supportId = nil
    end
end

---Return true when the active custom `MapData` differs from the last loaded/saved snapshot.
---@return boolean
function Realm:isMapDirty()
    if not self.mapData or not self.savedMapSerialized then
        return false
    end
    return self.mapData:serialize() ~= self.savedMapSerialized
end

---Save the active custom `MapData` to `maps/<name>.lua` and reset the dirty snapshot on success.
---@return boolean ok
---@return string pathOrErr
function Realm:saveMap()
    assert(self.mapData, "Realm:saveMap requires a loaded MapData")
    local ok, pathOrErr = self.mapData:save()
    if ok then
        self.savedMapSerialized = self.mapData:serialize()
    end
    return ok, pathOrErr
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

---Register active platform decks on `self.mapData`, invalidate `self.navGraph`,
---and optionally refresh `SurfaceMask` without recompiling static map tiles.
---@param rebuildMask boolean
---@return PlatformRecord[] platforms
function Realm:syncPlatforms(rebuildMask)
    local platforms = self:collectPlatforms()
    if self.mapData then
        self.mapData:setPlatforms(platforms)
    end
    self.navGraph:invalidate()
    if rebuildMask and self.tileRenderer then
        self.tileRenderer:rebuildSurfaceMask(platforms)
    end
    return platforms
end

---Rebuild live husks and souls from `self.mapData.spawns` so live entities stay in sync with authored records.
---@return nil
function Realm:syncSpawnsFromMapData()
    assert(self.mapData, "Realm:syncSpawnsFromMapData requires a loaded MapData")

    SoulSpawner.destroyAll(self.souls)
    self.souls = {}
    HuskSpawner.destroyAll(self.husks)
    self.husks = {}

    local spawns = self.mapData.spawns
    for i = 1, #spawns.souls do
        local soul = SoulSpawner.spawn(self.physics, self.player, spawns.souls[i], self)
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

    self:syncPlatforms(true)

    for i = 1, #self.husks do
        self:refreshVesselSupport(self.husks[i])
    end
    for i = 1, #self.souls do
        self:refreshVesselSupport(self.souls[i])
    end
end

---Replace `self.mapData` (e.g. from editor undo/redo), re-sync authored spawns, and rebuild geometry.
---@param newMapData MapData
---@return nil
function Realm:replaceMapData(newMapData)
    self.mapData = newMapData
    self.map = newMapData
    self:syncSpawnsFromMapData()
    self:rebuildMap()
end

---Compile `self.mapData`, rebuild z-ranged block colliders and static render batches,
---lift any enclosed actors onto new blocks, and refresh footing and `supportId` for every live Vessel.
---@return nil
function Realm:rebuildMap()
    assert(self.mapData, "Realm:rebuildMap requires a loaded MapData")

    local compiled = MapCompiler.compile(self.mapData)
    self.compiledMap = compiled
    self.mapData:setSurfaceClusterIds(compiled.surfaceClusterIds)
    self.mapData.topOverhangPx = compiled.topOverhangPx

    WallSpawner.destroyAll(self.blockColliders)
    self.blockColliders = {}
    for i = 1, #compiled.colliders do
        self.blockColliders[i] = WallSpawner.spawnBlock(self.physics, compiled.colliders[i])
    end

    local platforms = self:syncPlatforms(false)
    self.tileRenderer:build(compiled, self.mapData.groundBlock, platforms)

    Height.liftEnclosedVessel(self.player, self.mapData)
    Height.updateFooting(self.player, self.mapData)
    for i = 1, #self.souls do
        Height.liftEnclosedVessel(self.souls[i], self.mapData)
        Height.updateFooting(self.souls[i], self.mapData)
    end
    for i = 1, #self.husks do
        self:refreshVesselSupport(self.husks[i])
    end
    for i = 1, #self.projectiles do
        Height.updateProjectileSurface(self.projectiles[i], self.mapData)
    end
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
    self.map = self.mapData

    local spawns = self.mapData.spawns
    for i = 1, #spawns.barriers do
        self.walls[#self.walls + 1] = WallSpawner.spawn(self.physics, spawns.barriers[i])
    end
    for i = 1, #spawns.warps do
        self.warps[#self.warps + 1] = WarpSpawner.spawn(self.physics, spawns.warps[i])
    end
    for i = 1, #spawns.souls do
        local soul = SoulSpawner.spawn(self.physics, self.player, spawns.souls[i], self)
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
    self.player.elevation = spawnApex * TILE_Z
    self.player.z = 0
    self.player.vz = 0
    self.player.isAirborne = false
    self.player.supportId = nil
    self.player.supportPlatform = nil
    self.player:setLinearVelocity(0, 0)
    self.player:changeState(PlayerIdleState.STATE_NAME)

    self:rebuildMap()
    self.savedMapSerialized = self.mapData:serialize()
    Lens.snapTo(self.player, self.map)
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

---Spawn and register a projectile in this realm.
---@param projectileDef ProjectileSpawnDef
---@return nil
function Realm:fireProjectile(projectileDef)
    local spawnedProjectile = ProjectileSpawner.spawn(self.physics, projectileDef)
    if spawnedProjectile then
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

    self.player:update(dt)
    self.player:updateDamageTimers(dt)
    Height.updateVertical(self.player, dt, self.mapData)

    for _, soul in pairs(self.souls) do
        soul:capturePreviousPosition()
        soul:update(dt)
        Height.updateVertical(soul, dt, self.mapData)
    end

    for _, husk in pairs(self.husks) do
        husk:update(dt)
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:update(dt)
    end

    self.world:update(dt)

    self.player:syncPosition()
    Height.updateFooting(self.player, self.mapData)

    for _, soul in pairs(self.souls) do
        soul:syncPosition()
        Height.updateFooting(soul, self.mapData)
        soul:postPhysicsUpdate(dt)
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:syncPosition()
        Height.updateProjectileSurface(projectile, self.mapData)
    end

    -- Apply hitbox/hurtbox overlaps recorded during the physics step, after positions are synced
    -- so knockback uses current positions. Runs before projectile wall checks so a shuriken that
    -- reaches an enemy and a wall in the same step still lands its hit.
    self.combat:resolve()

    for _, projectile in pairs(self.projectiles) do
        projectile:postPhysicsUpdate(dt)
    end

    Lens.follow(self.player, self.map, dt)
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

    if self.mapData then
        local minX, minY, maxX, maxY = Lens.getVisibleBounds()
        self.tileRenderer:draw(self, minX, minY, maxX, maxY)

        if Debug.showColliders then
            Debug.drawAll(self.world, 0.7)
            local entries, count = self.tileRenderer:getMergedEntries()
            Debug.drawSortInspector(entries, count, 0.9)
        end
    end

    Lens.detach()
end

---Destroy all map-scoped entities (walls, warps, souls, husks, projectiles) and reset the map table.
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
    self.navGraph:invalidate()
    self.mapData = nil
    self.compiledMap = nil
    self.savedMapSerialized = nil
    self.map = nil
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
    self.bgColor = { 0, 0, 0, 1 }

    self.world = love.physics.newWorld(0, 0)
    self.physics = Physics.new(self.world)
    self.combat = Combat.new(self.world)

    self.map = nil
    self.mapData = nil
    self.compiledMap = nil
    self.savedMapSerialized = nil
    self.walls = {}
    self.blockColliders = {}
    self.warps = {}
    self.souls = {}
    self.husks = {}
    self.projectiles = {}
    self.tileRenderer = TileRenderer.new()
    self.navGraph = NavGraph.new()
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
    })

    return self
end

return Realm
