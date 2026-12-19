---Lazily built height-aware navigation graph for custom tilemaps.
---Bound to a `MapQuery` and live `husks` array by `Realm`. Derives walkable surface nodes from
---the cell interval matrix plus runtime platform decks (bridges), checking vertical headroom
---under overhangs and blocking static barriers/solid husks. Links 8-way same-height walk edges
---(no diagonal corner cutting), 4-way step-up edges (`<= STEP_UP`), and 4-way drop-down edges,
---and solves paths with bounded A* plus direct walkable-line checks.

local grid = require("src.tilemap.grid")

---@class NavNode
---@field id integer 1-based node index.
---@field col integer 1-based column.
---@field row integer 1-based row.
---@field apex integer Surface height in `TILE_Z` steps.
---@field elevation number Surface elevation in pixels (`apex * TILE_Z`).
---@field x number Ground-plane cell center X in pixels.
---@field y number Ground-plane cell center Y in pixels.
---@field edges {to: NavNode, cost: number, kind: "walk"|"step"|"drop"}[]

---@class NavWaypoint
---@field x number Ground-plane target X in pixels.
---@field y number Ground-plane target Y in pixels.
---@field elevation number Surface elevation in pixels.
---@field col integer 1-based column.
---@field row integer 1-based row.
---@field apex integer Surface height in `TILE_Z` steps.

---@class NavGraph
---@field mapQuery? MapQuery Bound runtime map query facade.
---@field husks? Husk[] Bound live Husk array for static obstacle checks.
---@field dirty boolean True until built for the latest map/platform state.
---@field buildCount integer Number of times `build()` has run (for diagnostics/scenarios).
---@field searchCount integer Number of times `findPath()` has run an A* search (for diagnostics/scenarios).
---@field width integer Map width in cells at last build.
---@field height integer Map height in cells at last build.
---@field tileWidth integer
---@field tileHeight integer
---@field nodes NavNode[]
---@field nodesByCell table<integer, table<integer, table<integer, NavNode>>> `[row][col][apex] = NavNode`.
local NavGraph = {}
NavGraph.__index = NavGraph

local MIN_HEADROOM_PX = 16
local MAX_DROP_PX = 32
local MAX_EXPANSIONS = 2000
local STEP_COST_MULT = 1.15
local DROP_COST_MULT = 1.35

local ORTHO_DIRS = grid.cardinalOffsets

local DIAG_DIRS = {
    { 1, -1 },
    { 1, 1 },
    { -1, 1 },
    { -1, -1 },
}

---Push `(nodeId, fScore)` onto a parallel-array binary min-heap.
---Storing `f` per entry prevents later score decreases from corrupting older entries still in the heap.
---@param heapIds integer[]
---@param heapFs number[]
---@param nodeId integer
---@param f number
---@return nil
local function heapPush(heapIds, heapFs, nodeId, f)
    local idx = #heapIds + 1
    heapIds[idx] = nodeId
    heapFs[idx] = f
    while idx > 1 do
        local parent = math.floor(idx / 2)
        if f >= heapFs[parent] then
            break
        end
        heapIds[idx] = heapIds[parent]
        heapFs[idx] = heapFs[parent]
        heapIds[parent] = nodeId
        heapFs[parent] = f
        idx = parent
    end
end

---Pop the `(nodeId, fScore)` pair with the smallest `fScore` from a parallel-array binary min-heap.
---@param heapIds integer[]
---@param heapFs number[]
---@return integer? nodeId
---@return number? fScore
local function heapPop(heapIds, heapFs)
    local count = #heapIds
    if count == 0 then
        return nil, nil
    end
    local topId = heapIds[1]
    local topF = heapFs[1]
    local lastId = heapIds[count]
    local lastF = heapFs[count]
    heapIds[count] = nil
    heapFs[count] = nil
    count = count - 1
    if count == 0 then
        return topId, topF
    end

    heapIds[1] = lastId
    heapFs[1] = lastF
    local idx = 1
    while true do
        local left = idx * 2
        if left > count then
            break
        end
        local smallest = left
        local right = left + 1
        if right <= count and heapFs[right] < heapFs[left] then
            smallest = right
        end
        if lastF <= heapFs[smallest] then
            break
        end
        heapIds[idx] = heapIds[smallest]
        heapFs[idx] = heapFs[smallest]
        heapIds[smallest] = lastId
        heapFs[smallest] = lastF
        idx = smallest
    end
    return topId, topF
end

---Check whether cell center `(px, py)` at `[elev, elev + MIN_HEADROOM_PX)` is blocked by a static barrier or solid Husk.
---@param px number
---@param py number
---@param elev number
---@param barriers BarrierSpawnSpec[]
---@param solidHusks {left: number, right: number, top: number, bottom: number, minZ: number, maxZ: number}[]
---@return boolean
local function isBlockedByStaticObstacle(px, py, elev, barriers, solidHusks)
    for i = 1, #barriers do
        local b = barriers[i]
        if px >= b.x and px <= b.x + b.width and py >= b.y and py <= b.y + b.height then
            return true
        end
    end

    local headTop = elev + MIN_HEADROOM_PX
    for i = 1, #solidHusks do
        local h = solidHusks[i]
        if px >= h.left and px <= h.right and py >= h.top and py <= h.bottom then
            if elev < h.maxZ and h.minZ < headTop then
                return true
            end
        end
    end

    return false
end

---Bind this graph to the active `MapQuery` and live `husks` array, marking it dirty for lazy rebuild.
---@param mapQuery? MapQuery
---@param husks? Husk[]
---@return nil
function NavGraph:bind(mapQuery, husks)
    self.mapQuery = mapQuery
    self.husks = husks
    self:invalidate()
end

---Return whether the bound map has no height-0 ground floor (`groundBlock == "none"`).
---@return boolean
function NavGraph:hasVoidGround()
    local mapData = self.mapQuery and self.mapQuery.mapData
    return mapData ~= nil and (mapData.groundBlock == nil or mapData.groundBlock == "none")
end

---Convert a ground-plane pixel point to 1-based cell coordinates using the bound map, or `(0, 0)` when unbound.
---@param x number
---@param y number
---@return integer col
---@return integer row
function NavGraph:worldToCell(x, y)
    if not self.mapQuery then
        return 0, 0
    end
    return self.mapQuery:worldToCell(x, y)
end

---Mark the graph dirty so the next AI path query rebuilds it lazily.
---@return nil
function NavGraph:invalidate()
    self.dirty = true
    self.nodes = {}
    self.nodesByCell = {}
end

---Rebuild all walkable surface nodes and walk/step/drop edges from the bound `mapQuery` and `husks`.
---@return nil
function NavGraph:build()
    local mapQuery = self.mapQuery
    if not mapQuery then
        return
    end

    local mapData = mapQuery.mapData
    local husks = self.husks
    local width = mapData.width
    local height = mapData.height
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local barriers = (mapData.spawns and mapData.spawns.barriers) or {}

    local solidHusks = {}
    if husks then
        for i = 1, #husks do
            local husk = husks[i]
            if
                husk
                and not husk:isRemoved()
                and not husk.platform
                and husk.collider
                and not husk.collider:isDestroyed()
                and not Physics.colliderIgnores(husk.collider, "soul")
            then
                local minZ = husk.elevation or 0
                local maxZ = minZ + (husk.zHeight or husk.height or 16)
                -- Every solid fixture counts, so `extraColliders` posts block too.
                for _, fixture in ipairs(husk.collider.body:getFixtures()) do
                    if not fixture:isSensor() then
                        local left, top, right, bottom = fixture:getBoundingBox()
                        solidHusks[#solidHusks + 1] = {
                            left = left,
                            right = right,
                            top = top,
                            bottom = bottom,
                            minZ = minZ,
                            maxZ = maxZ,
                        }
                    end
                end
            end
        end
    end

    local nodes = {}
    local nodesByCell = {}
    for r = 1, height do
        nodesByCell[r] = {}
        local y = (r - 0.5) * tileH
        for c = 1, width do
            local x = (c - 0.5) * tileW
            -- Walk down through all supports, including decks and the floor beneath them.
            local elev = mapQuery:surfaceAtPoint(x, y, math.huge)
            while elev do
                local ceiling, inside = mapQuery:ceilingAt(x, y, elev)
                if
                    not inside
                    and ceiling >= elev + MIN_HEADROOM_PX
                    and not isBlockedByStaticObstacle(x, y, elev, barriers, solidHusks)
                then
                    local apex = Height.fromPixels(elev)
                    local node = {
                        id = #nodes + 1,
                        col = c,
                        row = r,
                        apex = apex,
                        elevation = elev,
                        x = x,
                        y = y,
                        edges = {},
                    }
                    nodes[node.id] = node
                    nodesByCell[r][c] = nodesByCell[r][c] or {}
                    nodesByCell[r][c][apex] = node
                end
                if elev == 0 then
                    break
                end
                elev = mapQuery:surfaceAtPoint(x, y, elev - 1)
            end
        end
    end

    -- Pick the same landing as the feet before checking obstacles. An
    -- occupied deck must not become a shortcut to the floor below it.
    local function landing(node, col, row)
        local column = nodesByCell[row] and nodesByCell[row][col]
        if not column then
            return nil
        end
        local worldX = (col - 0.5) * tileW
        local worldY = (row - 0.5) * tileH
        local nextElev = mapQuery:surfaceAtPoint(worldX, worldY, node.elevation + STEP_UP, node.elevation)
        if not nextElev or node.elevation - nextElev > MAX_DROP_PX then
            return nil
        end
        if
            nextElev < node.elevation
            and mapQuery:ceilingAt(worldX, worldY, nextElev) < node.elevation + MIN_HEADROOM_PX
        then
            return nil
        end
        return column[Height.fromPixels(nextElev)]
    end

    local diagonalCost = math.sqrt(tileW * tileW + tileH * tileH)
    for _, node in ipairs(nodes) do
        local col = node.col
        local row = node.row
        local edges = node.edges
        for _, dir in ipairs(ORTHO_DIRS) do
            local neighbor = landing(node, col + dir[1], row + dir[2])
            if neighbor then
                local cost = dir[1] == 0 and tileH or tileW
                local delta = neighbor.elevation - node.elevation
                local kind = "walk"
                if delta > 0 then
                    kind = "step"
                    cost = cost * STEP_COST_MULT
                elseif delta < 0 then
                    kind = "drop"
                    cost = cost * DROP_COST_MULT - delta * 0.25
                end
                edges[#edges + 1] = { to = neighbor, cost = cost, kind = kind }
            end
        end
        for _, dir in ipairs(DIAG_DIRS) do
            local nextCol = col + dir[1]
            local nextRow = row + dir[2]
            local neighbor = landing(node, nextCol, nextRow)
            if neighbor and neighbor.apex == node.apex then
                local sideX = landing(node, nextCol, row)
                local sideY = landing(node, col, nextRow)
                if sideX and sideY and sideX.apex == node.apex and sideY.apex == node.apex then
                    edges[#edges + 1] = { to = neighbor, cost = diagonalCost, kind = "walk" }
                end
            end
        end
    end

    self.width = width
    self.height = height
    self.tileWidth = tileW
    self.tileHeight = tileH
    self.nodes = nodes
    self.nodesByCell = nodesByCell
    self.dirty = false
    self.buildCount = self.buildCount + 1
end

---Ensure the navigation graph is built before querying.
---@return boolean ready True when a map is bound and the graph is built.
function NavGraph:ensureBuilt()
    if not self.mapQuery then
        return false
    end
    if self.dirty then
        self:build()
    end
    return true
end

---Find the closest walkable node to `(worldX, worldY, elevation)` within a 1-cell neighborhood.
---@param worldX number
---@param worldY number
---@param elevation number
---@return NavNode?
function NavGraph:findNearestNode(worldX, worldY, elevation)
    if not self.mapQuery then
        return nil
    end
    local col, row = self.mapQuery:worldToCell(worldX, worldY)
    local targetApex = Height.fromPixels(elevation)

    local exact = self.nodesByCell[row] and self.nodesByCell[row][col] and self.nodesByCell[row][col][targetApex]
    if exact then
        return exact
    end

    local best = nil
    local bestScore = math.huge
    for dr = -1, 1 do
        local r = row + dr
        local nodeRow = self.nodesByCell[r]
        if nodeRow then
            for dc = -1, 1 do
                local colNodes = nodeRow[col + dc]
                if colNodes then
                    for _, node in pairs(colNodes) do
                        local dz = math.abs(node.elevation - (elevation or 0))
                        if dz <= STEP_UP then
                            local distSq = Util.distanceSquared(worldX, worldY, node.x, node.y)
                            local score = distSq + dz * dz * 4
                            if score < bestScore then
                                bestScore = score
                                best = node
                            end
                        end
                    end
                end
            end
        end
    end

    return best
end

---Return true when a straight ground-plane line from `(startX, startY, startElev)` to `(endX, endY, endElev)`
---stays continuously over walkable nav nodes without stepping off a cliff drop-off or hitting a gap.
---@param startX number
---@param startY number
---@param startElev number
---@param endX number
---@param endY number
---@param endElev number
---@return boolean walkable
function NavGraph:isWalkableLine(startX, startY, startElev, endX, endY, endElev)
    if not self:ensureBuilt() then
        return true
    end

    local startNode = self:findNearestNode(startX, startY, startElev)
    local goalNode = self:findNearestNode(endX, endY, endElev)
    if not startNode or not goalNode then
        return false
    end

    local dx = endX - startX
    local dy = endY - startY
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist == 0 then
        return math.abs(startNode.elevation - goalNode.elevation) <= STEP_UP
    end

    local stepSize = math.min(self.tileWidth, self.tileHeight) * 0.5
    local steps = math.max(1, math.ceil(dist / stepSize))
    local current = startNode
    for i = 1, steps do
        local t = i / steps
        local col, row = self:worldToCell(startX + dx * t, startY + dy * t)
        if col ~= current.col or row ~= current.row then
            local nextNode
            for _, edge in ipairs(current.edges) do
                local node = edge.to
                if node.col == col and node.row == row and math.abs(node.elevation - current.elevation) <= STEP_UP then
                    nextNode = node
                    break
                end
            end
            if not nextNode then
                return false
            end
            current = nextNode
        end
    end
    return current == goalNode
end

---Solve a height-aware path from `(startX, startY, startElev)` to `(goalX, goalY, goalElev)` using bounded A*.
---Returns an array of `NavWaypoint`s and the total path cost, or `(nil, nil)` when unreachable or exceeding `maxCost`.
---@param startX number
---@param startY number
---@param startElev number
---@param goalX number
---@param goalY number
---@param goalElev number
---@param opts? {maxCost?: number, maxExpansions?: integer}
---@return NavWaypoint[]? path
---@return number? totalCost
function NavGraph:findPath(startX, startY, startElev, goalX, goalY, goalElev, opts)
    if not self:ensureBuilt() then
        return nil, nil
    end
    self.searchCount = self.searchCount + 1

    local startNode = self:findNearestNode(startX, startY, startElev)
    local goalNode = self:findNearestNode(goalX, goalY, goalElev)
    if not startNode or not goalNode then
        return nil, nil
    end

    if startNode.id == goalNode.id then
        return {
            {
                x = goalX,
                y = goalY,
                elevation = goalNode.elevation,
                col = goalNode.col,
                row = goalNode.row,
                apex = goalNode.apex,
            },
        },
            0
    end

    local maxCost = opts and opts.maxCost or math.huge
    local maxExpansions = (opts and opts.maxExpansions) or MAX_EXPANSIONS

    local nodes = self.nodes
    local gScores = { [startNode.id] = 0 }
    local fScores = {}
    local cameFrom = {}
    local closed = {}
    local openIds = {}
    local openFs = {}

    local function heuristic(node)
        local dx = goalNode.x - node.x
        local dy = goalNode.y - node.y
        -- Every edge costs at least its planar length, even on stairs.
        return math.sqrt(dx * dx + dy * dy)
    end

    local startF = heuristic(startNode)
    fScores[startNode.id] = startF
    heapPush(openIds, openFs, startNode.id, startF)

    local expansions = 0
    local found = false

    while #openIds > 0 and expansions < maxExpansions do
        local currentId, poppedF = heapPop(openIds, openFs)
        if not currentId then
            break
        end
        if not closed[currentId] and poppedF <= fScores[currentId] + 1e-6 then
            if poppedF > maxCost then
                break
            end
            if currentId == goalNode.id then
                found = true
                break
            end

            closed[currentId] = true
            expansions = expansions + 1

            local current = nodes[currentId]
            local currentG = gScores[currentId]
            local edges = current.edges

            for i = 1, #edges do
                local edge = edges[i]
                local neighbor = edge.to
                local nid = neighbor.id
                if not closed[nid] then
                    local tentativeG = currentG + edge.cost
                    if tentativeG <= maxCost and (not gScores[nid] or tentativeG < gScores[nid]) then
                        cameFrom[nid] = currentId
                        gScores[nid] = tentativeG
                        local newF = tentativeG + heuristic(neighbor)
                        fScores[nid] = newF
                        heapPush(openIds, openFs, nid, newF)
                    end
                end
            end
        end
    end

    if not found then
        return nil, nil
    end

    -- Reconstruct node sequence (excluding start node, appending exact goal position on final step).
    local rev = {}
    local cur = goalNode.id
    while cur and cur ~= startNode.id do
        rev[#rev + 1] = nodes[cur]
        cur = cameFrom[cur]
    end

    local path = {}
    for i = #rev, 1, -1 do
        local node = rev[i]
        local isLast = (i == 1)
        path[#path + 1] = {
            x = isLast and goalX or node.x,
            y = isLast and goalY or node.y,
            elevation = node.elevation,
            col = node.col,
            row = node.row,
            apex = node.apex,
        }
    end

    return path, gScores[goalNode.id]
end

---Create a new lazy `NavGraph`.
---@return NavGraph
function NavGraph.new()
    local self = setmetatable({}, NavGraph)
    self.mapQuery = nil
    self.husks = nil
    self.dirty = true
    self.buildCount = 0
    self.searchCount = 0
    self.width = 0
    self.height = 0
    self.tileWidth = 16
    self.tileHeight = 16
    self.nodes = {}
    self.nodesByCell = {}
    return self
end

return NavGraph
