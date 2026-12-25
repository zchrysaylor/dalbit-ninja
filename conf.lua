-- Keep LuaJIT FFI callbacks anchored for the lifetime of the process so GC never frees them.
local pinnedCallbacks = {}

local AGENT_ENV_VARS = {
    "PI_CODING_AGENT",
    "CLAUDECODE",
    "CODEX_CI",
    "T3CODE_THREAD_ID",
    "T3_ACP_MCP_ENDPOINT",
    "ANTIGRAVITY_AGENT",
    "ANTIGRAVITY_CONVERSATION_ID",
    "ANTIGRAVITY_TRAJECTORY_ID",
}

---Return whether the current process should launch without stealing desktop focus (macOS agent/scripted runs).
---@return boolean
local function shouldSuppressFocus()
    local override = os.getenv("LOVE_NO_FOCUS")
    if override ~= nil and override ~= "" then
        return override ~= "0" and override ~= "false"
    end
    for _, value in ipairs(arg or {}) do
        local flag = value:match("^[^=]+")
        if flag == "--scenario" or flag == "--test" then
            return true
        end
    end
    for _, name in ipairs(AGENT_ENV_VARS) do
        if os.getenv(name) ~= nil then
            return true
        end
    end
    return false
end

---Prevent SDL2/Cocoa from activating LÖVE or ordering its window on-screen on macOS.
---Runs before SDL initializes video so OpenGL rendering and screenshot capture still work normally,
---while tiling window managers (e.g. Spaceman) never see or flash a visible window.
---@return nil
local function suppressMacFocus()
    local ok, ffi = pcall(require, "ffi")
    if not ok or ffi.os ~= "OSX" then
        return
    end

    ffi.cdef([[
        typedef void* id;
        typedef void* SEL;
        typedef void* Class;
        typedef void* Method;
        typedef void* IMP;
        Class objc_getClass(const char* name);
        SEL sel_registerName(const char* name);
        Method class_getInstanceMethod(Class cls, SEL name);
        IMP method_setImplementation(Method m, IMP imp);
        int setenv(const char* name, const char* value, int overwrite);
    ]])

    -- Stop SDL2's Cocoa_RegisterApp from promoting the process to a regular foreground/Dock app.
    ffi.C.setenv("SDL_MAC_BACKGROUND_APP", "1", 1)
    ffi.load("/System/Library/Frameworks/AppKit.framework/AppKit")
    local objc = ffi.load("/usr/lib/libobjc.A.dylib")

    local function swizzle(className, selectorName, cb)
        local cls = objc.objc_getClass(className)
        if cls == nil then
            return
        end
        local method = objc.class_getInstanceMethod(cls, objc.sel_registerName(selectorName))
        if method ~= nil then
            objc.method_setImplementation(method, ffi.cast("IMP", cb))
        end
    end

    local noopBool = ffi.cast("void (*)(id, SEL, bool)", function() end)
    local noopVoid = ffi.cast("void (*)(id, SEL)", function() end)
    local noopId = ffi.cast("void (*)(id, SEL, id)", function() end)
    local noopActivateOpts = ffi.cast("bool (*)(id, SEL, unsigned long)", function()
        return false
    end)
    pinnedCallbacks[#pinnedCallbacks + 1] = noopBool
    pinnedCallbacks[#pinnedCallbacks + 1] = noopVoid
    pinnedCallbacks[#pinnedCallbacks + 1] = noopId
    pinnedCallbacks[#pinnedCallbacks + 1] = noopActivateOpts

    swizzle("NSApplication", "activateIgnoringOtherApps:", noopBool)
    swizzle("NSApplication", "activate", noopVoid)
    swizzle("NSRunningApplication", "activateWithOptions:", noopActivateOpts)
    swizzle("NSWindow", "makeKeyAndOrderFront:", noopId)
    swizzle("NSWindow", "orderFront:", noopId)
    swizzle("NSWindow", "orderFrontRegardless", noopVoid)
    swizzle("NSWindow", "orderBack:", noopId)
end

---Configure LÖVE engine modules and version before startup.
---@param t table
---@return nil
function love.conf(t)
    t.version = "11.5"
    t.identity = "dalbit-ninja"

    if shouldSuppressFocus() then
        suppressMacFocus()
    end

    -- high dpi monitors can mess up shader calculations unless accounted for
    t.modules.highdpi = false

    -- deactivating unused interaction methods
    t.modules.touch = false

    -- t.window.icon = ""
end
