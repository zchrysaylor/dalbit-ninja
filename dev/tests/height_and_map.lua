---@param t TestHarness
return function(t)
    t.test("A jump clears two steps at every frame rate, never three", function()
        for _, hz in ipairs({ 15, 20, 30, 60, 120 }) do
            local actor = {
                z = 0,
                elevation = 0,
                isRemoved = function()
                    return false
                end,
            }
            Height.jump(actor)
            local peak = 0
            for _ = 1, hz do
                Height.updateVertical(actor, 1 / hz)
                peak = math.max(peak, actor.z)
            end
            t.near(peak, 21.6, 0.3, "jump peak at " .. hz .. " Hz")
            t.eq(actor.z, 0, "landed")
        end
    end)

    t.test("Map properties round trip through compact and multiline Lua records", function()
        for _, value in ipairs({ "camp", string.rep("camp", 30) }) do
            local map = MapData.new({
                version = 1,
                width = 2,
                height = 1,
                properties = {
                    ["music-id"] = value,
                    ["end"] = true,
                },
            })
            local raw = assert(loadstring(map:serialize()))()
            t.eq(raw.properties["music-id"], value)
            t.eq(raw.properties["end"], true)
        end
    end)

    local function navigation(map, decks)
        local nav = NavGraph.new()
        local query = MapQuery.new(map, MapCompiler.compile(map), decks)
        nav:bind(query, {})
        return nav, query
    end

    t.test("A plateau leads onto the bridge, never through it", function()
        local map = MapData.new({
            version = 1,
            width = 4,
            height = 2,
            blocks = { { type = "clay", x = 1, y = 1, ySpan = 2, zSpan = 4 } },
        })
        local deck = {
            left = 16,
            right = 64,
            top = 0,
            bottom = 32,
            elevation = 32,
            underside = 28,
            thickness = 4,
            surfaceOnly = true,
        }
        local nav = navigation(map, { deck })
        t.ok(nav:findPath(8, 8, 32, 24, 8, 32) ~= nil, "can walk onto deck")
        t.eq(nav:findPath(8, 8, 32, 24, 8, 0), nil, "cannot drop through deck")
        t.ok(nav:isWalkableLine(24, 8, 0, 56, 8, 0), "can still walk underneath")
    end)

    t.test("A* accepts a step within its actual cost budget", function()
        local nav = navigation(
            MapData.new({ version = 1, width = 2, height = 1, blocks = { { type = "clay", x = 2, y = 1, zSpan = 1 } } })
        )
        local path, cost = nav:findPath(8, 8, 0, 24, 8, 8, { maxCost = 19 })
        t.ok(path and cost <= 19, "18.4px step fits")
        t.eq(nav:findPath(8, 8, 0, 24, 8, 8, { maxCost = 18 }), nil, "18.4px step exceeds budget")
    end)

    t.test("Explicit tent floor tiles support paths while empty cells stay void", function()
        local nav, query = navigation(MapData.load("map-tent"))
        t.eq(query:surfaceAtPoint(8, 8, 0), nil)
        t.eq(query:surfaceAtPoint(120, 168, 0), 0)
        t.ok(nav:isWalkableLine(120, 168, 0, 136, 168, 0), "tent floor is connected")
    end)

    t.test("Height.blockCollidesVessel enforces z-range separation and STEP_UP clearance", function()
        local block = { base = 0, top = 16 }
        local lowStepBlock = { base = 0, top = STEP_UP }
        local groundVessel = { elevation = 0, z = 0, zHeight = 16 }
        local highVessel = { elevation = 16, z = 0, zHeight = 16 }
        local jumpingClear = { elevation = 0, z = 16, zHeight = 16 }
        local airborneLow = { elevation = 0, z = 1, zHeight = 16 }

        t.eq(Height.blockCollidesVessel(block, groundVessel), true, "ground vessel collides with 0..16 block")
        t.eq(Height.blockCollidesVessel(block, highVessel), false, "vessel standing at elevation=16 clears 0..16 block")
        t.eq(Height.blockCollidesVessel(block, jumpingClear), false, "vessel jumping at z=16 clears 0..16 block")
        t.eq(
            Height.blockCollidesVessel(lowStepBlock, groundVessel),
            false,
            "grounded vessel auto-climbs block of height STEP_UP"
        )
        t.eq(
            Height.blockCollidesVessel(lowStepBlock, airborneLow),
            true,
            "airborne vessel at z=1 gets no grounded STEP_UP bonus against STEP_UP block"
        )
    end)

    t.test("MapCompiler + MapQuery compute elevated block surfaces accurately", function()
        local map = MapData.new({
            version = 1,
            width = 8,
            height = 8,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- cols 3..4 (world x=32..64), rows 3..4 (world y=32..64), height 2 steps (16px)
                { x = 3, y = 3, xSpan = 2, ySpan = 2, zSpan = 2, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-synthetic")

        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)

        local elevInside = query:surfaceAtPoint(48, 48, 16)
        t.eq(elevInside, 16, "surface inside 2-step block is 16px")

        local elevOutside = query:surfaceAtPoint(16, 16, 0)
        t.eq(elevOutside, 0, "surface outside block is 0px")
    end)

    t.test("NavGraph finds a path around an impassable cliff block", function()
        local map = MapData.new({
            version = 1,
            width = 8,
            height = 8,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- Tall cliff wall across row 4 (cols 1..5), leaving cols 6..8 open
                { x = 1, y = 4, xSpan = 5, ySpan = 1, zSpan = 4, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-nav")

        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)
        local nav = NavGraph.new()
        nav:bind(query, {})

        local path = nav:findPath(40, 24, 0, 40, 104, 0)
        t.ok(path and #path >= 2, "NavGraph routes around cliff wall")
    end)

    t.test("MapQuery:pickSurfaceAt picks bridge platform decks above lower ground", function()
        local map = MapData.new({
            version = 1,
            width = 10,
            height = 10,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {},
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-bridge-pick")

        local compiled = MapCompiler.compile(map)
        local bridge = {
            left = 48,
            right = 96,
            top = 64,
            bottom = 96,
            elevation = 32,
            underside = 28,
            thickness = 4,
            surfaceOnly = true,
            owner = nil,
        }
        local query = MapQuery.new(map, compiled, { bridge })

        -- Ground (72, 80) at elevation 32 projects to visual (72, 48)
        local hitBridge = query:pickSurfaceAt(72, 48)
        t.ok(hitBridge ~= nil, "bridge surface pick succeeds")
        t.eq(hitBridge.apex, 4, "picked bridge has apex 4 (32px)")
        t.eq(hitBridge.platform, bridge, "picked hit identifies bridge platform")

        -- Below the bridge deck at visual (72, 92) -> ground (72, 92) at apex 0
        local hitGround = query:pickSurfaceAt(72, 92)
        t.ok(hitGround ~= nil, "ground surface pick succeeds")
        t.eq(hitGround.apex, 0, "ground outside projected bridge returns apex 0")
        t.eq(hitGround.platform, nil, "ground hit has no platform")
    end)

    t.test("Projectile downhill arc reaches targetWorldZ, clears cliff lip, and flags surface impact", function()
        local launchZ = 35
        local targetZ = 5
        local dist = 40
        local coeff = ProjectileFlight.computeDownhillDropCoeff(launchZ, targetZ, dist)
        t.ok(coeff > 0, "downhill shot produces positive dropCoeff")
        t.eq(ProjectileFlight.computeDownhillDropCoeff(10, 10, dist), 0, "flat shot produces zero dropCoeff")
        t.eq(ProjectileFlight.computeDownhillDropCoeff(10, 24, dist), 0, "uphill shot produces zero dropCoeff")

        -- At 20% of horizontal travel (passing over a cliff lip), drop is only 4% (1.2px), clearing 32px plateau
        local lipZ = launchZ - coeff * (8 * 8)
        t.ok(lipZ > 32, string.format("projectile clears 32px plateau lip (lipZ=%.2f)", lipZ))

        -- At exact targetDist, worldZ equals targetZ
        local arrivedZ = launchZ - coeff * (dist * dist)
        t.ok(math.abs(arrivedZ - targetZ) < 1e-6, "arc arrives at exact targetWorldZ")

        -- Verify ProjectileFlight.updateSurface descends by distance and triggers hitGround on bridge & ground
        local map = MapData.new({
            version = 1,
            width = 10,
            height = 10,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 24, y = 24, apex = 0 },
            groundBlock = "sod",
            blocks = {},
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-downhill-proj")
        local compiled = MapCompiler.compile(map)
        local bridge = {
            left = 64,
            right = 112,
            top = 32,
            bottom = 64,
            elevation = 16,
            underside = 12,
            thickness = 4,
            surfaceOnly = true,
            owner = nil,
        }
        local query = MapQuery.new(map, compiled, { bridge })

        local function makeProj(x, y, elev, z, drop)
            return {
                x = x,
                y = y,
                prevX = x,
                prevY = y,
                elevation = elev,
                z = z,
                launchWorldZ = elev + z,
                dropCoeff = drop,
                travelDist = 0,
                hitGround = false,
                isRemoved = function()
                    return false
                end,
            }
        end

        -- Descend from 35 toward ground (targetZ=5 at dist=40)
        local pGround = makeProj(20, 80, 32, 3, coeff)
        pGround.x = 40 -- traveled 20px -> z = 35 - 30 * 0.25 = 27.5
        ProjectileFlight.updateSurface(pGround, query)
        t.eq(pGround.hitGround, false, "still airborne mid-flight")
        t.ok(math.abs(Height.getWorldZ(pGround) - 27.5) < 1e-6, "mid-flight worldZ matches parabola")

        pGround.x = 60 -- traveled 40px -> z = 5
        ProjectileFlight.updateSurface(pGround, query)
        t.eq(pGround.hitGround, false, "still airborne at target torso height")
        t.ok(math.abs(Height.getWorldZ(pGround) - 5) < 1e-6, "worldZ matches targetZ at targetDist")

        pGround.x = 66 -- traveled 46px -> z = 35 - (30/1600)*2116 = -4.675 <= 0
        ProjectileFlight.updateSurface(pGround, query)
        t.eq(pGround.hitGround, true, "flags hitGround when descending to height 0")
        t.eq(pGround.z, 0, "clamps z to 0 on ground impact")

        -- Descend from 35 onto 16px sensor bridge deck at x=80, y=48
        local bridgeCoeff = ProjectileFlight.computeDownhillDropCoeff(35, 19, 32)
        local pBridge = makeProj(48, 48, 32, 3, bridgeCoeff)
        pBridge.x = 80 -- traveled 32px -> worldZ = 19 over bridge (elev=16)
        ProjectileFlight.updateSurface(pBridge, query)
        t.eq(pBridge.hitGround, false, "still airborne above bridge deck")
        t.eq(pBridge.elevation, 16, "shadow/elevation tracks bridge deck below")

        pBridge.x = 86 -- traveled 38px -> worldZ = 35 - (16/1024)*1444 = 12.44 <= 16
        ProjectileFlight.updateSurface(pBridge, query)
        t.eq(pBridge.hitGround, true, "flags hitGround when crossing downward through sensor bridge deck")
        t.eq(pBridge.elevation, 16, "impact snaps onto bridge deck elevation")
    end)

    t.test("RangedAim.resolve picks lower visible targets and surfaces while respecting occlusion", function()
        local map = MapData.new({
            version = 1,
            width = 14,
            height = 12,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 48, y = 80, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- Left plateau: cols 2..5 (x=16..80), rows 4..6 (y=48..96), apex=4 (32px)
                { x = 2, y = 4, xSpan = 4, ySpan = 3, zSpan = 4, type = "sod" },
                -- Tall right plateau: cols 9..11 (x=128..176), rows 4..6 (y=48..96), apex=5 (40px)
                { x = 9, y = 4, xSpan = 3, ySpan = 3, zSpan = 5, type = "stone" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-aim")
        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)

        local function makeVessel(x, y, elev, team, hasHurtbox)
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
                hurtbox = hasHurtbox and {} or nil,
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

        local shooter = makeVessel(72, 80, 32, "player", true)
        local visibleGroundEnemy = makeVessel(104, 120, 0, "enemy", true)
        local occludedBehindCliff = makeVessel(144, 56, 0, "enemy", true)
        local groups = { { visibleGroundEnemy, occludedBehindCliff } }

        -- 1. Aim directly at visible ground enemy -> locks onto enemy ground coords & torso height
        local aimEnemy = RangedAim.resolve(shooter, 104, 114, query, groups, 3)
        t.eq(aimEnemy.isDownhill, true, "aiming at lower enemy enables downhill")
        t.eq(aimEnemy.targetVessel, visibleGroundEnemy, "locks onto visible lower enemy")
        t.eq(aimEnemy.targetX, 104, "locks onto enemy ground X")
        t.eq(aimEnemy.targetY, 120, "locks onto enemy ground Y")
        t.eq(aimEnemy.targetWorldZ, 5, "targets enemy torso height")

        -- 2. Aim at enemy hidden north of taller 40px stone plateau (visual y=50 sits over cap of row 6 at apex 5)
        local aimOccluded = RangedAim.resolve(shooter, 144, 50, query, groups, 3)
        t.eq(aimOccluded.targetVessel, nil, "does not lock onto enemy occluded behind taller cliff")
        t.eq(aimOccluded.isDownhill, false, "aiming at higher stone plateau stays flat")

        -- 3. Aim at empty lower ground -> downhill to ground + offsetZ
        local aimGround = RangedAim.resolve(shooter, 104, 140, query, groups, 3)
        t.eq(aimGround.isDownhill, true, "aiming at empty lower ground enables downhill")
        t.eq(aimGround.targetWorldZ, 3, "empty ground target height is surfaceElev + launchOffsetZ")
        t.eq(aimGround.targetY, 143, "unprojects cursor onto targetWorldZ plane")

        -- 4. Ground shooter aiming up at 32px plateau stays flat
        local groundShooter = makeVessel(104, 120, 0, "player", true)
        local aimUphill = RangedAim.resolve(groundShooter, 48, 48, query, groups, 3)
        t.eq(aimUphill.isDownhill, false, "ground shooter aiming uphill stays flat")

        -- 5. Jumping shooter on flat ground aiming at flat ground stays flat (does not dip)
        groundShooter.z = 14
        local aimJumpingFlat = RangedAim.resolve(groundShooter, 140, 120, query, groups, 3)
        t.eq(aimJumpingFlat.isDownhill, false, "jumping shooter on flat ground keeps level shots flat")
        groundShooter.z = 0

        -- 6. Peaceful non-damageable NPC (`damageable = false`) is not locked as a target
        local peacefulNpc = makeVessel(104, 148, 0, nil, true)
        peacefulNpc.hurtbox.damageable = false
        local aimPeaceful = RangedAim.resolve(shooter, 104, 142, query, { { peacefulNpc } }, 3)
        t.eq(aimPeaceful.targetVessel, nil, "non-damageable NPC is not locked as a ranged target")

        -- 7. Same-level enemy in front blocks locking onto a lower enemy visually behind it
        local sameLevelBlocker = makeVessel(96, 86, 32, "enemy", true)
        local lowerBehind = makeVessel(96, 54, 0, "enemy", true) -- visual Y=54 matches sameLevelBlocker visual Y=86-32=54
        local aimBlocked = RangedAim.resolve(shooter, 96, 52, query, { { sameLevelBlocker, lowerBehind } }, 3)
        t.eq(aimBlocked.targetVessel, nil, "same-level enemy in front blocks locking onto lower enemy behind it")
        t.eq(aimBlocked.isDownhill, false, "aiming at same-level enemy stays flat")

        -- 8. Enemy standing just south of a bridge (head visually overlaps bridge deck) is NOT occluded
        local bridge = {
            left = 80,
            right = 128,
            top = 96,
            bottom = 128,
            elevation = 16,
            underside = 12,
            thickness = 4,
            surfaceOnly = true,
            owner = nil,
        }
        local queryWithBridge = MapQuery.new(map, compiled, { bridge })
        -- Feet sortY=129 (> bridge.bottom=128) while head visual Y=110 overlaps projected bridge Y=80..112
        local enemySouthOfBridge = makeVessel(104, 125, 0, "enemy", true)
        enemySouthOfBridge.originY = 15
        local aimSouthBridge = RangedAim.resolve(shooter, 104, 111, queryWithBridge, { { enemySouthOfBridge } }, 3)
        t.eq(aimSouthBridge.targetVessel, enemySouthOfBridge, "ground enemy south of bridge is pickable over deck")
        t.eq(aimSouthBridge.isDownhill, true, "ground enemy south of bridge triggers downhill aim")

        -- 9. Enemy standing ON a lower bridge (elev=16) is pickable from a 32px plateau
        local enemyOnBridge = makeVessel(104, 112, 16, "enemy", true) -- visual Y=96 (over bridge projected 80..112)
        local aimOnBridge = RangedAim.resolve(shooter, 104, 92, queryWithBridge, { { enemyOnBridge } }, 3)
        t.eq(aimOnBridge.targetVessel, enemyOnBridge, "enemy standing on lower bridge is locked")
        t.eq(aimOnBridge.targetWorldZ, 21, "locks onto bridge enemy torso height (16 + 5)")

        -- 10. Aiming at shooter's own plateau south wall face retargets past the cliff base instead of self-clipping
        local _, leftPlateauCid = query:surfaceAt(4, 5, 4)
        shooter.supportId = leftPlateauCid
        -- Left plateau south face at row 6 (y=96), visual top=64, bottom=96
        local aimOwnWall = RangedAim.resolve(shooter, 48, 80, query, {}, 3)
        t.eq(aimOwnWall.isDownhill, true, "aiming at own cliff south face still shoots downhill")
        t.ok(aimOwnWall.targetY > 96, "retargets past own cliff base (y > 96)")

        -- 11. Shooter set back 30px from a 32px plateau rim clears the lip via findPlateauRimDistance + dropStartDist
        local rimDist = ProjectileFlight.findPlateauRimDistance(query, 48, 66, 0, 1, 40, 32)
        t.ok(rimDist >= 29.5 and rimDist <= 31.5, string.format("finds 32px rim ~30px ahead (got %.2f)", rimDist))
        local dropRun = 40 - rimDist
        local setbackCoeff = ProjectileFlight.computeDownhillDropCoeff(35, 5, dropRun)
        local setbackProj = {
            x = 48,
            y = 66,
            prevX = 48,
            prevY = 66,
            elevation = 32,
            z = 3,
            launchWorldZ = 35,
            dropStartDist = rimDist,
            dropCoeff = setbackCoeff,
            travelDist = 0,
            hitGround = false,
            isRemoved = function()
                return false
            end,
        }
        -- Move 28px south (still on plateau at y=94) -> stays level at worldZ=35, does NOT self-clip
        setbackProj.y = 94
        ProjectileFlight.updateSurface(setbackProj, query)
        t.eq(setbackProj.hitGround, false, "setback shot clears shooter's own plateau without self-clipping")
        t.eq(Height.getWorldZ(setbackProj), 35, "stays at launchWorldZ until crossing rim")

        -- Move to target at y=106 (total travel=40px) -> arrives at exact targetWorldZ=5
        setbackProj.y = 106
        ProjectileFlight.updateSurface(setbackProj, query)
        t.eq(setbackProj.hitGround, false, "airborne at target torso height after crossing rim")
        t.ok(math.abs(Height.getWorldZ(setbackProj) - 5) < 1e-5, "setback shot arrives at exact targetWorldZ")

        -- 12. Bare dropCoeff with nil launchWorldZ is treated as flat (no instant hitGround)
        local bareProj = {
            x = 100,
            y = 120,
            prevX = 100,
            prevY = 120,
            elevation = 0,
            z = 0,
            launchWorldZ = nil,
            dropCoeff = 0.05,
            travelDist = 0,
            hitGround = false,
            isRemoved = function()
                return false
            end,
        }
        ProjectileFlight.updateSurface(bareProj, query)
        t.eq(bareProj.hitGround, false, "bare dropCoeff without launchWorldZ stays flat and does not flag hitGround")

        -- 13. Invulnerable/dying enemy (`canTakeDamage() == false`) is skipped by target lock
        local invulnEnemy = makeVessel(104, 148, 0, "enemy", true)
        invulnEnemy.canTakeDamage = function()
            return false
        end
        local aimInvuln = RangedAim.resolve(shooter, 104, 142, query, { { invulnEnemy } }, 3)
        t.eq(aimInvuln.targetVessel, nil, "invulnerable enemy does not capture ranged aim lock")

        -- 14. Zero-distance cursor coincides with shooter -> falls back to facing direction
        local aimZero = RangedAim.resolve(shooter, 72, 45, nil, nil, 3, -1, 0)
        t.eq(aimZero.dirX, -1, "zero-distance aim falls back to fallbackDirX")
        t.eq(aimZero.dirY, 0, "zero-distance aim falls back to fallbackDirY")
        t.eq(aimZero.isDownhill, false, "zero-distance aim stays flat")

        -- 15. findPlateauRimDistance stays at maxDist when entire ray remains on the plateau
        local noRim = ProjectileFlight.findPlateauRimDistance(query, 40, 64, 1, 0, 20, 32)
        t.eq(noRim, 20, "findPlateauRimDistance returns maxDist when ray never leaves plateau")

        -- 16. findPlateauRimDistance bisects the tail segment rather than underestimating onto the plateau
        -- South rim is at y=96: starting at y=68.2 with maxDist=28 puts the rim at 27.8 (inside [24, 28])
        local tailRim = ProjectileFlight.findPlateauRimDistance(query, 48, 68.2, 0, 1, 28, 32)
        t.ok(
            tailRim >= 27.8 and tailRim <= 28,
            string.format("tail-segment rim does not underestimate (got %.3f)", tailRim)
        )

        -- 17. Downhill projectile launched at z=0 (launchWorldZ == launchElev) does not ground before dropS > 0
        local zeroLaunchProj = {
            x = 48,
            y = 76,
            prevX = 48,
            prevY = 76,
            elevation = 32,
            z = 0,
            launchWorldZ = 32,
            dropStartDist = 20,
            dropCoeff = ProjectileFlight.computeDownhillDropCoeff(32, 0, 20),
            travelDist = 0,
            hitGround = false,
            isRemoved = function()
                return false
            end,
        }
        -- On spawn (travel=0) and while clearing launch plateau (travel=16 <= 20), stays ungrounded
        ProjectileFlight.updateSurface(zeroLaunchProj, query)
        t.eq(zeroLaunchProj.hitGround, false, "z=0 downhill projectile does not flag hitGround on spawn")
        zeroLaunchProj.y = 92
        ProjectileFlight.updateSurface(zeroLaunchProj, query)
        t.eq(zeroLaunchProj.hitGround, false, "z=0 downhill projectile does not flag hitGround before dropStartDist")
        -- After crossing rim and descending past target ground at y=118 (travel=42, dropS=22) -> grounds cleanly
        zeroLaunchProj.y = 118
        ProjectileFlight.updateSurface(zeroLaunchProj, query)
        t.eq(zeroLaunchProj.hitGround, true, "z=0 downhill projectile flags hitGround once descent reaches ground")
    end)

    t.test("ProjectileSpawner clamps close downhill spawn offset and handles rim clearance", function()
        local map = MapData.new({
            version = 1,
            width = 10,
            height = 10,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 48, y = 80, apex = 0 },
            groundBlock = "sod",
            blocks = {
                -- Plateau: cols 2..5 (x=16..80), rows 2..4 (y=16..64), apex=4 (32px)
                { x = 2, y = 2, xSpan = 4, ySpan = 3, zSpan = 4, type = "sod" },
            },
            layers = { ground = {}, overhead = {} },
            stickers = {},
            spawns = { souls = {}, husks = {}, warps = {} },
        }, "test-spawner-downhill")
        local compiled = MapCompiler.compile(map)
        local query = MapQuery.new(map, compiled)
        local world = love.physics.newWorld(0, 0)
        local physics = Physics.new(world)
        local blockColliders = {}
        for i = 1, #compiled.colliders do
            blockColliders[i] = WallSpawner.spawnBlock(physics, compiled.colliders[i])
        end

        -- Close downhill target 10px south of shooter near rim (y=60 -> target y=70):
        -- spawnOffset (12) clamps to targetDist * 0.5 = 5px so spawnY = 65; hitRadius (3) still overlaps
        -- plateau wall y<=64 until y=67, so dropStartDist pads clearance (~2px) before descent begins.
        local closeProj = ProjectileSpawner.spawn(physics, {
            weaponName = "shuriken",
            x = 48,
            y = 60,
            elevation = 32,
            z = 3,
            dirX = 0,
            dirY = 1,
            targetWorldZ = 5,
            targetDist = 10,
            isDownhill = true,
        }, query)
        t.ok(closeProj ~= nil, "close downhill shuriken spawns")
        t.eq(closeProj.y, 65, "close downhill spawnOffset clamps to targetDist * 0.5")
        t.ok(
            closeProj.dropStartDist >= 2 and closeProj.dropStartDist <= 2.5,
            string.format("close spawn pads dropStartDist for hitRadius clearance (got %.2f)", closeProj.dropStartDist)
        )
        t.ok(closeProj.dropCoeff > 0, "close downhill shot receives positive dropCoeff")
        closeProj:destroy()

        -- Spawn already past rim + hitRadius (y=60 -> target y=76, offset=8 -> spawnY=68 >= 64+3) gets dropStartDist == 0
        local clearProj = ProjectileSpawner.spawn(physics, {
            weaponName = "shuriken",
            x = 48,
            y = 60,
            elevation = 32,
            z = 3,
            dirX = 0,
            dirY = 1,
            targetWorldZ = 5,
            targetDist = 16,
            isDownhill = true,
        }, query)
        t.ok(clearProj ~= nil, "rim-clear downhill shuriken spawns")
        t.eq(clearProj.dropStartDist, 0, "spawn already past rim + hitRadius gets dropStartDist == 0")
        t.ok(clearProj.dropCoeff > 0, "rim-clear downhill shot receives positive dropCoeff")
        clearProj:destroy()

        -- Diagonal SE shot off the south rim (e.g. aiming at own south cliff wall from (48, 56) -> (64, 72)):
        -- spawn lies right on y=64, so hitRadius clearance keeps it above 32px until clear of the wall collider.
        local diagDist = math.sqrt(16 * 16 + 16 * 16)
        local diagProj = ProjectileSpawner.spawn(physics, {
            weaponName = "shuriken",
            x = 48,
            y = 56,
            elevation = 32,
            z = 3,
            dirX = 1,
            dirY = 1,
            targetWorldZ = 3,
            targetDist = diagDist,
            isDownhill = true,
        }, query)
        t.ok(diagProj ~= nil, "diagonal downhill shuriken spawns")
        t.ok(diagProj.dropStartDist > 4, "diagonal rim shot defers descent until hitRadius clears cliff wall")
        ProjectileFlight.updateSurface(diagProj, query)
        local clippedWall = false
        for _ = 1, 15 do
            world:update(1 / 60)
            diagProj:syncPosition()
            ProjectileFlight.updateSurface(diagProj, query)
            diagProj:postPhysicsUpdate(1 / 60)
            if diagProj:isRemoved() then
                clippedWall = not diagProj.hitGround
                break
            end
        end
        t.eq(clippedWall, false, "diagonal downhill shot does not self-clip its own cliff wall collider")
        t.eq(diagProj.hitGround, true, "diagonal downhill shot completes arc and impacts lower ground")
        diagProj:destroy()

        -- Target completely inside shooter's own plateau (no rim reached) falls back to dropCoeff == 0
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
        t.ok(insideProj ~= nil, "inside-plateau shuriken spawns")
        t.eq(insideProj.dropCoeff, 0, "target without rim clearance falls back to flat (dropCoeff == 0)")
        insideProj:destroy()

        WallSpawner.destroyAll(blockColliders)
        world:destroy()
    end)
end
