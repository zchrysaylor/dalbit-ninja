---Moonshire-inspired O(1) cell-grid trigger sensor system with no Box2D bodies.
---Authored `SensorSpec` rectangles are compiled into a sparse `[apex][row][col]` grid; each actor
---tracks the sensor it is currently inside so entering edge-triggers the sensor's trigger once.
---@class SensorSystem
---@field sensors SensorSpec[] Authored sensor specs compiled into the grid.
---@field mapData? MapData Active map used to convert world positions to 1-based tile cells.
---@field onTrigger fun(triggerId: string, value: boolean) Callback invoked when an actor enters a sensor.
---@field cells table<integer, table<integer, table<integer, SensorSpec[]>>> Sparse `[apex][row][col] = sensors`.
---@field cellCount integer Number of populated grid cells.
---@field inside table<Vessel, table<SensorSpec, boolean>> Weak-keyed per-actor active sensor set.
local SensorSystem = {}
SensorSystem.__index = SensorSystem

---Default sensor entry callback that sets the named trigger through `Triggers`.
---@param triggerId string
---@param value boolean
---@return boolean changed
local function defaultOnTrigger(triggerId, value)
    return Triggers.set(triggerId, value)
end

---Compile `sensors` into a cell grid bound to `mapData`.
---@param sensors SensorSpec[] Authored sensor specs.
---@param mapData? MapData Map providing `tileWidth`, `tileHeight`, and `worldToCell`.
---@param onTrigger? fun(triggerId: string, value: boolean) Entry callback (defaults to `Triggers.set`).
---@return SensorSystem
function SensorSystem.new(sensors, mapData, onTrigger)
    local self = setmetatable({
        sensors = {},
        mapData = mapData,
        onTrigger = onTrigger or defaultOnTrigger,
        cells = {},
        cellCount = 0,
        inside = setmetatable({}, { __mode = "k" }),
    }, SensorSystem)

    for _, spec in ipairs(sensors or {}) do
        assert(type(spec) == "table", "SensorSystem.new requires sensor tables")
        assert(type(spec.trigger) == "string" and spec.trigger ~= "", "Sensor requires a non-empty trigger")
        assert(type(spec.cells) == "table", "Sensor requires a cells array")

        local apex = spec.apex or 0
        local rows = self.cells[apex]
        if not rows then
            rows = {}
            self.cells[apex] = rows
        end

        for _, rect in ipairs(spec.cells) do
            local xSpan = rect.xSpan or 1
            local ySpan = rect.ySpan or 1
            for row = rect.y, rect.y + ySpan - 1 do
                local cols = rows[row]
                if not cols then
                    cols = {}
                    rows[row] = cols
                end
                for col = rect.x, rect.x + xSpan - 1 do
                    local bucket = cols[col]
                    if bucket == nil then
                        self.cellCount = self.cellCount + 1
                        cols[col] = { spec }
                    else
                        local present = false
                        for i = 1, #bucket do
                            if bucket[i] == spec then
                                present = true
                                break
                            end
                        end
                        if not present then
                            bucket[#bucket + 1] = spec
                        end
                    end
                end
            end
        end
        self.sensors[#self.sensors + 1] = spec
    end

    return self
end

---Update `actor` against the cell grid, edge-triggering its sensor on entry.
---Staying inside the same sensor never re-fires, even when moving between its cells.
---@param actor Soul|Vessel Actor with `x`, `y`, and `elevation` fields.
---@return nil
function SensorSystem:update(actor)
    if not actor or not self.mapData then
        return
    end
    if (actor.isRemoved and actor:isRemoved()) or (actor.isDead and actor:isDead()) then
        self.inside[actor] = nil
        return
    end

    local col, row = self.mapData:worldToCell(actor.x, actor.y)
    local apex = Height.fromPixels(actor.elevation)
    local rows = self.cells[apex]
    local cols = rows and rows[row]
    local sensors = cols and cols[col]

    if not sensors then
        self.inside[actor] = nil
        return
    end

    local prev = self.inside[actor]
    local nextInside = {}
    for i = 1, #sensors do
        local sensor = sensors[i]
        nextInside[sensor] = true
        if not (prev and prev[sensor]) then
            self.onTrigger(sensor.trigger, true)
        end
    end
    self.inside[actor] = nextInside
end

---Clear the compiled cell grid and all active actor guards.
---@return nil
function SensorSystem:clear()
    self.sensors = {}
    self.cells = {}
    self.cellCount = 0
    self.inside = setmetatable({}, { __mode = "k" })
end

---Return the number of populated cells in the compiled grid.
---@return integer
function SensorSystem:getCellCount()
    return self.cellCount
end

---Draw sensor cell outlines when the collider debug overlay is enabled.
---@return nil
function SensorSystem:drawDebug()
    if not Debug.showColliders or not self.mapData or #self.sensors == 0 then
        return
    end

    local tileW, tileH = self.mapData.tileWidth, self.mapData.tileHeight
    Util.safeDraw(function()
        local color = GTheme.colors.editorAccent
        love.graphics.setColor(color[1], color[2], color[3], 0.8)
        love.graphics.setLineWidth(1)
        for _, sensor in ipairs(self.sensors) do
            local offsetY = Height.toPixels(sensor.apex or 0)
            for _, rect in ipairs(sensor.cells) do
                local x = (rect.x - 1) * tileW
                local y = (rect.y - 1) * tileH - offsetY
                local width = (rect.xSpan or 1) * tileW
                local height = (rect.ySpan or 1) * tileH
                love.graphics.rectangle("line", x, y, width, height)
            end
        end
    end)
end

return SensorSystem
