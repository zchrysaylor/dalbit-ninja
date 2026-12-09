---Game menu checks: Escape opens it and freezes the world, keyboard navigation into Settings,
---adjusting settings, Escape backing out a page then closing, and mouse hover/click.
---@param s scenario
return function(s)
    local player = s.player()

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

    -- open while walking: the world should hold still underneath
    s.press(KEY_RIGHT)
    s.wait(10)
    s.tap(KEY_MENU)
    s.expect(isMenuOpen(), "Escape opens the menu")
    local frozenX = player.x
    s.wait(20)
    s.expect(player.x == frozenX, "the world is frozen while the menu is open")
    s.release(KEY_RIGHT)
    s.expect(focusedLabel() == "Resume", "focus starts on Resume")
    s.screenshot("main")
    s.wait()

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
    s.wait()
    s.screenshot("settings")
    s.wait()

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
    s.wait()
    s.screenshot("controls")
    s.wait()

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
    s.wait()
    s.expect(isMenuOpen(), "a button waits for the click's release")
    s.release(MOUSE_PRIMARY)
    s.expect(not isMenuOpen(), "clicking Resume closes the menu")
    s.expect(
        player.stateMachine.currentState.stateName ~= PlayerMeleeState.STATE_NAME,
        "menu clicks never reach the player"
    )

    Debug.showFPS = false
end
