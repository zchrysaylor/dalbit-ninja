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
        local customSortOverrides = { pointTent = true }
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
            if not customSortOverrides[id] then
                t.near(husk:getSortY(), anchorY, 0.01, id .. " default getSortY() == obj.y")
            end
            if husk.platform then
                t.ok(husk.platform.width > 0 and husk.platform.height > 0, id .. " platform has positive dimensions")
                t.ok(husk.collider.fixture:isSensor(), id .. " platform body fixture must be a sensor")
            end
            husk:destroy()
        end
        t.ok(count > 0, "at least one HuskRegistry entry exists")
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
end
