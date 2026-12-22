--!strict
local test    = require("@std/test")
local Harness = require("../Harness")
local LuauVM  = require("../../../output/LuauVM")

local LuaTypes = LuauVM.LuaTypes

test.suite("VM.Libraries", function(suite)
    suite:case("a new VM has no libraries", function(check)
        local vm = LuauVM.new()
        check.eq(vm:GetGlobal("print"), LuaTypes.LUA_TNIL)
        check.eq(vm:GetGlobal("math"), LuaTypes.LUA_TNIL)
    end)

    suite:case("LOpenLibs opens every library", function(check)
        local vm = Harness.NewVM()
        check.eq(vm:GetGlobal("print"), LuaTypes.LUA_TFUNCTION)
        for _, name in { "coroutine", "table", "os", "string", "bit32", "buffer", "utf8", "math", "debug", "vector" } do
            check.that(vm:GetGlobal(name) == LuaTypes.LUA_TTABLE, `{name} is missing`)
        end
    end)

    suite:case("libraries open individually", function(check)
        local vm = LuauVM.new()
        vm:OpenMath()
        check.eq(vm:GetGlobal("math"), LuaTypes.LUA_TTABLE)
        check.eq(vm:GetGlobal("string"), LuaTypes.LUA_TNIL)
    end)

    suite:case("os reads the host clock", function(check)
        local before = os.time()
        local result = Harness.Run("return os.time(), os.clock() >= 0, #os.date('%Y')")
        local time   = tonumber(result[1]) :: number
        check.that(math.abs(time - before) <= 2, `expected {before}, got {time}`)
        check.eq({ result[2], result[3] }, { "true", "4" })
    end)

    suite:case("LSandbox makes globals and libraries read-only", function(check)
        local vm = Harness.NewVM()
        vm:LSandbox()
        check.eq(vm:GetReadOnly(LuauVM.LuaStack.LUA_GLOBALSINDEX), true)
        vm:GetGlobal("math")
        check.eq(vm:GetReadOnly(-1), true)
    end)

    suite:case("string buffers", function(check)
        local vm      = LuauVM.new()
        local pointer = vm.Helper.WasmClosureCall(vm.WASM.malloc, 1024) --// luaL_Strbuf
        vm:LBufferInit(pointer)
        vm:LBufferAddLString(pointer, "hello ")
        vm:LBufferAddLString(pointer, string.rep("x", 2000))
        vm:LBufferPushResult(pointer)
        check.eq(vm:ToString(-1), "hello " .. string.rep("x", 2000))
    end)

    suite:case("PushFStringL formats its arguments", function(check)
        local vm = LuauVM.new()
        check.eq(vm:PushFStringL("plain 100%%"), "plain 100%")
        check.eq(vm:PushFStringL("value %d", 5), "value 5")
        check.eq(vm:PushFStringL("%s|%d|%.2f|%5s|%*d|%x|%g", "text", -5, 1.5, "ab", 4, 7, 255, 0.25), "text|-5|1.50|   ab|   7|ff|0.25")
    end)
end)
