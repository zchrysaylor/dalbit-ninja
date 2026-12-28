local huskFactory = require("src.vessel.husk.huskFactory")
local props = require("src.vessel.husk.scantlings.props")

---@param t TestHarness
return function(t)
    local DT = 1 / 60

    local function makeWorld()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        t.defer(function()
            world:destroy()
        end)
        return world, physics
    end

    local function isolated(name, fn)
        t.test(name, function()
            t.stub(Save, "data", nil)
            t.stub(Save, "slot", nil)
            t.stub(Save, "dirty", false)
            Save.new(1)
            fn()
        end)
    end

    local function makePlayer(x, y)
        local player = {
            x = x or 0,
            y = y or 0,
            elevation = 0,
            z = 0,
            zHeight = 14,
            height = 16,
            removed = false,
            dead = false,
        }
        function player:isRemoved()
            return self.removed
        end
        function player:isDead()
            return self.dead
        end
        function player:getPosition()
            return self.x, self.y
        end
        return player
    end

    local function makeCtx(physics, behaviorCtx)
        return { physics = physics, behaviorCtx = behaviorCtx or {} }
    end

    local function makeHit(source, damageType, amount)
        return {
            source = source,
            hitbox = nil,
            damage = amount or 1,
            knockbackSpeed = 0,
            stunDuration = 0,
            hitstopDuration = 0,
            x = 0,
            y = 0,
            damageType = damageType or Damage.TYPES.PHYSICAL,
        } --[[@as DamageHit]]
    end

    local function strike(physics, combat, attacker, damageType)
        local hitbox = Hitbox.new(attacker, {
            radius = 12,
            hitOnce = true,
            damageSource = {
                type = damageType or Damage.TYPES.PHYSICAL,
                amount = 1,
                knockbackSpeed = 120,
                stunDuration = 0.1,
            },
        })
        for _ = 1, 2 do
            physics:update(DT)
            combat:resolve()
        end
        hitbox:destroy()
    end

    isolated("husk behaviors attach on live spawns, merge props, and reject damageable+cuttable", function()
        local _, physics = makeWorld()
        local spawned = {}
        local spec = huskFactory.define({
            spriteKey = "potted-plant",
            colliderWidth = 10,
            colliderHeight = 8,
            interactPrompt = "Open",
            behaviors = {
                container = {
                    openSpriteKey = "ninja-chest-little-blue-open",
                    cargo = "ninja-amber-orb",
                },
                damageable = { hp = 2 },
            },
        })
        local behaviorCtx = {
            spawnHusk = function(cargoSpec, opts)
                spawned[#spawned + 1] = { spec = cargoSpec, opts = opts }
            end,
        }

        local inert = spec.spawn({ inert = true }, { id = "test", uid = "inert", x = 10, y = 20 })
        t.eq(inert.container, nil, "inert preview skips container behavior")
        t.eq(inert.damageable, nil, "inert preview skips damageable behavior")
        t.eq(inert:canInteract(), false, "inert preview is not interactable")

        local live = spec.spawn(makeCtx(physics, behaviorCtx), {
            id = "test",
            uid = "live1",
            x = 10,
            y = 20,
            props = { cargo = { { id = "ninja-clay-pot", count = 2 } }, hp = 5 },
        })
        t.ok(live.container ~= nil, "live spawn attaches container behavior")
        t.eq(live.damageable.hp, 5, "per-instance props override behavior config")
        t.eq(live.damageable.maxHp, 5)
        t.eq(live.container.config.openSpriteKey, "ninja-chest-little-blue-open", "scantling config preserved")
        t.eq(live:canInteract(), true)
        t.eq(live:getInteractPrompt(), "Open")
        live:interact(nil)
        t.eq(#spawned, 2, "counted cargo emits one husk per unit")
        t.eq(spawned[1].spec.id, "ninja-clay-pot")
        t.eq(spawned[1].opts.transient, false, "container cargo is non-transient so debris never evicts loot")
        t.ok(spawned[1].spec.x ~= spawned[2].spec.x or spawned[1].spec.y ~= spawned[2].spec.y, "counted drops scatter")

        t.fails(function()
            live:attachBehavior("cuttable", { hp = 1 })
        end, "cannot combine", "attachBehavior rejects combining damageable and cuttable")
        live:destroy()

        t.fails(function()
            huskFactory.define({
                spriteKey = "potted-plant",
                colliderWidth = 10,
                colliderHeight = 8,
                behaviors = { damageable = { hp = 1 }, cuttable = { hp = 1 } },
            })
        end, "cannot combine", "huskFactory.define rejects combining damageable and cuttable")

        local inspected = 0
        local mixedSpec = huskFactory.define({
            spriteKey = "ninja-brazier",
            colliderWidth = 12,
            colliderHeight = 8,
            interactPrompt = "Inspect",
            behaviors = { checkpoint = { saveRadius = 24 } },
            onInteract = function()
                inspected = inspected + 1
            end,
        })
        local mixed = mixedSpec.spawn(makeCtx(physics), { id = "test", uid = "mixed1", x = 30, y = 30 })
        t.eq(mixed:canInteract(), true, "proximity checkpoint does not shadow onInteract")
        mixed:interact(nil)
        t.eq(inspected, 1, "onInteract runs when proximity checkpoint is non-manual")
        mixed:destroy()

        local ctxObj = {}
        local viaContext = assert(
            HuskSpawner.spawn(
                { physics = physics, behaviorCtx = ctxObj },
                { id = "pointChest", uid = "spawner_context", x = 50, y = 50 }
            )
        )
        t.eq(viaContext.behaviorCtx, ctxObj, "HuskSpawner forwards behaviorCtx from context table")
        t.ok(viaContext.container ~= nil)
        viaContext:destroy()

        local legacy = assert(HuskSpawner.spawn(physics, { id = "pointChest", uid = "spawner_legacy", x = 60, y = 60 }))
        t.ok(legacy.container ~= nil, "legacy physics-first HuskSpawner signature still attaches behaviors")
        legacy:destroy()
    end)

    isolated("container persists opened state and discards cargo on reload", function()
        local _, physics = makeWorld()
        local spawned = {}
        local behaviorCtx = {
            spawnHusk = function(spec)
                spawned[#spawned + 1] = spec
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "ninja-chest-little-blue-closed",
            colliderWidth = 14,
            colliderHeight = 10,
            interactPrompt = "Open",
            behaviors = {
                container = {
                    openSpriteKey = "ninja-chest-little-blue-open",
                    cargo = "ninja-amber-orb",
                },
            },
        })

        local chest = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "chest1", x = 20, y = 20 })
        t.eq(chest.opened, false)
        t.eq(chest.spriteSheet, GArt["ninja-chest-little-blue-closed"])
        chest:interact(nil)
        t.eq(chest.opened, true)
        t.eq(chest.spriteSheet, GArt["ninja-chest-little-blue-open"])
        t.eq(Save.getState("chests", "chest1"), true)
        t.eq(#spawned, 1, "opening emits cargo once")
        chest:interact(nil)
        t.eq(#spawned, 1, "opened chest cannot emit again")
        chest:destroy()

        local reloaded = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "chest1", x = 20, y = 20 })
        t.eq(reloaded.opened, true, "saved opened state restored")
        t.eq(reloaded.spriteSheet, GArt["ninja-chest-little-blue-open"], "opened sprite restored on init")
        t.eq(reloaded:canInteract(), false)
        reloaded:interact(nil)
        t.eq(#spawned, 1, "reloaded chest does not duplicate loot")
        reloaded:destroy()
    end)

    isolated("damageable tracks HP, spawns chip/break drops, and persists defeat", function()
        local _, physics = makeWorld()
        local combat = Combat.new(physics)
        local spawned = {}
        local behaviorCtx = {
            spawnHusk = function(spec, opts)
                spawned[#spawned + 1] = { spec = spec, opts = opts }
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "potted-plant",
            colliderWidth = 10,
            colliderHeight = 8,
            behaviors = {
                damageable = {
                    hp = 2,
                    persist = true,
                    chip = "chipA",
                    debris = { { id = "debrisA", count = 2 } },
                    cargo = "lootA",
                },
            },
        })

        local target = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "pot1", x = 100, y = 104 })
        local attacker = Husk.new({
            x = target.x,
            y = target.y,
            width = 8,
            height = 8,
            colliderWidth = 8,
            colliderHeight = 8,
            bodyType = "dynamic",
            team = Damage.TEAMS.PLAYER,
            spriteSheet = GArt["potted-plant"],
            physics = physics,
        })

        strike(physics, combat, attacker)
        t.eq(target.damageable.hp, 1, "first hit leaves 1 HP")
        t.ok(target.flashTimer > 0, "hit flashes the prop")
        t.eq(#spawned, 1, "partial hit spawns chip debris")
        t.eq(spawned[1].spec.id, "chipA")
        t.eq(spawned[1].opts.transient, true)
        t.eq(Save.getState("defeated", "pot1"), nil)

        strike(physics, combat, attacker)
        t.eq(target.damageable.hp, 0)
        t.eq(#spawned, 4, "lethal hit spawns debris and cargo")
        t.eq(spawned[2].spec.id, "debrisA")
        t.eq(spawned[3].spec.id, "debrisA")
        t.eq(spawned[4].spec.id, "lootA")
        t.eq(spawned[2].opts.transient, true)
        t.eq(Save.getState("defeated", "pot1"), true, "persistent defeat saved")
        t.eq(target:isRemoved(), true, "destroyed prop marked for removal")
        t.eq(target:canTakeDamage(), false)

        local defeated = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "pot1", x = 100, y = 104 })
        t.eq(defeated:isRemoved(), true, "persisted defeat removes prop immediately on spawn")
        t.eq(defeated.damageable.hp, 0)

        attacker:destroy()
        target:destroy()
        defeated:destroy()
    end)

    isolated("collectible ghosts, bobs, magnets with height check, and delivers via collectItem", function()
        local _, physics = makeWorld()
        local player = makePlayer(230, 200)
        local collected = {}
        local behaviorCtx = {
            getPlayer = function()
                return player
            end,
            collectItem = function(husk, itemId, count, unlock)
                collected[#collected + 1] = { husk = husk, itemId = itemId, count = count, unlock = unlock }
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "ninja-amber-orb",
            colliderWidth = 8,
            colliderHeight = 8,
            sensor = true,
            colliderTags = { "effect" },
            behaviors = {
                collectible = {
                    itemId = "amberOrb",
                    count = 2,
                    unlock = "hasOrb",
                    ghostDuration = 0.2,
                    magnetRadius = 44,
                    collectRadius = 8,
                    bobAmplitude = 2,
                },
            },
        })

        local orb = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "orb1", x = 200, y = 204 })
        t.eq(orb:hasColliderTag("ghost"), true, "spawned collectible is ghosted")
        t.eq(orb:hasColliderTag("effect"), true)
        orb:update(0.1)
        t.eq(orb:hasColliderTag("ghost"), true, "ghost lasts through short window")
        t.ok(math.abs(orb.drawOffsetY) > 0 and math.abs(orb.drawOffsetY) <= 2, "collectible bobs within amplitude")
        t.near(orb.x, 200, 0.01, "ghosted collectible does not magnet yet")

        -- Non-overlapping Z blocks magnet pull even after ghost expires.
        player.elevation = 32
        orb:update(0.1)
        t.eq(orb:hasColliderTag("ghost"), false, "ghost tag restored after duration")
        t.eq(orb:hasColliderTag("effect"), true, "normal tags preserved")
        t.near(orb.x, 200, 0.01, "height mismatch blocks magnet pull")

        player.elevation = 0
        orb:update(0.1)
        t.ok(orb.x > 200 and orb.x < 230, "collectible pulls toward player inside magnet radius")
        t.eq(orb.collectible.collected, false, "not collected before reaching pickup radius")

        orb:update(0.1)
        t.eq(orb.collectible.collected, true)
        t.eq(#collected, 1, "collectItem called once")
        t.eq(collected[1].itemId, "amberOrb")
        t.eq(collected[1].count, 2)
        t.eq(collected[1].unlock, "hasOrb")
        t.eq(Save.getState("visited", "amberOrb"), nil, "visited bucket is never polluted")
        t.eq(Save.getState("chests", "orb1"), true, "world pickup uid persisted in chests")
        t.eq(orb:isRemoved(), true)
        orb.collectible:collect()
        t.eq(#collected, 1, "single-collection guard blocks duplicates")
        orb:destroy()

        local reloaded = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "orb1", x = 200, y = 204 })
        t.eq(reloaded:isRemoved(), true, "persisted world pickup does not respawn on reload")
        reloaded:destroy()

        -- Transient drop (no uid) does not write to chests, and early destroy safely handles ghost cleanup.
        local transient = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", x = 230, y = 204 })
        t.eq(transient:hasColliderTag("ghost"), true)
        transient:destroy()

        -- Custom onCollect hook overrides ctx.collectItem.
        local callbackCount = 0
        local customSpec = huskFactory.define({
            spriteKey = "ninja-amber-orb",
            colliderWidth = 8,
            colliderHeight = 8,
            behaviors = {
                collectible = {
                    itemId = "amberOrb",
                    ghostDuration = 0,
                    collectRadius = 8,
                    onCollect = function()
                        callbackCount = callbackCount + 1
                    end,
                },
            },
        })
        player.x, player.y = 100, 100
        local customOrb = customSpec.spawn(makeCtx(physics, behaviorCtx), { id = "test", x = 100, y = 104 })
        customOrb:update(DT)
        t.eq(callbackCount, 1, "onCollect callback runs instead of ctx.collectItem")
        t.eq(#collected, 1)
        t.eq(customOrb:isRemoved(), true)
        customOrb:destroy()
    end)

    isolated(
        "switch syncs with triggers across multiple levers, swaps sprites, and honors once/hitOnce modes",
        function()
            local _, physics = makeWorld()
            local combat = Combat.new(physics)
            local spec = huskFactory.define({
                spriteKey = "ninja-chest-little-blue-closed",
                colliderWidth = 10,
                colliderHeight = 8,
                interactPrompt = "Pull",
                behaviors = {
                    switch = {
                        mode = "toggle",
                        hitActivates = true,
                        triggerId = "gate",
                        offSpriteKey = "ninja-chest-little-blue-closed",
                        onSpriteKey = "ninja-chest-little-blue-open",
                    },
                },
            })

            local leverA = spec.spawn(makeCtx(physics), { id = "test", uid = "levA", x = 30, y = 30 })
            local leverB = spec.spawn(makeCtx(physics), { id = "test", uid = "levB", x = 50, y = 30 })
            local unhearkenSync = Herald.hearken(Events.REALM_TRIGGER_CHANGED, function(id, value)
                leverA:onTriggerChanged(id, value)
                leverB:onTriggerChanged(id, value)
            end)
            t.defer(unhearkenSync)

            t.eq(leverA.switch.on, false)
            t.eq(leverB.switch.on, false)
            t.eq(leverA.spriteSheet, GArt["ninja-chest-little-blue-closed"])
            t.eq(leverA:getInteractPrompt(), "Pull")
            t.ok(leverA.hurtbox ~= nil, "hitActivates auto-attaches a hurtbox")

            leverA:interact(nil)
            t.eq(Triggers.isSet("gate"), true)
            t.eq(leverA.switch.on, true)
            t.eq(leverB.switch.on, true, "second lever on same trigger syncs automatically")
            t.eq(leverB.spriteSheet, GArt["ninja-chest-little-blue-open"])

            -- Turning leverB off clears the shared trigger and updates leverA; reload does NOT flip it back on.
            leverB:interact(nil)
            t.eq(Triggers.isSet("gate"), false)
            t.eq(leverA.switch.on, false)
            t.eq(leverB.switch.on, false)
            leverA:destroy()
            leverB:destroy()
            unhearkenSync()

            local reloadedA = spec.spawn(makeCtx(physics), { id = "test", uid = "levA", x = 30, y = 30 })
            t.eq(reloadedA.switch.on, false, "reloaded lever derives state from trigger, not stale levers bucket")
            t.eq(Triggers.isSet("gate"), false, "reload does not clobber cleared trigger")

            -- Verify real Combat hitOnce attack flips hitActivates, while continuous contact hitbox does not.
            local attacker = Husk.new({
                x = reloadedA.x,
                y = reloadedA.y,
                width = 8,
                height = 8,
                colliderWidth = 8,
                colliderHeight = 8,
                bodyType = "dynamic",
                team = Damage.TEAMS.PLAYER,
                spriteSheet = GArt["potted-plant"],
                physics = physics,
            })
            local contactHb = Hitbox.new(attacker, {
                radius = 12,
                damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1 },
                hitOnce = false,
            })
            physics:update(DT)
            combat:resolve()
            contactHb:destroy()
            t.eq(reloadedA.switch.on, false, "continuous contact hitbox does not flip hitActivates switch")

            reloadedA.hitCooldownTimer = 0
            strike(physics, combat, attacker)
            t.eq(reloadedA.switch.on, true, "discrete hitOnce attack flips hitActivates switch")
            t.eq(Triggers.isSet("gate"), true)
            t.ok(reloadedA.flashTimer > 0)
            attacker:destroy()
            reloadedA:destroy()

            local events = {}
            local unhearken = Herald.hearken(Events.REALM_TRIGGER_CHANGED, function(id, value)
                events[#events + 1] = { id = id, value = value }
            end)
            t.defer(unhearken)

            local onceSpec = huskFactory.define({
                spriteKey = "potted-plant",
                colliderWidth = 10,
                colliderHeight = 8,
                behaviors = {
                    switch = { mode = "once", triggerId = "gate2" },
                },
            })
            local once = onceSpec.spawn(makeCtx(physics), { id = "test", uid = "lev2", x = 40, y = 40 })
            t.eq(once:canInteract(), true)
            once:interact(nil)
            t.eq(once.switch.on, true)
            t.eq(Save.getState("triggers", "gate2"), true)
            t.eq(#events, 1, "trigger publish broadcasts once")
            t.eq(events[1].id, "gate2")
            t.eq(events[1].value, true)
            t.eq(once:canInteract(), false, "once switch locks after activation")
            once:interact(nil)
            t.eq(#events, 1, "locked once switch does not republish")
            once:destroy()

            local overrideSpec = huskFactory.define({
                spriteKey = "potted-plant",
                colliderWidth = 10,
                colliderHeight = 8,
                behaviors = { switch = { triggerId = "defaultDoor" } },
            })
            local override = overrideSpec.spawn(makeCtx(physics), {
                id = "test",
                uid = "lev3",
                x = 50,
                y = 50,
                props = { trigger = "doorX" },
            })
            t.eq(override.switch.triggerId, "doorX", "per-instance trigger prop overrides default triggerId")
            override:destroy()
        end
    )

    isolated("hazard cycles active/idle, filters trigger changes, and cleans up its hitbox", function()
        local _, physics = makeWorld()
        local combat = Combat.new(physics)
        local triggerOn = true
        local behaviorCtx = {
            getTrigger = function(id)
                return id == "trapOn" and triggerOn
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "ninja-trapdoor-wood",
            colliderWidth = 14,
            colliderHeight = 10,
            sensor = true,
            colliderTags = { "effect" },
            zHeight = 6,
            behaviors = {
                hazard = {
                    radius = 8,
                    activeDuration = 0.5,
                    idleDuration = 0.5,
                    requireTrigger = "trapOn",
                    damageSource = {
                        type = Damage.TYPES.ENVIRONMENT,
                        amount = 1,
                        knockbackSpeed = 100,
                        stunDuration = 0.1,
                    },
                },
            },
        })

        local trap = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "trap1", x = 100, y = 104 })
        t.ok(trap.hazard.hitbox ~= nil, "hazard attaches a hitbox")
        t.eq(trap.hazard.active, true)
        t.eq(trap:canDealDamage(), true)

        local targetCollider =
            physics:collider(trap.x, trap.y, { width = 10, height = 10, bodyType = "dynamic", tags = { "soul" } })
        local hits = 0
        local target = {
            x = trap.x,
            y = trap.y,
            elevation = 0,
            z = 0,
            zHeight = 16,
            collider = targetCollider,
            removed = false,
        }
        function target:isRemoved()
            return self.removed
        end
        function target:getPosition()
            return self.collider:getPosition()
        end
        function target:canTakeDamage()
            return true
        end
        function target:hurt()
            hits = hits + 1
        end
        function target:nudge() end
        target.hurtbox = HurtBox.new(target, { radius = 8 })
        targetCollider.owner = target

        for _ = 1, 2 do
            physics:update(DT)
            combat:resolve()
        end
        t.ok(hits > 0, "active armed hazard damages an overlapping hurtbox")

        trap:update(0.5)
        t.eq(trap.hazard.active, false, "hazard enters idle phase")
        t.eq(trap:canDealDamage(), false)
        hits = 0
        for _ = 1, 2 do
            physics:update(DT)
            combat:resolve()
        end
        t.eq(hits, 0, "idle hazard deals no damage")

        trap:update(0.5)
        t.eq(trap.hazard.active, true, "hazard returns to active phase")
        trap:onTriggerChanged("unrelated", false)
        t.eq(trap:canDealDamage(), true, "unrelated trigger ID does not disarm hazard")
        trap:onTriggerChanged("trapOn", false)
        t.eq(trap:canDealDamage(), false, "matching trigger ID disarms hazard")
        trap:onTriggerChanged("trapOn", true)
        t.eq(trap:canDealDamage(), true, "matching trigger ID re-arms hazard")

        local invertedSpec = huskFactory.define({
            spriteKey = "ninja-trapdoor-wood",
            colliderWidth = 14,
            colliderHeight = 10,
            sensor = true,
            colliderTags = { "effect" },
            behaviors = { hazard = { idleDuration = 0, requireTrigger = "!disableTrap" } },
        })
        local inverted = invertedSpec.spawn(makeCtx(physics), { id = "test", uid = "trap2", x = 160, y = 160 })
        t.eq(inverted:canDealDamage(), true, "inverted trigger starts armed while trigger unset")
        inverted:onTriggerChanged("disableTrap", true)
        t.eq(inverted:canDealDamage(), false, "inverted trigger disarms when set")
        inverted:update(10)
        t.eq(inverted.hazard.active, true, "idleDuration 0 stays always-on")
        inverted:destroy()

        local fixture = trap.hazard.hitbox.fixture
        trap:destroy()
        t.eq(fixture:isDestroyed(), true, "hazard destroy removes hitbox fixture")
        t.eq(trap.hazard.hitbox, nil)
    end)

    isolated("checkpoint uses proximity hysteresis, elevation overlap, and manual interact", function()
        local _, physics = makeWorld()
        local player = makePlayer(125, 100)
        local reached = {}
        local behaviorCtx = {
            getPlayer = function()
                return player
            end,
            reachCheckpoint = function(husk)
                reached[#reached + 1] = husk
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "ninja-brazier",
            colliderWidth = 12,
            colliderHeight = 8,
            zHeight = 16,
            behaviors = {
                checkpoint = { saveRadius = 24, saveResetRadius = 36 },
            },
        })

        local shrine = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "cp1", x = 100, y = 104 })
        t.eq(shrine:canInteract(), false, "proximity checkpoint is not a manual interactable")
        shrine:update(DT)
        t.eq(#reached, 0, "outside saveRadius does not trigger")

        player.x = 120
        shrine:update(DT)
        t.eq(#reached, 1, "entering saveRadius reaches checkpoint")

        player.x = 130
        shrine:update(DT)
        t.eq(#reached, 1, "staying inside reset radius keeps hysteresis latch")

        player.x = 137
        shrine:update(DT)
        player.x = 120
        shrine:update(DT)
        t.eq(#reached, 2, "leaving reset radius re-arms checkpoint")

        player.elevation = 32
        shrine:update(DT)
        t.eq(#reached, 2, "jumping beside a shrine does not break hysteresis latch")
        player.elevation = 0
        shrine:update(DT)
        t.eq(#reached, 2, "landing beside a shrine does not re-trigger checkpoint")

        player.x = 137
        shrine:update(DT)
        player.x = 120
        player.elevation = 32
        shrine:update(DT)
        t.eq(#reached, 2, "entering from non-overlapping elevation does not trigger checkpoint")
        player.elevation = 0
        shrine:update(DT)
        t.eq(#reached, 3, "entering at matching elevation triggers checkpoint")

        player.x = 137
        shrine:update(DT)
        player.x = 120
        player.dead = true
        shrine:update(DT)
        t.eq(#reached, 3, "dead player does not trigger checkpoint")
        player.dead = false
        shrine:update(DT)
        t.eq(#reached, 4)
        shrine:destroy()

        local manualSpec = huskFactory.define({
            spriteKey = "ninja-brazier",
            colliderWidth = 12,
            colliderHeight = 8,
            interactPrompt = "Rest",
            behaviors = { checkpoint = { interact = true } },
        })
        local manual = manualSpec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "cp2", x = 200, y = 200 })
        t.eq(manual:canInteract(), true)
        t.eq(manual:getInteractPrompt(), "Rest")
        manual:interact(nil)
        t.eq(#reached, 5)
        t.eq(reached[5], manual)
        manual:destroy()

        local fallbackEvents = {}
        local unhearken = Herald.hearken(Events.REALM_CHECKPOINT_REACHED, function(source)
            fallbackEvents[#fallbackEvents + 1] = source
        end)
        t.defer(unhearken)
        local fallback = manualSpec.spawn(makeCtx(physics), { id = "test", uid = "cp3", x = 220, y = 200 })
        fallback:interact(nil)
        t.eq(#fallbackEvents, 1, "omitted reachCheckpoint falls back to Herald event")
        t.eq(fallbackEvents[1], fallback)
        fallback:destroy()
    end)

    isolated("cuttable accepts only melee damage, drops cargo, and can stay as a stump", function()
        local _, physics = makeWorld()
        local spawned = {}
        local behaviorCtx = {
            spawnHusk = function(spec, opts)
                spawned[#spawned + 1] = { spec = spec, opts = opts }
            end,
        }
        local spec = huskFactory.define({
            spriteKey = "potted-plant",
            colliderWidth = 10,
            colliderHeight = 8,
            behaviors = {
                cuttable = { hp = 1, cargo = "grassDrop" },
            },
        })
        local meleeType = Damage.TYPES.MELEE

        local grass = spec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "grass1", x = 70, y = 70 })
        t.ok(grass.hurtbox ~= nil, "cuttable attaches a hurtbox")
        t.eq(grass.hurtbox:acceptsType(Damage.TYPES.ENVIRONMENT), false, "environmental damage rejected")
        t.eq(grass.hurtbox:acceptsType(Damage.TYPES.PHYSICAL), false, "shuriken/physical damage rejected")
        t.eq(grass.hurtbox:acceptsType(meleeType), true, "melee damage accepted")

        grass:hurt(makeHit(grass, Damage.TYPES.ENVIRONMENT))
        t.eq(grass.cuttable.cut, false, "wrong damageType ignored even on direct hurt()")

        grass.hitCooldownTimer = 0
        grass:hurt(makeHit(grass, meleeType))
        t.eq(grass.cuttable.cut, true)
        t.eq(#spawned, 1, "cut spawns cargo once")
        t.eq(spawned[1].spec.id, "grassDrop")
        t.eq(spawned[1].opts.transient, false, "cuttable cargo is non-transient")
        t.eq(grass:isRemoved(), true, "cuttable without stump sprite is removed")
        grass:hurt(makeHit(grass, meleeType))
        t.eq(#spawned, 1)
        grass:destroy()

        local stumpSpec = huskFactory.define({
            spriteKey = "potted-plant",
            colliderWidth = 10,
            colliderHeight = 8,
            behaviors = {
                cuttable = {
                    hp = 1,
                    cutSpriteKey = "ninja-chest-little-blue-open",
                    cargo = "grassDrop",
                },
            },
        })
        local stump = stumpSpec.spawn(makeCtx(physics, behaviorCtx), { id = "test", uid = "grass2", x = 80, y = 80 })
        stump:hurt(makeHit(stump, meleeType))
        t.eq(stump:isRemoved(), false, "cuttable with cutSpriteKey stays in the scene")
        t.eq(stump.spriteSheet, GArt["ninja-chest-little-blue-open"])
        t.eq(stump:canTakeDamage(), false, "cut stump cannot be cut again")
        t.eq(#spawned, 2)
        stump:hurt(makeHit(stump, meleeType))
        t.eq(#spawned, 2)
        stump:destroy()
    end)

    isolated("reference behavior props spawn with attached behaviors and dialogue alignment", function()
        local _, physics = makeWorld()
        local opened = {}
        local behaviorCtx = {
            openDialogue = function(opts)
                opened[#opened + 1] = opts
            end,
        }
        local ctx = makeCtx(physics, behaviorCtx)

        local pot = props.clayPot.spawn(ctx, { id = "clayPot", uid = "p1", x = 40, y = 40 })
        t.ok(pot.damageable ~= nil and pot.damageable.hp == 2, "clayPot has damageable hp 2")
        t.ok(pot.hurtbox ~= nil, "clayPot attaches hurtbox")
        pot:destroy()

        local orb = props.amberOrb.spawn(ctx, { id = "amberOrb", uid = "p2", x = 50, y = 50 })
        t.ok(orb.collectible ~= nil and orb.collectible.config.itemId == "amberOrb")
        t.eq(orb:hasColliderTag("effect"), true)
        t.eq(orb:hasColliderTag("ghost"), true)
        orb:destroy()

        local sign = props.woodenSign.spawn(ctx, {
            id = "woodenSign",
            uid = "p3",
            x = 60,
            y = 60,
            props = { dialogue = "hello", speaker = "Signpost" },
        })
        t.eq(sign:hasTag("interactive"), true)
        t.eq(sign:hasColliderTag("interactable"), true)
        t.eq(sign:getInteractPrompt(), "Read")
        sign:interact(nil)
        t.eq(#opened, 1, "woodenSign opens dialogue when instance dialogue prop exists")
        t.eq(opened[1].pages, "hello")
        t.eq(opened[1].speaker, "Signpost")
        t.eq(opened[1].source, sign)
        sign:destroy()

        local lever = props.lever.spawn(ctx, { id = "lever", uid = "p4", x = 70, y = 70 })
        t.ok(lever.switch ~= nil, "lever has switch behavior")
        t.eq(lever:getInteractPrompt(), "Pull")
        lever:interact(nil)
        t.eq(lever.switch.on, true)
        lever:destroy()

        local shrine = props.shrine.spawn(ctx, { id = "shrine", uid = "p5", x = 80, y = 80 })
        t.ok(shrine.checkpoint ~= nil, "shrine has checkpoint behavior")
        t.eq(shrine:canInteract(), false, "shrine checkpoint is proximity-based")
        shrine:destroy()

        local spike = props.floorSpike.spawn(ctx, { id = "floorSpike", uid = "p6", x = 90, y = 90 })
        t.ok(spike.hazard ~= nil, "floorSpike has hazard behavior")
        t.ok(spike.hazard.hitbox ~= nil, "floorSpike attaches hitbox")
        spike:destroy()
    end)
end
