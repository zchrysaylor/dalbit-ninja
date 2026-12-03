---Reusable stacked-page menu UI controller and renderer.
---Handles layout, keyboard focus navigation, mouse hover/click/drag, and wood-panel drawing.
---Game states supply pages and an `onClose` callback; UI widgets live in `src/ui/widgets.lua`.

local widgets = require("src.ui.widgets")

-- Layout sizes are in UI pixels: the same pixel size as the game world, so the UI theme art
-- draws at the world's chunky scale (see `getUiScale`).
local PANEL_PADDING_X = 10
local PANEL_PADDING_TOP = 7
local PANEL_PADDING_BOTTOM = 10
local TITLE_GAP = 5
local CONTENT_INSET = 4 -- interior panel margin around the rows
local ROW_GAP = 3

---@class MenuPage
---@field title string
---@field width? integer Minimum panel width in UI pixels; expands automatically if content is wider.
---@field items MenuItem[]

---@class MenuPageLayout
---@field panel MenuRect
---@field content MenuRect Interior panel behind the rows.
---@field titleHeight integer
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

---Return the integer screen pixels per UI pixel, matching the world camera's zoom.
---@return integer
local function getUiScale()
    return math.max(1, math.floor(View.getScale()))
end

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
    table.insert(self.pages, { page = page, focusIndex = findFocusable(page.items, 1, 1) })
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

---Adjust a focusable item (e.g. slider step or choice option).
---@param item MenuItem?
---@param delta integer
---@return nil
function MenuView:adjust(item, delta)
    if not item or not widgets.isFocusable(item) then
        return
    end

    local handler = widgets.getHandler(item)
    if handler.adjust then
        handler.adjust(item, delta)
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
        handler.activate(item, self)
    end
end

---Lay out the current page centered on screen, in UI pixels.
---@return MenuPageLayout
function MenuView:layoutPage()
    local page = assert(self:currentEntry(), "MenuView has no open pages").page
    local scale = getUiScale()
    local uiWidth = math.floor(View.getWidth() / scale)
    local uiHeight = math.floor(View.getHeight() / scale)
    local titleFont = GTheme.fonts.title
    local titleHeight = titleFont:getHeight()

    local rowsHeight = 0
    local minContentWidth = titleFont:getWidth(page.title)
    for i, item in ipairs(page.items) do
        local handler = widgets.getHandler(item)
        rowsHeight = rowsHeight + handler.height(item) + (i > 1 and ROW_GAP or 0)
        minContentWidth = math.max(minContentWidth, handler.minWidth(item))
    end

    local contentHeight = rowsHeight + CONTENT_INSET * 2
    local panelWidth = math.max(page.width or 0, math.ceil(minContentWidth) + PANEL_PADDING_X * 2)
    local panelHeight = PANEL_PADDING_TOP + titleHeight + TITLE_GAP + contentHeight + PANEL_PADDING_BOTTOM
    local panel = {
        x = math.floor((uiWidth - panelWidth) / 2),
        y = math.floor((uiHeight - panelHeight) / 2),
        w = panelWidth,
        h = panelHeight,
    }
    local content = {
        x = panel.x + PANEL_PADDING_X - CONTENT_INSET,
        y = panel.y + PANEL_PADDING_TOP + titleHeight + TITLE_GAP,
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

    return { panel = panel, content = content, titleHeight = titleHeight, items = items }
end

---Return the mouse position in UI pixels.
---@return number x
---@return number y
function MenuView:getMouseUiPosition()
    local scale = getUiScale()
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

        love.graphics.scale(getUiScale())
        love.graphics.setColor(1, 1, 1, 1)

        local panel = layout.panel
        local content = layout.content
        GTheme.panels.outer:draw(panel.x, panel.y, panel.w, panel.h)
        GTheme.panels.inner:draw(content.x, content.y, content.w, content.h)

        local titleFont = GTheme.fonts.title
        local title = entry.page.title
        love.graphics.setFont(titleFont)
        widgets.printShadowed(
            title,
            widgets.centeredX(titleFont, title, panel.x, panel.w),
            widgets.centeredY(titleFont, panel.y + PANEL_PADDING_TOP, layout.titleHeight),
            GTheme.colors.textFocused
        )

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

    local scale = getUiScale()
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
