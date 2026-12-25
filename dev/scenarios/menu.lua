---Title screen and game menu checks: title -> menu -> Back -> play transition through normal input,
---gameplay HUD suppression underneath MenuState and EditorState, Escape opening/closing the pause
---menu while freezing the world, keyboard navigation through the Settings subpages, settings
---persistence on close, and mouse hover/click/drag.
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

    -- Storage stays in memory here; loading makes menu changes land in the values that get saved.
    Settings.load()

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

    s.screenshot("settings")

    -- each audio bus has its own slider
    s.tap(KEY_DOWN)
    s.tap(KEY_CONFIRM)
    s.expect(pageTitle() == "Audio Mix" and focusedLabel() == "Effects", "Audio Mix opens on Effects")
    s.tap(KEY_LEFT)
    s.tap(KEY_DOWN)
    s.tap(KEY_LEFT)
    s.tap(KEY_LEFT)
    local volumes = Settings.values.volumes
    s.expect(
        volumes.sfx == 0.9 and volumes.music == 0.8 and volumes.ambience == 1 and volumes.ui == 1,
        string.format("Effects and Music change independently (%.1f, %.1f)", volumes.sfx, volumes.music)
    )
    s.screenshot("audio-mix")
    s.tap(KEY_MENU)
    s.expect(pageTitle() == "Settings" and focusedLabel() == "Audio Mix", "Escape returns to Audio Mix's button")

    -- down to Show FPS (skipping fullscreen/vsync, which would change the test window)
    s.tap(KEY_DOWN)
    s.tap(KEY_CONFIRM)
    s.expect(pageTitle() == "Display" and focusedLabel() == "Fullscreen", "Display opens on Fullscreen")
    s.tap(KEY_DOWN)
    s.tap(KEY_DOWN)
    s.expect(focusedLabel() == "Show FPS", "focus reaches Show FPS")
    s.tap(KEY_RIGHT)
    s.expect(Debug.showFPS and Settings.values.showFps, "right turns Show FPS on")
    s.screenshot("display")

    -- Escape backs out one page at a time, keeping focus on the button that opened it
    s.tap(KEY_MENU)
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
    for _, title in ipairs({ "Movement", "Actions" }) do
        x, y = menu():getItemScreenCenter(title)
        s.aimScreen(x, y)
        s.tap(MOUSE_PRIMARY)
        s.expect(pageTitle() == title, "clicking " .. title .. " opens its bindings")
        s.screenshot(title:lower())
        s.tap(KEY_MENU)
    end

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
    -- closing the title menu already stored the window size, but none of these changes
    local _, saved = Storage.read("settings.lua")
    s.expect(not (saved and (saved.showFps or saved.volumes)), "nothing is stored while the menu is open")

    -- Escape twice closes; a click on Resume also closes
    s.tap(KEY_MENU)
    s.tap(KEY_MENU)
    s.expect(not isMenuOpen(), "Escape from the main page closes the menu")

    _, saved = Storage.read("settings.lua")
    s.expect(
        saved and saved.showFps == true and saved.volumes.sfx == 0.9 and saved.volumes.music == 0.8,
        "closing the menu stores the changed settings"
    )
    Settings.setVolume("music", 0)
    Settings.setShowFps(false)
    Settings.load()
    s.expect(Debug.showFPS and Settings.values.volumes.music == 0.8, "loading restores the stored settings")
    Settings.setShowFps(false)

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

    -- New Game confirmation: from the main page, and directly over an unreadable save
    local started = 0
    local function onNewGame()
        started = started + 1
        GStateStack:pop()
    end
    GStateStack:push(MenuState.new({ title = "Menu", closeLabel = "Back", onNewGame = onNewGame }))
    s.screenshot("main-new-game")
    for _ = 1, 3 do
        s.tap(KEY_DOWN)
    end
    s.expect(focusedLabel() == "New Game", "onNewGame adds New Game to the main page")
    s.tap(KEY_CONFIRM)
    s.expect(pageTitle() == "New Game" and focusedLabel() == "Cancel", "New Game asks first, focused on Cancel")
    s.screenshot("new-game")
    s.tap(KEY_CONFIRM)
    s.expect(pageTitle() == "Menu" and started == 0, "Cancel returns to the main page")
    s.tap(KEY_MENU)

    GStateStack:push(MenuState.new({ onNewGame = onNewGame, newGameTitle = "Save from newer version" }))
    s.expect(pageTitle() == "Save from newer version", "newGameTitle opens directly on the confirmation")
    s.screenshot("new-game-direct")
    s.tap(KEY_CONFIRM)
    s.expect(not isMenuOpen() and started == 0, "Cancel closes a directly opened confirmation")
    GStateStack:push(MenuState.new({ onNewGame = onNewGame, newGameTitle = "Save unreadable" }))
    s.tap(KEY_UP)
    s.expect(focusedLabel() == "Erase and Start", "up reaches Erase and Start")
    s.tap(KEY_CONFIRM)
    s.expect(started == 1 and not isMenuOpen(), "Erase and Start runs onNewGame once")
end
