local BaseState = require("src.state.BaseState")
local widgets = require("src.ui.widgets")

---@param t TestHarness
return function(t)
    t.test("Util.safeDraw restores color, font, blend mode, and shader", function()
        local origR, origG, origB, origA = 0.25, 0.5, 0.75, 0.9
        love.graphics.setColor(origR, origG, origB, origA)
        love.graphics.setFont(Fonts.get("title"))
        love.graphics.setBlendMode("alpha")
        love.graphics.setShader()

        Util.safeDraw(function()
            love.graphics.setColor(1, 0, 0, 0.2)
            love.graphics.setFont(Fonts.get("body"))
            love.graphics.setBlendMode("add")
            love.graphics.setShader(GShaders.whiteout)
            love.graphics.translate(42, 99)
        end)

        local r, g, b, a = love.graphics.getColor()
        t.near(r, origR, 0.01, "color R restored")
        t.near(g, origG, 0.01, "color G restored")
        t.near(b, origB, 0.01, "color B restored")
        t.near(a, origA, 0.01, "color A restored")
        t.eq(love.graphics.getFont(), Fonts.get("title"), "font restored")
        t.eq(love.graphics.getBlendMode(), "alpha", "blend mode restored")
        t.eq(love.graphics.getShader(), nil, "shader restored")
        love.graphics.setColor(1, 1, 1, 1)
    end)

    t.test("StateStack updates only the top state and draws all states bottom-to-top", function()
        local stack = StateStack.new()
        local log = {}

        local function makeState(name)
            local s = BaseState.new()
            s.stateName = name
            function s:enterState()
                table.insert(log, "enter:" .. name)
            end
            function s:exitState()
                table.insert(log, "exit:" .. name)
            end
            function s:update()
                table.insert(log, "update:" .. name)
            end
            function s:draw()
                table.insert(log, "draw:" .. name)
            end
            return s
        end

        stack:push(makeState("bottom"))
        stack:push(makeState("top"))
        t.eq(stack:isTop("top"), true)
        t.eq(stack:isTop("bottom"), false)

        stack:update(0.016)
        stack:draw()
        stack:pop()
        t.eq(stack:isTop("bottom"), true)

        t.eq(table.concat(log, ","), "enter:bottom,enter:top,update:top,draw:bottom,draw:top,exit:top")
    end)

    t.test("GWorldFlux freezes with gameplay while GUiFlux keeps advancing", function()
        local origStack = GStateStack
        local origTransitionActive = Transition.isActive
        local uiTween = nil
        local ok, err = xpcall(function()
            GStateStack = StateStack.new()
            local play = PlayState.new()
            GStateStack:push(play)

            local dt = 0.025
            local world, ui = { x = 0 }, { x = 0 }
            GWorldFlux:to(world, 1, { x = 1 }):ease("linear")
            uiTween = GUiFlux:to(ui, 1, { x = 1 }):ease("linear")
            local function step(label, worldX, uiX)
                love.update(dt)
                t.near(world.x, worldX, 1e-4, label .. ": world tween")
                t.near(ui.x, uiX, 1e-4, label .. ": UI tween")
            end

            step("gameplay", dt, dt)
            play.realm.hitstopTimer = dt
            step("hitstop", dt, 2 * dt)
            GStateStack:push(MenuState.new())
            step("menu", dt, 3 * dt)
            GStateStack:pop()
            Transition.isActive = true
            step("transition", dt, 4 * dt)
            Transition.isActive = false
            step("resumed", 2 * dt, 5 * dt)
            play.realm:loadMap("map-start")
            step("map load drops world tweens", 2 * dt, 6 * dt)
        end, debug.traceback)

        if uiTween then
            uiTween:stop()
        end
        Transition.isActive = origTransitionActive
        while GStateStack and GStateStack:peek() do
            GStateStack:pop()
        end
        GStateStack = origStack
        if not ok then
            error(err, 0)
        end
    end)

    t.test("virtual input seams are inactive during normal startup", function()
        t.eq(Input.isActionDown(Input.ACTION.INTERACT, Input.CONTEXT.GAMEPLAY), false)
        t.eq(Input.isActionDown(Input.ACTION.PRIMARY_ATTACK, Input.CONTEXT.GAMEPLAY), false)
        t.eq(package.loaded["dev.scenario"], nil, "dev.scenario is not loaded during normal or test runs")
    end)

    t.test("all MenuState pages fit inside the virtual UI viewport bounds", function()
        local menuState = MenuState.new()
        menuState:enterState()
        local scale = View.getUiScale()
        local maxUiWidth = math.floor(View.getWidth() / scale)
        local maxUiHeight = math.floor(View.getHeight() / scale)
        local pages = {
            main = menuState:buildMainPage(),
            settings = menuState:buildSettingsPage(),
            controls = menuState:buildControlsPage(),
        }
        for name, page in pairs(pages) do
            menuState.menu.pages = { { page = page, focusIndex = 1 } }
            local layout = menuState.menu:layoutPage()
            t.ok(
                layout.banner.y >= 0 and layout.panel.y + layout.panel.h <= maxUiHeight,
                string.format(
                    "MenuState %s page vertical span [%d, %d] exceeds virtual height %d",
                    name,
                    layout.banner.y,
                    layout.panel.y + layout.panel.h,
                    maxUiHeight
                )
            )
            t.ok(
                layout.banner.x >= 0 and layout.banner.x + layout.banner.w <= maxUiWidth,
                string.format(
                    "MenuState %s page banner horizontal span [%d, %d] exceeds virtual width %d",
                    name,
                    layout.banner.x,
                    layout.banner.x + layout.banner.w,
                    maxUiWidth
                )
            )
            t.ok(
                layout.panel.x >= 0 and layout.panel.x + layout.panel.w <= maxUiWidth,
                string.format(
                    "MenuState %s page panel horizontal span [%d, %d] exceeds virtual width %d",
                    name,
                    layout.panel.x,
                    layout.panel.x + layout.panel.w,
                    maxUiWidth
                )
            )
        end
        menuState:exitState()
    end)

    t.test("clicking a slider knob center preserves its exact step across 0..10", function()
        local value = 0
        local menu = MenuView.new()
        menu:openPage({
            title = "Slider",
            width = 148,
            items = {
                {
                    kind = "slider",
                    label = "Volume",
                    steps = 10,
                    get = function()
                        return value
                    end,
                    set = function(step)
                        value = step
                    end,
                },
            },
        })
        local placed = menu:layoutPage().items[1]
        local handler = widgets.getHandler(placed.item)
        for step = 0, 10 do
            value = step
            local tFrac = step / 10
            local knobCenter = placed.knob.x0 + math.floor(placed.knob.travel * tFrac + 0.5)
            handler.pointerPressed(placed, knobCenter, placed.y + placed.h / 2, menu)
            t.eq(value, step, "clicking knob center at step " .. step .. " keeps step unchanged")
        end
    end)

    t.test("Fonts rebuilds scaled vector/pixel fonts, caches by pixel size, and syncs GTheme", function()
        local origScale = Fonts.scale
        local rebuiltScales = {}
        Fonts.onRebuild(function(scale)
            table.insert(rebuiltScales, scale)
        end)

        Fonts.rebuild(3)
        local body3 = Fonts.get("body")
        local title3 = Fonts.get("title")
        local startTitle3 = Fonts.get("startTitle")
        t.eq(GFonts.body, body3, "GFonts.body tracks rebuilt scale")
        t.eq(GTheme.fonts.body, body3, "GTheme.fonts.body synced on rebuild")
        t.eq(GTheme.fonts.title, title3, "GTheme.fonts.title synced on rebuild")
        t.eq(Fonts.get("body", 3), body3, "identical role+scale returns cached love.Font")

        local bodyMin, bodyMag = body3:getFilter()
        t.eq(bodyMin, "linear", "smooth vector font uses linear min filter")
        t.eq(bodyMag, "linear", "smooth vector font uses linear mag filter")
        local pixelMin, pixelMag = startTitle3:getFilter()
        t.eq(pixelMin, "nearest", "pixel font keeps nearest min filter")
        t.eq(pixelMag, "nearest", "pixel font keeps nearest mag filter")

        Fonts.rebuild(6)
        local body6 = Fonts.get("body")
        t.ok(body6:getHeight() > body3:getHeight() * 1.8, "doubling scale nearly doubles rasterized height")
        t.eq(GTheme.fonts.body, body6, "GTheme.fonts.body updates after second rebuild")
        t.near(
            Fonts.measureWidth("body", "Dalbit Ninja", 3),
            Fonts.measureWidth("body", "Dalbit Ninja", 6),
            3,
            "logical text width stays consistent across window scales"
        )
        t.eq(#rebuiltScales, 2, "rebuild listener invoked once per rebuild")

        Fonts.rebuild(origScale)
    end)

    t.test("Paper and Hologram themes load valid NineSlices and images that fit their widgets", function()
        local paper, holo = GTheme.paper, GTheme.hologram
        local slices = {
            ["paper.panels.outer"] = paper.panels.outer,
            ["paper.panels.inner"] = paper.panels.inner,
            ["paper.banner"] = paper.banner,
            ["paper.slider.bar"] = paper.slider.bar,
            ["paper.slider.fill"] = paper.slider.fill,
            ["hologram.panel"] = holo.panel,
            ["hologram.panelInner"] = holo.panelInner,
            ["hologram.tab.normal"] = holo.tab.normal,
            ["hologram.tab.selected"] = holo.tab.selected,
            ["hologram.tag"] = holo.tag,
            ["hologram.fillbar.track"] = holo.fillbar.track,
            ["hologram.fillbar.fill"] = holo.fillbar.fill,
            ["hologram.reticle"] = holo.reticle,
        }
        for _, state in ipairs({ "normal", "hover", "pressed", "disabled" }) do
            slices["paper.buttons." .. state] = paper.buttons[state]
        end
        for _, state in ipairs({ "normal", "selected", "pressed" }) do
            slices["hologram.slot." .. state] = holo.slot[state]
        end
        for name, ns in pairs(slices) do
            t.eq(getmetatable(ns), NineSlice, name .. " is a NineSlice")
            t.ok(ns.midW > 0 and ns.midH > 0, name .. " keeps a stretchable middle")
        end

        local images = {
            ["paper.slider.knobs.normal"] = paper.slider.knobs.normal,
            ["paper.slider.knobs.hover"] = paper.slider.knobs.hover,
            ["paper.slider.knobs.disabled"] = paper.slider.knobs.disabled,
            ["hologram.icons.close"] = holo.icons.close,
            ["hologram.icons.arrowLeft"] = holo.icons.arrowLeft,
            ["hologram.icons.arrowRight"] = holo.icons.arrowRight,
        }
        for _, side in ipairs({ "left", "right" }) do
            for _, state in ipairs({ "normal", "hover" }) do
                images[("paper.arrows.%s.%s"):format(side, state)] = paper.arrows[side][state]
            end
        end
        for name, img in pairs(images) do
            t.ok(img and img:getWidth() > 0 and img:getHeight() > 0, name .. " is a loaded image")
        end

        for state, ns in pairs(paper.buttons) do
            t.ok(ns.borders.t + ns.borders.b <= 14, "paper button " .. state .. " border fits 14px height")
        end
        local m = paper.metrics
        t.ok(m.buttonFaceTop + m.buttonFaceBottom < 14, "paper button face leaves room for text")
        for state, ns in pairs(holo.slot) do
            local b = ns.borders
            t.ok(b.t + b.b <= 12 and b.l + b.r <= 40, "hologram slot " .. state .. " fits 12px deck/skin rows")
        end
        t.ok(holo.tag.borders.t + holo.tag.borders.b <= 13, "hologram tag fits 13px HUD pills")
        local track = holo.fillbar.track.borders
        t.ok(track.t + track.b <= 5, "hologram fillbar track fits a 5px track")
    end)

    t.test("theme colors come from the Apollo color table and Paper menu pages draw", function()
        local function fromPalette(color)
            for _, entry in pairs(GTheme.colors) do
                if rawequal(entry, color) then
                    return true
                end
            end
            return false
        end
        for themeName, colors in pairs({ paper = GTheme.paper.colors, hologram = GTheme.hologram.colors }) do
            for key, color in pairs(colors) do
                t.ok(fromPalette(color), ("%s.colors.%s references a GTheme.colors entry"):format(themeName, key))
            end
        end
        for _, key in ipairs({ "text", "textFocused", "textShadow", "backdrop", "meleeSwing", "editorAccent" }) do
            t.ok(GTheme.colors[key], "shared GTheme.colors." .. key .. " remains")
        end

        local menuState = MenuState.new()
        menuState:enterState()
        local canvas = love.graphics.newCanvas(320, 180)
        local pages = {
            main = menuState:buildMainPage(),
            settings = menuState:buildSettingsPage(),
            controls = menuState:buildControlsPage(),
        }
        for name, page in pairs(pages) do
            menuState.menu.pages = { { page = page, focusIndex = 1 } }
            love.graphics.setCanvas(canvas)
            local ok, err = pcall(menuState.draw, menuState)
            love.graphics.setCanvas()
            t.ok(ok, ("Paper %s page draws: %s"):format(name, tostring(err)))
        end
        canvas:release()
        menuState:exitState()
    end)
end
