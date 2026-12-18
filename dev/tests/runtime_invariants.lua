local BaseState = require("src.state.BaseState")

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

    t.test("virtual input seams are inactive during normal startup", function()
        t.eq(Input.isActionDown(Input.ACTION.INTERACT, Input.CONTEXT.GAMEPLAY), false)
        t.eq(Input.isActionDown(Input.ACTION.PRIMARY_ATTACK, Input.CONTEXT.GAMEPLAY), false)
        t.eq(package.loaded["dev.scenario"], nil, "dev.scenario is not loaded during normal or test runs")
    end)

    t.test("all MenuState pages fit inside the virtual UI viewport height", function()
        local menuState = MenuState.new()
        menuState:enterState()
        local maxUiHeight = math.floor(View.getHeight() / View.getUiScale())
        local pages = {
            main = menuState:buildMainPage(),
            settings = menuState:buildSettingsPage(),
            controls = menuState:buildControlsPage(),
        }
        for name, page in pairs(pages) do
            menuState.menu.pages = { { page = page, focusIndex = 1 } }
            local layout = menuState.menu:layoutPage()
            t.ok(
                layout.panel.h <= maxUiHeight,
                string.format(
                    "MenuState %s page height %d exceeds virtual height %d",
                    name,
                    layout.panel.h,
                    maxUiHeight
                )
            )
        end
        menuState:exitState()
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
end
