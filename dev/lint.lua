--- Repository-specific static linter enforcing structural, architectural, and LuaLS invariants.
--- Run via: `lua dev/lint.lua`

local errors = {}

local function fail(file, line, msg)
    if line then
        table.insert(errors, string.format("%s:%d: %s", file, line, msg))
    else
        table.insert(errors, string.format("%s: %s", file, msg))
    end
end

local function readFile(path)
    local f, err = io.open(path, "r")
    if not f then
        return nil, err
    end
    local content = f:read("*a")
    f:close()
    return content
end

local function splitLines(content)
    local lines = {}
    for line in (content .. "\n"):gmatch("([^\n]*)\n") do
        table.insert(lines, line)
    end
    return lines
end

local function listLuaFiles(cmd)
    local p = io.popen(cmd)
    assert(p, "Failed to run: " .. cmd)
    local files = {}
    for line in p:lines() do
        if line ~= "" then
            table.insert(files, line)
        end
    end
    p:close()
    table.sort(files)
    return files
end

local function stripComment(line)
    -- Remove Lua line comments outside simple double-quoted strings.
    local inStr = false
    local esc = false
    for i = 1, #line do
        local c = line:sub(i, i)
        if inStr then
            if esc then
                esc = false
            elseif c == "\\" then
                esc = true
            elseif c == "\"" then
                inStr = false
            end
        else
            if c == "\"" then
                inStr = true
            elseif c == "-" and line:sub(i, i + 1) == "--" then
                return line:sub(1, i - 1)
            end
        end
    end
    return line
end

---Nothing ticks Flux's default group, so tweens must pick a clock.
local function checkDefaultFlux(path, lineNum, code)
    local method = code:match("%f[%w_]Flux[%.:](%w+)%s*%(")
    if method == "to" or method == "update" or method == "remove" then
        fail(
            path,
            lineNum,
            "Use GWorldFlux (gameplay) or GUiFlux (menus, transitions) instead of Flux." .. method .. "()"
        )
    end
end

---Runtime Husks must register via Realm:addHusk() so support, platforms, and NavGraph stay in sync.
local function checkDirectHuskInsert(path, lineNum, code)
    if path == "src/realm/Realm.lua" or path == "dev/lint.lua" then
        return
    end
    local target = code:match("table%.insert%s*%(%s*([^,]+)%s*,")
    if target and target:match("%.husks%s*$") and not target:match("%.spawns%.husks%s*$") then
        fail(path, lineNum, "Register runtime Husks via realm:addHusk() instead of table.insert(realm.husks, ...)")
    end
end

-- 1. Collect target Lua files
local srcFiles = listLuaFiles("find src -type f -name '*.lua'")
local devFiles = listLuaFiles("find dev -type f -name '*.lua' -not -path 'dev/scenarios/scratch/*'")
local allFiles = { "main.lua", "conf.lua" }
for _, f in ipairs(srcFiles) do
    table.insert(allFiles, f)
end
for _, f in ipairs(devFiles) do
    table.insert(allFiles, f)
end

-- A case-insensitive checkout can hide broken imports in a .love archive.
local modules, filesOnDisk = {}, {}
for _, path in ipairs(srcFiles) do
    filesOnDisk[path] = true
end
for _, path in ipairs(listLuaFiles("git ls-files --cached --others --exclude-standard -- src")) do
    modules[path] = true
end

-- 2. Syntax check via luac -p
for _, path in ipairs(allFiles) do
    local ok = os.execute(string.format("luac -p \"%s\" >/dev/null 2>&1", path))
    if ok ~= 0 and ok ~= true then
        fail(path, nil, "luac -p syntax check failed")
    end
end

-- 3. Parse global requires in src/deps.lua so src/ files do not re-require globals
local depsContent = assert(readFile("src/deps.lua"))
local depsGlobals = {} -- modulePath -> globalName
for line in depsContent:gmatch("[^\n]+") do
    local globalName, modPath = line:match("^([%w_]+)%s*=%s*require%(\"([^\"]+)\"%)")
    if globalName and modPath then
        depsGlobals[modPath] = globalName
    end
end

-- 3b. Parse canonical Box2D collider tags from src/engine/physicsIgnore.lua
local physicsIgnoreContent = assert(readFile("src/engine/physicsIgnore.lua"))
local colliderTags = {} -- tag -> true
local colliderTagCount = 0
local colliderTagsBlock = physicsIgnoreContent:match("physicsIgnore%.COLLIDER_TAGS%s*=%s*(%b{})")
assert(colliderTagsBlock, "Failed to parse physicsIgnore.COLLIDER_TAGS from src/engine/physicsIgnore.lua")
for tagName in colliderTagsBlock:gmatch("([%w_]+)%s*=%s*true") do
    colliderTags[tagName] = true
    colliderTagCount = colliderTagCount + 1
end
assert(colliderTagCount > 0, "physicsIgnore.COLLIDER_TAGS must not be empty")

local COLLIDER_TAG_METHODS = {
    addTags = true,
    removeTags = true,
    hasColliderTag = true,
    isTouching = true,
    getCollisions = true,
    getBlockingCollisions = true,
    addIgnoreRule = true,
    removeIgnoreRule = true,
}

local METADATA_REGISTRY_METHODS = {
    getByTag = true,
    getByTags = true,
    getByAnyTag = true,
}

---Count occurrences of `openCh` minus `closeCh` outside double-quoted strings.
local function braceDelta(code, openCh, closeCh)
    local delta = 0
    local inStr, esc = false, false
    for idx = 1, #code do
        local c = code:sub(idx, idx)
        if inStr then
            if esc then
                esc = false
            elseif c == "\\" then
                esc = true
            elseif c == "\"" then
                inStr = false
            end
        else
            if c == "\"" then
                inStr = true
            elseif c == openCh then
                delta = delta + 1
            elseif c == closeCh then
                delta = delta - 1
            end
        end
    end
    return delta
end

---Enforce separation between Box2D collider tags and metadata/catalog tags across `lines`.
local function checkTagSeparation(path, lines)
    if path == "src/engine/physicsIgnore.lua" then
        return
    end
    local isPhysicsModule = path == "src/engine/physics.lua"
    local colliderCallDepth = 0
    local activeListKind = nil -- "metadata" | "collider" | nil
    local activeListDepth = 0

    local function checkListStrings(snippet, kind, lineNum)
        for str in snippet:gmatch("\"([^\"]+)\"") do
            if kind == "metadata" and colliderTags[str] then
                fail(
                    path,
                    lineNum,
                    string.format("Collider tag '%s' cannot be used in metadata tags; use colliderTags instead", str)
                )
            elseif kind == "collider" and not colliderTags[str] then
                fail(
                    path,
                    lineNum,
                    string.format(
                        "Unknown collider tag '%s'; add it to physicsIgnore.COLLIDER_TAGS or use metadata tags",
                        str
                    )
                )
            end
        end
    end

    for i, rawLine in ipairs(lines) do
        local code = stripComment(rawLine)

        -- Track whether we are inside a `physics:collider(...)` call so its `tags = { ... }` is treated as collider tags.
        local startedColliderCall = false
        if colliderCallDepth == 0 then
            local colliderArgs = code:match(":collider%s*(%(.+)$")
            if colliderArgs then
                colliderCallDepth = braceDelta(colliderArgs, "(", ")")
                startedColliderCall = true
            end
        end

        -- Track multi-line `tags = { ... }`, `defaultTags = { ... }`, and `colliderTags = { ... }` table literals.
        if activeListKind then
            checkListStrings(code, activeListKind, i)
            activeListDepth = activeListDepth + braceDelta(code, "{", "}")
            if activeListDepth <= 0 then
                activeListKind = nil
                activeListDepth = 0
            end
        else
            local function checkFieldList(pattern, kind)
                local matchedAny = false
                for tbl in code:gmatch(pattern .. "%s*=%s*(%b{})") do
                    checkListStrings(tbl, kind, i)
                    matchedAny = true
                end
                if not matchedAny then
                    local openTail = code:match(pattern .. "%s*=%s*({.*)$")
                    if openTail then
                        checkListStrings(openTail, kind, i)
                        local depth = braceDelta(openTail, "{", "}")
                        if depth > 0 then
                            activeListKind = kind
                            activeListDepth = depth
                        end
                    end
                end
            end

            checkFieldList("%f[%w_]colliderTags", "collider")
            if not isPhysicsModule then
                local tagsKind = (startedColliderCall or colliderCallDepth > 0) and "collider" or "metadata"
                checkFieldList("%f[%w_]defaultTags", "metadata")
                checkFieldList("%f[%w_]tags", tagsKind)
            end
        end

        -- Method calls: collider tag methods, registry metadata queries, and receiver-qualified `:hasTag(...)`
        for receiver, method, args in code:gmatch("([%w_%.]+):([%w_]+)%s*(%b())") do
            if COLLIDER_TAG_METHODS[method] then
                checkListStrings(args, "collider", i)
            elseif METADATA_REGISTRY_METHODS[method] then
                checkListStrings(args, "metadata", i)
            elseif method == "hasTag" then
                local tailName = receiver:match("([%w_]+)$") or ""
                if tailName:match("Registry$") then
                    local secondArg = args:match(",%s*\"([^\"]+)\"")
                    if secondArg and colliderTags[secondArg] then
                        fail(
                            path,
                            i,
                            string.format(
                                "Collider tag '%s' cannot be queried on %s:hasTag(); use hasColliderTag() on a spawned Vessel",
                                secondArg,
                                tailName
                            )
                        )
                    end
                elseif tailName == "col" or tailName:lower():match("collider$") then
                    checkListStrings(args, "collider", i)
                end
            end
        end

        if not startedColliderCall and colliderCallDepth > 0 then
            colliderCallDepth = math.max(0, colliderCallDepth + braceDelta(code, "(", ")"))
        end
    end
end

-- Parent classes explicitly allowed to be locally required for subclass metatables
local PARENT_REQUIRE_ALLOWLIST = {
    ["src.state.BaseState"] = true,
    ["src.vessel.Vessel"] = true,
    ["src.vessel.soul.Soul"] = true,
    ["src.vessel.husk.Husk"] = true,
}

-- LÖVE APIs that only their owning engine modules may use, matched as plain text.
local INPUT_OWNER = { ["src/engine/input.lua"] = true }
local AUDIO_OWNER = { ["src/engine/audio.lua"] = true }
local SETTINGS_OWNER = { ["src/engine/settings.lua"] = true }
local OWNED_LOVE_APIS = {
    {
        name = "love.mouse.getPosition",
        owners = { ["src/engine/input.lua"] = true, ["src/engine/lens.lua"] = true },
        instead = "Input.getMousePosition() or Lens.getMouseWorldPosition()",
    },
    { name = "love.keyboard.isDown", owners = INPUT_OWNER, instead = "Input.isActionDown()" },
    { name = "love.mouse.isDown", owners = INPUT_OWNER, instead = "Input.isActionDown()" },
    { name = "love.joystick.", owners = INPUT_OWNER, instead = "Input" },
    { name = "love.audio.", owners = AUDIO_OWNER, instead = "Audio" },
    { name = "love.window.setMode", owners = SETTINGS_OWNER, instead = "Settings" },
    { name = "love.window.updateMode", owners = SETTINGS_OWNER, instead = "Settings" },
    { name = "love.window.setFullscreen", owners = SETTINGS_OWNER, instead = "Settings.setFullscreen()" },
    { name = "love.window.setVSync", owners = SETTINGS_OWNER, instead = "Settings.setVsync()" },
}

-- 4. Per-file rules on src/
local classParents = {} -- className -> parentName
local classFields = {} -- className -> { [fieldName] = { type = ..., file = ..., line = ... } }

for _, path in ipairs(srcFiles) do
    local content = assert(readFile(path))
    local lines = splitLines(content)
    local basename = path:match("([^/]+)$")

    -- 4a. Directory & naming conventions
    if path:match("^src/engine/") then
        if not basename:match("^[a-z][%w]*%.lua$") then
            fail(path, nil, "src/engine/ modules must use camelCase filenames")
        end
    end

    if path:match("^src/state/.*State%.lua$") then
        if path ~= "src/state/BaseState.lua" and not path:match("^src/state/game/[^/]+State%.lua$") then
            fail(path, nil, "Entity states must live next to their owning class (<kind>/states/), not under src/state/")
        end
    end

    if path:match("/states/[^/]+%.lua$") or path:match("^src/state/game/[^/]+%.lua$") then
        if not basename:match("^[A-Z][%w]*State%.lua$") then
            fail(path, nil, "State modules must be named PascalCaseState.lua")
        end
    end

    local isConcreteState = basename:match("State%.lua$") and path ~= "src/state/BaseState.lua"
    local hasStateNameConst = false
    local hasSelfStateName = false
    local seenFunction = false
    local returnedModule = content:match("\nreturn%s+([%w_]+)%s*$")

    -- Track LuaLS class definitions for cross-file inheritance audit
    local currentClass = nil

    for i, rawLine in ipairs(lines) do
        local code = stripComment(rawLine)

        for name in code:gmatch("require%(\"(src%.[^\"]+)\"%)") do
            local modulePath = name:gsub("%.", "/") .. ".lua"
            if not modules[modulePath] or not filesOnDisk[modulePath] then
                fail(path, i, "Missing module or incorrect filename case: " .. modulePath)
            end
            if (path:match("^src/tilemap/") or path:match("^src/engine/")) and name:match("^src%.game%.") then
                fail(path, i, "Generic engine/tilemap modules must not depend on game-specific module: " .. name)
            end
        end

        -- 4a2. Keep require() calls at the top of modules (before any function definition)
        if path ~= "src/deps.lua" and seenFunction and code:match("%f[%w_]require%s*%(") then
            fail(path, i, "Move require() calls to the top of the file (before function definitions)")
        end

        -- 4a3. Metatable class modules must use PascalCase filenames (outside camelCase src/engine/)
        if
            not path:match("^src/engine/")
            and code:match("^%s*([%w_]+)%.__index%s*=%s*([%w_]+)")
            and not basename:match("^[A-Z][%w]*%.lua$")
        then
            fail(path, i, "Metatable class modules must use PascalCase filenames")
        end

        -- 4a4. Avoid packing 3+ dotted-field assignments onto a single line
        if not code:match("^%s*local%s+") and not code:match("^%s*if%s+") and not code:match("^%s*elseif%s+") then
            local lhs = code:match("^%s*([^=]-)%s*=[^=]")
            if lhs and lhs:find("%.") then
                local fieldCount = 0
                local allDotted = true
                for part in (lhs .. ","):gmatch("([^,]+),") do
                    local trimmed = part:match("^%s*(.-)%s*$")
                    if trimmed:match("^[%w_]+%.[%w_%.]+$") then
                        fieldCount = fieldCount + 1
                    else
                        allDotted = false
                    end
                end
                if allDotted and fieldCount >= 3 then
                    fail(path, i, "Split packed multi-field assignments (3+ fields) onto separate lines")
                end
            end
        end

        -- 4a5. Public module functions must have a LuaDoc (`---`) comment immediately above
        if returnedModule then
            local fnOwner = code:match("^function%s+([%w_]+)[:%.][%w_]+%s*%(")
            if fnOwner == returnedModule then
                local prev = i > 1 and lines[i - 1] or ""
                if not prev:match("^%s*%-%-%-") then
                    fail(path, i, "Public module function must have a LuaDoc (`---`) header above it")
                end
            end
        end

        if code:match("^%s*local%s+function%s+") or code:match("^%s*function%s+") then
            seenFunction = true
        end

        -- 4b. No pcall/xpcall in game runtime code
        if code:match("%f[%w_]x?pcall%s*%(") then
            fail(path, i, "Avoid pcall/xpcall in src/ runtime code")
        end

        -- 4c. world:setCallbacks owned exclusively by src/engine/physics.lua
        if path ~= "src/engine/physics.lua" and code:match(":setCallbacks%s*%(") then
            fail(path, i, "Only src/engine/physics.lua may call world:setCallbacks")
        end

        -- 4d. LÖVE APIs wrapped by one engine module
        for _, api in ipairs(OWNED_LOVE_APIS) do
            if not api.owners[path] and code:find(api.name, 1, true) then
                fail(path, i, string.format("Use %s instead of calling %s directly", api.instead, api.name))
            end
        end

        -- 4e. Single HUMP camera owned by lens.lua
        if path ~= "src/engine/lens.lua" and code:match("require%(\"lib%.hump%.camera\"%)") then
            fail(path, i, "Only src/engine/lens.lua may instantiate HUMP camera")
        end

        -- 4e1a. Sort keys owned exclusively by DepthSorter.lua and occlusion.lua.
        -- Line-based check: catches direct/multi-LHS/table-constructor writes (not bracket indexing or `rawset`).
        if path ~= "src/tilemap/render/DepthSorter.lua" and path ~= "src/tilemap/render/occlusion.lua" then
            local assignLhs = not code:match("^%s*local%s+") and code:match("^%s*([%w_%.%[%]\"',%s]-)%s*=%f[^=]")
            local assignsSortKey = assignLhs
                and (assignLhs:match("%.effectiveSortY%f[^%w_]") or assignLhs:match("%.depthSortY%f[^%w_]"))
            local setsTableKey = code:match("^%s*effectiveSortY%s*=%f[^=]")
                or code:match("^%s*depthSortY%s*=%f[^=]")
                or code:match("[{,]%s*effectiveSortY%s*=%f[^=]")
                or code:match("[{,]%s*depthSortY%s*=%f[^=]")
            if assignsSortKey or setsTableKey then
                fail(path, i, "Only DepthSorter.lua and occlusion.lua may assign effectiveSortY/depthSortY")
            end
        end

        -- 4e1b. World props must go through huskFactory.define() rather than Husk.new() directly.
        -- Line-based check on src/ only (does not catch `Vessel.new(def, Husk)` or aliased `Husk`).
        if
            path ~= "src/vessel/husk/huskFactory.lua"
            and path ~= "src/vessel/husk/Husk.lua"
            and code:match("%f[%w_]Husk%.new%s*%(")
        then
            fail(path, i, "Define props via huskFactory.define() instead of calling Husk.new() directly")
        end

        -- 4e1c. Tweens must not use Flux's default group
        checkDefaultFlux(path, i, code)

        -- 4e1d. Runtime Husks must register via Realm:addHusk()
        checkDirectHuskInsert(path, i, code)

        -- 4e2. UI modules must use GTheme.colors rather than hardcoded non-white RGB tuples (and must not alias love.graphics)
        if path:match("^src/ui/") then
            if code:match("=%s*love%.graphics%s*$") then
                fail(path, i, "Do not alias `love.graphics` in src/ui/ (keeps Apollo color checks reliable)")
            end
            local colorArgs = code:match("love%.graphics%.setColor%s*%(([^%)]+)%)")
            if colorArgs then
                local r, g, b = colorArgs:match("^%s*([%d%.]+)%s*,%s*([%d%.]+)%s*,%s*([%d%.]+)")
                if r and not (tonumber(r) == 1 and tonumber(g) == 1 and tonumber(b) == 1) then
                    fail(
                        path,
                        i,
                        "UI modules must use GTheme.colors (Apollo palette) instead of hardcoded RGB in setColor()"
                    )
                end
            end
        end

        -- 4f. No re-requiring globals already loaded in src/deps.lua
        if path ~= "src/deps.lua" then
            for modPath in code:gmatch("require%(\"([^\"]+)\"%)") do
                if depsGlobals[modPath] and not PARENT_REQUIRE_ALLOWLIST[modPath] then
                    fail(
                        path,
                        i,
                        string.format(
                            "Do not re-require \"%s\"; use global `%s` from src/deps.lua",
                            modPath,
                            depsGlobals[modPath]
                        )
                    )
                end
            end
        end

        -- 4g. Concrete state invariants
        if isConcreteState then
            if code:match("%.STATE_NAME%s*=") then
                hasStateNameConst = true
            end
            if code:match("self%.stateName%s*=") then
                hasSelfStateName = true
            end
        end

        -- 4h. LuaLS annotations: ban single-primitive aliases
        local aliasName, aliasTarget = rawLine:match("^%-%-%-@alias%s+([%w_]+)%s+(.+)$")
        if aliasName and aliasTarget then
            local cleanTarget = aliasTarget:match("^%s*(.-)%s*$")
            if
                cleanTarget == "string"
                or cleanTarget == "number"
                or cleanTarget == "integer"
                or cleanTarget == "boolean"
            then
                fail(
                    path,
                    i,
                    string.format(
                        "Avoid single-primitive LuaLS alias `%s` -> `%s`; use the primitive directly",
                        aliasName,
                        cleanTarget
                    )
                )
            end
        end

        -- 4i. Collect ---@class and ---@field for inherited-field duplication check
        local clsName, parentName = rawLine:match("^%-%-%-@class%s+([%w_]+)%s*:%s*([%w_]+)")
        if clsName then
            currentClass = clsName
            classParents[clsName] = parentName
            classFields[clsName] = classFields[clsName] or {}
        else
            local plainCls = rawLine:match("^%-%-%-@class%s+([%w_]+)")
            if plainCls then
                currentClass = plainCls
                classFields[plainCls] = classFields[plainCls] or {}
            elseif currentClass then
                local fieldName, fieldType = rawLine:match("^%-%-%-@field%s+([%w_]+)%??%s+([^%s]+)")
                if fieldName and fieldType then
                    classFields[currentClass][fieldName] = {
                        type = fieldType,
                        file = path,
                        line = i,
                    }
                elseif not rawLine:match("^%-%-%-") then
                    currentClass = nil
                end
            end
        end
    end

    if isConcreteState then
        if not hasStateNameConst then
            fail(path, nil, "Concrete state module must define STATE_NAME")
        end
        if not hasSelfStateName then
            fail(path, nil, "Concrete state module must assign self.stateName in constructor")
        end
    end

    -- 4j. Enforce collider tag vs metadata tag separation
    checkTagSeparation(path, lines)
end

-- Check main.lua against dead default Flux usage too.
for i, rawLine in ipairs(splitLines(assert(readFile("main.lua")))) do
    checkDefaultFlux("main.lua", i, stripComment(rawLine))
end

-- 4b. Keep static require("...") calls at the top of dev/ modules too (before function definitions),
-- and enforce tag separation in playtest scenarios.
for _, path in ipairs(devFiles) do
    local content = assert(readFile(path))
    local lines = splitLines(content)
    local seenFunction = false
    for i, rawLine in ipairs(lines) do
        local code = stripComment(rawLine)
        if seenFunction and code:match("%f[%w_]require%s*%(%s*\"[^\"]+\"%s*%)") then
            fail(path, i, "Move require() calls to the top of the file (before function definitions)")
        end
        checkDirectHuskInsert(path, i, code)
        if
            code:match("^%s*local%s+function%s+")
            or code:match("^%s*function%s+")
            or code:match("%f[%w_]function%s*%(")
        then
            seenFunction = true
        end
    end
    if path:match("^dev/scenarios/") then
        checkTagSeparation(path, lines)
    end
end

-- 5. Cross-file LuaLS check: child class must not repeat identical inherited @field
for childName, parentName in pairs(classParents) do
    local childFields = classFields[childName] or {}
    local ancestor = parentName
    local visited = {}
    while ancestor and not visited[ancestor] do
        visited[ancestor] = true
        local ancestorFields = classFields[ancestor]
        if ancestorFields then
            for fieldName, info in pairs(childFields) do
                local parentInfo = ancestorFields[fieldName]
                if parentInfo and parentInfo.type == info.type then
                    fail(
                        info.file,
                        info.line,
                        string.format(
                            "Redundant inherited @field `%s` (%s) on `%s`; already declared on `%s`",
                            fieldName,
                            info.type,
                            childName,
                            ancestor
                        )
                    )
                end
            end
        end
        ancestor = classParents[ancestor]
    end
end

if #errors > 0 then
    for _, err in ipairs(errors) do
        io.stderr:write("LINT FAIL: " .. err .. "\n")
    end
    io.stderr:write(string.format("\ndev/lint.lua: %d error(s) found.\n", #errors))
    os.exit(1)
end

print(string.format("dev/lint.lua: OK (%d Lua files checked)", #allFiles))
