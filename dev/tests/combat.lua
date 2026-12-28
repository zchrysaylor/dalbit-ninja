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

    local function stepCombat(physics, combat, frames)
        for _ = 1, (frames or 2) do
            physics:update(1 / 60)
            combat:resolve()
        end
    end

    t.test("team filtering: same team ignored, opposite team and team-less hit", function()
        local world, physics = makeWorld()
        local combat = Combat.new(physics)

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
        stepCombat(physics, combat, 2)
        t.eq(#ally.hurtHits, 0, "owner does not hit itself")
        t.eq(#foe.hurtHits, 1, "opposite team takes hit")

        -- Team-less hazard hits both player and enemy
        local hazardHit = Hitbox.new(hazard, {
            radius = 12,
            hitOnce = true,
            damageSource = { type = Damage.TYPES.ENVIRONMENT, amount = 1 },
        })
        stepCombat(physics, combat, 2)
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
            local combat = Combat.new(physics)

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
            stepCombat(physics, combat, 2)
            t.eq(#friendly.nudgeHits, 0, "contact hitbox ignored by damageable=false hurtbox")
            t.eq(#friendly.hurtHits, 0)
            contact:destroy()

            -- hitOnce hitbox DOES nudge, scaled by knockbackScale, and skips REALM_HIT_LANDED
            local swing = Hitbox.new(attacker, {
                radius = 12,
                hitOnce = true,
                damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1, knockbackSpeed = 100 },
            })
            stepCombat(physics, combat, 2)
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
        local combat = Combat.new(physics)

        local attacker = makeDummyVessel(physics, { x = 80, y = 100, team = Damage.TEAMS.PLAYER, canDeal = false })
        local target = makeDummyVessel(physics, { x = 100, y = 100, team = Damage.TEAMS.ENEMY })
        local targetHurt = HurtBox.new(target, { radius = 14 })
        local swing = Hitbox.new(attacker, {
            radius = 28,
            hitOnce = true,
            requiresLineOfSight = true,
            damageSource = { type = Damage.TYPES.PHYSICAL, amount = 1 },
        })

        stepCombat(physics, combat, 2)
        t.eq(#target.hurtHits, 0, "attacker with canDealDamage=false deals no hit")

        -- Place a static solid wall between x=80 and x=100, then re-enable attacker
        local wall = physics:collider(90, 100, { width = 4, height = 40, bodyType = "static", shape = "rectangle" })
        attacker.canDeal = true
        stepCombat(physics, combat, 2)
        t.eq(#target.hurtHits, 0, "intervening static wall blocks requiresLineOfSight hit")

        -- Destroy wall and verify hit now lands and emits REALM_HIT_LANDED
        local hitEvents = 0
        local unsub = Herald.hearken(Events.REALM_HIT_LANDED, function()
            hitEvents = hitEvents + 1
        end)
        wall:destroy()
        stepCombat(physics, combat, 2)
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
        physics:update(1 / 60)

        -- Query at (130, 100) radius 5: overlaps the 40px sensors, NOT the 12x12 body at (100, 100)
        local hits = Collision.queryCircleArea(world, 130, 100, 5, function(collider)
            return collider:hasTag("soul")
        end)
        t.eq(#hits, 0, "sensor fixtures must be ignored by queryCircleArea")

        hb:destroy()
        world:destroy()
    end)

    t.test("Projectile hits a static damageable vessel via Combat instead of stopping as a wall", function()
        local world, physics = makeWorld()
        local combat = Combat.new(physics)

        -- Static body carrying an active HurtBox (like a breakable prop)
        local targetBody = physics:collider(140, 100, {
            width = 14,
            height = 10,
            bodyType = "static",
            shape = "rectangle",
            tags = { "solid" },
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
            physics:update(1 / 60)
            shuriken:advance()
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

    t.test("shuriken cover blocking and knockback direction match at 30, 60 and 120 Hz", function()
        local realm = Realm.new()
        realm:enterMap(MapData.new({ version = 1, width = 20, height = 10, blocks = {} }), 16, 16)
        local context = realm:getSoulSpawnContext()

        ---Throw along `(dirX, dirY)` at an inert enemy, optionally behind a 1px wall.
        ---Returns the enemy's velocity along the flight direction on hit, or nil if never hit.
        local function throw(hz, startX, startY, dirX, dirY, enemyX, enemyY, wallOpts)
            local enemy = assert(SoulSpawner.spawn(context, { id = "pointCamoRed", x = enemyX, y = enemyY }))
            enemy:setPosition(enemyX, enemyY)
            enemy:syncPosition()
            enemy.ai = nil
            enemy.health = 2 -- survive the hit so its knockback can be read
            enemy:changeState(NpcIdleState.STATE_NAME)
            realm.souls = { enemy }
            local wall = wallOpts
                and realm.physics:collider(
                    wallOpts.x,
                    wallOpts.y,
                    { width = wallOpts.width, height = wallOpts.height, bodyType = "static" }
                )
            realm:fireProjectile({
                weaponName = "shuriken",
                x = startX,
                y = startY,
                z = 3,
                dirX = dirX,
                dirY = dirY,
            })

            local knockbackDot
            for _ = 1, hz do
                realm:update(1 / hz)
                if enemy.health < 2 then
                    local vx, vy = enemy:getLinearVelocity()
                    knockbackDot = vx * dirX + vy * dirY
                    break
                end
            end

            realm.hitstopTimer = 0
            ProjectileSpawner.destroyAll(realm.projectiles)
            realm.projectiles = {}
            SoulSpawner.destroyAll(realm.souls)
            realm.souls = {}
            if wall then
                wall:destroy()
            end
            return knockbackDot
        end

        local hWall = { x = 80, y = 100, width = 40, height = 1 }
        local vWall = { x = 100, y = 100, width = 1, height = 40 }
        for _, hz in ipairs({ 30, 60, 120 }) do
            -- Offsets cover different alignments of a 30 Hz step (~8.3px) with the thin wall.
            for offset = 0, 8, 2 do
                local label = string.format(" (%d Hz, offset %d)", hz, offset)
                local downY = 65 + offset
                t.eq(throw(hz, 80, downY, 0, 1, 80, 111, hWall), nil, "down shot blocked by wall" .. label)
                t.ok(throw(hz, 80, downY, 0, 1, 89, 95, hWall), "grazed enemy in front of wall still hit" .. label)
                t.ok((throw(hz, 80, downY, 0, 1, 80, 111) or 0) > 0, "down knockback follows flight" .. label)

                local upY = 135 - offset
                t.eq(throw(hz, 80, upY, 0, -1, 80, 95, hWall), nil, "up shot blocked by wall" .. label)
                t.ok((throw(hz, 80, upY, 0, -1, 80, 95) or 0) > 0, "up knockback follows flight" .. label)

                local rightX = 65 + offset
                t.eq(throw(hz, rightX, 100, 1, 0, 107, 100, vWall), nil, "right shot blocked by wall" .. label)
                t.ok((throw(hz, rightX, 100, 1, 0, 107, 100) or 0) > 0, "right knockback follows flight" .. label)
            end
        end
        realm:destroy()
    end)

    t.test("ProjectileFlight holds plateau height until the rim and grounds on lower surfaces", function()
        t.eq(ProjectileFlight.computeDownhillDropCoeff(10, 10, 40), 0, "flat shot stays flat")
        t.eq(ProjectileFlight.computeDownhillDropCoeff(10, 24, 40), 0, "uphill shot stays flat")

        local map = MapData.new({
            version = 1,
            width = 10,
            height = 10,
            blocks = { { x = 2, y = 2, xSpan = 4, ySpan = 3, zSpan = 4, type = "sod" } },
        })
        local bridge = {
            left = 64,
            right = 112,
            top = 64,
            bottom = 96,
            elevation = 16,
            underside = 12,
            thickness = 4,
            surfaceOnly = true,
        }
        local query = MapQuery.new(map, MapCompiler.compile(map), { bridge })

        local rimDist = ProjectileFlight.findPlateauRimDistance(query, 48, 34, 0, 1, 40, 32)
        t.near(rimDist, 30, 1, "finds south plateau rim ~30px ahead")
        t.eq(ProjectileFlight.findPlateauRimDistance(query, 40, 40, 1, 0, 20, 32), 20, "stays maxDist inside plateau")

        local proj = {
            x = 48,
            y = 34,
            prevX = 48,
            prevY = 34,
            elevation = 32,
            z = 3,
            launchWorldZ = 35,
            dropStartDist = rimDist,
            dropCoeff = ProjectileFlight.computeDownhillDropCoeff(35, 5, 40 - rimDist),
            travelDist = 0,
            hitGround = false,
            isRemoved = function()
                return false
            end,
        }
        proj.y = 62 -- still on plateau
        ProjectileFlight.updateSurface(proj, query)
        t.eq(proj.hitGround, false, "clears own plateau without self-clipping")
        t.eq(Height.getWorldZ(proj), 35, "holds launch height until crossing rim")

        proj.y = 74 -- at targetDist (40px)
        ProjectileFlight.updateSurface(proj, query)
        t.near(Height.getWorldZ(proj), 5, 1e-4, "arrives at targetWorldZ")

        proj.y = 82 -- past target onto ground
        ProjectileFlight.updateSurface(proj, query)
        t.eq(proj.hitGround, true, "flags ground impact on descent")

        -- Descending onto an elevated sensor bridge deck grounds on the deck.
        local bridgeProj = {
            x = 80,
            y = 48,
            prevX = 80,
            prevY = 48,
            elevation = 32,
            z = 3,
            launchWorldZ = 35,
            dropStartDist = 0,
            dropCoeff = ProjectileFlight.computeDownhillDropCoeff(35, 19, 24),
            travelDist = 0,
            hitGround = false,
            isRemoved = function()
                return false
            end,
        }
        bridgeProj.y = 78
        ProjectileFlight.updateSurface(bridgeProj, query)
        t.eq(bridgeProj.hitGround, true, "flags impact when descending through sensor bridge deck")
        t.eq(bridgeProj.elevation, 16, "snaps impact elevation onto bridge deck")

        local world, physics = makeWorld()
        local insideProj = ProjectileSpawner.spawn(physics, {
            weaponName = "shuriken",
            x = 48,
            y = 24,
            elevation = 32,
            z = 3,
            dirX = 0,
            dirY = 1,
            targetWorldZ = 5,
            targetDist = 20,
            isDownhill = true,
        }, query)
        t.eq(insideProj.dropCoeff, 0, "target inside shooter plateau falls back to flat")
        insideProj:destroy()
        world:destroy()
    end)

    t.test("RangedAim.resolve locks visible lower targets while respecting occlusion and damageability", function()
        local map = MapData.new({
            version = 1,
            width = 14,
            height = 12,
            blocks = {
                { x = 2, y = 4, xSpan = 4, ySpan = 3, zSpan = 4, type = "sod" },
                { x = 9, y = 4, xSpan = 3, ySpan = 3, zSpan = 5, type = "stone" },
            },
        })
        local compiled = MapCompiler.compile(map)
        local bridge = {
            left = 80,
            right = 128,
            top = 96,
            bottom = 128,
            elevation = 16,
            underside = 12,
            thickness = 4,
            surfaceOnly = true,
        }
        local query = MapQuery.new(map, compiled, { bridge })

        local function makeAimVessel(x, y, elev, team)
            return {
                x = x,
                y = y,
                width = 16,
                height = 16,
                originX = 8,
                originY = 12,
                scale = 1,
                elevation = elev,
                z = 0,
                zHeight = 16,
                sortOffsetY = 4,
                team = team,
                hurtbox = {},
                isRemoved = function()
                    return false
                end,
                getPosition = function(self)
                    return self.x, self.y
                end,
                getDrawPosition = function(self)
                    return self.x, self.y - self.elevation - self.z
                end,
                getSortY = function(self)
                    return self.y + self.sortOffsetY
                end,
            }
        end

        local shooter = makeAimVessel(72, 80, 32, "player")
        local _, plateauCid = query:surfaceAt(4, 5, 4)
        shooter.supportId = plateauCid

        local lowerEnemy = makeAimVessel(104, 120, 0, "enemy")
        local occludedEnemy = makeAimVessel(144, 56, 0, "enemy")
        local bridgeEnemy = makeAimVessel(104, 112, 16, "enemy")
        local peaceful = makeAimVessel(104, 148, 0, nil)
        peaceful.hurtbox.damageable = false
        local sameLevelBlocker = makeAimVessel(96, 86, 32, "enemy")
        local behindBlocker = makeAimVessel(96, 54, 0, "enemy")

        local aimEnemy = RangedAim.resolve(shooter, 104, 114, query, { { lowerEnemy, occludedEnemy } }, 3)
        t.eq(aimEnemy.targetVessel, lowerEnemy, "locks onto visible lower enemy")
        t.eq(aimEnemy.isDownhill, true, "enables downhill for lower enemy")

        local aimOccluded = RangedAim.resolve(shooter, 144, 50, query, { { occludedEnemy } }, 3)
        t.eq(aimOccluded.targetVessel, nil, "skips enemy occluded behind taller cliff")

        local aimBlocked = RangedAim.resolve(shooter, 96, 52, query, { { sameLevelBlocker, behindBlocker } }, 3)
        t.eq(aimBlocked.targetVessel, nil, "same-level enemy blocks lock onto lower enemy behind it")

        local aimBridge = RangedAim.resolve(shooter, 104, 92, query, { { bridgeEnemy } }, 3)
        t.eq(aimBridge.targetVessel, bridgeEnemy, "locks onto enemy standing on lower bridge")

        local aimPeaceful = RangedAim.resolve(shooter, 104, 142, query, { { peaceful } }, 3)
        t.eq(aimPeaceful.targetVessel, nil, "skips non-damageable hurtbox")

        local aimOwnWall = RangedAim.resolve(shooter, 48, 80, query, {}, 3)
        t.ok(aimOwnWall.isDownhill and aimOwnWall.targetY > 96, "retargets past shooter's own south cliff base")

        local groundShooter = makeAimVessel(104, 120, 0, "player")
        groundShooter.z = 14
        t.eq(RangedAim.resolve(groundShooter, 140, 120, query, {}, 3).isDownhill, false, "jumping on ground stays flat")
    end)
end
