---Lazily built height-aware navigation graph for custom tilemaps.
---Bound to a `MapQuery` and live `husks` array by `Realm`. Derives walkable surface nodes from
---the cell interval matrix plus runtime platform decks (bridges), checking vertical headroom
---under overhangs and static barriers. Links 8-way same-height walk edges (no diagonal corner
---cutting), 4-way step-up edges (`<= STEP_UP`), and 4-way drop-down edges, and solves paths with
---bounded A* plus direct walkable-line checks.
---Solid Husks never change the graph: queries refresh a `blocked` overlay of the nodes they cover.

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

---@class NavPathOpts
---@field maxCost? number Path cost budget in pixels.
---@field maxExpansions? integer A* node expansion budget.
---@field radius? number Actor half-width kept clear when shortcutting waypoints.
---@field blockedNodes? table<integer, any> Node IDs to route around (the start and goal nodes are exempt).
---@field allowPartial? boolean Fall back to the reachable node closest to the goal when the goal is unreachable.
---@field obstacleToken? any Optional override for the per-tick obstacle refresh token (defaults to the current tick; see `NavGraph:syncObstacles`).

---@class NavLineOpts
---@field radius? number Actor half-width in pixels (defaults to a single center ray).
---@field blockedNodes? table<integer, any> Node IDs to treat as unwalkable (see `NavPathOpts`).
---@field maxStep? number Maximum elevation difference in pixels (defaults to `STEP_UP`).
---@field obstacleToken? any Optional override for the per-tick obstacle refresh token (defaults to the current tick; see `NavGraph:syncObstacles`).

---@class NavCoverage
---@field x number Body X at capture.
---@field y number Body Y at capture.
---@field minZ number
---@field maxZ number
---@field nodes NavNode[] Nodes covered by the Husk's solid fixtures.

---@class NavGraph
---@field mapQuery? MapQuery Bound runtime map query facade.
---@field husks? Husk[] Bound live Husk array for the obstacle overlay.
---@field blocked table<NavNode, true> Nodes covered by a solid Husk at the last `syncObstacles()`.
---@field staticCoverage table<Husk, NavCoverage> Weak-keyed node coverage of static Husks.
---@field frame integer Simulation tick, advanced by `beginTick()` (0 until the first tick).
---@field obstacleFrame? any Token of the last `syncObstacles()`; nil forces the next one to refresh.
---@field dirty boolean True until built for the latest map/platform state.
---@field revision integer Bumped by every `invalidate()`, so holders of paths or node IDs can tell they are stale.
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
-- Overlap on both axes before a prop or barrier blocks a cell whose center it misses.
local MIN_OVERLAP_PX = 4
local WALK_SAMPLE_STEP = 4
-- Dynamic Husks faster than this (px/s, squared) are in motion and do not block.
local MOVING_SPEED_SQ = 4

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

---Return whether an AABB is centered on cell `(col, row)` or overlaps it by `MIN_OVERLAP_PX` on both axes.
---@param col integer
---@param row integer
---@param tileW integer
---@param tileH integer
---@param left number
---@param top number
---@param right number
---@param bottom number
---@return boolean
local function coversCell(col, row, tileW, tileH, left, top, right, bottom)
    local cellX, cellY = (col - 1) * tileW, (row - 1) * tileH
    local centerX, centerY = (left + right) / 2, (top + bottom) / 2
    if centerX >= cellX and centerX < cellX + tileW and centerY >= cellY and centerY < cellY + tileH then
        return true
    end
    return math.min(right, cellX + tileW) - math.max(left, cellX) >= MIN_OVERLAP_PX
        and math.min(bottom, cellY + tileH) - math.max(top, cellY) >= MIN_OVERLAP_PX
end

---Drop overlay state that refers to the current nodes.
---@param graph NavGraph
---@return nil
local function resetOverlay(graph)
    graph.blocked = {}
    graph.staticCoverage = setmetatable({}, { __mode = "k" })
    graph.obstacleFrame = nil
end

---Resolve the obstacle refresh token, defaulting to the current tick once ticks have begun.
---@param graph NavGraph
---@param opts? {obstacleToken?: any}
---@return any
local function resolveObstacleToken(graph, opts)
    if opts and opts.obstacleToken ~= nil then
        return opts.obstacleToken
    end
    return graph.frame > 0 and graph.frame or nil
end

---Advance the simulation tick so queries share one obstacle refresh per tick.
---@return nil
function NavGraph:beginTick()
    self.frame = self.frame + 1
end

---Force the next query to refresh the solid-Husk obstacle overlay.
---@return nil
function NavGraph:markObstaclesChanged()
    self.obstacleFrame = nil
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

---Return the nodes covered by an AABB whose headroom overlaps `[minZ, maxZ)`.
---@param left number
---@param top number
---@param right number
---@param bottom number
---@param minZ number
---@param maxZ number
---@return NavNode[]
function NavGraph:coveredNodes(left, top, right, bottom, minZ, maxZ)
    local covered = {}
    local tileW, tileH = self.tileWidth, self.tileHeight
    for row = math.floor(top / tileH) + 1, math.floor(bottom / tileH) + 1 do
        local nodeRow = self.nodesByCell[row]
        for col = math.floor(left / tileW) + 1, math.floor(right / tileW) + 1 do
            local column = nodeRow and nodeRow[col]
            if column and coversCell(col, row, tileW, tileH, left, top, right, bottom) then
                for _, node in pairs(column) do
                    if node.elevation < maxZ and minZ < node.elevation + MIN_HEADROOM_PX then
                        covered[#covered + 1] = node
                    end
                end
            end
        end
    end
    return covered
end

---Return the nodes `husk` currently blocks, or nil when it is a deck, does not block Souls, or is in motion.
---@param husk Husk
---@return NavNode[]?
function NavGraph:obstacleNodes(husk)
    if husk.platform or not husk:blocksSouls() then
        return nil
    end

    local body = husk.collider.body
    local isDynamic = body:getType() == "dynamic"
    if isDynamic then
        local vx, vy = body:getLinearVelocity()
        if (husk.z or 0) > 0 or vx * vx + vy * vy > MOVING_SPEED_SQ then
            return nil
        end
    end

    local x, y = body:getPosition()
    local minZ = husk.elevation or 0
    local maxZ = minZ + (husk.zHeight or husk.height or 16)
    local cached = self.staticCoverage[husk]
    if not isDynamic and cached and cached.x == x and cached.y == y and cached.minZ == minZ and cached.maxZ == maxZ then
        return cached.nodes
    end

    local nodes = {}
    local angle = body:getAngle()
    -- Every solid fixture counts, so `extraColliders` posts block too.
    for _, fixture in ipairs(body:getFixtures()) do
        if not fixture:isSensor() then
            -- Unlike `Fixture:getBoundingBox`, this excludes the last step's sweep.
            local left, top, right, bottom = fixture:getShape():computeAABB(x, y, angle, 1)
            for _, node in ipairs(self:coveredNodes(left, top, right, bottom, minZ, maxZ)) do
                nodes[#nodes + 1] = node
            end
        end
    end
    if not isDynamic then
        self.staticCoverage[husk] = { x = x, y = y, minZ = minZ, maxZ = maxZ, nodes = nodes }
    end
    return nodes
end

---Build the graph if needed and refresh `blocked` from the live Husks.
---@param token? any Skips the refresh when it equals the previous call's token (e.g. `frame`); nil always refreshes.
---@return boolean ready False when no map is bound.
function NavGraph:syncObstacles(token)
    if not self:ensureBuilt() then
        return false
    end
    if token ~= nil and token == self.obstacleFrame then
        return true
    end

    self.obstacleFrame = token
    local blocked = {}
    local husks = self.husks
    if husks then
        for i = 1, #husks do
            local nodes = self:obstacleNodes(husks[i])
            if nodes then
                for j = 1, #nodes do
                    blocked[nodes[j]] = true
                end
            end
        end
    end
    self.blocked = blocked
    return true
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

---Mark the graph dirty so the next AI path query rebuilds it lazily, and bump `revision`.
---@return nil
function NavGraph:invalidate()
    self.dirty = true
    self.revision = self.revision + 1
    self.nodes = {}
    self.nodesByCell = {}
    resetOverlay(self)
end

---Rebuild all walkable surface nodes and walk/step/drop edges from the bound `mapQuery`.
---@return nil
function NavGraph:build()
    local mapQuery = self.mapQuery
    if not mapQuery then
        return
    end

    local mapData = mapQuery.mapData
    local width = mapData.width
    local height = mapData.height
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local barriers = mapData.spawns and mapData.spawns.barriers or {}

    local function hitsBarrier(col, row)
        for _, b in ipairs(barriers) do
            if coversCell(col, row, tileW, tileH, b.x, b.y, b.x + b.width, b.y + b.height) then
                return true
            end
        end
        return false
    end

    local nodes = {}
    local nodesByCell = {}
    for r = 1, height do
        nodesByCell[r] = {}
        local y = (r - 0.5) * tileH
        for c = 1, width do
            local x = (c - 0.5) * tileW
            -- Walk down through all supports, including decks and the floor beneath them.
            local elev = not hitsBarrier(c, r) and mapQuery:surfaceAtPoint(x, y, math.huge)
            while elev do
                local ceiling, inside = mapQuery:ceilingAt(x, y, elev)
                if not inside and ceiling >= elev + MIN_HEADROOM_PX then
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

    -- Pick the same landing as the feet before checking for a node. An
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
    resetOverlay(self)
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
---Requires `ensureBuilt()` or `syncObstacles()` to have run since the last `invalidate()`.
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

---Return whether a solid Husk or `blockedNodes` closes `node`. The start and goal nodes are always open.
---@param node NavNode
---@param startNode NavNode
---@param goalNode? NavNode
---@param blockedNodes? table<integer, any>
---@return boolean
function NavGraph:isNodeBlocked(node, startNode, goalNode, blockedNodes)
    if node == startNode or node == goalNode then
        return false
    end
    return self.blocked[node] ~= nil or (blockedNodes ~= nil and blockedNodes[node.id] ~= nil)
end

---Return whether the edge `from -> to` enters a blocked node or diagonally cuts the corner of one.
---@param from NavNode
---@param to NavNode
---@param startNode NavNode
---@param goalNode? NavNode
---@param blockedNodes? table<integer, any>
---@return boolean
function NavGraph:isEdgeBlocked(from, to, startNode, goalNode, blockedNodes)
    if self:isNodeBlocked(to, startNode, goalNode, blockedNodes) then
        return true
    end
    if from.col == to.col or from.row == to.row then
        return false
    end
    -- Diagonal edges are only linked when both side nodes exist at the same height.
    local sideX = self.nodesByCell[from.row][to.col][from.apex]
    local sideY = self.nodesByCell[to.row][from.col][from.apex]
    return self:isNodeBlocked(sideX, startNode, goalNode, blockedNodes)
        or self:isNodeBlocked(sideY, startNode, goalNode, blockedNodes)
end

---`isWalkableLine` against the current graph and overlay, without refreshing either.
---@param startX number
---@param startY number
---@param startElev number
---@param endX number
---@param endY number
---@param endElev number
---@param radius? number
---@param blockedNodes? table<integer, any>
---@param maxStep? number
---@return boolean
function NavGraph:isLineClear(startX, startY, startElev, endX, endY, endElev, radius, blockedNodes, maxStep)
    local startNode = self:findNearestNode(startX, startY, startElev)
    local goalNode = self:findNearestNode(endX, endY, endElev)
    if not startNode or not goalNode or math.abs(startNode.elevation - goalNode.elevation) > (maxStep or STEP_UP) then
        return false
    end

    local startApex, goalApex = startNode.apex, goalNode.apex
    local dx, dy = endX - startX, endY - startY
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.ceil(dist / WALK_SAMPLE_STEP))

    local function isRayClear(offsetX, offsetY)
        local current
        for i = 0, steps do
            local t = i / steps
            local col, row = self:worldToCell(startX + offsetX + dx * t, startY + offsetY + dy * t)
            local column = self.nodesByCell[row] and self.nodesByCell[row][col]
            if not column then
                return false
            end
            local node = column[current and current.apex or startApex]
            if not node then
                -- The line may change height once, along a real edge so jump-only tops stay out of reach.
                node = column[goalApex]
                local linked = node ~= nil and current == nil
                for _, edge in ipairs(node and current and current.edges or {}) do
                    linked = linked or edge.to == node
                end
                if not linked then
                    return false
                end
            end
            if self:isNodeBlocked(node, startNode, goalNode, blockedNodes) then
                return false
            end
            current = node
        end
        return current.apex == goalApex
    end

    if not isRayClear(0, 0) then
        return false
    end
    if not radius or radius <= 0 or dist == 0 then
        return true
    end
    local sideX, sideY = -dy / dist * radius, dx / dist * radius
    return isRayClear(sideX, sideY) and isRayClear(-sideX, -sideY)
end

---Return true when a straight ground-plane line from `(startX, startY, startElev)` to `(endX, endY, endElev)`
---stays over open nav nodes: no cliff, gap, barrier or solid Husk, and at most one height change of `maxStep`.
---With `opts.radius`, both edges of an actor that wide must be clear as well.
---Returns `true` when no map is bound.
---@param startX number
---@param startY number
---@param startElev number
---@param endX number
---@param endY number
---@param endElev number
---@param opts? NavLineOpts
---@return boolean walkable
function NavGraph:isWalkableLine(startX, startY, startElev, endX, endY, endElev, opts)
    if not self:syncObstacles(resolveObstacleToken(self, opts)) then
        return true
    end
    return self:isLineClear(
        startX,
        startY,
        startElev,
        endX,
        endY,
        endElev,
        opts and opts.radius,
        opts and opts.blockedNodes,
        opts and opts.maxStep
    )
end

---Drop waypoints that a straight flat walk at the same height can skip.
---@param path NavWaypoint[]
---@param startX number
---@param startY number
---@param startElev number
---@param opts? NavPathOpts
---@return NavWaypoint[]
function NavGraph:pullString(path, startX, startY, startElev, opts)
    local radius = opts and opts.radius
    local blockedNodes = opts and opts.blockedNodes
    local pulled = {}
    local x, y, elev = startX, startY, startElev
    for i = 1, #path do
        local wp, following = path[i], path[i + 1]
        local skippable = following
            and wp.elevation == elev
            and following.elevation == elev
            and self:isLineClear(x, y, elev, following.x, following.y, elev, radius, blockedNodes, 0)
        if not skippable then
            pulled[#pulled + 1] = wp
            x, y, elev = wp.x, wp.y, wp.elevation
        end
    end
    return pulled
end

---Solve a height-aware path from `(startX, startY, startElev)` to `(goalX, goalY, goalElev)` using bounded A*.
---Returns an array of `NavWaypoint`s and the total path cost, or `(nil, nil)` when unreachable, exceeding `maxCost`,
---or exhausting `maxExpansions`.
---With `opts.allowPartial`, those cases instead return a path to the reachable node closest to the goal and
---`isPartial = true`; the path is empty when the start is already the closest node.
---@param startX number
---@param startY number
---@param startElev number
---@param goalX number
---@param goalY number
---@param goalElev number
---@param opts? NavPathOpts
---@return NavWaypoint[]? path
---@return number? totalCost
---@return boolean? isPartial True when the path stops short of the goal.
function NavGraph:findPath(startX, startY, startElev, goalX, goalY, goalElev, opts)
    if not self:syncObstacles(resolveObstacleToken(self, opts)) then
        return nil, nil
    end
    self.searchCount = self.searchCount + 1

    local startNode = self:findNearestNode(startX, startY, startElev)
    local goalNode = self:findNearestNode(goalX, goalY, goalElev)
    local allowPartial = opts and opts.allowPartial
    local blockedNodes = opts and opts.blockedNodes
    if not startNode or not (goalNode or allowPartial) then
        return nil, nil
    end

    if goalNode and startNode.id == goalNode.id then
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
            0,
            false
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

    local targetX = goalNode and goalNode.x or goalX
    local targetY = goalNode and goalNode.y or goalY
    local function heuristic(node)
        local dx = targetX - node.x
        local dy = targetY - node.y
        -- Every edge costs at least its planar length, even on stairs.
        return math.sqrt(dx * dx + dy * dy)
    end

    local startF = heuristic(startNode)
    fScores[startNode.id] = startF
    heapPush(openIds, openFs, startNode.id, startF)

    local expansions = 0
    local found = false
    local closest, closestDistance = startNode, startF

    while #openIds > 0 and expansions < maxExpansions do
        local currentId, poppedF = heapPop(openIds, openFs)
        if not currentId then
            break
        end
        if not closed[currentId] and poppedF <= fScores[currentId] + 1e-6 then
            if poppedF > maxCost then
                break
            end
            if goalNode and currentId == goalNode.id then
                found = true
                break
            end

            closed[currentId] = true
            expansions = expansions + 1

            local current = nodes[currentId]
            local distance = heuristic(current)
            if distance < closestDistance then
                closest, closestDistance = current, distance
            end
            local currentG = gScores[currentId]
            local edges = current.edges

            for i = 1, #edges do
                local edge = edges[i]
                local neighbor = edge.to
                local nid = neighbor.id
                if not closed[nid] and not self:isEdgeBlocked(current, neighbor, startNode, goalNode, blockedNodes) then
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

    if not found and not allowPartial then
        return nil, nil
    end

    local endNode = found and goalNode or closest
    local rev = {}
    local cur = endNode.id
    while cur and cur ~= startNode.id do
        rev[#rev + 1] = nodes[cur]
        cur = cameFrom[cur]
    end

    local path = {}
    for i = #rev, 1, -1 do
        local node = rev[i]
        local isGoal = found and i == 1
        path[#path + 1] = {
            x = isGoal and goalX or node.x,
            y = isGoal and goalY or node.y,
            elevation = node.elevation,
            col = node.col,
            row = node.row,
            apex = node.apex,
        }
    end

    return self:pullString(path, startX, startY, startNode.elevation, opts), gScores[endNode.id], not found
end

---Create a new lazy `NavGraph`.
---@return NavGraph
function NavGraph.new()
    local self = setmetatable({}, NavGraph)
    self.mapQuery = nil
    self.husks = nil
    self.frame = 0
    resetOverlay(self)
    self.dirty = true
    self.revision = 0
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
