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

---Match Lua long bracket opener `[=*[` starting at `pos`; return `(eqLen, endPos)` or nil.
local function matchLongBracketOpen(str, pos)
    if str:sub(pos, pos) ~= "[" then
        return nil
    end
    local i = pos + 1
    while str:sub(i, i) == "=" do
        i = i + 1
    end
    if str:sub(i, i) == "[" then
        return i - pos - 1, i
    end
    return nil
end

---Scan one line with persistent lexer state, returning `(codeWithoutComments, codeWithoutCommentsOrStrings)`.
---Tracks `'...'`, `"..."`, `[[...]]` / `[=[...]=]` long strings, and `--[[...]]` / `--[=[...]=]` block comments.
local function scanLine(line, state)
    local len = #line
    local i = 1
    local codeOut = {}
    local noStrOut = {}

    while i <= len do
        if state.mode == "block_comment" then
            local closePat = "]" .. string.rep("=", state.eqLen) .. "]"
            local _, closeEnd = line:find(closePat, i, true)
            if closeEnd then
                state.mode = nil
                state.eqLen = 0
                i = closeEnd + 1
            else
                break
            end
        elseif state.mode == "long_string" then
            local closePat = "]" .. string.rep("=", state.eqLen) .. "]"
            local _, closeEnd = line:find(closePat, i, true)
            if closeEnd then
                codeOut[#codeOut + 1] = line:sub(i, closeEnd)
                noStrOut[#noStrOut + 1] = line:sub(closeEnd - state.eqLen - 1, closeEnd)
                state.mode = nil
                state.eqLen = 0
                i = closeEnd + 1
            else
                codeOut[#codeOut + 1] = line:sub(i)
                break
            end
        elseif state.mode == "quote" then
            local c = line:sub(i, i)
            codeOut[#codeOut + 1] = c
            if state.esc then
                state.esc = false
            elseif c == "\\" then
                state.esc = true
            elseif c == state.quote then
                noStrOut[#noStrOut + 1] = c
                state.mode = nil
                state.quote = nil
            end
            i = i + 1
        else
            local c = line:sub(i, i)
            if c == "-" and line:sub(i, i + 1) == "--" then
                local eqLen, openEnd = matchLongBracketOpen(line, i + 2)
                if eqLen then
                    state.mode = "block_comment"
                    state.eqLen = eqLen
                    i = openEnd + 1
                else
                    break
                end
            elseif c == "\"" or c == "'" then
                state.mode = "quote"
                state.quote = c
                state.esc = false
                codeOut[#codeOut + 1] = c
                noStrOut[#noStrOut + 1] = c
                i = i + 1
            else
                local eqLen, openEnd = matchLongBracketOpen(line, i)
                if eqLen then
                    state.mode = "long_string"
                    state.eqLen = eqLen
                    local opener = line:sub(i, openEnd)
                    codeOut[#codeOut + 1] = opener
                    noStrOut[#noStrOut + 1] = opener
                    i = openEnd + 1
                else
                    codeOut[#codeOut + 1] = c
                    noStrOut[#noStrOut + 1] = c
                    i = i + 1
                end
            end
        end
    end

    -- Short quotes cannot legally span unescaped newlines; reset defensively.
    if state.mode == "quote" and not state.esc then
        state.mode = nil
        state.quote = nil
    end
    state.esc = false

    return table.concat(codeOut), table.concat(noStrOut)
end

---Strip comments (and produce a parallel string-stripped view) across a full file.
local function scanFile(lines)
    local state = { mode = nil, eqLen = 0, quote = nil, esc = false }
    local codes = {}
    local codesNoStrings = {}
    for i, line in ipairs(lines) do
        codes[i], codesNoStrings[i] = scanLine(line, state)
    end
    return codes, codesNoStrings
end

local function isSpawnsHusks(target)
    local trimmed = target:match("^%s*(.-)%s*$")
    return trimmed:match("%.spawns%.husks$") ~= nil or trimmed:match("^spawns%.husks$") ~= nil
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
    local insertTarget = code:match("table%.insert%s*%(%s*([^,]+)%s*,")
    if insertTarget and insertTarget:match("%.husks%s*$") and not isSpawnsHusks(insertTarget) then
        fail(path, lineNum, "Register runtime Husks via realm:addHusk() instead of table.insert(realm.husks, ...)")
    end
    local removeTarget = code:match("table%.remove%s*%(%s*([^,%)]+)%s*[,%)]")
    if removeTarget and removeTarget:match("%.husks%s*$") and not isSpawnsHusks(removeTarget) then
        fail(path, lineNum, "Remove runtime Husks via husk:destroy() instead of table.remove(realm.husks, ...)")
    end
    local appendTarget = code:match("([%w_%.]*%.husks)%s*%[%s*#%s*([%w_%.]*%.husks)%s*%+%s*1%s*%]%s*=")
    if appendTarget and not isSpawnsHusks(appendTarget) then
        fail(path, lineNum, "Register runtime Husks via realm:addHusk() instead of appending to *.husks")
    end
end

---Return true when `code` writes to or mutates any field matching `fieldPattern`.
local function mutatesField(code, fieldPattern)
    for tbl in code:gmatch("table%.insert%s*%(%s*([^,%)]+)") do
        if tbl:match(fieldPattern) then
            return true
        end
    end
    for tbl in code:gmatch("table%.remove%s*%(%s*([^,%)]+)") do
        if tbl:match(fieldPattern) then
            return true
        end
    end
    for tbl in code:gmatch("table%.sort%s*%(%s*([^,%)]+)") do
        if tbl:match(fieldPattern) then
            return true
        end
    end
    if not code:match("^%s*if%s+") and not code:match("^%s*elseif%s+") and not code:match("^%s*return%s+") then
        local lhs = code:match("^%s*([^=]-)%s*=%f[^=]")
        if lhs then
            local last = lhs:sub(-1)
            if last ~= "~" and last ~= "<" and last ~= ">" and last ~= "=" then
                if lhs:match(fieldPattern) then
                    return true
                end
            end
        end
    end
    return false
end

local STATE_OWNERSHIP_RULES = {
    {
        pattern = "%f[%w_]Save%.data%f[^%w_]",
        owner = "src/engine/save.lua",
        msg = "Only src/engine/save.lua may write or mutate Save.data",
    },
    {
        pattern = "%f[%w_]Save%.dirty%f[^%w_]",
        owner = "src/engine/save.lua",
        msg = "Only src/engine/save.lua may write Save.dirty",
    },
    {
        pattern = "%f[%w_]Save%.slot%f[^%w_]",
        owner = "src/engine/save.lua",
        msg = "Only src/engine/save.lua may write Save.slot",
    },
    {
        pattern = "%f[%w_]Settings%.values%f[^%w_]",
        owner = "src/engine/settings.lua",
        msg = "Only src/engine/settings.lua may write or mutate Settings.values",
    },
    {
        pattern = "%f[%w_][nN]avGraph%.obstacleFrame%f[^%w_]",
        owner = "src/realm/NavGraph.lua",
        msg = "Only src/realm/NavGraph.lua may write navGraph.obstacleFrame",
    },
    {
        pattern = "%f[%w_][nN]avGraph%.frame%f[^%w_]",
        owner = "src/realm/NavGraph.lua",
        msg = "Only src/realm/NavGraph.lua may write navGraph.frame",
    },
    {
        pattern = "%f[%w_][nN]avGraph%.blocked%f[^%w_]",
        owner = "src/realm/NavGraph.lua",
        msg = "Only src/realm/NavGraph.lua may write or mutate navGraph.blocked",
    },
}

local function checkStateOwnership(path, lineNum, codeNoStr)
    for _, rule in ipairs(STATE_OWNERSHIP_RULES) do
        if path ~= rule.owner and mutatesField(codeNoStr, rule.pattern) then
            fail(path, lineNum, rule.msg)
        end
    end
    if path ~= "src/deps.lua" and path ~= "src/realm/Realm.lua" and codeNoStr:match("%f[%w_]Flux%.group%f[^%w_]") then
        fail(path, lineNum, "Only src/deps.lua and src/realm/Realm.lua may call Flux.group()")
    end
end

-- 1. Collect target Lua files
local srcFiles = listLuaFiles("find src -type f -name '*.lua'")
local devFiles =
    listLuaFiles("find dev -type f -name '*.lua' -not -path 'dev/out/*' -not -path 'dev/scenarios/scratch/*'")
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

-- 2. Syntax check and LuaJIT bytecode GSET audit
local hasLuajit = false
do
    local ok = os.execute("command -v luajit >/dev/null 2>&1")
    hasLuajit = (ok == 0 or ok == true)
end

local GSET_EXEMPT_FILES = {
    ["src/deps.lua"] = true,
    ["src/constants.lua"] = true,
}

local GSET_ALLOWLIST = {
    ["main.lua"] = { GStateStack = true },
    ["src/realm/Realm.lua"] = { GWorldFlux = true },
}

local function checkSyntaxAndGlobals(path, auditGlobals)
    if hasLuajit then
        local cmd = string.format("luajit -bl %q 2>&1", path)
        local p = io.popen(cmd)
        assert(p, "Failed to run: " .. cmd)
        local out = p:read("*a")
        local ok = p:close()
        if ok ~= true and ok ~= 0 then
            fail(path, nil, "luajit -bl syntax check failed")
            return
        end
        if auditGlobals and not GSET_EXEMPT_FILES[path] then
            local allowed = GSET_ALLOWLIST[path] or {}
            for line in out:gmatch("[^\n]+") do
                local globalName = line:match("%f[%w_]GSET%f[^%w_].-\"([^\"]+)\"")
                if globalName and not allowed[globalName] then
                    fail(
                        path,
                        nil,
                        string.format("Unexpected global write (GSET `%s`); declare it `local`", globalName)
                    )
                end
            end
        end
    else
        local ok = os.execute(string.format("luac -p %q >/dev/null 2>&1", path))
        if ok ~= 0 and ok ~= true then
            fail(path, nil, "luac -p syntax check failed")
        end
    end
end

local runtimeFiles = { "main.lua", "conf.lua" }
for _, path in ipairs(srcFiles) do
    table.insert(runtimeFiles, path)
end
for _, path in ipairs(runtimeFiles) do
    checkSyntaxAndGlobals(path, true)
end
for _, path in ipairs(devFiles) do
    checkSyntaxAndGlobals(path, false)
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

---Count occurrences of `openCh` minus `closeCh` outside quoted strings.
local function braceDelta(code, openCh, closeCh)
    local delta = 0
    local quote, esc = nil, false
    for idx = 1, #code do
        local c = code:sub(idx, idx)
        if quote then
            if esc then
                esc = false
            elseif c == "\\" then
                esc = true
            elseif c == quote then
                quote = nil
            end
        else
            if c == "\"" or c == "'" then
                quote = c
            elseif c == openCh then
                delta = delta + 1
            elseif c == closeCh then
                delta = delta - 1
            end
        end
    end
    return delta
end

---Enforce separation between Box2D collider tags and metadata/catalog tags across `codes`.
local function checkTagSeparation(path, codes)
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

    for i, code in ipairs(codes) do
        local startedColliderCall = false
        if colliderCallDepth == 0 then
            local colliderArgs = code:match(":collider%s*(%(.+)$")
            if colliderArgs then
                colliderCallDepth = braceDelta(colliderArgs, "(", ")")
                startedColliderCall = true
            end
        end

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

-- LÖVE and Lua I/O APIs restricted to their owning modules (or banned outright).
local NO_OWNER = {}
local INPUT_OWNER = { ["src/engine/input.lua"] = true }
local AUDIO_OWNER = { ["src/engine/audio.lua"] = true }
local SETTINGS_OWNER = { ["src/engine/settings.lua"] = true }
local STORAGE_OWNER = { ["src/engine/storage.lua"] = true }
local DIR_OWNERS = { ["src/engine/storage.lua"] = true, ["src/tilemap/MapData.lua"] = true }
local UTIL_OWNER = { ["src/util.lua"] = true }
local OWNED_LOVE_APIS = {
    {
        name = "love.mouse.getPosition",
        pattern = "%f[%w_]love%.mouse%.getPosition%f[^%w_]",
        owners = { ["src/engine/input.lua"] = true, ["src/engine/lens.lua"] = true },
        instead = "Input.getMousePosition() or Lens.getMouseWorldPosition()",
    },
    {
        name = "love.mouse.getX",
        pattern = "%f[%w_]love%.mouse%.getX%f[^%w_]",
        owners = { ["src/engine/input.lua"] = true, ["src/engine/lens.lua"] = true },
        instead = "Input.getMousePosition() or Lens.getMouseWorldPosition()",
    },
    {
        name = "love.mouse.getY",
        pattern = "%f[%w_]love%.mouse%.getY%f[^%w_]",
        owners = { ["src/engine/input.lua"] = true, ["src/engine/lens.lua"] = true },
        instead = "Input.getMousePosition() or Lens.getMouseWorldPosition()",
    },
    {
        name = "love.keyboard.isDown",
        pattern = "%f[%w_]love%.keyboard%.isDown%f[^%w_]",
        owners = INPUT_OWNER,
        instead = "Input.isActionDown()",
    },
    {
        name = "love.keyboard.isScancodeDown",
        pattern = "%f[%w_]love%.keyboard%.isScancodeDown%f[^%w_]",
        owners = INPUT_OWNER,
        instead = "Input.isActionDown()",
    },
    {
        name = "love.mouse.isDown",
        pattern = "%f[%w_]love%.mouse%.isDown%f[^%w_]",
        owners = INPUT_OWNER,
        instead = "Input.isActionDown()",
    },
    {
        name = "love.joystick",
        pattern = "%f[%w_]love%.joystick%f[^%w_]",
        owners = INPUT_OWNER,
        instead = "Input",
    },
    {
        name = "love.audio",
        pattern = "%f[%w_]love%.audio%f[^%w_]",
        owners = AUDIO_OWNER,
        instead = "Audio",
    },
    {
        name = "love.window.setMode",
        pattern = "%f[%w_]love%.window%.setMode%f[^%w_]",
        owners = SETTINGS_OWNER,
        instead = "Settings",
    },
    {
        name = "love.window.updateMode",
        pattern = "%f[%w_]love%.window%.updateMode%f[^%w_]",
        owners = SETTINGS_OWNER,
        instead = "Settings",
    },
    {
        name = "love.window.setFullscreen",
        pattern = "%f[%w_]love%.window%.setFullscreen%f[^%w_]",
        owners = SETTINGS_OWNER,
        instead = "Settings.setFullscreen()",
    },
    {
        name = "love.window.setVSync",
        pattern = "%f[%w_]love%.window%.setVSync%f[^%w_]",
        owners = SETTINGS_OWNER,
        instead = "Settings.setVsync()",
    },
    {
        name = "love.filesystem.write",
        pattern = "%f[%w_]love%.filesystem%.write%f[^%w_]",
        owners = STORAGE_OWNER,
        instead = "Storage",
    },
    {
        name = "love.filesystem.append",
        pattern = "%f[%w_]love%.filesystem%.append%f[^%w_]",
        owners = STORAGE_OWNER,
        instead = "Storage",
    },
    {
        name = "love.filesystem.remove",
        pattern = "%f[%w_]love%.filesystem%.remove%f[^%w_]",
        owners = STORAGE_OWNER,
        instead = "Storage",
    },
    {
        name = "love.filesystem.createDirectory",
        pattern = "%f[%w_]love%.filesystem%.createDirectory%f[^%w_]",
        owners = DIR_OWNERS,
        instead = "Storage",
    },
    {
        name = "love.filesystem.newFile",
        pattern = "%f[%w_]love%.filesystem%.newFile%f[^%w_]",
        owners = STORAGE_OWNER,
        instead = "Storage",
    },
    {
        name = "io.open",
        pattern = "%f[%w_]io%.open%f[^%w_]",
        owners = UTIL_OWNER,
        instead = "Util.writeFileAtomic() or Storage",
    },
    {
        name = "os.rename",
        pattern = "%f[%w_]os%.rename%f[^%w_]",
        owners = UTIL_OWNER,
        instead = "Util.writeFileAtomic()",
    },
    {
        name = "os.remove",
        pattern = "%f[%w_]os%.remove%f[^%w_]",
        owners = UTIL_OWNER,
        instead = "Storage",
    },
    {
        name = "loadstring",
        pattern = "%f[%w_]loadstring%f[^%w_]",
        owners = NO_OWNER,
        instead = "serialize.parse()",
    },
    {
        name = "dofile",
        pattern = "%f[%w_]dofile%f[^%w_]",
        owners = NO_OWNER,
        instead = "require() or serialize.parse()",
    },
    {
        name = "love.filesystem.load",
        pattern = "%f[%w_]love%.filesystem%.load%f[^%w_]",
        owners = NO_OWNER,
        instead = "serialize.parse()",
    },
}

local function checkOwnedApis(path, lineNum, codeNoStr)
    for _, api in ipairs(OWNED_LOVE_APIS) do
        if not api.owners[path] and codeNoStr:match(api.pattern) then
            if api.owners == NO_OWNER then
                fail(path, lineNum, string.format("%s is banned; use %s instead", api.name, api.instead))
            else
                fail(path, lineNum, string.format("Use %s instead of calling %s directly", api.instead, api.name))
            end
        end
    end
end

---Parse a `---@field` annotation line while preserving `?` optionality and full spaced types.
local function parseFieldAnnotation(rawLine)
    local fieldName, optFlag, rest = rawLine:match("^%-%-%-@field%s+([%w_]+)(%??)%s+(.+)$")
    if not fieldName then
        return nil
    end

    local len = #rest
    local i = 1
    local depthBrace, depthParen, depthBracket, depthAngle = 0, 0, 0, 0
    local quote = nil
    local typeEnd = len
    local afterColon = false
    local afterUnion = false
    local afterComma = false

    while i <= len do
        local c = rest:sub(i, i)
        if quote then
            if c == "\\" then
                i = i + 1
            elseif c == quote then
                quote = nil
            end
        elseif c == "\"" or c == "'" then
            quote = c
            afterColon, afterUnion, afterComma = false, false, false
        elseif c == "{" then
            depthBrace = depthBrace + 1
            afterColon, afterUnion, afterComma = false, false, false
        elseif c == "}" then
            depthBrace = math.max(0, depthBrace - 1)
        elseif c == "(" then
            depthParen = depthParen + 1
            afterColon, afterUnion, afterComma = false, false, false
        elseif c == ")" then
            depthParen = math.max(0, depthParen - 1)
        elseif c == "[" then
            depthBracket = depthBracket + 1
            afterColon, afterUnion, afterComma = false, false, false
        elseif c == "]" then
            depthBracket = math.max(0, depthBracket - 1)
        elseif c == "<" then
            depthAngle = depthAngle + 1
            afterColon, afterUnion, afterComma = false, false, false
        elseif c == ">" then
            depthAngle = math.max(0, depthAngle - 1)
        elseif depthBrace == 0 and depthParen == 0 and depthBracket == 0 and depthAngle == 0 then
            if c == "|" then
                afterUnion = true
                afterColon, afterComma = false, false
            elseif c == ":" then
                afterColon = true
                afterUnion, afterComma = false, false
            elseif c == "," then
                afterComma = true
                afterColon, afterUnion = false, false
            elseif c:match("%s") then
                local nextNonSpace = rest:match("^%s*([^%s])", i)
                if
                    not afterUnion
                    and not afterColon
                    and not afterComma
                    and nextNonSpace ~= "|"
                    and nextNonSpace ~= ":"
                then
                    typeEnd = i - 1
                    break
                end
            else
                afterColon, afterUnion, afterComma = false, false, false
            end
        end
        i = i + 1
    end

    local fieldType = rest:sub(1, typeEnd):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return fieldName, optFlag == "?", fieldType
end

-- 4. Per-file rules on src/
local classParents = {} -- className -> parentName
local classFields = {} -- className -> { [fieldName] = { type = ..., optional = ..., file = ..., line = ... } }

for _, path in ipairs(srcFiles) do
    local content = assert(readFile(path))
    local lines = splitLines(content)
    local codes, codesNoStrings = scanFile(lines)
    local basename = path:match("([^/]+)$")

    -- 4a. Directory & naming conventions
    if path:match("^src/engine/") and not basename:match("^[a-z][%w]*%.lua$") then
        fail(path, nil, "src/engine/ modules must use camelCase filenames")
    end

    if path:match("^src/state/.*State%.lua$") then
        if path ~= "src/state/BaseState.lua" and not path:match("^src/state/game/[^/]+State%.lua$") then
            fail(path, nil, "Entity states must live next to their owning class (<kind>/states/), not under src/state/")
        end
    end

    if
        (path:match("/states/[^/]+%.lua$") or path:match("^src/state/game/[^/]+%.lua$"))
        and not basename:match("^[A-Z][%w]*State%.lua$")
    then
        fail(path, nil, "State modules must be named PascalCaseState.lua")
    end

    local isConcreteState = basename:match("State%.lua$") and path ~= "src/state/BaseState.lua"
    local hasStateNameConst = false
    local hasSelfStateName = false
    local seenFunction = false
    local returnedModule = content:match("\nreturn%s+([%w_]+)%s*$")
    local currentClass = nil

    for i, rawLine in ipairs(lines) do
        local code = codes[i]
        local codeNoStr = codesNoStrings[i]

        for name in code:gmatch("require%(\"(src%.[^\"]+)\"%)") do
            local modulePath = name:gsub("%.", "/") .. ".lua"
            if not modules[modulePath] or not filesOnDisk[modulePath] then
                fail(path, i, "Missing module or incorrect filename case: " .. modulePath)
            end
            if (path:match("^src/tilemap/") or path:match("^src/engine/")) and name:match("^src%.game%.") then
                fail(path, i, "Generic engine/tilemap modules must not depend on game-specific module: " .. name)
            end
        end

        -- 4a2. Keep require() calls at the top of modules
        if path ~= "src/deps.lua" and seenFunction and codeNoStr:match("%f[%w_]require%s*%(") then
            fail(path, i, "Move require() calls to the top of the file (before function definitions)")
        end

        -- 4a3. Metatable class modules use PascalCase filenames (outside camelCase src/engine/)
        if
            not path:match("^src/engine/")
            and codeNoStr:match("^%s*([%w_]+)%.__index%s*=%s*([%w_]+)")
            and not basename:match("^[A-Z][%w]*%.lua$")
        then
            fail(path, i, "Metatable class modules must use PascalCase filenames")
        end

        -- 4a4. Avoid packing 3+ dotted-field assignments onto a single line
        if
            not codeNoStr:match("^%s*local%s+")
            and not codeNoStr:match("^%s*if%s+")
            and not codeNoStr:match("^%s*elseif%s+")
        then
            local lhs = codeNoStr:match("^%s*([^=]-)%s*=[^=]")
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

        -- 4a5. Public module functions require a LuaDoc (`---`) block with at least one non-`@` prose line
        if returnedModule then
            local fnOwner = codeNoStr:match("^function%s+([%w_]+)[:%.][%w_]+%s*%(")
            if fnOwner == returnedModule then
                local hasProse = false
                local j = i - 1
                while j >= 1 and lines[j]:match("^%s*%-%-%-") do
                    local docBody = lines[j]:match("^%s*%-%-%-(.*)$") or ""
                    local trimmedDoc = docBody:match("^%s*(.-)%s*$")
                    if trimmedDoc ~= "" and trimmedDoc:sub(1, 1) ~= "@" then
                        hasProse = true
                    end
                    j = j - 1
                end
                if not hasProse then
                    fail(path, i, "Public module function must have a LuaDoc (`---`) prose description above it")
                end
            end
        end

        if codeNoStr:match("^%s*local%s+function%s+") or codeNoStr:match("^%s*function%s+") then
            seenFunction = true
        end

        -- 4b. No pcall/xpcall in game runtime code
        if codeNoStr:match("%f[%w_]x?pcall%s*%(") then
            fail(path, i, "Avoid pcall/xpcall in src/ runtime code")
        end

        -- 4c. world:setCallbacks owned exclusively by src/engine/physics.lua
        if path ~= "src/engine/physics.lua" and codeNoStr:match(":setCallbacks%s*%(") then
            fail(path, i, "Only src/engine/physics.lua may call world:setCallbacks")
        end

        -- 4d. Engine-owned LÖVE / I/O APIs and banned dynamic loaders
        checkOwnedApis(path, i, codeNoStr)

        -- 4e. Single HUMP camera owned by lens.lua
        if path ~= "src/engine/lens.lua" and code:match("require%(\"lib%.hump%.camera\"%)") then
            fail(path, i, "Only src/engine/lens.lua may instantiate HUMP camera")
        end

        -- 4e1a. Sort keys owned exclusively by DepthSorter.lua and occlusion.lua.
        if path ~= "src/tilemap/render/DepthSorter.lua" and path ~= "src/tilemap/render/occlusion.lua" then
            local assignLhs = not codeNoStr:match("^%s*local%s+")
                and codeNoStr:match("^%s*([%w_%.%[%]\"',%s]-)%s*=%f[^=]")
            local assignsSortKey = assignLhs
                and (assignLhs:match("%.effectiveSortY%f[^%w_]") or assignLhs:match("%.depthSortY%f[^%w_]"))
            local setsTableKey = codeNoStr:match("^%s*effectiveSortY%s*=%f[^=]")
                or codeNoStr:match("^%s*depthSortY%s*=%f[^=]")
                or codeNoStr:match("[{,]%s*effectiveSortY%s*=%f[^=]")
                or codeNoStr:match("[{,]%s*depthSortY%s*=%f[^=]")
            if assignsSortKey or setsTableKey then
                fail(path, i, "Only DepthSorter.lua and occlusion.lua may assign effectiveSortY/depthSortY")
            end
        end

        -- 4e1b. World props must go through huskFactory.define()
        if
            path ~= "src/vessel/husk/huskFactory.lua"
            and path ~= "src/vessel/husk/Husk.lua"
            and codeNoStr:match("%f[%w_]Husk%.new%s*%(")
        then
            fail(path, i, "Define props via huskFactory.define() instead of calling Husk.new() directly")
        end

        -- 4e1c-e. Clock group, Husk registration, and module state ownership
        checkDefaultFlux(path, i, codeNoStr)
        checkDirectHuskInsert(path, i, codeNoStr)
        checkStateOwnership(path, i, codeNoStr)

        -- 4e2. UI modules must use GTheme.colors rather than literal colors
        if path:match("^src/ui/") and path ~= "src/ui/theme.lua" then
            if codeNoStr:match("=%s*love%.graphics%s*$") then
                fail(path, i, "Do not alias `love.graphics` in src/ui/ (keeps Apollo color checks reliable)")
            end
            if codeNoStr:match("%f[%w_]love%.math%.colorFromBytes%f[^%w_]") then
                fail(path, i, "UI modules must use GTheme.colors (Apollo palette) instead of love.math.colorFromBytes")
            end
            if codeNoStr:match("%f[%w_]setColor%s*%(%s*{") then
                fail(
                    path,
                    i,
                    "UI modules must use GTheme.colors (Apollo palette) instead of table literals in setColor()"
                )
            end
            local colorArgs = codeNoStr:match("love%.graphics%.setColor%s*%(([^%)]+)%)")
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
            if codeNoStr:match("%.STATE_NAME%s*=") then
                hasStateNameConst = true
            end
            if codeNoStr:match("self%.stateName%s*=") then
                hasSelfStateName = true
            end
        end

        -- 4h. Ban single-primitive LuaLS aliases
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

        -- 4i. Collect ---@class and ---@field for cross-file inheritance audit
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
                local fieldName, isOptional, fieldType = parseFieldAnnotation(rawLine)
                if fieldName and fieldType then
                    classFields[currentClass][fieldName] = {
                        type = fieldType,
                        optional = isOptional,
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
    checkTagSeparation(path, codes)
end

-- 5. Rules on main.lua
do
    local lines = splitLines(assert(readFile("main.lua")))
    local _, codesNoStrings = scanFile(lines)
    for i, codeNoStr in ipairs(codesNoStrings) do
        checkDefaultFlux("main.lua", i, codeNoStr)
        checkOwnedApis("main.lua", i, codeNoStr)
        checkStateOwnership("main.lua", i, codeNoStr)
    end
end

-- 6. Rules on dev/ modules and playtest scenarios
for _, path in ipairs(devFiles) do
    local content = assert(readFile(path))
    local lines = splitLines(content)
    local codes, codesNoStrings = scanFile(lines)
    local seenFunction = false
    for i, code in ipairs(codes) do
        local codeNoStr = codesNoStrings[i]
        if seenFunction and code:match("%f[%w_]require%s*%(%s*\"[^\"]+\"%s*%)") then
            fail(path, i, "Move require() calls to the top of the file (before function definitions)")
        end
        checkDirectHuskInsert(path, i, codeNoStr)
        if
            codeNoStr:match("^%s*local%s+function%s+")
            or codeNoStr:match("^%s*function%s+")
            or codeNoStr:match("%f[%w_]function%s*%(")
        then
            seenFunction = true
        end
    end
    if path:match("^dev/scenarios/") then
        checkTagSeparation(path, codes)
    end
end

-- 7. Cross-file LuaLS check: child class must not repeat identical inherited @field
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
                if parentInfo and parentInfo.optional == info.optional and parentInfo.type == info.type then
                    local displayName = info.optional and (fieldName .. "?") or fieldName
                    fail(
                        info.file,
                        info.line,
                        string.format(
                            "Redundant inherited @field `%s` (%s) on `%s`; already declared on `%s`",
                            displayName,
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
