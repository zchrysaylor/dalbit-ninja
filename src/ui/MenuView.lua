---Reusable stacked-page menu UI controller and renderer.
---Handles layout, keyboard focus navigation, mouse hover/click/drag, and paper-panel drawing.
---Game states supply pages and an `onClose` callback; UI widgets live in `src/ui/widgets.lua`.

local widgets = require("src.ui.widgets")

-- Layout sizes are in UI pixels: the same pixel size as the game world, so the UI theme art
-- draws at the world's chunky scale (see `View.getUiScale`).
local PANEL_PADDING_X = 10
local PANEL_PADDING_BOTTOM = 10
-- The title banner straddles the panel's top edge and may overhang each side by up to 4px.
local BANNER_OVERHANG = 4
local BANNER_SIDE_OVERHANG = 4
-- Banner rows 1-13 are the ribbon face; row 14 is its lip and 15-17 the curled tails.
local BANNER_FACE_TOP = 1
local BANNER_FACE_HEIGHT = 13
-- Space between the banner's bottom edge and the interior panel.
local TITLE_GAP = 5
local CONTENT_INSET = 4 -- interior panel margin around the rows
local ROW_GAP = 3
local CLICK_SOUND = "audio/hanok/click.flac"

---@class MenuPage
---@field title string
---@field width? integer Minimum panel width in UI pixels; expands automatically if content is wider.
---@field items MenuItem[]
---@field initialFocus? integer Item to focus when opened; defaults to the first focusable item.

---@class MenuPageLayout
---@field panel MenuRect
---@field content MenuRect Interior panel behind the rows.
---@field banner MenuRect Title banner straddling the panel's top edge.
---@field items MenuItemLayout[]

---@class MenuPageEntry
---@field page MenuPage
---@field focusIndex integer? Focused item index, or nil when the page has no focusable items.

---@class MenuView
---@field pages MenuPageEntry[] Open pages; the last one is shown. `BACK` goes back one.
---@field onClose? fun(menu: MenuView) Called when closing from the root page.
---@field drawBackdrop boolean Whether to dim the screen behind the panel.
---@field pressedItem MenuItem? Item held down by the mouse; activates on release over it.
---@field draggedItem MenuItem? Item following the mouse while the click is held.
---@field lastMouseX number?
---@field lastMouseY number?
local MenuView = {}
MenuView.__index = MenuView

---Return the index of the first focusable item at or after `start`, wrapping around,
---or `nil` when no item on the page is focusable.
---@param items MenuItem[]
---@param start integer
---@param step integer 1 or -1
---@return integer?
local function findFocusable(items, start, step)
    local count = #items
    if count == 0 then
        return nil
    end

    for offset = 0, count - 1 do
        local index = (start - 1 + offset * step) % count + 1
        if widgets.isFocusable(items[index]) then
            return index
        end
    end

    return nil
end

---Return the item layout under a UI-pixel point, if any.
---@param layout MenuPageLayout
---@param x number
---@param y number
---@return MenuItemLayout?
local function hitTest(layout, x, y)
    for _, placed in ipairs(layout.items) do
        if widgets.isFocusable(placed.item) and widgets.contains(placed, x, y) then
            return placed
        end
    end
    return nil
end

---Return the layout entry for a specific menu item, if present.
---@param layout MenuPageLayout
---@param item MenuItem
---@return MenuItemLayout?
local function findPlaced(layout, item)
    for _, placed in ipairs(layout.items) do
        if placed.item == item then
            return placed
        end
    end
    return nil
end

---Return the currently displayed page entry, or nil if no pages are open.
---@return MenuPageEntry?
function MenuView:currentEntry()
    return self.pages[#self.pages]
end

---Return the currently focused item on the active page, or nil if none.
---@return MenuItem?
function MenuView:focusedItem()
    local entry = self:currentEntry()
    if not entry or not entry.focusIndex then
        return nil
    end
    return entry.page.items[entry.focusIndex]
end

---Show a page on top of the current one.
---@param page MenuPage
---@return nil
function MenuView:openPage(page)
    table.insert(self.pages, { page = page, focusIndex = findFocusable(page.items, page.initialFocus or 1, 1) })
    self.pressedItem = nil
    self.draggedItem = nil
end

---Go back one page, closing the menu from the first page.
---@return nil
function MenuView:back()
    if #self.pages > 1 then
        table.remove(self.pages)
        self.pressedItem = nil
        self.draggedItem = nil
        return
    end
    self:close()
end

---Close the menu via `onClose`.
---@return nil
function MenuView:close()
    self.pressedItem = nil
    self.draggedItem = nil
    if self.onClose then
        self.onClose(self)
    end
end

---Move keyboard focus to the next or previous focusable item.
---@param step integer 1 for down, -1 for up
---@return nil
function MenuView:moveFocus(step)
    local entry = self:currentEntry()
    if not entry then
        return
    end

    local start
    if entry.focusIndex then
        start = entry.focusIndex + step
    else
        start = step > 0 and 1 or #entry.page.items
    end
    entry.focusIndex = findFocusable(entry.page.items, start, step)
end

---Adjust a focusable item (e.g. slider step or choice option), clicking only if its value changed.
---@param item MenuItem?
---@param delta integer
---@return nil
function MenuView:adjust(item, delta)
    if not item or not widgets.isFocusable(item) then
        return
    end

    local handler = widgets.getHandler(item)
    if handler.adjust then
        local adjustable = item --[[@as MenuSlider|MenuChoice]]
        local before = adjustable.get()
        handler.adjust(item, delta)
        if adjustable.get() ~= before then
            Audio.play(CLICK_SOUND, { bus = "ui" })
        end
    end
end

---Activate a focusable item (e.g. press a button or advance a choice).
---@param item MenuItem?
---@return nil
function MenuView:activate(item)
    if not item or not widgets.isFocusable(item) then
        return
    end

    local handler = widgets.getHandler(item)
    if handler.activate then
        Audio.play(CLICK_SOUND, { bus = "ui" })
        handler.activate(item, self)
    end
end

---Lay out the current page centered on screen, in UI pixels.
---@return MenuPageLayout
function MenuView:layoutPage()
    local page = assert(self:currentEntry(), "MenuView has no open pages").page
    local P = GTheme.paper
    local scale = View.getUiScale()
    local uiWidth = math.floor(View.getWidth() / scale)
    local uiHeight = math.floor(View.getHeight() / scale)

    local titleW = Fonts.measureWidth("title", page.title, scale)
    local bannerH = P.metrics.bannerHeight
    local minContentWidth = math.ceil(titleW)
        + P.metrics.bannerPadX * 2
        - BANNER_SIDE_OVERHANG * 2
        - PANEL_PADDING_X * 2
    local rowsHeight = 0
    for i, item in ipairs(page.items) do
        local handler = widgets.getHandler(item)
        rowsHeight = rowsHeight + handler.height(item) + (i > 1 and ROW_GAP or 0)
        minContentWidth = math.max(minContentWidth, handler.minWidth(item))
    end

    local contentHeight = rowsHeight + CONTENT_INSET * 2
    local panelWidth = math.max(page.width or 0, math.ceil(minContentWidth) + PANEL_PADDING_X * 2)
    local headerHeight = bannerH - BANNER_OVERHANG + TITLE_GAP
    local panelHeight = headerHeight + contentHeight + PANEL_PADDING_BOTTOM
    -- center the whole footprint, banner overhang included
    local panel = {
        x = math.floor((uiWidth - panelWidth) / 2),
        y = math.floor((uiHeight - panelHeight - BANNER_OVERHANG) / 2) + BANNER_OVERHANG,
        w = panelWidth,
        h = panelHeight,
    }
    local bannerW =
        math.max(40, math.min(panelWidth + BANNER_SIDE_OVERHANG * 2, math.ceil(titleW) + P.metrics.bannerPadX * 2))
    local banner = {
        x = math.floor(panel.x + (panelWidth - bannerW) / 2),
        y = panel.y - BANNER_OVERHANG,
        w = bannerW,
        h = bannerH,
    }
    local content = {
        x = panel.x + PANEL_PADDING_X - CONTENT_INSET,
        y = panel.y + headerHeight,
        w = panelWidth - (PANEL_PADDING_X - CONTENT_INSET) * 2,
        h = contentHeight,
    }

    local rowX = panel.x + PANEL_PADDING_X
    local rowWidth = panelWidth - PANEL_PADDING_X * 2
    local y = content.y + CONTENT_INSET
    local items = {}

    for index, item in ipairs(page.items) do
        local handler = widgets.getHandler(item)
        local h = handler.height(item)
        ---@type MenuItemLayout
        local placed = { item = item, index = index, x = rowX, y = y, w = rowWidth, h = h }
        if handler.layout then
            handler.layout(item, placed)
        end

        table.insert(items, placed)
        y = y + h + ROW_GAP
    end

    return { panel = panel, content = content, banner = banner, items = items }
end

---Return the mouse position in UI pixels.
---@return number x
---@return number y
function MenuView:getMouseUiPosition()
    local scale = View.getUiScale()
    local x, y = Input.getMousePosition()
    return x / scale, y / scale
end

---Record the current mouse position so hover only takes focus once the mouse moves.
---@return nil
function MenuView:syncMousePosition()
    self.lastMouseX, self.lastMouseY = self:getMouseUiPosition()
end

---Handle a primary mouse press on the active page.
---@return nil
function MenuView:pointerPressed()
    if not self:currentEntry() then
        return
    end

    local mouseX, mouseY = self:getMouseUiPosition()
    local placed = hitTest(self:layoutPage(), mouseX, mouseY)
    if not placed then
        return
    end

    self:currentEntry().focusIndex = placed.index
    local handler = widgets.getHandler(placed.item)
    if handler.pointerPressed then
        local result = handler.pointerPressed(placed, mouseX, mouseY, self)
        if result then
            self.pressedItem = result.pressed
            self.draggedItem = result.dragged
        end
    end
end

---Handle a primary mouse release, activating the pressed item if still hovered.
---@return nil
function MenuView:pointerReleased()
    local pressedItem = self.pressedItem
    self.pressedItem = nil
    self.draggedItem = nil

    if not pressedItem or not self:currentEntry() then
        return
    end

    local mouseX, mouseY = self:getMouseUiPosition()
    local placed = hitTest(self:layoutPage(), mouseX, mouseY)
    if placed and placed.item == pressedItem then
        self:activate(pressedItem)
    end
end

---Handle an action from the `UI` input context.
---@param action InputAction
---@param phase InputPhase
---@return nil
function MenuView:handleInput(action, phase)
    if action == Input.ACTION.CLICK then
        if phase == Input.PHASE.PRESSED then
            self:pointerPressed()
        else
            self:pointerReleased()
        end
        return
    end

    if phase ~= Input.PHASE.PRESSED then
        return
    end

    if action == Input.ACTION.BACK then
        self:back()
    elseif action == Input.ACTION.NAVIGATE_UP then
        self:moveFocus(-1)
    elseif action == Input.ACTION.NAVIGATE_DOWN then
        self:moveFocus(1)
    elseif action == Input.ACTION.NAVIGATE_LEFT then
        self:adjust(self:focusedItem(), -1)
    elseif action == Input.ACTION.NAVIGATE_RIGHT then
        self:adjust(self:focusedItem(), 1)
    elseif action == Input.ACTION.CONFIRM then
        self:activate(self:focusedItem())
    end
end

---Follow the mouse: hover focus, slider dragging, and held-click recovery.
---@param dt number Delta time in seconds
---@return nil
function MenuView:update(dt)
    local entry = self:currentEntry()
    if not entry then
        return
    end

    local mouseX, mouseY = self:getMouseUiPosition()
    local moved = mouseX ~= self.lastMouseX or mouseY ~= self.lastMouseY
    self.lastMouseX, self.lastMouseY = mouseX, mouseY

    local clickHeld = Input.isActionDown(Input.ACTION.CLICK, Input.CONTEXT.UI)
    if self.pressedItem and not clickHeld then
        -- the release went elsewhere (e.g. outside the window)
        self.pressedItem = nil
    end

    if self.draggedItem then
        local layout = self:layoutPage()
        local placed = findPlaced(layout, self.draggedItem)
        local handler = placed and widgets.getHandler(placed.item)
        if placed and clickHeld and handler and handler.pointerDrag then
            handler.pointerDrag(placed, mouseX)
        else
            self.draggedItem = nil
        end
        return
    end

    if moved then
        local hovered = hitTest(self:layoutPage(), mouseX, mouseY)
        if hovered then
            entry.focusIndex = hovered.index
        end
    end
end

---Render the backdrop and the current page.
---@return nil
function MenuView:draw()
    local entry = self:currentEntry()
    if not entry then
        return
    end

    local layout = self:layoutPage()
    local mouseX, mouseY = self:getMouseUiPosition()
    local hovered = hitTest(layout, mouseX, mouseY)

    Util.safeDraw(function()
        if self.drawBackdrop then
            love.graphics.setColor(GTheme.colors.backdrop)
            love.graphics.rectangle("fill", 0, 0, View.getWidth(), View.getHeight())
        end

        love.graphics.scale(View.getUiScale())
        love.graphics.setColor(1, 1, 1, 1)

        local P = GTheme.paper
        local panel = layout.panel
        local content = layout.content
        local banner = layout.banner
        P.panels.outer:draw(panel.x, panel.y, panel.w, panel.h)
        P.panels.inner:draw(content.x, content.y, content.w, content.h)
        P.banner:draw(banner.x, banner.y, banner.w, banner.h)

        Fonts.print("title", entry.page.title, banner.x, banner.y + BANNER_FACE_TOP, {
            width = banner.w,
            height = BANNER_FACE_HEIGHT,
            align = "center",
            valign = "middle",
            color = P.colors.title,
            shadow = P.colors.textShadow,
            shadowOffset = 0.2,
        })

        for _, placed in ipairs(layout.items) do
            local item = placed.item
            local handler = widgets.getHandler(item)
            local isFocused = entry.focusIndex ~= nil and placed.index == entry.focusIndex
            local isPressed = self.pressedItem == item and hovered ~= nil and hovered.item == item
            handler.draw(placed, { focused = isFocused, pressed = isPressed })
        end
    end)
end

---Return the screen-pixel center of the current page's item with this label, for dev scenarios.
---@param label string
---@return number? x
---@return number? y
function MenuView:getItemScreenCenter(label)
    if not self:currentEntry() then
        return nil
    end

    local scale = View.getUiScale()
    for _, placed in ipairs(self:layoutPage().items) do
        if placed.item.label == label then
            return (placed.x + placed.w / 2) * scale, (placed.y + placed.h / 2) * scale
        end
    end
    return nil
end

---Create a new MenuView.
---@param opts? { onClose?: fun(menu: MenuView), drawBackdrop?: boolean }
---@return MenuView
function MenuView.new(opts)
    opts = opts or {}
    local self = setmetatable({}, MenuView)
    self.pages = {}
    self.onClose = opts.onClose
    self.drawBackdrop = opts.drawBackdrop ~= false
    return self
end

return MenuView
