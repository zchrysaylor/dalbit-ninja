local serialize = require("src.engine.serialize")

---@param t TestHarness
return function(t)
    ---Run `fn` with empty in-memory storage and fresh save and settings state, then restore everything.
    local function isolated(name, fn)
        t.test(name, function()
            t.stub(Storage, "files", {})
            t.stub(Save, "data", nil)
            t.stub(Save, "slot", nil)
            t.stub(Save, "dirty", false)
            t.stub(Save, "migrations", {})
            t.stub(Save, "FORMAT", Save.FORMAT)
            t.stub(Debug, "showFPS", false)
            t.stub(Audio, "setVolume", function() end)
            Settings.reset()
            t.defer(function()
                Settings.reset()
                Input.setBindings(Settings.values.bindings)
            end)
            fn()
        end)
    end

    local function same(actual, expected, label)
        t.eq(serialize.lua(actual), serialize.lua(expected), label)
    end

    local function rejects(text, label)
        local value, err = serialize.parse(text)
        t.eq(value, nil, label or text)
        t.eq(type(err), "string", "error for " .. (label or text))
    end

    local function nested(depth)
        return "return " .. ("{"):rep(depth) .. ("}"):rep(depth)
    end

    local function snapshot(x)
        return {
            checkpoint = { map = "map-isle", x = x, y = 20, apex = 2 },
            player = { slots = { "shuriken" } },
            hanok = { berth = 2, skin = 11, console = 1 },
        }
    end

    ---------------------------------------------------------------- serialize

    t.test("every map round-trips through serialize.parse", function()
        local count = 0
        for _, file in ipairs(love.filesystem.getDirectoryItems("maps")) do
            local name = file:match("^(.*)%.lua$")
            if name then
                count = count + 1
                local raw = MapData.loadRaw(name)
                local value, err = serialize.parse(serialize.lua(raw))
                t.eq(err, nil, name)
                same(value, raw, name)

                local map = MapData.new(raw, name)
                local text = map:serialize()
                t.eq(MapData.new(serialize.parse(text), name):serialize(), text, name .. " as MapData")
            end
        end
        t.ok(count > 0, "found maps")
    end)

    t.test("scalars, keys, and every string byte round-trip", function()
        local bytes = {}
        for byte = 0, 255 do
            bytes[#bytes + 1] = string.char(byte) .. "7"
        end
        local value = {
            text = table.concat(bytes),
            ["end"] = true,
            ["two words"] = false,
            [-3] = "negative key",
            [2.5] = "float key",
            [true] = "boolean key",
            numbers = { 0, -1, 0.5, -2.25, 1e300, 1e-7, 123456789 },
            empty = {},
            emptyItems = { {}, {} },
        }
        local parsed, err = serialize.parse(serialize.lua(value))
        t.eq(err, nil)
        t.eq(parsed.text, value.text)
        same(parsed, value)
        t.eq(serialize.parse("return -1.5e+3"), -1500)
        t.eq(serialize.parse("return \"a\\t\\n\\\"\\\\\\65\""), "a\t\n\"\\A")
    end)

    t.test("parse accepts comments, holes, and a nil value", function()
        local value, err = serialize.parse("-- header\nreturn { -- note\n    1, nil, 3, a = nil,\n} -- end\n")
        t.eq(err, nil)
        t.eq(value[1], 1)
        t.eq(value[2], nil)
        t.eq(value[3], 3)
        local none, noneErr = serialize.parse("return nil")
        t.eq(none, nil)
        t.eq(noneErr, nil)
    end)

    t.test("parse rejects every truncation", function()
        local text = "return { a = { 1, -2.5, \"x\\\"y\" }, [\"b c\"] = true }"
        for length = 0, #text - 1 do
            rejects(text:sub(1, length), "truncated to " .. length)
        end
    end)

    t.test("parse rejects code and malformed input", function()
        for _, text in ipairs({
            "return os.exit()",
            "return foo()",
            "return foo",
            "return { foo }",
            "return { a = foo }",
            "return { foo() }",
            "return { a = function() end }",
            "return 1 + 1",
            "return { 1 + 1 }",
            "return #{}",
            "return - 1",
            "return not true",
            "return (\"x\"):rep(9)",
            "return \"a\" .. \"b\"",
            "return [[text]]",
            "return 'text'",
            "return {} {}",
            "return {} return {}",
            "return {}, {}",
            "return {};",
            "return 0x10",
            "return 1e999",
            "return 1.2.3",
            "return 1x",
            "return \"\\300\"",
            "return \"\\q\"",
            "return \"a\nb\"",
            "return { , }",
            "return { 1,, 2 }",
            "return { 1 2 }",
            "return { [nil] = 1 }",
            "return { [{}] = 1 }",
            "return { [1] }",
            "return { end = 1 }",
            "return { a == 1 }",
            "return --[[ block ]] 1",
            "returned",
            "x = 1 return {}",
            "{}",
        }) do
            rejects(text)
        end
    end)

    t.test("parse limits nesting to 32 levels", function()
        local value, err = serialize.parse(nested(32))
        t.eq(type(value), "table")
        t.eq(err, nil)
        rejects(nested(33), "33 levels")
        rejects(nested(100000), "100000 levels")
        rejects(("return " .. ("{"):rep(100000)), "unclosed 100000 levels")
    end)

    t.test("serialize rejects non-finite numbers", function()
        for _, number in ipairs({ math.huge, -math.huge, 0 / 0 }) do
            t.fails(function()
                serialize.lua({ value = number })
            end, "non%-finite")
        end
        t.fails(function()
            serialize.lua({ [math.huge] = 1 })
        end, "non%-finite")
    end)

    ---------------------------------------------------------------- atomic writes

    t.test("writeFileAtomic preserves the previous file when writing temp or renaming fails", function()
        local function read(path)
            local file = io.open(path, "rb")
            if not file then
                return nil
            end
            local text = file:read("*a")
            file:close()
            return text
        end

        local path = os.tmpname()
        t.defer(function()
            os.remove(path)
            os.remove(path .. ".tmp")
        end)

        t.eq(Util.writeFileAtomic(path, "one"), true)
        t.eq(Util.writeFileAtomic(path, "two"), true)
        t.eq(read(path), "two")
        t.eq(read(path .. ".tmp"), nil)

        local open = io.open
        t.stub(io, "open", function(target, mode)
            if target == path .. ".tmp" and mode == "wb" then
                return {
                    write = function()
                        return nil, "disk full"
                    end,
                    close = function()
                        return true
                    end,
                }
            end
            return open(target, mode)
        end)
        local writeOk, writeErr = Util.writeFileAtomic(path, "three")
        t.eq(writeOk, false)
        t.eq(writeErr, "disk full")
        t.eq(read(path), "two", "failed temp write keeps previous file")
        io.open = open

        t.stub(os, "rename", function()
            return nil, "rename failed"
        end)
        local renameOk, renameErr = Util.writeFileAtomic(path, "four")
        t.eq(renameOk, false)
        t.eq(renameErr, "rename failed")
        t.eq(read(path), "two", "failed rename keeps previous file")
        t.eq(read(path .. ".tmp"), nil, "failed rename removes temp file")
    end)

    isolated("MapData:save writes to maps/<name>.lua and reports failures", function()
        local map = MapData.load("map-tent")
        local path, result, failure = nil, true, nil
        t.stub(Util, "writeFileAtomic", function(target)
            path = target
            return result, failure
        end)

        local ok, relPath = map:save("copy")
        t.eq(ok, true)
        t.eq(relPath, "maps/copy.lua")
        t.eq(path, love.filesystem.getSource() .. "/maps/copy.lua")

        result, failure = false, "disk full"
        local failedOk, err = map:save("copy")
        t.eq(failedOk, false)
        t.eq(err, "disk full")
    end)

    ---------------------------------------------------------------- storage

    isolated("storage stays in memory and copies values", function()
        local diskWrites = 0
        t.stub(love.filesystem, "write", function()
            diskWrites = diskWrites + 1
            return true
        end)
        local value = { list = { 1, 2 } }
        local ok = Storage.write("saves/a.lua", value)

        t.eq(ok, true)
        t.eq(diskWrites, 0)
        t.eq(type(Storage.files["saves/a.lua"]), "string")
        value.list[1] = 99
        local status, stored = Storage.read("saves/a.lua")
        t.eq(status, "ok")
        same(stored, { list = { 1, 2 } })
    end)

    isolated("storage recovers from the backup", function()
        t.eq(Storage.read("a.lua"), "missing")
        Storage.write("a.lua", { n = 1 })
        t.eq(Storage.files["a.lua.bak"], nil)
        Storage.write("a.lua", { n = 2 })

        Storage.files["a.lua"] = Storage.files["a.lua"]:sub(1, -4)
        local status, value = Storage.read("a.lua")
        t.eq(status, "ok")
        t.eq(value.n, 1)

        Storage.files["a.lua"] = nil
        status, value = Storage.read("a.lua")
        t.eq(status, "ok")
        t.eq(value.n, 1)

        Storage.files["a.lua.bak"] = "return {"
        t.eq(Storage.read("a.lua"), "corrupt", "only a corrupt backup")
        Storage.files["a.lua"] = ""
        t.eq(Storage.read("a.lua"), "corrupt", "both corrupt")
        Storage.files["a.lua.bak"] = nil
        t.eq(Storage.read("a.lua"), "corrupt", "corrupt with no backup")
    end)

    isolated("a corrupt main file never replaces a good backup", function()
        Storage.write("a.lua", { n = 1 })
        Storage.write("a.lua", { n = 2 })
        Storage.files["a.lua"] = "garbage"
        Storage.write("a.lua", { n = 3 })
        Storage.files["a.lua"] = "garbage"
        local status, value = Storage.read("a.lua")
        t.eq(status, "ok")
        t.eq(value.n, 1)
    end)

    isolated("a validator rejects parsed values and falls back to a valid backup", function()
        local function isPositive(value)
            return type(value) == "table" and value.n > 0
        end
        Storage.files["a.lua"] = "return { n = -1 }"
        t.eq(Storage.read("a.lua", isPositive), "corrupt", "no backup")
        t.eq(Storage.read("a.lua"), "ok", "without a validator")
        Storage.files["a.lua.bak"] = "return { n = -2 }"
        t.eq(Storage.read("a.lua", isPositive), "corrupt", "the backup is validated too")

        Storage.files["a.lua.bak"] = "return { n = 2 }"
        local status, value = Storage.read("a.lua", isPositive)
        t.eq(status, "ok")
        t.eq(value.n, 2)

        Storage.write("a.lua", { n = 3 }, isPositive)
        t.eq(Storage.files["a.lua.bak"], "return { n = 2 }", "an invalid main file never replaces a good backup")
    end)

    isolated("disk storage keeps backups in the save directory", function()
        -- a private copy, so the shared module stays in memory
        local disk = assert(love.filesystem.load("src/engine/storage.lua"))()
        disk.useDisk()
        local dir = "test-storage"
        local path = dir .. "/세이브.lua"
        local missing = disk.read(path)
        local first, second = disk.write(path, { n = 1 }), disk.write(path, { n = 2 })
        local _, main = disk.read(path)
        local truncated = love.filesystem.write(path, "return { n = ")
        local status, recovered = disk.read(path)

        local write, writes = love.filesystem.write, 0
        t.stub(love.filesystem, "write", function()
            writes = writes + 1
            return false, "disk full"
        end)
        love.filesystem.remove(path)
        write(path, "return { n = 5 }")
        local failed, failure = disk.write(path, { n = 6 })
        local _, kept = disk.read(path)
        for _, file in ipairs({ path, path .. ".bak", dir }) do
            love.filesystem.remove(file)
        end

        t.eq(missing, "missing")
        t.ok(first and second and truncated, "writes succeed")
        t.eq(main.n, 2)
        t.eq(status, "ok")
        t.eq(recovered.n, 1)
        t.eq(failed, false)
        t.eq(failure, "disk full")
        t.eq(writes, 1, "a failed backup leaves the main file alone")
        t.eq(kept.n, 5)
    end)

    isolated("storage refuses values it could not read back", function()
        Storage.write("a.lua", { n = 1 })
        local deep = {}
        for _ = 1, 40 do
            deep = { deep }
        end
        local ok, err = Storage.write("a.lua", deep)
        t.eq(ok, false)
        t.eq(type(err), "string")
        t.fails(function()
            Storage.write("a.lua", { n = math.huge })
        end, "non%-finite")
        local _, value = Storage.read("a.lua")
        t.eq(value.n, 1)
    end)

    ---------------------------------------------------------------- settings

    local defaults = {
        volume = 1,
        on = true,
        name = "a",
        bindings = { kbm = { jump = { "space", "w" }, attack = { "q" }, open = { "e" } } },
    }

    t.test("settings diff and patch round-trip, keeping arrays whole", function()
        same(Settings.diff(defaults, defaults), {})
        local current = Util.deepCopy(defaults)
        current.on = false
        current.bindings.kbm.jump = { "w", "space" }
        current.bindings.kbm.attack = {}
        current.bindings.kbm.open = { "r", "f", "g" }

        local overrides = Settings.diff(current, defaults)
        same(overrides, {
            on = false,
            bindings = { kbm = { jump = { "w", "space" }, attack = {}, open = { "r", "f", "g" } } },
        })
        same(Settings.patch(defaults, serialize.parse(serialize.lua(overrides))), current)
        t.eq(#defaults.bindings.kbm.attack, 1, "defaults are not modified")
    end)

    t.test("settings patch drops unknown keys and wrong types", function()
        same(Settings.patch(defaults, nil), defaults)
        same(
            Settings.patch(defaults, {
                unknown = 1,
                volume = "loud",
                on = 1,
                name = {},
                bindings = { gone = {}, kbm = { jump = "x", attack = { 1 }, open = { key = "e" }, fly = { "f" } } },
            }),
            defaults
        )
        same(Settings.patch(defaults, { bindings = { 1, 2 } }), defaults)
    end)

    isolated("settings load, clamp, apply, and skip unchanged saves", function()
        local volumes, bindings = {}, nil
        t.stub(Audio, "setVolume", function(bus, volume)
            volumes[bus] = volume
        end)
        t.stub(Input, "setBindings", function(active)
            bindings = active
        end)
        local width, height, fullscreen = 1080, 720, false
        t.stub(love.window, "getMode", function()
            return width, height, { fullscreen = fullscreen }
        end)

        Settings.load()
        same(Settings.values, Settings.DEFAULTS, "missing file gives defaults")
        Settings.save()
        t.eq(next(Storage.files), nil, "unchanged settings are not written")

        Storage.files["settings.lua"] =
            "return { volumes = { sfx = 7, ui = -1 }, showFps = true, windowWidth = 1, windowHeight = 1 }"
        Settings.load()
        same(volumes, { master = 1, sfx = 1, music = 1, ambience = 1, ui = 0 })
        t.eq(bindings, Settings.values.bindings)
        t.eq(Debug.showFPS, true)
        t.eq(Settings.values.windowWidth, 320)
        t.eq(Settings.values.windowHeight, 180)

        width, height = 900, 600
        Settings.setVolume("music", 0.5)
        Settings.save()
        local text = Storage.files["settings.lua"]
        same(serialize.parse(text), {
            volumes = { music = 0.5, ui = 0 },
            showFps = true,
            windowWidth = 900,
            windowHeight = 600,
        })

        fullscreen, width, height = true, 2560, 1440
        Storage.files = {}
        Settings.save()
        t.eq(next(Storage.files), nil, "fullscreen size is not captured and nothing is rewritten")

        Storage.files["settings.lua"] = "return { volumes = "
        Settings.load()
        same(Settings.values, Settings.DEFAULTS, "corrupt file gives defaults")
    end)

    isolated("a non-table settings file recovers from its backup without replacing it", function()
        local backup = "return { showFps = true }"
        for _, text in ipairs({ "return 5", "return nil" }) do
            Storage.files = { ["settings.lua"] = text, ["settings.lua.bak"] = backup }
            Settings.load()
            t.eq(Settings.values.showFps, true, text)

            Settings.setVolume("music", 0.5)
            Settings.save()
            t.eq(Storage.files["settings.lua.bak"], backup, text)
            t.eq(serialize.parse(Storage.files["settings.lua"]).volumes.music, 0.5, text)
        end
    end)

    isolated("rebinds are saved without a prior load and after Input drops its bindings", function()
        local jump = Input.ACTION.JUMP
        for _, key in ipairs({ "j", "k" }) do
            Input.setBindings(nil)
            t.eq(Settings.rebind("kbm", jump, "key:" .. key), true)
            t.eq(Input.getPromptLabel(jump, "kbm"), key:upper(), "applied to live input")
            Settings.save()
            same(serialize.parse(Storage.files["settings.lua"]).bindings, { kbm = { jump = { "key:" .. key } } })
        end
        t.eq(Settings.rebind("kbm", jump, "key:escape"), false, "reserved key")
    end)

    isolated("malformed bindings fall back to that action's defaults", function()
        Storage.files["settings.lua"] = serialize.lua({
            bindings = {
                kbm = {
                    jump = { "space" },
                    interact = { 5 },
                    directory = {},
                    handbrake = { "key:j", "button:a" },
                    move_up = { "key:escape" },
                    primary_attack = { "key:k", "mouse:1" },
                },
                gamepad = { jump = { "key:j" }, interact = { "axis:lefty-" } },
            },
        })
        Settings.load()
        local expected = Util.deepCopy(Input.DEFAULT_BINDINGS)
        expected.kbm[Input.ACTION.PRIMARY_ATTACK] = { "key:k", "mouse:1" }
        expected.gamepad[Input.ACTION.INTERACT] = { "axis:lefty-" }
        same(Settings.values.bindings, expected)
        t.ok(
            Settings.values.bindings.kbm[Input.ACTION.JUMP] ~= Settings.DEFAULTS.bindings.kbm[Input.ACTION.JUMP],
            "defaults are copied"
        )
    end)

    isolated("settings mutators restore fullscreen window size and reset bindings", function()
        local mode = { width = 900, height = 600, fullscreen = false }
        local applied
        t.stub(love.window, "getMode", function()
            return mode.width, mode.height, { fullscreen = mode.fullscreen }
        end)
        t.stub(love.graphics, "getDimensions", function()
            return mode.width, mode.height
        end)
        t.stub(love, "resize", function() end)
        t.stub(love.window, "setFullscreen", function(on)
            mode = on and { width = 2560, height = 1440, fullscreen = true }
                or { width = 800, height = 500, fullscreen = false }
            return true
        end)
        t.stub(love.window, "updateMode", function(width, height)
            mode.width, mode.height = width, height
            return true
        end)
        t.stub(Input, "setBindings", function(active)
            applied = active
        end)

        Settings.setFullscreen(true)
        t.eq(Settings.values.fullscreen, true)
        t.eq(Settings.values.windowWidth, 900)
        Settings.setFullscreen(true)
        t.eq(Settings.values.windowWidth, 900, "repeating fullscreen keeps the windowed size")
        Settings.setFullscreen(false)
        t.eq(Settings.values.fullscreen, false)
        t.eq(mode.width, 900)
        t.eq(mode.height, 600)

        Settings.values.bindings = { kbm = { jump = {} }, gamepad = {} }
        Settings.resetBindings()
        same(Settings.values.bindings, Input.DEFAULT_BINDINGS)
        t.eq(applied, Settings.values.bindings)
        t.ok(applied ~= Input.DEFAULT_BINDINGS, "defaults are copied")
    end)

    ---------------------------------------------------------------- saves

    isolated("a new save is stored on commit and loads back", function()
        t.eq(Save.load(1), "missing")
        t.eq(Save.slot, 1)
        t.eq(Save.data, nil)
        Save.new(1)
        Save.flush()
        t.eq(next(Storage.files), nil, "new does not write")
        Save.setState("chests", "a", true)
        Save.flush()
        t.eq(next(Storage.files), nil, "nor does flushing state recorded before the first commit")
        t.eq(Save.data.checkpoint, nil)
        t.eq(Save.dirty, true)

        local snap = snapshot(10)
        t.eq(Save.commit(snap), true)
        t.ok(Storage.files["saves/slot1.lua"], "commit writes")
        t.eq(serialize.parse(Storage.files["saves/slot1.lua"]).states.chests.a, true, "with the earlier state")
        snap.checkpoint.x = 99
        t.eq(Save.data.checkpoint.x, 10, "commit copies the snapshot")

        local expected = Save.data
        Save.data = nil
        t.eq(Save.load(1), "ok")
        same(Save.data, expected)
        t.eq(Save.dirty, false)

        local grounded = snapshot(30)
        grounded.hanok = nil
        Save.commit(grounded)
        t.eq(Save.data.hanok, nil)
        t.eq(Save.load(1), "ok")
        t.eq(Save.data.hanok, nil)
    end)

    isolated("a bad snapshot changes neither the active nor the stored save", function()
        Save.new(1)
        Save.commit(snapshot(10))
        local text = Storage.files["saves/slot1.lua"]
        for _, bad in ipairs({ snapshot(0 / 0), snapshot(math.huge), snapshot("ten"), {}, { player = {} } }) do
            t.fails(function()
                Save.commit(bad)
            end)
        end
        t.eq(Save.data.checkpoint.x, 10)
        t.eq(Storage.files["saves/slot1.lua"], text)
    end)

    isolated("corrupt and newer saves keep the active save", function()
        Save.new(1)
        Save.commit(snapshot(10))
        local active = Save.data
        local valid = Storage.files["saves/slot1.lua"]
        local function check(text, status)
            Storage.files["saves/slot2.lua"] = text
            t.eq(Save.load(2), status, text)
            t.eq(Save.data, active)
            t.eq(Save.slot, 1)
        end

        check("return { format = 1, ", "corrupt")
        check("return 5", "corrupt")
        check("return nil", "corrupt")
        check("return {}", "corrupt")
        check("return { format = \"1\" }", "corrupt")
        check("return { format = 0 }", "corrupt")
        check("return { format = 1.5 }", "corrupt")
        check("return { format = 1 }", "corrupt")
        check("return { format = 999 }", "newer")

        local function edited(edit)
            local data = serialize.parse(valid)
            edit(data)
            return serialize.lua(data)
        end
        for _, edit in ipairs({
            function(data)
                data.checkpoint = 1
            end,
            function(data)
                data.checkpoint.x = "1"
            end,
            function(data)
                data.checkpoint.map = nil
            end,
            function(data)
                data.player = nil
            end,
            function(data)
                data.player.slots = false
            end,
            function(data)
                data.hanok = true
            end,
            function(data)
                data.states.chests = 1
            end,
        }) do
            check(edited(edit), "corrupt")
        end

        Storage.files["saves/slot2.lua"] = edited(function(data)
            data.states = { chests = { c = true } }
            data.player = {}
            data.checkpoint = nil
        end)
        t.eq(Save.load(2), "ok", "missing optional fields are filled in")
        t.eq(Save.slot, 2)
        t.eq(Save.getState("chests", "c"), true)
        t.eq(Save.getState("levers", "l"), nil)
        same(Save.data.player.slots, {})
    end)

    isolated("load recovers a truncated save from its backup", function()
        Save.new(1)
        Save.commit(snapshot(10))
        Save.commit(snapshot(20))
        Storage.files["saves/slot1.lua"] = Storage.files["saves/slot1.lua"]:sub(1, 40)
        t.eq(Save.load(1), "ok")
        t.eq(Save.data.checkpoint.x, 10)
    end)

    isolated("load recovers a structurally invalid save, but never hides a newer one", function()
        Save.new(1)
        Save.commit(snapshot(10))
        Save.commit(snapshot(20))
        local backup = Storage.files["saves/slot1.lua.bak"]
        Storage.files["saves/slot1.lua"] = "return { format = 1 }"
        t.eq(Save.load(1), "ok")
        t.eq(Save.data.checkpoint.x, 10)
        Save.commit(snapshot(30))
        t.eq(Storage.files["saves/slot1.lua.bak"], backup, "the good backup is kept")

        Storage.files["saves/slot1.lua"] = "return { format = 999 }"
        t.eq(Save.load(1), "newer")
    end)

    isolated("migrations run in order and store the upgraded save", function()
        Save.new(1)
        Save.commit(snapshot(10))
        local current = Save.data
        Save.FORMAT = 3
        Save.migrations = {
            [1] = function(data)
                data.checkpoint.x = data.checkpoint.x * 2
            end,
        }
        t.eq(Save.load(1), "corrupt", "missing step")
        t.eq(Save.data, current)

        Save.migrations[2] = function(data)
            t.eq(data.format, 2)
            local copy = Util.deepCopy(data)
            copy.checkpoint.x = copy.checkpoint.x + 1
            return copy
        end
        t.eq(Save.load(1), "ok")
        t.eq(Save.data.checkpoint.x, 21)
        t.eq(Save.data.format, 3)
        t.eq(Save.dirty, false)
        t.eq(serialize.parse(Storage.files["saves/slot1.lua"]).format, 3)
        t.eq(Save.load(1), "ok")
        t.eq(Save.data.checkpoint.x, 21, "migrations do not run twice")
    end)

    isolated("persistent state tracks changes and flushes once", function()
        Save.setState("chests", "a", true)
        t.eq(Save.getState("chests", "a"), nil, "no active save")
        Save.flush()

        Save.new(1)
        Save.commit(snapshot(10))
        Save.setState("levers", "a", false)
        t.eq(Save.dirty, false, "clearing an absent entry changes nothing")

        local state = { frame = 2 }
        Save.setState("chests", "a", true)
        Save.setState("levers", "b", state)
        state.frame = 3
        t.eq(Save.dirty, true)
        t.eq(Save.getState("chests", "a"), true)
        t.eq(Save.getState("levers", "b").frame, 2)
        Save.flush()
        t.eq(Save.dirty, false)
        t.eq(Save.load(1), "ok")
        t.eq(Save.getState("chests", "a"), true)

        Save.setState("chests", "a", true)
        t.eq(Save.dirty, false, "same value")
        Save.setState("chests", "a", false)
        t.eq(next(Save.data.states.chests), nil)
        t.eq(Save.dirty, true)
        Save.setState("levers", "b", nil)
        t.eq(next(Save.data.states.levers), nil)
        Save.commit(snapshot(20))
        t.eq(Save.dirty, false)
        t.eq(Save.load(1), "ok")
        t.eq(Save.getState("chests", "a"), nil)

        t.fails(function()
            Save.setState("chests", "bad", 0 / 0)
        end, "non%-finite")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            Save.setState("doors", "a", true)
        end, "Unknown save bucket")
    end)

    isolated("a failed write leaves the active save unchanged", function()
        Save.new(1)
        Save.commit(snapshot(10))
        Save.setState("chests", "a", true)
        local data = Save.data
        local write = Storage.write
        t.stub(Storage, "write", function()
            return false, "disk full"
        end)
        t.eq(Save.commit(snapshot(20)), false)
        t.eq(Save.data, data)
        t.eq(Save.data.checkpoint.x, 10)
        Save.flush()
        t.eq(Save.dirty, true, "state changes are still waiting")

        Storage.write = write
        Save.flush()
        t.eq(Save.dirty, false)
        t.eq(serialize.parse(Storage.files["saves/slot1.lua"]).states.chests.a, true, "flush retried")
    end)
end
