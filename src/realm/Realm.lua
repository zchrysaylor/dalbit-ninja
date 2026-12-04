---@class Realm
---@field bgColor number[] the background color of all empty tiles
---@field world love.World Box2D physics world (zero gravity, top-down)
---@field physics physics Physics instance wrapping self.world
---@field combat Combat Hitbox/hurtbox resolver; owns self.world's contact callbacks
---@field map table STI map instance (or empty table before first load)
---@field walls collider[] Static wall colliders for the current map
---@field warps collider[] Warp-trigger colliders for the current map
---@field souls Soul[] Souls spawned from the current map's soul layer
---@field husks Husk[] Husks spawned from the current map's husk layer
---@field projectiles Projectile[] Active projectiles in the current realm
---@field player Player The player entity (persists across map loads)
---@field depthSort depthSort Reusable Y-depth sorter for world Vessels
---@field heraldGroup HeraldMuster Realm-scoped event subscriptions.
---@field hitstopTimer number Seconds left of the post-hit freeze; the world does not advance meanwhile.
local Realm = {}
Realm.__index = Realm

-- light camera kick for hits that freeze the realm (the player's own hurt shake is stronger)
local IMPACT_SHAKE_DURATION = 0.1
local IMPACT_SHAKE_INTENSITY = 1
local IMPACT_SHAKE_SPEED = 0.02

---Load a Tiled map by name, destroying all existing map entities first.
---Spawns walls, warps, and soul entities from the map's object layers.
---If destination coordinates are provided, teleports the player's physics body to that position.
---@param mapName string Filename stem under maps/ (e.g. "map-start")
---@param destX? number Player spawn X in pixels (optional)
---@param destY? number Player spawn Y in pixels (optional)
---@return nil
function Realm:loadMap(mapName, destX, destY)
    self:destroyAll()

    -- TODO: capture loaded map for save state
    -- loadedMap = mapName

    self.map = Tiled("maps/" .. mapName .. ".lua")

    if self.map.layers["wall"] then
        for _, obj in pairs(self.map.layers["wall"].objects) do
            local wall = WallSpawner.spawn(self.physics, obj)
            table.insert(self.walls, wall)
        end
    end

    if self.map.layers["warp"] then
        for _, obj in pairs(self.map.layers["warp"].objects) do
            local warp = WarpSpawner.spawn(self.physics, obj)
            table.insert(self.warps, warp)
        end
    end

    if self.map.layers["soul"] then
        for _, obj in pairs(self.map.layers["soul"].objects) do
            local soul = SoulSpawner.spawn(self.physics, self.player, obj)
            if soul then
                table.insert(self.souls, soul)
            end
        end
    end

    if self.map.layers["husk"] then
        for _, obj in pairs(self.map.layers["husk"].objects) do
            local husk = HuskSpawner.spawn(self.physics, obj)
            if husk then
                table.insert(self.husks, husk)
            end
        end
    end

    -- spawn the player in idle state with zero velocity
    if destX and destY then
        self.player:setPosition(destX, destY)
        self.player:syncPosition()
        self.player:setLinearVelocity(0, 0)
        self.player:changeState(PlayerIdleState.STATE_NAME)
    end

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

    for _, soul in pairs(self.souls) do
        soul:capturePreviousPosition()
        soul:update(dt)
    end

    for _, husk in pairs(self.husks) do
        husk:update(dt)
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:update(dt)
    end

    self.world:update(dt)

    self.player:syncPosition()
    for _, soul in pairs(self.souls) do
        soul:syncPosition()
        soul:postPhysicsUpdate(dt)
    end

    for _, projectile in pairs(self.projectiles) do
        projectile:syncPosition()
    end

    -- Apply hitbox/hurtbox overlaps recorded during the physics step, after positions are synced
    -- so knockback uses current positions. Runs before projectile wall checks so a shuriken that
    -- reaches an enemy and a wall in the same step still lands its hit.
    self.combat:resolve()

    for _, projectile in pairs(self.projectiles) do
        projectile:postPhysicsUpdate(dt)
    end

    Lens.follow(self.player, self.map)
    Lens.update(dt)

    self:checkWarps()

    self:flushRemovedSouls()
    self:flushRemovedProjectiles()
end

---Draw a named tile layer if the current map defines it.
---@param layerName string Tiled layer name.
---@return nil
function Realm:drawTileLayer(layerName)
    if self.map.layers and self.map.layers[layerName] then
        self.map:drawLayer(self.map.layers[layerName])
    end
end

---Collect active world Vessels, sort back-to-front by `(getSortY(), drawId)`, and draw their shadows then bodies.
---@return nil
function Realm:drawVessels()
    self.depthSort:begin()
    self.depthSort:add(self.player)
    self.depthSort:addAll(self.husks)
    self.depthSort:addAll(self.souls)
    self.depthSort:addAll(self.projectiles)
    self.depthSort:sort()
    self.depthSort:drawShadows()
    self.depthSort:draw()
end

---Render the current map layers, Y-sorted vessels, and optional debug overlays.
---Wrapped inside Lens:attach/detach to clip to the virtual viewport.
---@return nil
function Realm:draw()
    love.graphics.clear(self.bgColor)
    Lens.attach(0, 0, View.getWidth(), View.getHeight(), true)

    -- Ground tile layers (always below entities)
    self:drawTileLayer("base")
    self:drawTileLayer("ground")
    self:drawTileLayer("building")

    -- Main Y-sorted gameplay pass (player, husks, souls, projectiles)
    self:drawVessels()

    -- Overhead tile layer (always above walking entities)
    self:drawTileLayer("overhead")

    -- Draw collision borders and Y-sort baselines for debugging
    if Debug.showColliders then
        Debug.drawAll(self.world, 0.7)
        Debug.drawSortBaselines(self.depthSort:getEntries(), 0.9)
    end

    Lens.detach()
end

---Destroy all map-scoped entities (walls, warps, souls, husks, projectiles) and reset the map table.
---@return nil
function Realm:destroyAll()
    WallSpawner.destroyAll(self.walls)
    self.walls = {}

    WarpSpawner.destroyAll(self.warps)
    self.warps = {}

    SoulSpawner.destroyAll(self.souls)
    self.souls = {}

    HuskSpawner.destroyAll(self.husks)
    self.husks = {}

    ProjectileSpawner.destroyAll(self.projectiles)
    self.projectiles = {}

    self.depthSort:clear()
    self.map = {}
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

    self.map = {}
    self.walls = {}
    self.warps = {}
    self.souls = {}
    self.husks = {}
    self.projectiles = {}
    self.depthSort = DepthSort.new()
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
