---@param t TestHarness
return function(t)
    local function makeWorld()
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        return world, physics
    end

    local function makeDummyVessel(physics, opts)
        local body = physics:collider(opts.x, opts.y, {
            width = 12,
            height = 12,
            bodyType = "dynamic",
            tags = { "soul" },
        })
        local v = {
            x = opts.x,
            y = opts.y,
            elevation = opts.elevation or 0,
            z = opts.z or 0,
            zHeight = 16,
            team = opts.team,
            collider = body,
            pendingRemoval = false,
            destroyed = false,
            canDeal = opts.canDeal ~= false,
            canTake = opts.canTake ~= false,
            hurtHits = {},
            nudgeHits = {},
        }
        body.owner = v
        function v:getPosition()
            return self.collider:getPosition()
        end
        function v:isRemoved()
            return self.pendingRemoval or self.destroyed
        end
        function v:canDealDamage()
            return self.canDeal
        end
        function v:canTakeDamage()
            return self.canTake
        end
        function v:hurt(hit)
            table.insert(self.hurtHits, hit)
        end
        function v:nudge(hit)
            table.insert(self.nudgeHits, hit)
        end
        return v
    end

    local function stepCombat(world, combat, frames)
        for _ = 1, (frames or 2) do
            world:update(1 / 60)
            combat:resolve()
        end
    end

    t.test("team filtering: same team ignored, opposite team and team-less hit", function()
        local world, physics = makeWorld()
        local combat = Combat.new(world)

        local ally = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.PLAYER })
        local foe = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.ENEMY })
        local hazard = makeDummyVessel(physics, { x = 100, y = 100, team = nil })

        local allyHurt = HurtBox.new(ally, { radius = 10 })
        local foeHurt = HurtBox.new(foe, { radius = 10 })

        local playerHit = Hitbox.new(ally, {
            radius = 12,
            hitOnce = true,
            damageSource = { type = Damage.TYPES.PHYSICAL, amount = 2 },
        })
        stepCombat(world, combat, 2)
        t.eq(#ally.hurtHits, 0, "owner does not hit itself")
        t.eq(#foe.hurtHits, 1, "opposite team takes hit")

        -- Team-less hazard hits both player and enemy
        local hazardHit = Hitbox.new(hazard, {
            radius = 12,
            hitOnce = true,
            damageSource = { type = Damage.TYPES.ENVIRONMENT, amount = 1 },
        })
        stepCombat(world, combat, 2)
        t.eq(#ally.hurtHits, 1, "team-less hitbox hits player")
        t.eq(#foe.hurtHits, 2, "team-less hitbox hits enemy")

        playerHit:destroy()
        hazardHit:destroy()
        world:destroy()
    end)

    t.test(
        "damageable=false hurtbox rejects contact hitboxes, accepts hitOnce via nudge without REALM_HIT_LANDED",
        function()
            local world, physics = makeWorld()
            local combat = Combat.new(world)

            local hitEvents = 0
            local unsub = Herald.hearken(Events.REALM_HIT_LANDED, function()
                hitEvents = hitEvents + 1
            end)

            local attacker = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.PLAYER })
            local friendly = makeDummyVessel(physics, { x = 100, y = 100, team = nil })
            local friendlyHurt = HurtBox.new(friendly, { radius = 10, damageable = false, knockbackScale = 0.5 })

            -- Contact hitbox (hitOnce = false) must NOT shove non-damageable NPCs
            local contact = Hitbox.new(attacker, {
                radius = 12,
                hitOnce = false,
                damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1, knockbackSpeed = 100 },
            })
            stepCombat(world, combat, 2)
            t.eq(#friendly.nudgeHits, 0, "contact hitbox ignored by damageable=false hurtbox")
            t.eq(#friendly.hurtHits, 0)
            contact:destroy()

            -- hitOnce hitbox DOES nudge, scaled by knockbackScale, and skips REALM_HIT_LANDED
            local swing = Hitbox.new(attacker, {
                radius = 12,
                hitOnce = true,
                damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1, knockbackSpeed = 100 },
            })
            stepCombat(world, combat, 2)
            t.eq(#friendly.nudgeHits, 1, "hitOnce hitbox nudges damageable=false hurtbox")
            t.near(friendly.nudgeHits[1].knockbackSpeed, 50, 0.01, "knockback scaled by knockbackScale")
            t.eq(hitEvents, 0, "nudge must not emit REALM_HIT_LANDED")

            swing:destroy()
            unsub()
            world:destroy()
        end
    )

    t.test("canDealDamage=false suppresses damage, and requiresLineOfSight is blocked by static wall", function()
        local world, physics = makeWorld()
        local combat = Combat.new(world)

        local attacker = makeDummyVessel(physics, { x = 80, y = 100, team = Damage.TEAMS.PLAYER, canDeal = false })
        local target = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.ENEMY })
        local targetHurt = HurtBox.new(target, { radius = 14 })
        local swing = Hitbox.new(attacker, {
            radius = 28,
            hitOnce = true,
            requiresLineOfSight = true,
            damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1 },
        })

        stepCombat(world, combat, 2)
        t.eq(#target.hurtHits, 0, "attacker with canDealDamage=false deals no hit")

        -- Place a static solid wall between x=80 and x=100, then re-enable attacker
        local wall = physics:collider(90, 100, { width = 4, height = 40, bodyType = "static", shape = "rectangle" })
        attacker.canDeal = true
        stepCombat(world, combat, 2)
        t.eq(#target.hurtHits, 0, "intervening static wall blocks requiresLineOfSight hit")

        -- Destroy wall and verify hit now lands and emits REALM_HIT_LANDED
        local hitEvents = 0
        local unsub = Herald.hearken(Events.REALM_HIT_LANDED, function()
            hitEvents = hitEvents + 1
        end)
        wall:destroy()
        stepCombat(world, combat, 2)
        t.eq(#target.hurtHits, 1, "hit lands once wall is removed")
        t.eq(hitEvents, 1, "damaging hit emits REALM_HIT_LANDED")

        unsub()
        swing:destroy()
        world:destroy()
    end)

    t.test("Collision.queryCircleArea skips hitbox and hurtbox sensors", function()
        local world, physics = makeWorld()
        local actor = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.PLAYER })
        local hb = Hitbox.new(actor, {
            radius = 40,
            damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1 },
        })
        local hurt = HurtBox.new(actor, { radius = 40 })
        world:update(1 / 60)

        -- Query at (130, 100) radius 5: overlaps the 40px sensors, NOT the 12x12 body at (100, 100)
        local hits = Collision.queryCircleArea(world, 130, 100, 5, { "soul" })
        t.eq(#hits, 0, "sensor fixtures must be ignored by queryCircleArea")

        hb:destroy()
        world:destroy()
    end)

    t.test("Projectile hits a static damageable vessel via Combat instead of stopping as a wall", function()
        local world, physics = makeWorld()
        local combat = Combat.new(world)

        -- Static body carrying an active HurtBox (like a breakable prop)
        local targetBody = physics:collider(140, 100, {
            width = 14,
            height = 10,
            bodyType = "static",
            shape = "rectangle",
            tags = { "husk" },
        })
        local target = {
            x = 140,
            y = 100,
            elevation = 0,
            z = 0,
            zHeight = 16,
            collider = targetBody,
            pendingRemoval = false,
            destroyed = false,
            hurtHits = {},
        }
        targetBody.owner = target
        function target:getPosition()
            return self.collider:getPosition()
        end
        function target:isRemoved()
            return self.pendingRemoval or self.destroyed
        end
        function target:canTakeDamage()
            return true
        end
        function target:hurt(hit)
            table.insert(self.hurtHits, hit)
        end
        target.hurtbox = HurtBox.new(target, { radius = 9, offsetY = -3 })

        local shuriken = WeaponRegistry.ranged["shuriken"].spawn(
            { physics = physics },
            { x = 100, y = 100, z = 3, dirX = 1, dirY = 0, owner = nil }
        )
        for _ = 1, 20 do
            shuriken:update(1 / 60)
            world:update(1 / 60)
            shuriken:syncPosition()
            combat:resolve()
            shuriken:postPhysicsUpdate(1 / 60)
            if #target.hurtHits > 0 then
                break
            end
        end

        t.eq(#target.hurtHits, 1, "shuriken must damage static vessel with HurtBox before wall-stop removal")
        shuriken:destroy()
        world:destroy()
    end)
end
