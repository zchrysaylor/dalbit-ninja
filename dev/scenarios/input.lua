---Rebinding and gamepad checks: rebind Jump through the menu and play with it, cancel a capture,
---swap a key already in use, reset to defaults, then steer, jump, throw, and rebind on a gamepad.
---@param s scenario
return function(s)
    local realm, player = s.realm(), s.player()
    local JUMP = Input.ACTION.JUMP

    local function menu()
        return GStateStack:peek() --[[@as MenuState]]
    end

    local function isMenuOpen()
        return GStateStack:isTop(MenuState.STATE_NAME)
    end

    local function pageTitle()
        return menu():currentEntry().page.title
    end

    ---Return the text shown on the right of the current page's row with this label.
    local function rowValue(label)
        for _, item in ipairs(menu():currentEntry().page.items) do
            if item.label == label then
                return item.value()
            end
        end
    end

    ---Move focus down to the item with this label using `navigate`.
    local function focus(label, navigate)
        for _ = 1, #menu():currentEntry().page.items do
            if menu():focusedItem().label == label then
                return
            end
            s.tap(navigate)
        end
        s.expect(false, "focus reaches " .. label)
    end

    ---Focus and confirm each label in turn.
    local function select(labels, navigate, confirm)
        for _, label in ipairs(labels) do
            focus(label, navigate)
            s.tap(confirm)
        end
    end

    local function settle()
        return s.waitUntil(function()
            return not player.isAirborne and player.stateMachine.currentState.stateName == PlayerIdleState.STATE_NAME
        end, 120)
    end

    -- rebind Jump to J on the keyboard
    s.tap(KEY_MENU)
    select({ "Controls", "Actions" }, KEY_DOWN, KEY_CONFIRM)
    s.expect(pageTitle() == "Actions" and rowValue("Jump") == "Space", "Actions shows Jump on Space")
    s.screenshot("actions")
    s.tap(KEY_CONFIRM)
    s.expect(rowValue("Jump") == "Press key...", "selecting Jump waits for a key")
    s.screenshot("capture-key")
    s.aimScreen(menu():getItemScreenCenter("Throw"))
    s.wait()
    s.expect(menu():focusedItem().label == "Jump", "hovering during a capture keeps focus on Jump")
    s.tap(KEY_CONFIRM)
    s.expect(rowValue("Jump") == "Press key...", "reserved Enter does not bind")
    s.tap("j")
    s.expect(rowValue("Jump") == "J", "Jump is now J")
    s.wait()
    s.expect(menu():focusedItem().label == "Jump", "focus stays on Jump after the capture")
    s.screenshot("rebound")
    s.tap(KEY_MENU)
    s.expect(rowValue("Flip") == "Press J in air", "the Flip hint follows the rebind")
    s.tap(KEY_MENU)
    s.tap(KEY_MENU)
    s.expect(not isMenuOpen(), "Escape closes the menu")
    local _, saved = Storage.read("settings.lua")
    s.expect(saved and saved.bindings.kbm[JUMP][1] == "key:j", "closing the menu stores the rebind")

    s.tap(KEY_JUMP)
    s.expect(not player.isAirborne, "Space no longer jumps")
    s.tap("j")
    s.expect(player.isAirborne, "J jumps")
    s.expect(settle(), "the player lands")

    -- Escape cancels a capture without leaving the page
    s.tap(KEY_MENU)
    select({ "Controls", "Actions", "Jump" }, KEY_DOWN, KEY_CONFIRM)
    s.expect(rowValue("Jump") == "Press key...", "a new capture starts")
    s.tap(KEY_MENU)
    s.expect(pageTitle() == "Actions" and rowValue("Jump") == "J", "Escape cancels and keeps J")

    -- binding a key already in use swaps the two actions
    s.tap(KEY_CONFIRM)
    s.tap(KEY_INTERACT)
    s.expect(rowValue("Jump") == "E" and rowValue("Interact") == "J", "taking Interact's key swaps the two")

    -- a mouse click selects a row, and the next click binds without activating anything
    local x, y = menu():getItemScreenCenter("Brake")
    s.aimScreen(x, y)
    s.tap(MOUSE_PRIMARY)
    s.expect(rowValue("Brake") == "Press key...", "clicking a row starts its capture")
    s.tap(MOUSE_MIDDLE)
    s.expect(rowValue("Brake") == "MMB", "a mouse button can be bound")

    s.tap(KEY_MENU)
    select({ "Reset Defaults" }, KEY_DOWN, KEY_CONFIRM)
    s.expect(rowValue("Flip") == "Press Space in air", "Reset Defaults returns Jump to Space")
    s.expect(Input.getPromptLabel(Input.ACTION.HANDBRAKE) == "B", "Reset Defaults restores the other actions")
    s.tap(KEY_MENU)
    s.tap(KEY_MENU)
    s.tap(KEY_JUMP)
    s.expect(player.isAirborne, "Space jumps again")
    s.expect(settle(), "the player lands again")

    -- play on a gamepad
    local startX = player.x
    s.press("axis:leftx+")
    s.expect(Input.activeDevice == "gamepad", "stick input makes the gamepad active")
    s.expect(
        Input.getPromptLabel(JUMP) == "A" and Input.getPromptLabel(Input.ACTION.SECONDARY_ATTACK) == "RT",
        "prompts switch to gamepad labels"
    )
    s.wait(20)
    s.expect(player.x > startX + 5, string.format("the left stick walks right (%.1fpx)", player.x - startX))
    s.tap("button:a")
    s.expect(player.isAirborne, "A jumps")
    s.wait(6)
    s.screenshot("gamepad-jump")
    s.release("axis:leftx+")
    s.expect(settle(), "the player lands after the gamepad jump")

    local projectileCount = #realm.projectiles
    s.tap("axis:triggerright+", 2)
    s.expect(#realm.projectiles == projectileCount + 1, "the right trigger throws")
    s.wait(2)
    s.screenshot("gamepad-throw")
    s.expect(settle(), "the player recovers from the throw")

    -- the menus and capture work on the gamepad alone
    s.tap("button:start")
    s.expect(isMenuOpen(), "Start opens the menu")
    select({ "Controls", "Actions" }, "button:dpdown", "button:a")
    s.expect(rowValue("Jump") == "A" and rowValue("Throw") == "RT", "Actions shows gamepad controls")
    s.screenshot("gamepad-actions")
    s.tap("button:a")
    s.expect(rowValue("Jump") == "Press button...", "selecting Jump waits for a button")
    s.screenshot("capture-button")
    s.tap("button:start")
    s.expect(pageTitle() == "Actions" and rowValue("Jump") == "A", "Start cancels and keeps A")
    s.tap("button:a")
    s.tap("button:rightshoulder")
    s.expect(rowValue("Jump") == "RB", "Jump is now RB")
    s.expect(Input.getPromptLabel(JUMP, "kbm") == "Space", "the keyboard binding is unaffected")
    for _ = 1, 3 do
        s.tap("button:b")
    end
    s.expect(not isMenuOpen(), "B backs out of the menu")
    s.tap("button:rightshoulder")
    s.expect(player.isAirborne, "RB jumps")

    -- moving back to the keyboard switches the prompts back
    s.tap(KEY_LEFT)
    s.expect(Input.activeDevice == "kbm" and Input.getPromptLabel(JUMP) == "Space", "a key press restores key prompts")
end
