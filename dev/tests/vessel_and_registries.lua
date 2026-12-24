local huskFactory = require("src.vessel.husk.huskFactory")
local shapes = require("src.engine.shapes")

---@param t TestHarness
return function(t)
    t.test("Vessel.new enforces abstract/concrete and INITIAL_STATE invariants", function()
        t.eq(rawget(Soul, "new"), nil, "abstract Soul must not define its own .new")
        t.fails(function()
            Vessel.new({}, Vessel)
        end, "concrete subclass", "Vessel.new rejects Vessel itself")
        t.fails(function()
            Vessel.new({}, Soul)
        end, "INITIAL_STATE", "Vessel.new rejects abstract Soul")

        local BadVessel = {}
        BadVessel.__index = BadVessel
        setmetatable(BadVessel, { __index = Vessel })
        t.fails(function()
            Vessel.new({}, BadVessel)
        end, "INITIAL_STATE", "Vessel.new rejects subclass without INITIAL_STATE")
    end)

    t.test("Vessel:changeState fails loudly if called during init()", function()
        local BadInit = {}
        BadInit.__index = BadInit
        setmetatable(BadInit, { __index = Vessel })
        BadInit.INITIAL_STATE = HuskIdleState.STATE_NAME

        function BadInit:init(def)
            Vessel.init(self, def)
            self:changeState(HuskIdleState.STATE_NAME)
        end

        t.fails(function()
            Vessel.new({
                x = 0,
                y = 0,
                width = 16,
                height = 16,
                spriteSheet = GArt["potted-plant"],
                inert = true,
            }, BadInit)
        end, "cannot be called inside init", "changeState inside init() must error")
    end)

    t.test("Player animations divide the sheet cleanly and preserve walk phase across turns", function()
        local player = Player.new({
            x = 0,
            y = 0,
            width = Player.SPRITE.width,
            height = Player.SPRITE.height,
            speed = 50,
            spriteSheet = GArt["sprite-player"],
            inert = true,
        })
        local imgW, imgH = player.spriteSheet:getDimensions()
        t.eq(imgW % player.width, 0, "player frame width divides sheet width")
        t.eq(imgH % player.height, 0, "player frame height divides sheet height")

        player:changeState(PlayerWalkState.STATE_NAME)
        player.animations.current:update(0.2)
        local phase = player.animations.current.timer

        player:faceAim(-1, -1)
        t.eq(player.animations.current, player.animations.back.walk, "upward facing uses back view")
        t.eq(player.animations.current.flippedH, true, "leftward facing mirrors horizontally")
        t.near(player.animations.current.timer, phase, 1e-4, "turning preserves walk phase")

        player:faceAim(0, -1)
        t.eq(player.animations.current.flippedH, true, "straight up keeps previous horizontal mirror")

        player:faceAim(1, 0)
        t.eq(player.animations.current, player.animations.front.walk, "horizontal facing uses front view")
        t.eq(player.animations.current.flippedH, false, "rightward facing clears horizontal mirror")
        t.near(player.animations.current.timer, phase, 1e-4, "turning back preserves walk phase")
    end)

    t.test("all SoulRegistry scantlings spawn cleanly with valid sheets and ground-anchor sortY", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local count = 0
        for id, scantling in pairs(SoulRegistry) do
            count = count + 1
            local anchorY = 120
            local soul = scantling.spawn({ physics = physics }, { id = id, x = 100, y = anchorY })
            t.ok(soul, "spawned soul for " .. id)
            t.ok(soul.spriteSheet, "spriteSheet present for " .. id)
            local imgW, imgH = soul.spriteSheet:getDimensions()
            t.eq(imgW % soul.width, 0, id .. " frame width divides sheet width")
            t.eq(imgH % soul.height, 0, id .. " frame height divides sheet height")
            t.near(soul:getSortY(), anchorY, 0.01, id .. " default getSortY() == obj.y")
            soul:destroy()
        end
        t.ok(count > 0, "at least one SoulRegistry entry exists")
        world:destroy()
    end)

    t.test("all HuskRegistry scantlings spawn cleanly with valid sheets, anchors, and platforms", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local sortOffsets = { pointTent = -20 }
        local count = 0
        for id, scantling in pairs(HuskRegistry) do
            count = count + 1
            local anchorY = 140
            local husk = scantling.spawn({ physics = physics }, { id = id, x = 100, y = anchorY })
            t.ok(husk, "spawned husk for " .. id)
            t.ok(husk.spriteSheet, "spriteSheet present for " .. id)
            local imgW, imgH = husk.spriteSheet:getDimensions()
            t.eq(imgW % husk.width, 0, id .. " frame width divides sheet width")
            t.eq(imgH % husk.height, 0, id .. " frame height divides sheet height")
            t.near(husk:getSortY(), anchorY + (sortOffsets[id] or 0), 0.01, id .. " sort anchor")
            t.ok(husk.zHeight > 0, id .. " has positive zHeight")
            t.ok(husk.zHeight <= husk.height, id .. " zHeight does not exceed sprite frame height")
            if husk.platform then
                t.ok(husk.platform.width > 0 and husk.platform.height > 0, id .. " platform has positive dimensions")
                t.ok(husk.collider.fixture:isSensor(), id .. " platform body fixture must be a sensor")
            end
            if husk.walkableTop then
                t.ok(husk.collider and not husk.collider.fixture:isSensor(), id .. " walkableTop needs solid collider")
                t.ok(
                    husk.colliderWidth > 0 and husk.colliderHeight > 0,
                    id .. " walkableTop needs positive collider dimensions"
                )
                t.ok(
                    husk.zHeight <= Height.JUMP_PEAK,
                    id .. " walkableTop zHeight is single-jump reachable from its base"
                )
                t.eq(husk.bounceable, false, id .. " walkableTop must not be bounceable")
            end
            husk:destroy()
        end
        t.ok(count > 0, "at least one HuskRegistry entry exists")
        world:destroy()
    end)

    t.test("Husk prop model: noCollider, groundEffect, walkableTop, bounceable, and zHeight default", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local ctx = { physics = physics }

        -- Pass-through clutter has no Box2D collider and anchors sortY at obj.y.
        for _, id in ipairs({ "pointCampLog", "pointMossyLog", "pointLogStool", "pointNotchedStump" }) do
            local h = HuskRegistry[id].spawn(ctx, { id = id, x = 80, y = 120 })
            t.eq(h.collider, nil, id .. " spawns without a Box2D collider")
            t.eq(h.bounceable, false, id .. " is not bounceable")
            t.eq(h.groundEffect, false, id .. " Y-sorts as normal pass-through prop")
            t.near(h:getSortY(), 120, 0.01, id .. " keeps ground anchor sortY")
            h:destroy()
        end

        -- Flat floor props use groundEffect without a Box2D collider.
        for _, id in ipairs({ "pointCampfirePit", "pointBoots", "propBangseok", "propRope", "propOpenBook" }) do
            local h = HuskRegistry[id].spawn(ctx, { id = id, x = 80, y = 120 })
            t.eq(h.collider, nil, id .. " spawns without a Box2D collider")
            t.eq(h.groundEffect, true, id .. " is flagged as groundEffect")
            h:destroy()
        end

        -- Roasting spit is 1 block high, solid, and not bounceable so a single jump clears it cleanly.
        local spit = HuskRegistry.pointRoastingSpit.spawn(ctx, { id = "pointRoastingSpit", x = 80, y = 120 })
        t.ok(spit.collider ~= nil, "roastingSpit has solid collider")
        t.eq(spit.zHeight, 16, "roastingSpit is 16px (1 block) tall")
        t.eq(spit.bounceable, false, "roastingSpit is not bounceable")
        spit:destroy()

        -- Solid bounceable props rebound airborne actors by default.
        local chest = HuskRegistry.pointChest.spawn(ctx, { id = "pointChest", x = 80, y = 120 })
        t.eq(chest.bounceable, true, "pointChest is bounceable")
        t.eq(chest.walkableTop, false, "pointChest is not walkableTop")
        chest:destroy()

        -- Flat-topped solid props opt into walkableTop (which disables bounce).
        local stump = HuskRegistry.pointLargeStump.spawn(ctx, { id = "pointLargeStump", x = 80, y = 120 })
        t.eq(stump.walkableTop, true, "largeStump is walkableTop")
        t.eq(stump.bounceable, false, "largeStump is not bounceable")
        stump:destroy()

        -- Default zHeight on extracted objects is math.floor(height / 2).
        local vase = HuskRegistry.propVase.spawn(ctx, { id = "propVase", x = 80, y = 120 })
        t.eq(vase.zHeight, math.max(1, math.floor(vase.height / 2)), "propVase defaults zHeight to height / 2")
        vase:destroy()

        -- groundEffect exclusivity assertions
        t.fails(function()
            huskFactory.define({
                spriteKey = "ninja-boots",
                groundEffect = true,
                sortOffsetY = -16,
            })
        end, "sortOffsetY", "groundEffect scantling cannot combine with sortOffsetY")

        t.fails(function()
            huskFactory.define({
                spriteKey = "ninja-boots",
                groundEffect = true,
                sortOffsetY = 0,
            })
        end, "sortOffsetY", "groundEffect scantling rejects even explicit sortOffsetY = 0")

        local sprite = GArt["ninja-boots"]
        t.fails(function()
            Husk.new({
                x = 80,
                y = 120,
                width = 16,
                height = 16,
                colliderWidth = 12,
                colliderHeight = 8,
                groundEffect = true,
                spriteSheet = sprite,
                physics = physics,
            })
        end, "solid collider", "groundEffect Husk cannot have a solid blocking collider")

        t.fails(function()
            Husk.new({
                x = 80,
                y = 120,
                width = 16,
                height = 16,
                colliderWidth = 12,
                colliderHeight = 8,
                sensor = true,
                extraColliders = { { offsetX = 0, offsetY = 0, width = 6, height = 6, sensor = false } },
                groundEffect = true,
                spriteSheet = sprite,
                physics = physics,
            })
        end, "solid collider", "groundEffect Husk cannot hide a blocking extraCollider")

        t.fails(function()
            Husk.new({
                x = 80,
                y = 120,
                width = 16,
                height = 16,
                noCollider = true,
                groundEffect = true,
                walkableTop = true,
                spriteSheet = sprite,
                physics = physics,
            })
        end, "walkableTop", "groundEffect Husk cannot combine with walkableTop")

        t.fails(function()
            Husk.new({
                x = 80,
                y = 120,
                width = 16,
                height = 16,
                noCollider = true,
                groundEffect = true,
                overhang = { sprite = sprite, sortOffsetY = 0 },
                spriteSheet = sprite,
                physics = physics,
            })
        end, "overhang", "groundEffect Husk cannot combine with overhang")

        t.fails(function()
            Husk.new({
                x = 80,
                y = 120,
                width = 16,
                height = 16,
                colliderWidth = 12,
                colliderHeight = 8,
                sensor = true,
                groundEffect = true,
                platform = { width = 12, height = 8 },
                spriteSheet = sprite,
                physics = physics,
            })
        end, "platform", "groundEffect Husk cannot combine with platform")

        local floorTrigger = Husk.new({
            x = 80,
            y = 120,
            width = 16,
            height = 16,
            colliderWidth = 12,
            colliderHeight = 8,
            sensor = true,
            groundEffect = true,
            spriteSheet = sprite,
            physics = physics,
        })
        t.eq(floorTrigger.groundEffect, true, "groundEffect Husk allows a non-blocking sensor trigger")
        t.eq(floorTrigger.bounceable, false, "sensor groundEffect Husk is not bounceable")
        floorTrigger:destroy()

        local ghostDecal = Husk.new({
            x = 80,
            y = 120,
            width = 16,
            height = 16,
            colliderWidth = 12,
            colliderHeight = 8,
            colliderTags = { "ghost" },
            groundEffect = true,
            spriteSheet = sprite,
            physics = physics,
        })
        t.eq(ghostDecal.groundEffect, true, "groundEffect Husk allows soul-ignored colliderTags")
        t.eq(ghostDecal.bounceable, false, "soul-ignored groundEffect Husk is not bounceable")
        ghostDecal:destroy()

        world:destroy()
    end)

    t.test("all WeaponRegistry melee and ranged entries satisfy shape and data invariants", function()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local meleeCount = 0
        for name, weapon in pairs(WeaponRegistry.melee) do
            meleeCount = meleeCount + 1
            t.eq(weapon.name, name, "melee registry key matches weapon.name")
            t.ok(weapon.arc.spread > 0 and weapon.arc.spread <= math.pi, name .. " arc spread in (0, pi]")
            local poly = shapes.arc(1, 0, weapon.arc.radius, weapon.arc.spread, weapon.arc.backOffset)
            local pts = { poly:getPoints() }
            t.ok(#pts / 2 <= 8, name .. " arc has at most 8 Box2D vertices")
            local norm = Damage.normalizeSource(weapon.damageSource)
            t.ok(norm and norm.amount > 0, name .. " damageSource normalizes cleanly")
        end
        t.ok(meleeCount > 0, "at least one melee weapon exists")

        local rangedCount = 0
        for name, weapon in pairs(WeaponRegistry.ranged) do
            rangedCount = rangedCount + 1
            t.eq(weapon.name, name, "ranged registry key matches weapon.name")
            if weapon.aimSprite then
                t.ok(GArt[weapon.aimSprite], name .. " aimSprite exists in GArt")
            end
            local proj = weapon.spawn({ physics = physics }, { x = 50, y = 50, z = 3, dirX = 1, dirY = 0, owner = nil })
            t.ok(proj and proj.collider, name .. " spawns Projectile with collider")
            t.ok(proj.collider.fixture:isSensor(), name .. " projectile primary body is sensor")
            proj:destroy()
        end
        t.ok(rangedCount > 0, "at least one ranged weapon exists")
        world:destroy()
    end)

    t.test("all MapTransitions targets exist and load cleanly via MapData.load", function()
        for warpName, dest in pairs(MapTransitions) do
            local data = MapData.load(dest.mapName)
            t.ok(data, "map loaded for warp " .. warpName .. " -> " .. dest.mapName)
            t.ok(data.width > 0 and data.height > 0, dest.mapName .. " has positive tile dimensions")
        end
    end)

    t.test("all authored maps load, serialize, have unique uids, and reference valid entries", function()
        local mapCount = 0
        for _, filename in ipairs(love.filesystem.getDirectoryItems("maps")) do
            local name = filename:match("^(.+)%.lua$")
            if name then
                mapCount = mapCount + 1
                local map = MapData.load(name)
                t.ok(map.width > 0 and map.height > 0, name .. " has positive dimensions")
                t.ok(#map:serialize() > 0, name .. " serializes cleanly")

                local seenUids = {}
                local function checkUid(record, context)
                    if record.uid ~= nil then
                        t.ok(type(record.uid) == "string" and record.uid ~= "", context .. " uid is non-empty string")
                        t.ok(not seenUids[record.uid], name .. " duplicate uid: " .. tostring(record.uid))
                        seenUids[record.uid] = true
                    end
                end

                for i, sticker in ipairs(map.stickers) do
                    local ctx = string.format("%s sticker#%d (%s)", name, i, tostring(sticker.sprite))
                    checkUid(sticker, ctx)
                    t.ok(TileAtlas.getSticker(sticker.sprite) ~= nil, ctx .. " exists in TileAtlas")
                end
                for i, husk in ipairs(map.spawns.husks) do
                    local ctx = string.format("%s husk#%d (%s)", name, i, tostring(husk.id))
                    checkUid(husk, ctx)
                    t.ok(rawget(HuskRegistry, husk.id) ~= nil, ctx .. " exists in HuskRegistry")
                end
                for i, soul in ipairs(map.spawns.souls) do
                    local ctx = string.format("%s soul#%d (%s)", name, i, tostring(soul.id))
                    checkUid(soul, ctx)
                    t.ok(rawget(SoulRegistry, soul.id) ~= nil, ctx .. " exists in SoulRegistry")
                end
                for i, warp in ipairs(map.spawns.warps) do
                    local ctx = string.format("%s warp#%d (%s)", name, i, tostring(warp.id))
                    checkUid(warp, ctx)
                    t.ok(MapTransitions[warp.id] ~= nil, ctx .. " exists in MapTransitions")
                end
            end
        end
        t.ok(mapCount > 0, "at least one authored map exists under maps/")
    end)
end
