-- Read Lua syntax, never require the game. A call site is evidence of a possible path.
local ts = vim.treesitter
local query = ts.query.parse(
    "lua",
    [[
    (function_declaration) @fn
    (function_call) @call
    (assignment_statement) @assign
    (field name: (dot_index_expression)) @key
]]
)

local INVERT_OP = {
    [">"] = "<=",
    [">="] = "<",
    ["<"] = ">=",
    ["<="] = ">",
    ["=="] = "~=",
    ["~="] = "==",
}

local function notes(lines, i)
    local parts = {}
    while i > 0 and lines[i]:match("^%s*%-%-") do
        local prose = lines[i]:gsub("^%s*%-%-+%s*", "")
        if prose ~= "" and prose:sub(1, 1) ~= "@" then
            table.insert(parts, 1, prose)
        end
        i = i - 1
    end
    return table.concat(parts, " ")
end

local function blockReturns(block)
    if not block or block:type() ~= "block" then
        return false
    end
    local count = block:named_child_count()
    if count == 0 then
        return false
    end
    local last = block:named_child(count - 1)
    return last ~= nil and last:type() == "return_statement"
end

local function findReturnNode(block)
    if not block then
        return nil
    end
    local count = block:named_child_count()
    for i = count - 1, 0, -1 do
        local child = block:named_child(i)
        if child and child:type() == "return_statement" then
            return child
        end
    end
    return nil
end

local function scan(index, path, lines)
    local src = table.concat(lines, "\n")
    local tree = ts.get_string_parser(src, "lua"):parse()[1]
    local function text(n)
        return n and ts.get_node_text(n, src) or ""
    end
    local function field(n, key)
        return text(n:field(key)[1])
    end

    local function unwrapParens(n)
        while n and n:type() == "parenthesized_expression" do
            n = n:named_child(0)
        end
        return n
    end

    local function hasNegation(n)
        n = unwrapParens(n)
        if not n then
            return false
        end
        local kind = n:type()
        if kind == "unary_expression" and field(n, "operator") == "not" then
            return true
        end
        return kind == "binary_expression" and field(n, "operator") == "~="
    end

    local function negate(n)
        n = unwrapParens(n)
        if not n then
            return ""
        end
        local kind = n:type()
        if kind == "unary_expression" and field(n, "operator") == "not" then
            return text(unwrapParens(n:field("operand")[1]))
        elseif kind == "binary_expression" then
            local op = field(n, "operator")
            if INVERT_OP[op] then
                return text(n:field("left")[1]) .. " " .. INVERT_OP[op] .. " " .. text(n:field("right")[1])
            elseif op == "or" then
                local left, right = n:field("left")[1], n:field("right")[1]
                if hasNegation(left) or hasNegation(right) then
                    return negate(left) .. " and " .. negate(right)
                end
            end
            return "not (" .. text(n) .. ")"
        end
        return "not " .. text(n)
    end

    -- Collect enclosing conditions and preceding early-return guards, outer to inner.
    local function context(n)
        local chain = {}
        local function prepend(items)
            for i = #items, 1, -1 do
                if items[i] ~= "" then
                    table.insert(chain, 1, items[i])
                end
            end
        end

        local child, parent = n, n:parent()
        while parent do
            local kind = parent:type()
            if kind == "function_declaration" then
                return field(parent, "name"), chain
            elseif kind == "function_definition" then
                -- A callback may run much later than its enclosing function.
                return nil, chain
            elseif kind == "block" then
                local preceding = {}
                for i = 0, parent:named_child_count() - 1 do
                    local sib = parent:named_child(i)
                    if sib:equal(child) then
                        break
                    end
                    if sib:type() == "if_statement" then
                        local alts = sib:field("alternative")
                        local hasElse = false
                        local elseReturns = false
                        local allBranchesReturn = blockReturns(sib:field("consequence")[1])
                        local branchConds = { sib:field("condition")[1] }
                        for _, alt in ipairs(alts) do
                            if alt:type() == "else_statement" then
                                hasElse = true
                                elseReturns = blockReturns(alt:field("body")[1])
                            elseif alt:type() == "elseif_statement" then
                                table.insert(branchConds, alt:field("condition")[1])
                                allBranchesReturn = allBranchesReturn and blockReturns(alt:field("consequence")[1])
                            end
                        end
                        if allBranchesReturn and not elseReturns then
                            for _, cond in ipairs(branchConds) do
                                table.insert(preceding, negate(cond))
                            end
                        elseif
                            #alts == 1
                            and hasElse
                            and elseReturns
                            and not blockReturns(sib:field("consequence")[1])
                        then
                            table.insert(preceding, text(sib:field("condition")[1]))
                        end
                    end
                end
                prepend(preceding)
            elseif kind == "else_statement" and child:type() == "block" then
                local branch = parent:parent()
                local negs = { negate(branch:field("condition")[1]) }
                for _, alt in ipairs(branch:field("alternative")) do
                    if alt:type() == "elseif_statement" then
                        table.insert(negs, negate(alt:field("condition")[1]))
                    end
                end
                prepend(negs)
            elseif kind == "elseif_statement" and child:type() == "block" then
                local branch = parent:parent()
                local items = { negate(branch:field("condition")[1]) }
                for _, alt in ipairs(branch:field("alternative")) do
                    if alt:equal(parent) then
                        break
                    end
                    if alt:type() == "elseif_statement" then
                        table.insert(items, negate(alt:field("condition")[1]))
                    end
                end
                table.insert(items, text(parent:field("condition")[1]))
                prepend(items)
            elseif kind == "if_statement" and child:type() == "block" then
                prepend({ text(parent:field("condition")[1]) })
            end
            child, parent = parent, parent:parent()
        end
        return nil, chain
    end

    -- Walk a function body in statement order, preserving loops and early returns.
    local function extractSteps(fnNode)
        local steps = {}
        local function walk(block, depth, conds)
            if not block then
                return
            end
            for i = 0, block:named_child_count() - 1 do
                local stmt = block:named_child(i)
                local kind = stmt:type()
                if kind == "function_call" then
                    local name = field(stmt, "name")
                    if name ~= "pairs" and name ~= "ipairs" and not name:match("^math%.") then
                        local args = stmt:field("arguments")[1]
                        local first = text(args and args:named_child(0))
                        local line = stmt:start() + 1
                        table.insert(steps, {
                            kind = "call",
                            name = name,
                            arg = first,
                            guards = #conds > 0 and vim.list_slice(conds) or nil,
                            guard = conds[#conds],
                            depth = depth,
                            path = path,
                            line = line,
                            doc = notes(lines, line - 1),
                        })
                    end
                elseif kind == "for_statement" then
                    local clause = text(stmt:field("clause")[1])
                    local line = stmt:start() + 1
                    table.insert(steps, {
                        kind = "loop",
                        label = "for " .. clause,
                        depth = depth,
                        path = path,
                        line = line,
                        doc = notes(lines, line - 1),
                    })
                    walk(stmt:field("body")[1], depth + 1, conds)
                elseif kind == "while_statement" then
                    local cond = text(stmt:field("condition")[1])
                    local line = stmt:start() + 1
                    table.insert(steps, {
                        kind = "loop",
                        label = "while " .. cond,
                        depth = depth,
                        path = path,
                        line = line,
                        doc = notes(lines, line - 1),
                    })
                    walk(stmt:field("body")[1], depth + 1, conds)
                elseif kind == "if_statement" then
                    local condNode = stmt:field("condition")[1]
                    local condText = text(condNode)
                    local cons = stmt:field("consequence")[1]
                    local alts = stmt:field("alternative")
                    if #alts == 0 and blockReturns(cons) then
                        local line = stmt:start() + 1
                        table.insert(steps, {
                            kind = "early_if",
                            condition = condText,
                            negated = negate(condNode),
                            depth = depth,
                            path = path,
                            line = line,
                            doc = notes(lines, line - 1),
                        })
                        walk(cons, depth + 1, conds)
                        local ret = findReturnNode(cons)
                        if ret then
                            table.insert(steps, {
                                kind = "return",
                                depth = depth + 1,
                                path = path,
                                line = ret:start() + 1,
                                doc = "Early return skips the rest of the frame",
                            })
                        end
                        table.insert(steps, {
                            kind = "after_return",
                            condition = negate(condNode),
                            depth = depth,
                        })
                    else
                        local inner = vim.list_slice(conds)
                        table.insert(inner, condText)
                        walk(cons, depth, inner)
                        local negs = { negate(condNode) }
                        for _, alt in ipairs(alts) do
                            if alt:type() == "elseif_statement" then
                                local altCond = alt:field("condition")[1]
                                local altInner = vim.list_slice(conds)
                                vim.list_extend(altInner, negs)
                                table.insert(altInner, text(altCond))
                                walk(alt:field("consequence")[1], depth, altInner)
                                table.insert(negs, negate(altCond))
                            elseif alt:type() == "else_statement" then
                                local altInner = vim.list_slice(conds)
                                vim.list_extend(altInner, negs)
                                walk(alt:field("body")[1], depth, altInner)
                            end
                        end
                    end
                end
            end
        end
        walk(fnNode:field("body")[1], 0, {})
        return steps
    end

    if tree:root():has_error() then
        table.insert(index.errors, path)
    end
    for id, node in query:iter_captures(tree:root(), src) do
        local kind, line = query.captures[id], node:start() + 1
        local loc = { path = path, line = line, doc = notes(lines, line - 1) }
        if kind == "fn" then
            local name = field(node, "name")
            loc.name, loc.calls = name, {}
            if name == "Realm:update" then
                loc.steps = extractSteps(node)
            end
            index.methods[name] = loc
            table.insert(index.functions, loc)
        elseif kind == "assign" then
            local code = text(node)
            local class, name = code:match("^(%w+)%.STATE_NAME%s*=%s*[\"']([%w_]+)[\"']")
            local owner, start = code:match("^(%w+)%.INITIAL_STATE%s*=%s*(%w+)%.STATE_NAME")
            local event, value = code:match([=[^events%.([%w_]+)%s*=%s*["']([^"']+)["']]=])
            if event then
                loc.name = "Events." .. event
                index.eventNames[value] = loc
            elseif class then
                loc.name = name
                index.states[class] = loc
            elseif owner then
                index.initial[owner] = start
            end
        elseif kind == "key" then
            local class = field(node, "name"):match("^(%w+)%.STATE_NAME$")
            local owner = (context(node) or ""):match("^(%w+):createStateMachine$")
            local constructor = node:parent():parent():parent()
            if class and owner and constructor and field(constructor, "name") == "StateMachine.new" then
                index.registrations[owner] = index.registrations[owner] or {}
                table.insert(index.registrations[owner], class)
            end
        else
            local name = field(node, "name")
            local args = node:field("arguments")[1]
            local first = text(args and args:named_child(0))
            local fn, guards = context(node)
            local method = index.methods[fn]
            loc.name, loc.guards, loc.guard, loc.arg = name, guards, guards[#guards], first
            loc.owner = fn or vim.fn.fnamemodify(path, ":t:r")
            if loc.doc == "" and method then
                loc.doc = method.doc
            end
            if method then
                table.insert(method.calls, loc)
            end
            if name == "setmetatable" then
                local base = text(args and args:named_child(1)):match("__index%s*=%s*(%w+)")
                if base and first:match("^%w+$") then
                    loc.base = base
                    index.parents[first] = loc
                end
            elseif name == "GStateStack:push" or name == "GStateStack:pop" or name == "GStateStack:clear" then
                table.insert(index.stack, loc)
            elseif first:match("^Events%.") and (name == "Herald.decree" or name:match("[%.:]hearken$")) then
                index.events[first] = index.events[first] or {}
                table.insert(index.events[first], loc)
            elseif name:match(":changeState$") or name:match(":requestAction$") then
                table.insert(index.changes, loc)
            end
        end
    end
end

return function(root)
    local index = {
        methods = {},
        functions = {},
        registrations = {},
        states = {},
        initial = {},
        parents = {},
        stack = {},
        events = {},
        eventNames = {},
        changes = {},
        errors = {},
        runs = {},
        latestSourceMtime = 0,
        hasModifiedSource = false,
    }
    local open = {}
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) then
            open[vim.api.nvim_buf_get_name(buf)] = buf
        end
    end
    local function read(file)
        if open[file] and vim.bo[open[file]].modified then
            return vim.api.nvim_buf_get_lines(open[file], 0, -1, false), true
        end
        return vim.fn.readfile(file), false
    end
    local files = vim.fn.globpath(root, "src/**/*.lua", false, true)
    table.insert(files, 1, root .. "/main.lua")
    for _, file in ipairs(files) do
        local lines, modified = read(file)
        if modified then
            index.hasModifiedSource = true
        end
        local mtime = vim.fn.getftime(file)
        if mtime > index.latestSourceMtime then
            index.latestSourceMtime = mtime
        end
        scan(index, file:sub(#root + 2), lines)
    end
    -- Preserve file order within a frame. A state log records a request before changeState runs.
    for _, file in ipairs(vim.fn.globpath(root, "dev/out/*/log.txt", false, true)) do
        local mtime = vim.fn.getftime(file)
        local run = {
            path = file:sub(#root + 2),
            name = vim.fn.fnamemodify(file, ":h:t"),
            mtime = mtime,
            stale = index.hasModifiedSource or (mtime > 0 and index.latestSourceMtime > mtime),
            hasSites = false,
            rows = {},
        }
        for i, line in ipairs(read(file)) do
            local frame, kind, message = line:match("^%s*(%d+)%s+(%w+)%s+(.+)$")
            if kind == "run" then
                run.title = message
            elseif kind == "state" or kind == "input" or kind == "event" or kind == "fail" or kind == "error" then
                local actor, from, to, trace = message:match("^(%w+)#%d+ (%w+) %-> (%w+)%s*@%s*(.+)$")
                if not actor then
                    actor, from, to = message:match("^(%w+)#%d+ (%w+) %-> (%w+)$")
                end
                local sites = {}
                if trace then
                    run.hasSites = true
                    for sitePath, siteLine in trace:gmatch("([^%s<]+):(%d+)") do
                        table.insert(sites, { path = sitePath, line = tonumber(siteLine) })
                    end
                end
                local clean = trace and message:match("^(.-)%s*@%s*") or message
                local forced = sites[1] ~= nil and sites[1].path:match("^dev/") ~= nil
                table.insert(run.rows, {
                    path = run.path,
                    line = i,
                    frame = frame,
                    kind = kind,
                    message = clean,
                    rawMessage = message,
                    actor = actor,
                    from = from,
                    to = to,
                    sites = sites,
                    forced = forced,
                    doc = run.title or run.name,
                })
            end
        end
        if run.title then
            local script = "dev/scenarios/" .. run.name .. ".lua"
            if vim.fn.filereadable(root .. "/" .. script) == 1 then
                run.script = { path = script, line = 1 }
            end
            table.insert(index.runs, run)
        end
    end
    return index
end
