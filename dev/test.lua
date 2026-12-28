--- Dev-only automated unit and data/asset test runner.
--- Run via: `love . --test` (or `love . --test <suiteName>`).
--- Normal game runs never require this module.
---@class TestHarness
---@field test fun(name: string, fn: fun())
---@field eq fun(actual: any, expected: any, label?: string)
---@field ok fun(cond: any, label?: string)
---@field near fun(actual: number, expected: number, eps?: number, label?: string)
---@field fails fun(fn: fun(), pattern?: string, label?: string)
---@field defer fun(fn: fun())
---@field stub fun(owner: table, key: any, value: any)

local runner = {}
local realPrint = print

local SUITES = {
    "loaded_art",
    "herald",
    "vessel_and_registries",
    "combat",
    "height_and_map",
    "runtime_invariants",
    "hanok",
    "tagging",
    "instance_props",
    "map_transitions",
    "persistence",
    "audio",
    "input",
    "timers",
    "save_flow",
    "triggers",
    "husk_behaviors",
    "story",
    "terrain_fields",
    "world_graph",
}

local function formatVal(v)
    if type(v) == "string" then
        return string.format("%q", v)
    end
    return tostring(v)
end

---@param filter? string Optional suite name to run; runs all suites when nil or starts with "-".
---@return nil
function runner.run(filter)
    if filter and filter:sub(1, 1) == "-" then
        filter = nil
    end

    local passed = 0
    local failed = 0
    local failureMessages = {}
    ---@type fun()[]?
    local activeDefers = nil

    local function makeHarness(suiteName)
        ---@type TestHarness
        local t = {}

        function t.ok(cond, label)
            if not cond then
                error(label or "expected truthy value, got " .. formatVal(cond), 2)
            end
        end

        function t.eq(actual, expected, label)
            if actual ~= expected then
                local prefix = label and (label .. ": ") or ""
                error(prefix .. "expected " .. formatVal(expected) .. ", got " .. formatVal(actual), 2)
            end
        end

        function t.near(actual, expected, eps, label)
            local tol = eps or 1e-4
            if type(actual) ~= "number" or math.abs(actual - expected) > tol then
                local prefix = label and (label .. ": ") or ""
                error(string.format("%sexpected %.4f +/- %.4f, got %s", prefix, expected, tol, formatVal(actual)), 2)
            end
        end

        function t.fails(fn, pattern, label)
            local ok, err = pcall(fn)
            if ok then
                error((label or "expected error") .. ": call succeeded without error", 2)
            end
            if pattern and not tostring(err):match(pattern) then
                error(
                    string.format("%s: error %q did not match %q", label or "unexpected error", tostring(err), pattern),
                    2
                )
            end
        end

        function t.defer(fn)
            if not activeDefers then
                error("t.defer must be called inside t.test", 2)
            end
            activeDefers[#activeDefers + 1] = fn
        end

        function t.stub(owner, key, value)
            if not activeDefers then
                error("t.stub must be called inside t.test", 2)
            end
            local prev = owner[key]
            owner[key] = value
            t.defer(function()
                owner[key] = prev
            end)
        end

        function t.test(name, fn)
            local fullName = suiteName .. " :: " .. name
            local prevDefers = activeDefers
            local defers = {}
            activeDefers = defers
            local ok, err = xpcall(fn, debug.traceback)
            activeDefers = prevDefers

            local cleanupErrors = {}
            for i = #defers, 1, -1 do
                local cleanupOk, cleanupErr = xpcall(defers[i], debug.traceback)
                if not cleanupOk then
                    table.insert(cleanupErrors, tostring(cleanupErr))
                end
            end

            if ok and #cleanupErrors == 0 then
                passed = passed + 1
                realPrint("PASS  " .. fullName)
            else
                failed = failed + 1
                realPrint("FAIL  " .. fullName)
                if not ok then
                    realPrint("      " .. tostring(err))
                end
                for _, cleanupErr in ipairs(cleanupErrors) do
                    realPrint("      (defer) " .. cleanupErr)
                end
                table.insert(failureMessages, fullName)
            end
        end

        return t
    end

    local suitesRun = 0
    for _, suiteName in ipairs(SUITES) do
        if not filter or filter == suiteName then
            suitesRun = suitesRun + 1
            local ok, err = xpcall(function()
                local suiteFn = require("dev.tests." .. suiteName)
                assert(type(suiteFn) == "function", "test suite must return function(t): " .. suiteName)
                suiteFn(makeHarness(suiteName))
            end, debug.traceback)
            if not ok then
                failed = failed + 1
                local label = suiteName .. " :: <load>"
                realPrint("FAIL  " .. label)
                realPrint("      " .. tostring(err))
                table.insert(failureMessages, label)
            end
        end
    end

    if suitesRun == 0 then
        io.stderr:write("Unknown test suite: " .. tostring(filter) .. "\n")
        love.event.quit(1)
        return
    end

    realPrint(string.format("\ndev/test.lua: %d passed, %d failed", passed, failed))
    if #failureMessages > 0 then
        realPrint("Failed:")
        for _, name in ipairs(failureMessages) do
            realPrint("  " .. name)
        end
    end
    love.event.quit(failed == 0 and 0 or 1)
end

return runner
