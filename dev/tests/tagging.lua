local physicsIgnore = require("src.engine.physicsIgnore")
local huskFactory = require("src.vessel.husk.huskFactory")

---@param t TestHarness
return function(t)
    local DT = 1 / 60

    local function makePhysics()
        local world = love.physics.newWorld(0, 0)
        return world, Physics.new(world)
    end

    ---Step `physics` for `frames` fixed steps.
    local function step(physics, frames)
        for _ = 1, frames or 10 do
            physics:update(DT)
        end
    end

    ---Return how far collider `col` has moved from `(x, y)`.
    local function displacement(col, x, y)
        local cx, cy = col:getPosition()
        return math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2)
    end

    local function makePlayer(physics, x, y)
        return Player.new({
            x = x,
            y = y,
            width = Player.SPRITE.width,
            height = Player.SPRITE.height,
            colliderWidth = 10,
            colliderHeight = 8,
            speed = 50,
            spriteSheet = GArt["sprite-player"],
            physics = physics,
        })
    end

    ---Dynamic soul-like collider (no owner, so Height z-checks always collide).
    local function makeMover(physics, x, y, tags)
        return physics:collider(x, y, { width = 10, height = 10, tags = tags or { "soul", "passThrough" } })
    end

    local function makeStatic(physics, x, y, tags)
        return physics:collider(x, y, { width = 10, height = 10, bodyType = "static", tags = tags })
    end

    ---@param fixture love.Fixture
    local function filterKey(fixture)
        return table.concat({ fixture:getFilterData() }, ",")
    end

    t.test("Tag.merge keeps first-seen order, drops duplicates, and skips nil lists", function()
        local merged = Tag.merge({ "a", "b" }, nil, { "b", "c", "a" }, {}, { "d" })
        t.eq(table.concat(merged, ","), "a,b,c,d", "merged order")
        t.eq(#Tag.merge(), 0, "no lists -> empty")
        t.eq(#Tag.merge(nil, nil), 0, "nil lists -> empty")

        local source = { "x" }
        t.ok(Tag.merge(source) ~= source, "merge returns a fresh list")
    end)

    t.test("Tag.has, hasAll, and hasAny handle nil and empty lists", function()
        local tags = { "camp", "container" }
        t.eq(Tag.has(tags, "camp"), true)
        t.eq(Tag.has(tags, "nature"), false)
        t.eq(Tag.has(nil, "camp"), false, "has(nil) is false")

        t.eq(Tag.hasAll(tags, { "camp", "container" }), true)
        t.eq(Tag.hasAll(tags, { "camp", "nature" }), false)
        t.eq(Tag.hasAll(tags, {}), true, "empty required is vacuously true")
        t.eq(Tag.hasAll(nil, { "camp" }), false)
        t.eq(Tag.hasAll(tags, nil), false)

        t.eq(Tag.hasAny(tags, { "nature", "container" }), true)
        t.eq(Tag.hasAny(tags, { "nature" }), false)
        t.eq(Tag.hasAny(tags, {}), false, "empty candidates is false")
        t.eq(Tag.hasAny(nil, { "camp" }), false)
    end)

    t.test("Tag.attach adds sorted registry queries without adding keys", function()
        local registry = Tag.attach({
            b = { tags = { "camp", "container" } },
            a = { tags = { "camp" } },
            c = { tags = { "nature" } },
            d = {},
        })
        t.eq(registry:hasTag("a", "camp"), true)
        t.eq(registry:hasTag("a", "nature"), false)
        t.eq(registry:hasTag("missing", "camp"), false, "unknown id")
        t.eq(registry:hasTag("d", "camp"), false, "untagged entry")
        t.eq(table.concat(registry:getByTag("camp"), ","), "a,b")
        t.eq(table.concat(registry:getByTags({ "camp", "container" }), ","), "b")
        t.eq(table.concat(registry:getByAnyTag({ "container", "nature" }), ","), "b,c")
        t.eq(table.concat(registry:getAllTags(), ","), "camp,container,nature")

        local keys = {}
        for id in pairs(registry) do
            keys[#keys + 1] = id
        end
        t.eq(#keys, 4, "pairs yields only entries")
        t.eq(table.concat(Util.sortedKeys(registry), ","), "a,b,c,d", "sortedKeys yields only entries")
        t.fails(function()
            Tag.attach(registry)
        end, "already has a metatable")
    end)

    t.test("Husk and Soul registries answer metadata tag queries without spawning", function()
        for _, registry in ipairs({ HuskRegistry, SoulRegistry }) do
            for id, scantling in pairs(registry) do
                t.eq(type(scantling.spawn), "function", id .. " is a scantling entry")
                t.eq(type(scantling.tags), "table", id .. " exposes metadata tags")
            end
        end

        t.eq(HuskRegistry:hasTag("pointChest", "container"), true)
        t.eq(HuskRegistry:hasTag("pointChest", "interactive"), true, "onInteract adds interactive")
        t.ok(Tag.has(HuskRegistry:getByTag("camp"), "pointCampfirePit"), "camp includes campfire pit")
        t.ok(Tag.has(HuskRegistry:getByTags({ "camp", "container" }), "pointChest"), "camp+container includes chest")
        t.eq(Tag.has(HuskRegistry:getByTags({ "camp", "container" }), "pointCampfirePit"), false)
        local allHuskTags = HuskRegistry:getAllTags()
        local sorted = Util.shallowCopy(allHuskTags)
        table.sort(sorted)
        t.eq(table.concat(allHuskTags, ","), table.concat(sorted, ","), "getAllTags is sorted")

        local npcs = SoulRegistry:getByTag("npc")
        t.ok(Tag.has(npcs, "pointCamoRed") and Tag.has(npcs, "pointNinjaMageBlack"), "npc tag includes core NPCs")
        t.ok(Tag.has(SoulRegistry:getByTag("hostile"), "pointCamoRed"), "hostile tag includes camoRed")
        t.eq(SoulRegistry:hasTag("pointNinjaMageBlack", "interactive"), true)
        t.eq(Tag.has(SoulRegistry.pointNinjaMageBlack.tags, "pushable"), false, "pushable is a collider tag only")
    end)

    t.test("Spawned Vessels split metadata tags from collider tags", function()
        local world, physics = makePhysics()
        local ctx = { physics = physics }

        local pit = HuskRegistry.pointCampfirePit.spawn(ctx, { id = "pointCampfirePit", x = 40, y = 40 })
        t.eq(pit.collider, nil, "campfire pit has no collider")
        t.eq(pit:hasTag("camp"), true, "noCollider Husk keeps metadata tags")
        t.eq(pit:hasTag("decal"), true, "groundEffect Husk auto-merges decal")
        t.eq(pit:hasColliderTag("solid"), false, "no collider -> no collider tags")

        local chest = HuskRegistry.pointChest.spawn(ctx, { id = "pointChest", x = 100, y = 40 })
        t.eq(chest:hasTag("container"), true)
        t.eq(chest:hasColliderTag("solid"), true, "Husk collider defaults to solid")
        t.eq(chest:hasColliderTag("interactable"), true, "interactive Husk gets interactable")
        t.eq(chest.collider.tags["container"], nil, "metadata tags stay off the collider")

        local proj = WeaponRegistry.ranged.shuriken.spawn(ctx, { x = 160, y = 40, z = 3, dirX = 1, dirY = 0 })
        t.eq(Tag.has(proj.tags, "projectile"), false, "collider tag stays out of Projectile metadata tags")
        t.eq(proj:hasColliderTag("projectile"), true, "Projectile collider tag")
        t.eq(proj:hasColliderTag("solid"), false, "Projectile collider is not solid")

        local camo = SoulRegistry.pointCamoRed.spawn(ctx, { id = "pointCamoRed", x = 40, y = 120 })
        t.eq(camo:hasTag("hostile"), true)
        t.eq(camo:hasColliderTag("soul"), true)
        t.eq(camo:hasColliderTag("passThrough"), true, "non-pushable Soul passes through")
        t.eq(camo:hasColliderTag("interactable"), false)

        local mage = SoulRegistry.pointNinjaMageBlack.spawn(ctx, { id = "pointNinjaMageBlack", x = 100, y = 120 })
        t.eq(mage:hasTag("friendly"), true)
        t.eq(mage:hasColliderTag("soul"), true)
        t.eq(mage:hasColliderTag("pushable"), true)
        t.eq(mage:hasColliderTag("passThrough"), false, "pushable Soul omits passThrough")
        t.eq(mage:hasColliderTag("interactable"), true, "onInteract Soul gets interactable")

        local player = makePlayer(physics, 160, 120)
        t.eq(player:hasColliderTag("soul"), true)
        t.eq(player:hasColliderTag("passThrough"), true)

        for _, v in ipairs({ pit, chest, proj, camo, mage, player }) do
            v:destroy()
        end
        world:destroy()
    end)

    t.test("passThrough Souls overlap each other while pushable Souls shove the Player", function()
        local world, physics = makePhysics()
        local ctx = { physics = physics }

        local player = makePlayer(physics, 100, 100)
        local camo = SoulRegistry.pointCamoRed.spawn(ctx, { id = "pointCamoRed", x = 100, y = 100 })
        local camoX, camoY = camo.collider:getPosition()
        player.collider:setPosition(camoX + 3, camoY)
        step(physics)
        t.ok(displacement(player.collider, camoX + 3, camoY) < 0.01, "Player passes through camoRed")
        t.ok(player.collider:isTouching("soul"), "overlap is still tracked")
        t.eq(#player.collider:getBlockingCollisions("soul", -1, 0), 0, "passThrough overlap does not block")
        camo:destroy()

        local mage = SoulRegistry.pointNinjaMageBlack.spawn(ctx, { id = "pointNinjaMageBlack", x = 100, y = 100 })
        local mageX, mageY = mage.collider:getPosition()
        player.collider:setPosition(mageX + 3, mageY)
        step(physics)
        -- The heavy Player mostly shoves the mage aside; either way the pair separates.
        local px, py = player.collider:getPosition()
        t.ok(displacement(mage.collider, px, py) > 6, "pushable ninjaMageBlack collides with Player")

        player:destroy()
        mage:destroy()
        world:destroy()
    end)

    t.test("phasing Souls pass through pushable Souls but still report the overlap", function()
        local world, physics = makePhysics()
        local pushable = makeMover(physics, 100, 100, { "soul", "pushable" })
        local mover = makeMover(physics, 104, 100, { "soul", "pushable" })
        mover:addTags("phasing")

        step(physics)
        t.ok(displacement(mover, 104, 100) < 0.01, "phasing Soul is not pushed")
        t.ok(displacement(pushable, 100, 100) < 0.01, "pushable Soul is not pushed")
        t.ok(mover:isTouching("soul"), "isTouching still sees the phased Soul")
        t.eq(#mover:getCollisions("soul"), 1, "getCollisions reports the overlap")
        t.eq(#mover:getBlockingCollisions(nil, -1, 0), 0, "phased overlap is not blocking")

        mover:removeTags("phasing")
        step(physics)
        t.ok(displacement(mover, 104, 100) > 1, "removing phasing restores pushing")
        world:destroy()
    end)

    t.test("ghost tag ignores solid and soul colliders but not barriers or blocks", function()
        local world, physics = makePhysics()
        local ghost = makeMover(physics, 100, 100, { "soul", "pushable" })
        ghost:addTags("ghost")
        makeStatic(physics, 104, 100, { "solid" })
        makeMover(physics, 96, 100, { "soul", "pushable" })
        step(physics)
        t.ok(displacement(ghost, 100, 100) < 0.01, "ghost passes through solid and soul")

        for _, tag in ipairs({ "barrier", "block" }) do
            local wall = makeStatic(physics, 200, 100, { tag })
            ghost:setPosition(204, 100)
            step(physics)
            t.ok(displacement(ghost, 204, 100) > 1, "ghost is blocked by " .. tag)
            t.eq(#ghost:getBlockingCollisions(tag, -1, 0), 1, tag .. " reported as blocking")
            wall:destroy()
            ghost:setPosition(100, 100)
            ghost:setLinearVelocity(0, 0)
            step(physics, 1)
        end
        world:destroy()
    end)

    t.test("collider:ignore disables every contact and unignore restores tags and filters", function()
        local world, physics = makePhysics()
        local mover = makeMover(physics, 104, 100)
        makeStatic(physics, 100, 100, { "barrier" })
        local before = filterKey(mover.fixture)

        mover:ignore()
        t.eq(mover:hasTag("ignore"), true)
        t.eq(mover:hasTag("soul"), false, "original tags are stashed")
        local _, mask = mover.fixture:getFilterData()
        t.eq(mask, 0, "fixture mask cleared")
        mover:ignore() -- idempotent: must not overwrite the stash
        step(physics)
        t.ok(displacement(mover, 104, 100) < 0.01, "ignored collider passes through barrier")
        t.eq(mover:isTouching(), false, "ignored collider has no contacts")

        mover:unignore()
        t.eq(mover:hasTag("soul") and mover:hasTag("passThrough"), true, "tags restored")
        t.eq(mover:hasTag("ignore"), false)
        t.eq(filterKey(mover.fixture), before, "filter data restored")
        mover:unignore() -- no-op when not ignored
        step(physics)
        t.ok(displacement(mover, 104, 100) > 1, "barrier blocks again after unignore")

        local tent = HuskRegistry.pointTent.spawn({ physics = physics }, { id = "pointTent", x = 300, y = 300 })
        local fixtures = tent.collider.body:getFixtures()
        local solid, saved = 0, {}
        for _, fixture in ipairs(fixtures) do
            saved[fixture] = filterKey(fixture)
            if not fixture:isSensor() then
                solid = solid + 1
            end
        end
        t.ok(solid > 1, "pointTent has multiple solid fixtures")
        tent.collider:ignore()
        for _, fixture in ipairs(fixtures) do
            local _, fixtureMask = fixture:getFilterData()
            if not fixture:isSensor() then
                t.eq(fixtureMask, 0, "every solid tent fixture is masked out")
            end
        end
        tent.collider:unignore()
        for _, fixture in ipairs(fixtures) do
            t.eq(filterKey(fixture), saved[fixture], "tent fixture filter restored")
        end
        t.eq(tent:hasColliderTag("solid"), true, "tent collider tags restored")
        tent:destroy()
        world:destroy()
    end)

    t.test("held pair ignores and custom ignore rules toggle collisions", function()
        local world, physics = makePhysics()
        local a = makeMover(physics, 100, 100, { "solid" })
        local b = makeMover(physics, 104, 100, { "solid" })
        t.eq(physics:shouldIgnoreCollision(a, b), false, "solid pair collides by default")

        local handle = physics:holdCollisionIgnore(a, b)
        t.eq(physics:shouldIgnoreCollision(b, a), true, "held ignore is symmetric")
        step(physics)
        t.ok(displacement(b, 104, 100) < 0.01, "held pair overlaps")
        t.eq(physics:releaseCollisionIgnore(handle), true)
        t.eq(physics:releaseCollisionIgnore(handle), false, "double release reports false")
        step(physics)
        t.ok(displacement(b, 104, 100) > 1, "released pair collides again")

        a:addTags("solid")
        b:addTags("object")
        t.eq(physics:shouldIgnoreCollision(a, b), false, "solid and object collide by default")
        physics:addIgnoreRule("solid", "object")
        t.eq(physics:shouldIgnoreCollision(b, a), true, "custom rule is symmetric")
        physics:removeIgnoreRule("object", "solid")
        t.eq(physics:shouldIgnoreCollision(a, b), false, "removed rule no longer ignores")

        physics:addTemporaryIgnore(a, b, 0.1)
        t.eq(physics:isPairIgnored(b, a), true)
        physics:update(0.2)
        t.eq(physics:isPairIgnored(a, b), false, "temporary ignore expires")
        world:destroy()
    end)

    t.test("warp colliders never block Souls but still register as touching", function()
        local world, physics = makePhysics()
        local warp = WarpSpawner.spawn(physics, { id = "testWarp", x = 90, y = 90, width = 20, height = 20 })
        local soul = makeMover(physics, 104, 100, { "soul", "pushable" })
        step(physics)
        t.ok(displacement(soul, 104, 100) < 0.01, "warp does not push the Soul")
        t.eq(Collision.isColliding(soul, warp), true, "Collision.isColliding detects warp")
        t.eq(soul:isTouching("warp"), true, "isTouching detects warp")
        t.eq(#soul:getBlockingCollisions("warp", -1, 0), 0, "warp never blocks")

        -- Sensor-body Husks (e.g. platform bridges) must never register as blocking collisions.
        local bridge = HuskRegistry.pointWoodBridgeH.spawn(
            { physics = physics },
            { id = "pointWoodBridgeH", x = 200, y = 100 }
        )
        soul:setPosition(200, 100)
        step(physics)
        t.eq(soul:isTouching("solid"), true, "bridge sensor body still reports touching")
        t.eq(#soul:getBlockingCollisions("solid", 1, 0), 0, "sensor body never reports as blocking")
        t.eq(#soul:getBlockingCollisions("solid", -1, 0), 0, "sensor body never reports as blocking (reverse)")
        bridge:destroy()
        world:destroy()
    end)

    t.test("Collider and metadata tag vocabularies stay strictly disjoint", function()
        for tagA, others in pairs(physicsIgnore.DEFAULT_RULES) do
            t.eq(Physics.isColliderTag(tagA), true, "DEFAULT_RULES key is registered: " .. tagA)
            for _, tagB in ipairs(others) do
                t.eq(Physics.isColliderTag(tagB), true, "DEFAULT_RULES value is registered: " .. tagB)
            end
        end

        for _, registry in ipairs({ HuskRegistry, SoulRegistry }) do
            for id, scantling in pairs(registry) do
                for _, metaTag in ipairs(scantling.tags) do
                    t.eq(
                        Physics.isColliderTag(metaTag),
                        false,
                        string.format("%s metadata tag '%s' must not be a collider tag", id, metaTag)
                    )
                end
            end
        end

        local world, physics = makePhysics()
        local ctx = { physics = physics }
        local chest = HuskRegistry.pointChest.spawn(ctx, { id = "pointChest", x = 100, y = 100 })
        local pit = HuskRegistry.pointCampfirePit.spawn(ctx, { id = "pointCampfirePit", x = 40, y = 40 })

        -- Unknown or metadata tags are rejected on collider APIs.
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            chest.collider:addTags("container")
        end, "Unknown collider tag")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            chest.collider:hasTag("container")
        end, "Unknown collider tag")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            chest.collider:isTouching("container")
        end, "Unknown collider tag")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            chest:hasColliderTag("container")
        end, "Unknown collider tag")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            pit:hasColliderTag("container")
        end, "Unknown collider tag")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            physics:addIgnoreRule("foo", "solid")
        end, "Unknown collider tag")

        -- Collider tags are rejected on metadata APIs.
        t.fails(function()
            chest:hasTag("solid")
        end, "Box2D collider tag")
        t.fails(function()
            SoulRegistry:hasTag("pointNinjaMageBlack", "pushable")
        end, "Box2D collider tag")
        t.fails(function()
            HuskRegistry:getByTag("solid")
        end, "Box2D collider tag")
        t.fails(function()
            Husk.new({
                x = 0,
                y = 0,
                width = 16,
                height = 16,
                spriteSheet = GArt["potted-plant"],
                inert = true,
                tags = { "solid" },
            })
        end, "Box2D collider tag")

        chest:destroy()
        pit:destroy()
        world:destroy()
    end)

    t.test("Husk enforces noCollider/walkableTop/bounceable invariants with colliderTags and NavGraph", function()
        local world, physics = makePhysics()

        t.fails(function()
            huskFactory.define({
                spriteKey = "potted-plant",
                collider = false,
                colliderTags = { "solid" },
            })
        end, "needs a collider")

        t.fails(function()
            huskFactory.define({
                spriteKey = "potted-plant",
                collider = false,
                tags = { "decal" },
            })
        end, "without groundEffect = true")

        -- Every HuskRegistry entry keeps `groundEffect` and metadata tag `"decal"` strictly 1:1.
        for id, scantling in pairs(HuskRegistry) do
            local preview = scantling.spawn({ inert = true }, { id = id, x = 0, y = 0 })
            t.eq(
                HuskRegistry:hasTag(id, "decal"),
                preview.groundEffect,
                id .. " registry decal tag matches groundEffect"
            )
            t.eq(preview:hasTag("decal"), preview.groundEffect, id .. " instance decal tag matches groundEffect")
        end

        t.fails(function()
            Husk.new({
                x = 0,
                y = 0,
                width = 16,
                height = 16,
                spriteSheet = GArt["potted-plant"],
                noCollider = true,
                colliderTags = { "solid" },
                physics = physics,
            })
        end, "noCollider Husk cannot specify colliderTags")

        for _, tag in ipairs({ "effect", "ghost", "ignore", "warp" }) do
            t.fails(function()
                Husk.new({
                    x = 0,
                    y = 0,
                    width = 16,
                    height = 16,
                    colliderWidth = 12,
                    colliderHeight = 12,
                    spriteSheet = GArt["potted-plant"],
                    walkableTop = true,
                    colliderTags = { tag },
                    physics = physics,
                })
            end, "walkableTop Husk needs a solid collider")

            t.fails(function()
                Husk.new({
                    x = 0,
                    y = 0,
                    width = 16,
                    height = 16,
                    colliderWidth = 12,
                    colliderHeight = 12,
                    spriteSheet = GArt["potted-plant"],
                    bounceable = true,
                    colliderTags = { tag },
                    physics = physics,
                })
            end, "bounceable Husk needs a solid collider")

            local nonBlocking = Husk.new({
                x = 24,
                y = 8,
                width = 16,
                height = 16,
                colliderWidth = 14,
                colliderHeight = 14,
                spriteSheet = GArt["potted-plant"],
                colliderTags = { tag },
                physics = physics,
            })
            t.eq(nonBlocking.bounceable, false, tag .. " Husk defaults bounceable=false")
            nonBlocking:destroy()
        end

        -- NavGraph blocks on solid Husks but walks straight through soul-ignored collider tags.
        local map = MapData.new({ version = 1, width = 3, height = 1 })
        local query = MapQuery.new(map, MapCompiler.compile(map), {})
        local solidHusk = Husk.new({
            x = 24,
            y = 8,
            width = 16,
            height = 16,
            colliderWidth = 14,
            colliderHeight = 14,
            spriteSheet = GArt["potted-plant"],
            physics = physics,
        })
        local nav = NavGraph.new()
        nav:bind(query, { solidHusk })
        t.eq(nav:findPath(8, 8, 0, 40, 8, 0), nil, "solid Husk blocks NavGraph corridor")
        solidHusk:destroy()

        local effectHusk = Husk.new({
            x = 24,
            y = 8,
            width = 16,
            height = 16,
            colliderWidth = 14,
            colliderHeight = 14,
            spriteSheet = GArt["potted-plant"],
            colliderTags = { "effect" },
            physics = physics,
        })
        nav:bind(query, { effectHusk })
        t.ok(nav:findPath(8, 8, 0, 40, 8, 0) ~= nil, "effect Husk does not block NavGraph")
        effectHusk:destroy()

        world:destroy()
    end)
end
