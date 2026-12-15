---Title screen and game menu checks: title -> menu -> Back -> play transition through normal input,
---gameplay HUD suppression underneath MenuState and EditorState, Escape opening/closing the pause
---menu while freezing the world, keyboard navigation into Settings, and mouse hover/click/drag.
---@param s scenario
return function(s)
    local function menu()
        return GStateStack:peek() --[[@as MenuState]]
    end

    local function isMenuOpen()
        return GStateStack:isTop(MenuState.STATE_NAME)
    end

    local function focusedLabel()
        local item = menu():focusedItem()
        return item and item.label
    end

    local function pageTitle()
        return menu():currentEntry().page.title
    end

    -- Enter through the title menu so a fresh PlayState replaces the scenario arena.
    s.resetToTitle()
    s.tap(KEY_MENU)
    s.expect(isMenuOpen() and focusedLabel() == "Back", "the title menu offers Back")
    s.screenshot("title-menu")
    s.tap(KEY_CONFIRM)
    s.expect(GStateStack:isTop(StartState.STATE_NAME) and not Transition.isActive, "Back returns to the title")
    s.tap(KEY_CONFIRM)
    local started = s.waitUntil(function()
        return GStateStack:isTop(PlayState.STATE_NAME) and not Transition.isActive
    end, 120)
    local realm, player = s.realm(), s.player()
    s.expect(
        started and realm == GStateStack:peek().realm and realm.mapData.name == "map-start" and player == realm.player,
        "Enter fades into the active camp realm"
    )

    -- Capture the prompt and the pause menu on the same tick. The first shot must draw
    -- immediately, and PlayState underneath the menu must leave the HUD hidden.
    s.press(KEY_LEFT)
    s.wait(10)
    local hudDrawn = false
    local drawHud = realm.hanok.drawHud
    realm.hanok.drawHud = function(self, activeRealm)
        hudDrawn = true
        drawHud(self, activeRealm)
    end

    local frame = s.frame()
    s.screenshot("camp-prompt")
    s.expect(hudDrawn and realm.hanok:nearby(player), "gameplay draws the Hanok prompt near the entrance")
    hudDrawn = false
    s.press(KEY_MENU)
    s.expect(isMenuOpen(), "Escape opens the menu")
    s.screenshot("main")
    s.expect(not hudDrawn and s.frame() == frame, "same-frame pause capture hides the gameplay HUD")
    s.release(KEY_MENU)
    local frozenX = player.x
    s.wait(20)
    s.expect(player.x == frozenX, "the world is frozen while the menu is open")
    s.release(KEY_LEFT)
    s.expect(focusedLabel() == "Resume", "focus starts on Resume")

    -- keyboard into Settings
    s.tap(KEY_DOWN)
    s.expect(focusedLabel() == "Settings", "down moves focus to Settings")
    s.tap(KEY_CONFIRM)
    s.expect(pageTitle() == "Settings", "Enter opens the Settings page")

    local volume = love.audio.getVolume()
    s.tap(KEY_LEFT)
    s.expect(
        love.audio.getVolume() < volume,
        string.format("left lowers the volume (%.1f -> %.1f)", volume, love.audio.getVolume())
    )

    -- down to Show FPS (skipping fullscreen/vsync, which would change the test window)
    s.tap(KEY_DOWN)
    s.tap(KEY_DOWN)
    s.tap(KEY_DOWN)
    s.expect(focusedLabel() == "Show FPS", "focus reaches Show FPS")
    s.tap(KEY_RIGHT)
    s.expect(Debug.showFPS, "right turns Show FPS on")
    s.screenshot("settings")
    Debug.showFPS = false

    -- Escape backs out one page, keeping focus on the button that opened it
    s.tap(KEY_MENU)
    s.expect(pageTitle() == "Paused", "Escape returns to the main page")
    s.expect(focusedLabel() == "Settings", "focus returns to Settings")

    -- mouse: hover Controls, then click it
    local x, y = menu():getItemScreenCenter("Controls")
    s.aimScreen(x, y)
    s.wait()
    s.expect(focusedLabel() == "Controls", "hovering a button focuses it")
    s.tap(MOUSE_PRIMARY)
    s.expect(pageTitle() == "Controls", "clicking Controls opens the Controls page")
    s.screenshot("controls")

    -- mouse: drag the volume slider to full
    s.tap(KEY_MENU)
    x, y = menu():getItemScreenCenter("Settings")
    s.aimScreen(x, y)
    s.tap(MOUSE_PRIMARY)
    s.expect(pageTitle() == "Settings", "clicking Settings opens the Settings page")
    x, y = menu():getItemScreenCenter("Volume")
    s.aimScreen(x, y)
    s.press(MOUSE_PRIMARY)
    s.aimScreen(x + 400, y)
    s.wait(2)
    s.release(MOUSE_PRIMARY)
    s.expect(love.audio.getVolume() == 1, "dragging the volume knob right fills it")

    -- Escape twice closes; a click on Resume also closes
    s.tap(KEY_MENU)
    s.tap(KEY_MENU)
    s.expect(not isMenuOpen(), "Escape from the main page closes the menu")
    s.tap(KEY_MENU)
    x, y = menu():getItemScreenCenter("Resume")
    s.aimScreen(x, y)
    s.press(MOUSE_PRIMARY)
    s.wait()
    s.screenshot("resume-pressed")
    s.expect(isMenuOpen(), "a button waits for the click's release")
    s.release(MOUSE_PRIMARY)
    s.expect(not isMenuOpen(), "clicking Resume closes the menu")
    s.expect(
        player.stateMachine.currentState.stateName ~= PlayerMeleeState.STATE_NAME,
        "menu clicks never reach the player"
    )

    hudDrawn = false
    s.tap(KEY_EDITOR)
    s.expect(GStateStack:isTop(EditorState.STATE_NAME), "Tab opens EditorState over PlayState")
    s.screenshot("editor-over-play")
    s.expect(not hudDrawn, "gameplay HUD does not draw underneath EditorState")
    realm.hanok.drawHud = drawHud
end
