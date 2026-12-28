local soulFactory = require("src.vessel.soul.soulFactory")

---@param t TestHarness
return function(t)
    local function makePhysics()
        local world = love.physics.newWorld(0, 0)
        return world, Physics.new(world)
    end

    local function makeRealPlayer(physics, x, y, direction)
        local player = Player.new({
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
        player.direction = direction or "right"
        return player
    end

    ---Create a lightweight static interactable collider with a Vessel-like owner table.
    ---@param physics physics
    ---@param x number
    ---@param y number
    ---@param opts? table
    ---@return table owner
    ---@return collider col
    local function makeTarget(physics, x, y, opts)
        opts = opts or {}
        local col = physics:collider(x, y, {
            width = 8,
            height = 8,
            bodyType = "static",
            tags = { "interactable" },
        })
        local owner = {
            collider = col,
            x = x,
            y = y,
            elevation = opts.elevation or 0,
            z = opts.z or 0,
            height = opts.height or 16,
            interactPrompt = opts.interactPrompt,
            canInteract = opts.canInteract,
            getInteractPrompt = opts.getInteractPrompt,
            removed = false,
        }
        function owner:getPosition()
            return self.collider:getPosition()
        end
        function owner:isRemoved()
            return self.removed == true
        end
        col.owner = owner
        return owner, col
    end

    local function makeMockActor(x, y, uid)
        local actor = {
            x = x,
            y = y,
            uid = uid,
            direction = "down",
            elevation = 0,
            height = 16,
            width = 16,
            removed = false,
            locked = false,
        }
        function actor:getPosition()
            return self.x, self.y
        end
        function actor:setPosition(px, py)
            self.x, self.y = px, py
        end
        function actor:syncPosition() end
        function actor:setLinearVelocity() end
        function actor:isRemoved()
            return self.removed == true
        end
        function actor:refreshAnimation() end
        return actor
    end

    t.test("InteractionResolver picks nearest valid target with prompt label", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        local player = makeRealPlayer(physics, 100, 100, "right")
        local near = makeTarget(physics, 108, 94, { interactPrompt = "Open" })
        local far = makeTarget(physics, 108, 108, { interactPrompt = "Close" })

        local target, label = InteractionResolver.resolve(player, world)
        t.eq(target, near, "nearest interactable wins")
        t.eq(label, "Open", "target interactPrompt used")

        near.getInteractPrompt = function()
            return "Read"
        end
        local _, methodLabel = InteractionResolver.resolve(player, world)
        t.eq(methodLabel, "Read", "getInteractPrompt takes priority")
        near.getInteractPrompt = nil
        near.interactPrompt = nil
        local _, fallbackLabel = InteractionResolver.resolve(player, world)
        t.eq(fallbackLabel, "Interact", "default prompt fallback")
        t.ok(target ~= far, "far target is not selected")
    end)

    t.test("InteractionResolver hysteresis keeps previous target until clearly beaten", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        local player = makeRealPlayer(physics, 100, 100, "right")
        local a = makeTarget(physics, 108, 94)
        local b = makeTarget(physics, 108, 106)

        local chosen = InteractionResolver.resolve(player, world, b)
        t.eq(chosen, b, "previous target keeps priority on equal distance")

        player.collider:setPosition(100, 94)
        player:syncPosition()
        chosen = InteractionResolver.resolve(player, world, b)
        t.eq(chosen, a, "clearly closer candidate overrides hysteresis")
    end)

    t.test("InteractionResolver filters elevation, canInteract, LoS, and inactive players", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        local player = makeRealPlayer(physics, 100, 100, "right")
        local target = makeTarget(physics, 112, 100)

        target.elevation = 32
        t.eq(InteractionResolver.resolve(player, world), nil, "elevation mismatch rejected")
        target.elevation = 0

        local allowInteract = false
        target.canInteract = function()
            return allowInteract
        end
        t.eq(InteractionResolver.resolve(player, world), nil, "canInteract false rejected")
        allowInteract = true
        t.eq(InteractionResolver.resolve(player, world), target, "canInteract true accepted")

        local wall = physics:collider(106, 100, { width = 4, height = 24, bodyType = "static" })
        t.eq(InteractionResolver.resolve(player, world), nil, "wall blocks line of sight")
        wall:destroy()
        t.eq(InteractionResolver.resolve(player, world), target, "clear LoS resolves target again")

        player.isAirborne = true
        t.eq(InteractionResolver.resolve(player, world), nil, "airborne player cannot interact")
        player.isAirborne = false

        local maxHealth = player.health
        player.health = 0
        t.eq(InteractionResolver.resolve(player, world), nil, "dead player cannot interact")
        player.health = maxHealth

        t.stub(player, "canAct", function()
            return false
        end)
        t.eq(InteractionResolver.resolve(player, world), nil, "busy player cannot interact")
    end)

    t.test("InteractionResolver prefers faced target over slightly closer target behind player", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        local player = makeRealPlayer(physics, 100, 100, "right")
        local inFront = makeTarget(physics, 114, 100, { interactPrompt = "Front" })
        local behind = makeTarget(physics, 89, 100, { interactPrompt = "Back" })

        local target, label = InteractionResolver.resolve(player, world)
        t.eq(target, inFront, "facing alignment favors target in front")
        t.eq(label, "Front")
        t.ok(target ~= behind)
    end)

    t.test("InteractionResolver ignores removed targets and removed players", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        local player = makeRealPlayer(physics, 100, 100, "right")
        local target = makeTarget(physics, 108, 100)
        target.removed = true
        t.eq(InteractionResolver.resolve(player, world), nil, "removed target skipped")
        target.removed = false
        t.eq(InteractionResolver.resolve(player, world), target)
        player:markForRemoval()
        t.eq(InteractionResolver.resolve(player, world), nil, "removed player returns nil")
    end)

    t.test("Dialogue normalizes pages and resolves input prompt tokens", function()
        t.stub(Input, "activeDevice", "kbm")
        local dialogue = Dialogue.new()
        dialogue:prepare({
            "First",
            { text = "Ask {{input:interact}}", speaker = "Mage", portrait = "portrait-key", speed = 10 },
        })
        t.eq(#dialogue.pages, 2)
        t.eq(dialogue.pages[1].text, "First")
        t.eq(dialogue.pages[1].speed, 45, "default speed applied")
        t.eq(dialogue.pages[2].speaker, "Mage")
        t.eq(dialogue.pages[2].portrait, "portrait-key")
        t.eq(dialogue.pages[2].speed, 10, "explicit speed kept")

        dialogue:prepare("Solo")
        t.eq(#dialogue.pages, 1)
        t.eq(dialogue.pages[1].text, "Solo")

        dialogue:prepare({ text = "Single table", speaker = "Elder" })
        t.eq(#dialogue.pages, 1, "single page table accepted")
        t.eq(dialogue.pages[1].speaker, "Elder")

        dialogue:prepare("Ask {{input:interact}}")
        t.eq(dialogue:start(), true)
        local resolved = dialogue.resolvedText or ""
        local key = Input.getPromptLabel("interact")
        t.ok(resolved:find(key, 1, true) ~= nil, "prompt token replaced with input label")
        t.ok(resolved:find("{{input:", 1, true) == nil, "token markup removed")
    end)

    t.test("Dialogue typewriter reveals, skips, advances pages, and completes once", function()
        local completed = 0
        local dialogue = Dialogue.new({
            pages = { "Hello there", "Second" },
            onComplete = function()
                completed = completed + 1
            end,
        })
        t.eq(dialogue:start(), true)
        t.eq(dialogue:isShowing(), true)
        t.eq(dialogue:currentPage().text, "Hello there")
        t.eq(dialogue:isRevealed(), false)

        dialogue:update(0.1)
        local visible = table.concat(dialogue:getVisibleLines(), "")
        t.ok(#visible > 0 and #visible < #"Hello there", "typewriter reveals partially")

        t.eq(dialogue:advance(), true, "advance finishes reveal first")
        t.eq(dialogue:isRevealed(), true)
        t.eq(dialogue:currentPage().text, "Hello there", "still on first page after reveal finish")
        dialogue:update(1)
        t.eq(dialogue:isRevealed(), true)

        t.eq(dialogue:advance(), true, "advance moves to next page")
        t.eq(dialogue:currentPage().text, "Second")
        t.eq(dialogue:isRevealed(), false)
        t.eq(dialogue:advance(), true, "second page finishes reveal")
        t.eq(dialogue:isRevealed(), true)
        t.eq(dialogue:advance(), true, "last page advance stops")
        t.eq(dialogue:isShowing(), false)
        t.eq(dialogue:isRevealed(), false)
        t.eq(dialogue:currentPage(), nil)
        t.eq(completed, 1, "onComplete invoked once")
        t.eq(dialogue:advance(), false, "inactive advance returns false")

        dialogue:skip()
        dialogue:stop()
        t.eq(completed, 1, "repeated skip/stop does not re-invoke onComplete")
    end)

    t.test("Dialogue pauses briefly after punctuation and stop resets all state", function()
        local completed = 0
        local dialogue = Dialogue.new({
            pages = { { text = "A.B", speed = 100 } },
            onComplete = function()
                completed = completed + 1
            end,
        })
        t.eq(dialogue:start(), true)
        dialogue:update(0.02)
        t.eq(table.concat(dialogue:getVisibleLines(), ""), "A.", "period revealed then pause")
        dialogue:update(0.1)
        t.eq(table.concat(dialogue:getVisibleLines(), ""), "A.", "still paused after 0.1s")
        dialogue:update(0.2)
        t.eq(table.concat(dialogue:getVisibleLines(), ""), "A.B", "remaining text revealed after pause")

        dialogue:skip()
        t.eq(dialogue:isShowing(), false)
        t.eq(#dialogue.pages, 0, "pages cleared")
        t.eq(dialogue:currentPage(), nil)
        t.eq(dialogue:isRevealed(), false)
        t.eq(completed, 1)
        dialogue:stop()
        t.eq(completed, 1, "stop after skip does not invoke callback twice")
    end)

    t.test("Dialogue reveals UTF-8 Korean text cleanly and skips onComplete when stopped before start", function()
        local unstartedCompleted = 0
        local unstarted = Dialogue.new({
            pages = { "안녕" },
            onComplete = function()
                unstartedCompleted = unstartedCompleted + 1
            end,
        })
        unstarted:stop()
        t.eq(unstartedCompleted, 0, "stop before start does not invoke onComplete")

        local korean = Dialogue.new({
            pages = { { text = "안녕하세요!", speed = 10 } },
        })
        t.eq(korean:start(), true)
        korean:update(0.25)
        t.eq(table.concat(korean:getVisibleLines(), ""), "안녕", "multi-byte Hangul sliced on codepoint boundary")
        korean:finishReveal()
        t.eq(table.concat(korean:getVisibleLines(), ""), "안녕하세요!", "full Hangul text revealed")
    end)

    t.test("soulFactory attaches dialogue interaction for instance dialogue props", function()
        local world, physics = makePhysics()
        t.defer(function()
            world:destroy()
        end)
        ---@type { pages: string[], speaker?: string }?
        local opened = nil
        local ctx = {
            physics = physics,
            openDialogue = function(opts)
                opened = opts
            end,
        }
        local scantling = soulFactory.define({
            spriteKey = "sprite-ninja-mage-black",
            colliderWidth = 10,
            colliderHeight = 8,
            speed = 40,
        })
        local npc = scantling.spawn(ctx, {
            id = "talker",
            x = 50,
            y = 50,
            props = { dialogue = { "Hello traveler." }, speaker = "Sage", interactPrompt = "Listen" },
        })
        local rawNpc = npc --[[@as table<string, any>]]
        t.eq(npc:hasTag("interactive"), true, "instance dialogue adds interactive tag")
        t.eq(npc:hasColliderTag("interactable"), true, "instance dialogue adds interactable collider tag")
        t.eq(rawNpc.interactPrompt, "Listen", "instance interactPrompt overrides default")
        npc:interact(nil)
        assert(opened, "interact opens dialogue")
        t.eq(opened.pages[1], "Hello traveler.")
        t.eq(opened.speaker, "Sage")

        local plain = scantling.spawn(ctx, {
            id = "silent",
            x = 70,
            y = 50,
        })
        t.eq(plain:hasTag("interactive"), false, "shared scantling tags not mutated by prior dialogue instance")
        t.eq(plain:hasColliderTag("interactable"), false, "shared collider tags not mutated")

        local inert = scantling.spawn({ inert = true }, {
            id = "talker",
            x = 50,
            y = 50,
            props = { dialogue = { "Preview" } },
        })
        t.eq(inert:hasTag("interactive"), false, "inert preview does not add interaction")
        t.eq(inert.interact, nil)
    end)

    t.test("DialogueState advances on confirm/back, ignores release, and invokes onClose once", function()
        t.stub(_G, "GStateStack", StateStack.new())
        local closed = 0
        local state = DialogueState.new({
            pages = { { text = "Hi there", speaker = "Elder" } },
            onClose = function()
                closed = closed + 1
            end,
        })
        GStateStack:push(state)
        t.eq(GStateStack:isTop(DialogueState.STATE_NAME), true)
        t.eq(state.inputContext, Input.CONTEXT.UI)

        state:handleInput(Input.ACTION.CONFIRM, Input.PHASE.RELEASED)
        t.eq(state.dialogue:isRevealed(), false, "release phase ignored")

        state:handleInput(Input.ACTION.BACK, Input.PHASE.PRESSED)
        t.eq(state.dialogue:isRevealed(), true, "first back finishes reveal")
        t.eq(state.dialogue:isShowing(), true)

        state:handleInput(Input.ACTION.CONFIRM, Input.PHASE.PRESSED)
        t.eq(GStateStack:isTop(DialogueState.STATE_NAME), false, "last page closes state")
        t.eq(closed, 1, "onClose invoked once")
    end)

    t.test("Cutscene runs sequential steps, moves and faces an actor, and restores player lock", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)

        local log = {}
        local player = makeMockActor(0, 100, "player")
        local cutscene = Cutscene.new({
            player = player,
            setTrigger = function(name, value)
                log[#log + 1] = name .. "=" .. tostring(value)
            end,
        })
        cutscene:start({
            { type = "lockPlayer", locked = true },
            { type = "setTrigger", trigger = "gate" },
            { type = "setTrigger", trigger = "latch", value = false },
            {
                type = "callback",
                fn = function()
                    log[#log + 1] = "callback"
                end,
            },
            { type = "moveActor", target = "player", x = 100, y = 100, speed = 100, facing = "left" },
        })

        t.eq(cutscene:isActive(), true)
        t.eq(player.locked, true, "lockPlayer applied")
        t.eq(table.concat(log, ","), "gate=true,latch=false,callback")

        cutscene:update(0.25)
        t.near(player.x, 25, 1e-6, "moved smoothly mid-step")
        t.near(player.y, 100, 1e-6)
        t.eq(cutscene:isActive(), true)

        cutscene:update(1.0)
        t.eq(cutscene:isActive(), false, "cutscene finished")
        t.near(player.x, 100, 1e-6, "snapped to target")
        t.near(player.y, 100, 1e-6)
        t.eq(player.direction, "left", "facing applied on arrival")
        t.eq(player.locked, false, "player lock restored")

        local lockCalls = {}
        local methodPlayer = makeMockActor(0, 0, "player")
        function methodPlayer:setLocked(v)
            self.locked = v
            lockCalls[#lockCalls + 1] = v
        end
        function methodPlayer:isLocked()
            return self.locked
        end
        local methodCutscene = Cutscene.new({ player = methodPlayer })
        methodCutscene:start({ { type = "lockPlayer" } })
        t.eq(methodPlayer.locked, false, "lock restored after completion")
        t.eq(#lockCalls, 2, "setLocked called for lock and restore")
        t.eq(lockCalls[1], true)
        t.eq(lockCalls[2], false)
    end)

    t.test("Cutscene clears completed step onCancel and runs remaining onCancel in reverse on abort", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)

        local completedCancels = 0
        local completedRun = Cutscene.new({ player = makeMockActor(0, 0, "player") })
        completedRun:start({
            {
                type = "wait",
                duration = 0.1,
                onCancel = function()
                    completedCancels = completedCancels + 1
                end,
            },
        })
        completedRun:update(0.2)
        t.eq(completedRun:isActive(), false)
        t.eq(completedCancels, 0, "completed step onCancel cleared")

        local order = {}
        local cancelled = Cutscene.new({ player = makeMockActor(0, 0, "player") })
        local steps = {
            {
                type = "wait",
                duration = 5,
                onCancel = function()
                    order[#order + 1] = "first"
                end,
            },
            {
                type = "wait",
                duration = 5,
                onCancel = function()
                    order[#order + 1] = "second"
                end,
            },
        }
        cancelled:start(steps)
        cancelled:cancel()
        t.eq(cancelled:isActive(), false)
        t.eq(table.concat(order, ","), "second,first", "remaining onCancel callbacks run in reverse")
        t.ok(steps[1].onCancel ~= nil and steps[2].onCancel ~= nil, "caller step tables are not mutated for reuse")

        -- Re-running the same step table still runs onCancel on a second abort.
        order = {}
        cancelled:start(steps)
        cancelled:cancel()
        t.eq(table.concat(order, ","), "second,first", "reused step tables preserve rollback handlers")
    end)

    t.test("Cutscene auto-cancels when a tracked actor is removed", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)

        local cancelled = 0
        local player = makeMockActor(0, 0, "player")
        local npc = makeMockActor(50, 0, "npc")
        local cutscene = Cutscene.new({ player = player, souls = { npc } })
        cutscene:start({
            {
                type = "moveActor",
                target = "npc",
                x = 100,
                y = 0,
                speed = 10,
                onCancel = function()
                    cancelled = cancelled + 1
                end,
            },
            { type = "wait", duration = 1 },
        })
        cutscene:update(0.1)
        t.ok(npc.x > 50, "actor moved before removal")
        npc.removed = true
        cutscene:update(0.1)
        t.eq(cutscene:isActive(), false, "cutscene aborted")
        t.eq(cancelled, 1, "step onCancel invoked on auto-cancel")
        t.near(npc.x, 51, 1e-6, "removed actor no longer moved")
        t.eq(player.locked, false, "player unlocked")
    end)

    t.test("Cutscene dialogue waits for external close and StateStack supports chained dialogues", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)

        ---@type { pages: string[], onClose: fun() }?
        local opts = nil
        local externalClosed = 0
        local external = Cutscene.new({
            player = makeMockActor(0, 0, "player"),
            openDialogue = function(dialogueOpts)
                opts = dialogueOpts
            end,
        })
        external:start({
            {
                type = "dialogue",
                pages = { "External" },
                onClose = function()
                    externalClosed = externalClosed + 1
                end,
            },
            {
                type = "callback",
                fn = function()
                    externalClosed = externalClosed + 10
                end,
            },
        })
        t.eq(external:isActive(), true)
        assert(opts, "ctx.openDialogue should have been called")
        t.eq(opts.pages[1], "External", "ctx.openDialogue received pages")
        opts.onClose()
        t.eq(externalClosed, 1, "external onClose forwarded")
        external:update(0)
        t.eq(externalClosed, 11, "subsequent step runs after dialogue close")
        t.eq(external:isActive(), false)

        local syncClosed = 0
        local syncCutscene = Cutscene.new({
            player = makeMockActor(0, 0, "player"),
            openDialogue = function(dialogueOpts)
                dialogueOpts.onClose()
            end,
        })
        syncCutscene:start({
            {
                type = "dialogue",
                pages = { "Sync" },
                onClose = function()
                    syncClosed = syncClosed + 1
                end,
            },
        })
        t.eq(syncClosed, 1, "synchronous dialogue close still invokes step.onClose")
        t.eq(syncCutscene:isActive(), false)

        -- Regression for C1: opening a follow-up DialogueState from onClose must not be popped by StateStack:pop().
        local stack = StateStack.new()
        t.stub(_G, "GStateStack", stack)
        local secondClosed = false
        local first = DialogueState.new({
            pages = { "First" },
            onClose = function()
                stack:push(DialogueState.new({
                    pages = { "Second" },
                    onClose = function()
                        secondClosed = true
                    end,
                }))
            end,
        })
        stack:push(first)
        stack:handleInput(Input.ACTION.CONFIRM, Input.PHASE.PRESSED)
        stack:handleInput(Input.ACTION.CONFIRM, Input.PHASE.PRESSED)
        local top = stack:peek()
        t.ok(top ~= nil and top ~= first, "chained DialogueState remains active on top of stack")
        stack:handleInput(Input.ACTION.CONFIRM, Input.PHASE.PRESSED)
        stack:handleInput(Input.ACTION.CONFIRM, Input.PHASE.PRESSED)
        t.eq(secondClosed, true, "chained dialogue closes cleanly without soft-locking")
        t.eq(stack:peek(), nil)
    end)

    t.test("Cutscene panCamera overrides lens, restores smoother with identity check, and clears override", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)
        t.stub(love.timer, "getDelta", function()
            return 1 / 60
        end)

        local map = { width = 256, height = 256, tileWidth = 16, tileHeight = 16 }
        local player = makeMockActor(600, 500, "player")
        Lens.setSmoother("default")
        Lens.setZoom(1)
        Lens.snapTo(player, map)
        local original = Lens.saveCameraState()

        local cutscene = Cutscene.new({ player = player })
        cutscene:start({
            { type = "panCamera", x = 800, y = 700, damping = "slow", duration = 0.1, hold = 0.05 },
        }, { restoreDamping = "medium", restoreDuration = 0.5 })

        t.ok(Lens.saveCameraState().smoother ~= original.smoother, "pan damping applied")
        Lens.follow(player, map, 1 / 60)
        local movedX = Lens.getPosition()
        t.ok(movedX > 600, "override pulls camera away from player toward pan target")

        cutscene:update(0.05)
        t.eq(cutscene:isActive(), true, "pan still running during duration")
        cutscene:update(0.05)
        cutscene:update(0.05)
        t.eq(cutscene:isActive(), false, "pan completes after duration and hold")
        t.ok(Lens.saveCameraState().smoother ~= original.smoother, "temporary restore damping in use")
        t.ok(Lens.saveCameraState().smoother ~= nil)

        Lens.follow(player, map, 1 / 60)
        local afterRestoreX = Lens.getPosition()
        t.ok(afterRestoreX < movedX, "override cleared after cutscene finish")

        Lens.update(0.25)
        t.ok(Lens.saveCameraState().smoother ~= original.smoother, "pending restore not yet expired")
        Lens.update(0.25)
        t.eq(Lens.saveCameraState().smoother, original.smoother, "snapshot smoother restored by identity check")

        local tamper = Cutscene.new({ player = player })
        tamper:start({
            { type = "panCamera", x = 700, y = 600, damping = "fast" },
        }, { restoreDamping = "slow", restoreDuration = 0.5 })
        t.eq(tamper:isActive(), false, "zero-time pan completes immediately")
        Lens.setSmoother("instant")
        local external = Lens.saveCameraState().smoother
        Lens.update(1)
        t.eq(Lens.saveCameraState().smoother, external, "replaced smoother is not overwritten by late restore")
    end)

    t.test("Lens worldToScreen, instant smoother, easeZoom, and snapTo cleanup behave consistently", function()
        local saved = Lens.saveCameraState()
        t.defer(function()
            Lens.restoreCameraState(saved)
        end)
        t.stub(love.timer, "getDelta", function()
            return 1 / 30
        end)

        local map = { width = 256, height = 256, tileWidth = 16, tileHeight = 16 }
        local player = makeMockActor(600, 500, "player")
        Lens.setSmoother("default")
        Lens.setZoom(2)
        Lens.snapTo(player, map)

        local sx, sy = Lens.worldToScreen(610, 505)
        t.near(sx, View.getWidth() / 2 + 20, 1e-4, "worldToScreen X matches zoom")
        t.near(sy, View.getHeight() / 2 + 10, 1e-4, "worldToScreen Y matches zoom")

        Lens.setSmoother("instant")
        Lens.setOverride(700, 550)
        Lens.follow(player, map, 1 / 30)
        local ix, iy = Lens.getPosition()
        t.near(ix, 700, 1e-4, "instant smoother lands directly on target without overshoot")
        t.near(iy, 550, 1e-4)

        local beforeSnap = Lens.saveCameraState()
        Lens.easeZoom(4, 0.5)
        GWorldFlux:update(0.25)
        local midMult = Lens.saveCameraState().zoomMultiplier
        t.ok(midMult > 1 and midMult < 2, "easeZoom tweens relative zoomMultiplier via GWorldFlux")

        -- Resizing the window (updating baseZoom) during a cutscene preserves the new base zoom on restore.
        Lens.setZoom(4)
        Lens.restoreCameraState(beforeSnap)
        t.near(Lens.saveCameraState().zoomMultiplier, 1, 1e-4, "restore resets relative zoomMultiplier to 1")

        Lens.setZoom(2)
        Lens.easeZoom(4, 0.5)
        GWorldFlux:update(0.25)
        Lens.restoreCameraState(beforeSnap, { restoreDamping = "slow", duration = 1 })
        Lens.setOverride(900, 900)
        Lens.snapTo(player, map)
        t.eq(Lens.saveCameraState().smoother, beforeSnap.smoother, "snapTo finalizes pending smoother restore")
        t.near(Lens.saveCameraState().zoomMultiplier, 1, 1e-4, "snapTo finalizes zoom multiplier")
        local snappedX = Lens.getPosition()
        t.near(snappedX, 600, 1e-4, "snapTo centers on player")
        Lens.follow(player, map, 1 / 30)
        t.near(Lens.getPosition(), 600, 1e-4, "snapTo cleared stale override")

        Lens.easeZoom(3, 0)
        t.near(
            Lens.saveCameraState().zoomMultiplier,
            1.5,
            1e-4,
            "easeZoom with duration <= 0 updates multiplier immediately"
        )
        Lens.snapTo(player, map)

        -- panCamera with arriveThreshold toward a clamped corner completes against clamped target without hanging.
        local cornerPan = Cutscene.new({ player = player, mapQuery = map })
        cornerPan:start({
            { type = "panCamera", x = 0, y = 0, damping = "instant", arriveThreshold = 4 },
        })
        Lens.follow(player, map, 1 / 30)
        cornerPan:update(1 / 30)
        t.eq(cornerPan:isActive(), false, "arriveThreshold compares against map-clamped camera target")
    end)
end
