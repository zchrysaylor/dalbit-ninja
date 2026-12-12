local grid = {}

grid.cardinalOffsets = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

---Return true if `(col, row)` is in `lookup`.
---@param lookup table<integer, table<integer, boolean>>
---@param col integer
---@param row integer
---@return boolean
function grid.contains(lookup, col, row)
    return lookup[row] ~= nil and lookup[row][col] == true
end

---Look up a sparse cell at a specific height, including missing rows or columns.
function grid.atHeight(lookup, col, row, z)
    local cells = lookup[row]
    local levels = cells and cells[col]
    return levels and levels[z]
end

---Sort keys of a table ascending and return them in an array.
---@param tbl table
---@return table
function grid.sortedKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

---Greedily pack a sparse boolean `[row][col] = true` lookup into non-overlapping rectangles.
---Deterministic: scans rows ascending, columns ascending, extending right then down.
---@param lookup table<integer, table<integer, boolean>>
---@return PackedRect[]
function grid.packRectangles(lookup)
    local visited = {}
    local rects = {}
    local function available(c, r)
        return grid.contains(lookup, c, r) and not grid.contains(visited, c, r)
    end
    local function fitsRow(r, first, last)
        for c = first, last do
            if not available(c, r) then
                return false
            end
        end
        return true
    end

    for _, r in ipairs(grid.sortedKeys(lookup)) do
        for _, c in ipairs(grid.sortedKeys(lookup[r])) do
            if available(c, r) then
                local cEnd, rEnd = c, r
                while available(cEnd + 1, r) do
                    cEnd = cEnd + 1
                end
                while fitsRow(rEnd + 1, c, cEnd) do
                    rEnd = rEnd + 1
                end

                for rr = r, rEnd do
                    visited[rr] = visited[rr] or {}
                    for cc = c, cEnd do
                        visited[rr][cc] = true
                    end
                end

                rects[#rects + 1] = {
                    x = c,
                    y = r,
                    xSpan = cEnd - c + 1,
                    ySpan = rEnd - r + 1,
                }
            end
        end
    end

    return rects
end

return grid
