---Reusable Y-depth sorter for world Vessels.
---Collects active Vessels into a single reused array each frame, sorts ascending by
---`(getSortY(), drawId)`, and draws them in back-to-front order.
---@class depthSort
---@field entries Vessel[] Reused list of Vessels collected for the current draw pass.
---@field count integer Number of active Vessels collected since the last `begin`.
local depthSort = {}
depthSort.__index = depthSort

---Compare two Vessels by sort baseline Y, tie-breaking deterministically by `drawId`.
---@param a Vessel
---@param b Vessel
---@return boolean
local function compareBySortY(a, b)
    local ay = a:getSortY()
    local by = b:getSortY()
    if ay ~= by then
        return ay < by
    end
    return a.drawId < b.drawId
end

---Start a fresh collection pass, clearing previous entries without allocating a new backing table.
---@return nil
function depthSort:begin()
    self:clear()
end

---Add a single Vessel to the current pass if it is still active.
---@param vessel? Vessel
---@return nil
function depthSort:add(vessel)
    if not vessel or vessel:isRemoved() then
        return
    end

    self.count = self.count + 1
    self.entries[self.count] = vessel
end

---Add all active Vessels from an array to the current pass.
---@param vessels Vessel[]
---@return nil
function depthSort:addAll(vessels)
    for i = 1, #vessels do
        self:add(vessels[i])
    end
end

---Sort collected Vessels back-to-front by `(getSortY(), drawId)`.
---@return nil
function depthSort:sort()
    if self.count > 1 then
        table.sort(self.entries, compareBySortY)
    end
end

---Draw ground shadows for all collected Vessels in a single pass beneath the world sprites.
---@return nil
function depthSort:drawShadows()
    Util.safeDraw(function()
        for i = 1, self.count do
            self.entries[i]:drawShadow()
        end
    end)
end

---Draw all collected Vessels in their current sorted order.
---@return nil
function depthSort:draw()
    for i = 1, self.count do
        self.entries[i]:draw()
    end
end

---Release all stored Vessel references (e.g., on map unload).
---@return nil
function depthSort:clear()
    for i = 1, #self.entries do
        self.entries[i] = nil
    end
    self.count = 0
end

---Return the sorted Vessel array from the most recent pass (e.g., for debug overlays).
---@return Vessel[]
function depthSort:getEntries()
    return self.entries
end

---Create a new reusable depth sorter.
---@return depthSort
function depthSort.new()
    local self = setmetatable({}, depthSort)
    self.entries = {}
    self.count = 0
    return self
end

return depthSort
