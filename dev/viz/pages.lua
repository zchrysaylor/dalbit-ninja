-- Turn the index into navigable rows. Keep locations and targets out of the display text.
local function short(s)
    return (s or ""):gsub("%s+", " "):gsub("self%.npc:", ""):gsub("self%.player:", ""):gsub("self[:%.]", "")
end

local function formatGuards(guards)
    if not guards or #guards == 0 then
        return ""
    end
    local parts = {}
    for _, g in ipairs(guards) do
        local s = short(g)
        if s ~= "" then
            table.insert(parts, s)
        end
    end
    return table.concat(parts, ", ")
end

local function shortSite(site)
    return vim.fn.fnamemodify(site.path, ":t") .. ":" .. site.line
end

local function formatTrace(sites)
    if not sites or #sites == 0 then
        return ""
    end
    local parts = {}
    for i = 1, math.min(2, #sites) do
        table.insert(parts, shortSite(sites[i]))
    end
    return table.concat(parts, " < ")
end

local function sorted(t)
    local names = vim.tbl_keys(t)
    table.sort(names)
    return names
end

return function(index)
    local pages, methods, states = {}, index.methods, index.states
    local function page(id, title, caption)
        local rows = {}
        pages[id] = { title = title, caption = caption, rows = rows }
        return function(label, hint, source, target, definition, focus, extra)
            local row = {
                label = label:gsub("[\r\n]+", " "),
                hint = hint,
                source = source,
                target = target,
                definition = definition,
                focus = focus,
            }
            if extra then
                for k, v in pairs(extra) do
                    row[k] = v
                end
            end
            table.insert(rows, row)
        end
    end

    local function destination(arg)
        return arg:match("^(%w+)%.STATE_NAME$")
    end
    local function stateName(class)
        return states[class] and states[class].name or class or "?"
    end
    local function lookup(owner, name)
        local seen = {}
        while owner and name and not seen[owner] do
            seen[owner] = true
            local method = methods[owner .. ":" .. name]
            if method then
                return method
            end
            owner = index.parents[owner] and index.parents[owner].base
        end
    end
    local function helper(owner, call)
        local key = call.name:match("^self%." .. owner:lower() .. ":(%w+)$") or call.name:match("^self:(%w+)$")
        return lookup(owner, key) or methods[call.name]
    end
    local function guardMethod(owner, call)
        local guards = call.guards or (call.guard and { call.guard } or {})
        for i = #guards, 1, -1 do
            local predicate = guards[i]:match(":(%w+)%(")
            local test = lookup(owner, predicate)
            if test then
                return test
            end
        end
    end

    -- Collect concrete targets passed to :requestAction(...) per owner (e.g. melee / throw).
    local requestTargets = {}
    for _, call in ipairs(index.changes) do
        if call.name:match(":requestAction$") then
            local to = destination(call.arg)
            if to then
                local caller = call.owner:match("^(%w+):")
                if caller then
                    requestTargets[caller] = requestTargets[caller] or {}
                    if not vim.tbl_contains(requestTargets[caller], to) then
                        table.insert(requestTargets[caller], to)
                    end
                end
            end
        end
    end
    local function resolvedRequestTargets(owner)
        local list = requestTargets[owner]
        if not list or #list == 0 then
            return nil, nil
        end
        local names = {}
        for _, class in ipairs(list) do
            table.insert(names, stateName(class))
        end
        return table.concat(names, " / "), #list == 1 and list[1] or nil
    end

    -- Aggregate recorded transitions across saved runs that carry call-site traces.
    local tracedRuns, staleRuns, staleTracedRuns, legacyRuns = 0, 0, 0, 0
    local siteCounts = {}
    local forcedByActor = {}
    for _, run in ipairs(index.runs) do
        if run.stale then
            staleRuns = staleRuns + 1
        end
        if run.hasSites then
            tracedRuns = tracedRuns + 1
            if run.stale then
                staleTracedRuns = staleTracedRuns + 1
            end
            for _, row in ipairs(run.rows) do
                if row.kind == "state" and row.frame ~= "0" and row.from ~= "none" and #row.sites > 0 then
                    if row.forced then
                        local actor = row.actor or ""
                        forcedByActor[actor] = forcedByActor[actor] or {}
                        local key = row.from .. " -> " .. row.to
                        local entry = forcedByActor[actor][key]
                        if not entry then
                            entry = {
                                from = row.from,
                                to = row.to,
                                count = 0,
                                sites = {},
                                sample = row,
                                runName = run.name,
                                firstSite = row.sites[1],
                            }
                            forcedByActor[actor][key] = entry
                        end
                        entry.count = entry.count + 1
                        local label = shortSite(row.sites[1])
                        if not vim.tbl_contains(entry.sites, label) then
                            table.insert(entry.sites, label)
                        end
                    else
                        local counted = {}
                        for _, site in ipairs(row.sites) do
                            local key = site.path .. ":" .. site.line
                            if not counted[key] then
                                counted[key] = true
                                siteCounts[key] = (siteCounts[key] or 0) + 1
                            end
                        end
                    end
                end
            end
        else
            legacyRuns = legacyRuns + 1
        end
    end

    local function countBadge(call)
        if tracedRuns == 0 or not call or not call.path then
            return nil
        end
        local n = siteCounts[call.path .. ":" .. call.line] or 0
        if n > 0 then
            return { badge = "×" .. n, badgeHl = "Number" }
        end
        return { badge = "never seen", badgeHl = "DiagnosticWarn" }
    end

    local function transitions(owner, fn)
        local targets, target = {}, nil
        local hasDynamicRequest = false
        for _, call in ipairs(fn and fn.calls or {}) do
            if call.name == "self:changeState" then
                local to = destination(call.arg)
                if to then
                    target = to
                    if not vim.tbl_contains(targets, stateName(to)) then
                        table.insert(targets, stateName(to))
                    end
                else
                    hasDynamicRequest = true
                end
            elseif call.name:match(":requestAction$") then
                local to = destination(call.arg)
                if to then
                    target = to
                    if not vim.tbl_contains(targets, stateName(to)) then
                        table.insert(targets, stateName(to))
                    end
                else
                    hasDynamicRequest = true
                end
            end
        end
        if #targets > 0 then
            return table.concat(targets, " / "), #targets == 1 and target or nil
        end
        if hasDynamicRequest then
            local resolved, only = resolvedRequestTargets(owner)
            if resolved then
                return resolved, only
            end
            return "?", nil
        end
        return nil, nil
    end

    -- Describe a state-changing call as (arrowLabel, condText, targetPage, definition).
    local function action(owner, call)
        local def = helper(owner, call)
        local cond = formatGuards(call.guards)
        if call.name:match(":changeState$") then
            local to = destination(call.arg)
            local targetText = to and stateName(to) or nil
            if not targetText and call.owner == owner .. ":requestAction" then
                targetText, to = resolvedRequestTargets(owner)
            end
            local test = guardMethod(owner, call)
            return "→ " .. (targetText or "?"), cond, to, test or states[to]
        end
        if call.name:match(":requestAction$") then
            local to = destination(call.arg)
            local targetText = to and stateName(to) or nil
            if not targetText then
                targetText, to = resolvedRequestTargets(owner)
            end
            return "⇢ " .. (targetText or "?"), cond, to, def
        end
        local targets, only = transitions(owner, def)
        if targets then
            return "⇢ " .. targets .. "  (" .. short(call.name) .. ")", cond, only, def
        end
    end

    local home = page("home", "Dalbit Ninja", "Source index   /   saved scenarios")
    if #index.errors > 0 then
        home("Incomplete parse", table.concat(index.errors, ", "))
    end
    home("Behavior")

    local function statePage(owner, class)
        local title = owner .. "  ›  " .. stateName(class)
        local caption = "Calls in source order   /   gd inspects a helper or condition"
        if tracedRuns > 0 and staleTracedRuns > 0 then
            caption = caption .. "   /   stale logs"
        end
        local add = page(class, title, caption)
        local outline = {}
        for _, fn in ipairs(index.functions) do
            local phase = fn.name:match("^" .. class .. ":(%w+)$")
            if phase then
                add(phase, fn.name, fn)
                for _, call in ipairs(fn.calls) do
                    local label, cond, to, def = action(owner, call)
                    if label then
                        table.insert(outline, {
                            label = label,
                            cond = cond,
                            phase = phase,
                            call = call,
                            to = to,
                            def = def,
                        })
                    end
                    if label or call.name:match("^self[:%.]") or call.name:match("^%u") then
                        local localName = call.name:match("^self:(%w+)$")
                        local localDef = localName and methods[class .. ":" .. localName]
                        def = def or localDef or helper(owner, call)
                        local event
                        for _, site in ipairs(def and def.calls or {}) do
                            if site.name == "Herald.decree" and index.events[site.arg] then
                                event = site
                                break
                            end
                        end
                        local hint = event and event.arg or (label and cond or formatGuards(call.guards))
                        add(
                            "  " .. (label or short(call.name) .. "()"),
                            hint,
                            call,
                            to or (event and "herald"),
                            def,
                            event,
                            label and countBadge(call) or nil
                        )
                    end
                end
            end
        end

        local gameplay, forced = {}, {}
        for _, run in ipairs(index.runs) do
            for _, row in ipairs(run.rows) do
                if row.actor == owner:lower() and row.from == stateName(class) and row.frame ~= "0" then
                    table.insert(row.forced and forced or gameplay, { run = run, row = row })
                end
            end
        end
        if #gameplay > 0 then
            add("Recorded gameplay requests", "Enter opens run   /   gd jumps to call site")
            for _, item in ipairs(gameplay) do
                local run, row = item.run, item.row
                local trace = formatTrace(row.sites)
                local hint = trace ~= "" and (row.message .. "  ·  " .. trace) or row.message
                add(
                    "  " .. run.name .. "  ·  f" .. row.frame,
                    hint,
                    row,
                    "run/" .. run.name,
                    row.sites[1] or run.script,
                    row
                )
            end
        end
        if #forced > 0 then
            add("Scenario-forced requests", "called directly from dev/")
            for _, item in ipairs(forced) do
                local run, row = item.run, item.row
                local trace = formatTrace(row.sites)
                local hint = trace ~= "" and (row.message .. "  ·  " .. trace) or row.message
                add(
                    "  " .. run.name .. "  ·  f" .. row.frame,
                    hint,
                    row,
                    "run/" .. run.name,
                    row.sites[1] or run.script,
                    row
                )
            end
        end
        return outline
    end

    local byActor = {}
    local owners = sorted(index.registrations)
    -- Keep multi-state machines first.
    table.sort(owners, function(a, b)
        local x, y = #index.registrations[a], #index.registrations[b]
        return x > y or (x == y and a < b)
    end)
    for _, owner in ipairs(owners) do
        local keys = index.registrations[owner]
        local register = methods[owner .. ":createStateMachine"]
        if register then
            home(owner, #keys .. (#keys == 1 and " state" or " states") .. "  ·  " .. register.path, register, owner)
            local caption = "→ direct   ⇢ helper or request   /   full guards"
            if tracedRuns > 0 then
                local notes = {}
                if staleTracedRuns > 0 then
                    table.insert(notes, staleTracedRuns .. " stale")
                end
                if legacyRuns > 0 then
                    table.insert(notes, legacyRuns .. " untraced skipped")
                end
                local suffix = #notes > 0 and (" (" .. table.concat(notes, ", ") .. ")") or ""
                caption = caption .. "   /   counts from " .. tracedRuns .. " runs" .. suffix
            else
                caption = caption .. "   /   run ./dev/playtest for call-site counts"
            end
            local add = page(owner, owner, caption)
            for _, class in ipairs(keys) do
                byActor[owner:lower() .. "/" .. stateName(class)] = class
                local start = index.initial[owner] == class and "  ·  start" or ""
                add(stateName(class) .. start, class, states[class] or register, class)
                for _, item in ipairs(statePage(owner, class)) do
                    local hint = item.cond ~= "" and (item.phase .. "  ·  " .. item.cond) or item.phase
                    add("  " .. item.label, hint, item.call, item.to, item.def, nil, countBadge(item.call))
                end
            end

            -- Distinguish owner-internal helpers (called by states or other owner methods)
            -- from external entry points / interrupts that can fire from any state.
            local calledInternally = {}
            for _, fn in ipairs(index.functions) do
                local fnOwner = fn.name:match("^(%w+):")
                if fnOwner == owner or vim.tbl_contains(keys, fnOwner) then
                    for _, call in ipairs(fn.calls) do
                        local def = helper(owner, call)
                        if def and def.name ~= fn.name then
                            calledInternally[def.name] = true
                        end
                    end
                end
            end

            local interrupts, helpers = {}, {}
            for _, call in ipairs(index.changes) do
                local caller = call.owner:match("^(%w+):")
                if
                    caller == owner
                    or (vim.tbl_contains(keys, destination(call.arg)) and not vim.tbl_contains(keys, caller))
                then
                    table.insert(calledInternally[call.owner] and helpers or interrupts, call)
                end
            end

            if #interrupts > 0 then
                add("From any state", "interrupts and external triggers")
                for _, call in ipairs(interrupts) do
                    local label, cond, to, def = action(owner, call)
                    local hint = cond
                    if call.name:match(":requestAction$") then
                        hint = hint ~= "" and (hint .. "  (buffers unless canAct())") or "buffers unless canAct()"
                    end
                    add(
                        "  any state " .. label .. "  (" .. call.owner .. ")",
                        hint,
                        call,
                        to,
                        def,
                        nil,
                        countBadge(call)
                    )
                end
            end

            if #helpers > 0 then
                add("Helpers", "called from states or triggers above")
                for _, call in ipairs(helpers) do
                    local label, cond, to, def = action(owner, call)
                    add("  " .. label .. "  (" .. call.owner .. ")", cond, call, to, def, nil, countBadge(call))
                end
            end

            local forced = forcedByActor[owner:lower()]
            if forced then
                local forcedKeys = sorted(forced)
                if #forcedKeys > 0 then
                    add("Scenario-forced", "dev/ calls excluded from gameplay counts")
                    for _, key in ipairs(forcedKeys) do
                        local entry = forced[key]
                        add(
                            "  " .. entry.from .. " → " .. entry.to,
                            table.concat(entry.sites, ", "),
                            entry.sample,
                            "run/" .. entry.runName,
                            entry.firstSite,
                            entry.sample,
                            { badge = "×" .. entry.count, badgeHl = "Special" }
                        )
                    end
                end
            end
        end
    end

    -- A subclass such as Projectile can use its parent's machine unchanged.
    local function machineOwner(class)
        local setup = lookup(class, "createStateMachine")
        local owner = setup and setup.name:match("^(%w+):")
        return index.registrations[owner] and owner or nil
    end
    for class in pairs(index.parents) do
        local owner = machineOwner(class)
        if owner and owner ~= class then
            for _, state in ipairs(index.registrations[owner]) do
                byActor[class:lower() .. "/" .. stateName(state)] = state
            end
        end
    end

    home("Across the game")
    home("Frame", "Realm:update  ·  control flow in source order", methods["Realm:update"], "frame")
    local frame = page("frame", "Realm:update", "Control flow in source order   /   early returns and loops shown")
    local steps = (methods["Realm:update"] or {}).steps or {}
    for _, step in ipairs(steps) do
        local indent = string.rep("  ", step.depth or 0)
        if step.kind == "early_if" then
            frame(
                indent .. "if " .. short(step.condition),
                "early return · freezes rest of frame",
                step,
                nil,
                nil,
                nil,
                { hl = "Keyword" }
            )
        elseif step.kind == "return" then
            frame(
                indent .. "return",
                "skips entities, physics, combat & warps",
                step,
                nil,
                nil,
                nil,
                { hl = "Keyword" }
            )
        elseif step.kind == "after_return" then
            frame("Normal frame", "when " .. short(step.condition))
        elseif step.kind == "loop" then
            frame(indent .. short(step.label), "loop", step, nil, nil, nil, { hl = "Keyword" })
        elseif step.kind == "call" then
            local label = step.name:gsub("^self%.", ""):gsub("^self:", "Realm:")
            local receiver, method = label:match("^(%w+):(%w+)$")
            local class = receiver and receiver:gsub("^%l", string.upper)
            local to = method == "update" and machineOwner(class) or nil
            local def = lookup(class, method) or methods[step.name] or methods[step.name:gsub("^%u", string.lower)]
            local guard = formatGuards(step.guards)
            frame(indent .. label .. "()", guard ~= "" and ("if " .. guard) or "", step, to, def)
        end
    end

    home("Game stack", "push, pop and clear sites", methods["StateStack:update"], "stack")
    local stack = page("stack", "Game stack", "Top state receives input and updates   /   all draw bottom to top")
    for _, call in ipairs(index.stack) do
        local class = call.arg:match("^(%w+)%.new")
        stack(call.owner, call.name:match(":(%w+)") .. "  " .. (class or ""), call, nil, states[class])
    end

    home("Herald", "publishers and listeners", methods["herald.decree"], "herald")
    local events = page("herald", "Herald", "References to Events.*   /   subscriptions depend on object lifetime")
    local eventAnchor = {}
    for _, key in ipairs(sorted(index.events)) do
        events(key:sub(8))
        for _, role in ipairs({ "emit", "listen" }) do
            for _, call in ipairs(index.events[key]) do
                if (call.name == "Herald.decree") == (role == "emit") then
                    eventAnchor[key] = eventAnchor[key] or call
                    events("  " .. role, call.owner, call)
                end
            end
        end
    end

    home("Vessel family", "inheritance and construction", methods["Vessel.new"], "family")
    local family = page("family", "Vessels", "Inheritance   /   p for parent   gd for update   Enter for behavior")
    local function children(base, indent)
        for _, child in ipairs(sorted(index.parents)) do
            local loc = index.parents[child]
            if loc.base == base then
                family(indent .. child, loc.path, loc, machineOwner(child), lookup(child, "update"))
                children(child, indent .. "  ")
            end
        end
    end
    family("Vessel", "abstract base", methods["Vessel.new"])
    children("Vessel", "  ")
    family("Construction", "Vessel.new")
    for _, call in ipairs((methods["Vessel.new"] or {}).calls or {}) do
        if call.name:match("^self:") then
            family("  " .. call.name .. "(" .. call.arg .. ")", "", call)
        end
    end

    local inputHandlers = {}
    for class, state in pairs(states) do
        if state.path:match("^src/state/game/") then
            inputHandlers[state.name] = methods[class .. ":handleInput"]
        end
    end

    local runsHint
    if #index.runs == 0 then
        runsHint = "No logs yet  ·  try ./dev/playtest"
    else
        local notes = {}
        if staleRuns > 0 then
            table.insert(notes, staleRuns .. " stale (source newer)")
        end
        if legacyRuns > 0 then
            table.insert(notes, legacyRuns .. " without call sites")
        end
        runsHint = #notes > 0 and ("dev/out  ·  " .. table.concat(notes, "  ·  ")) or "dev/out  ·  all up to date"
    end
    home("Saved runs", runsHint)
    for _, run in ipairs(index.runs) do
        local id = "run/" .. run.name
        local extra
        if run.stale then
            extra = { badge = "stale", badgeHl = "DiagnosticWarn" }
        elseif not run.hasSites then
            extra = { badge = "no sites", badgeHl = "DiagnosticWarn" }
        end
        home(run.name, run.title:gsub("^%S+%s+", ""), { path = run.path, line = 1 }, id, run.script, nil, extra)
        local runCaption = "After frame 0   /   Enter for state or event   gd for call site or handler"
        if run.stale then
            runCaption = "STALE LOG (source files newer)   /   " .. runCaption
        elseif not run.hasSites then
            runCaption = "NO CALL SITES (re-run scenario)   /   " .. runCaption
        end
        local add = page(id, run.title, runCaption)
        for _, row in ipairs(run.rows) do
            if row.frame ~= "0" or row.kind == "fail" or row.kind == "error" then
                local target = row.actor and byActor[row.actor .. "/" .. row.to]
                local name = row.message:match("^%S+")
                local def, focus = states[target], nil
                local hint = row.kind
                if row.kind == "state" and #row.sites > 0 then
                    def = row.sites[1]
                    hint = (row.forced and "scenario" or "state") .. "  ·  " .. formatTrace(row.sites)
                elseif row.kind == "input" then
                    def = inputHandlers[name]
                elseif row.kind == "event" then
                    def = index.eventNames[name]
                    if def and eventAnchor[def.name] then
                        target, focus = "herald", eventAnchor[def.name]
                    end
                end
                local message = row.message:match("^[^{]+") or row.message
                add(("f%-4s  %s"):format(row.frame, message), hint, row, target, def, focus)
            end
        end
    end
    return pages
end
