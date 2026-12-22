--!strict
local test         = require("@std/test")
local Harness      = require("./Harness")
local LuauAnalysis = require("../../output/LuauAnalysis")
local LuauCompiler = require("../../output/LuauCompiler")
local LuauVM       = require("../../output/LuauVM")

test.suite("Isolation", function(suite)
    for name, api in { VM = LuauVM, Compiler = LuauCompiler, Analysis = LuauAnalysis } :: { [string]: { new: () -> any } } do
        suite:case(`{name} instances own separate memory`, function(check)
            local a, b = api.new(), api.new()
            check.that(a.Memory ~= b.Memory, "memory buffer is shared")
            check.that(a.Memory == a.WASM.memory[1][1], "Memory is not the module memory")

            local last  = buffer.len(a.Memory) - 1
            local other = buffer.readu8(b.Memory, last)
            buffer.writeu8(a.Memory, last, (other + 1) % 256)
            check.eq(buffer.readu8(b.Memory, last), other)
        end)

        suite:case(`{name} instances own separate tables`, function(check)
            local a, b = api.new(), api.new()
            check.that(a.WASM ~= b.WASM, "exports are shared")
            check.that(a.ImportTable ~= b.ImportTable, "imports are shared")
            check.that(a.WASM.__indirect_function_table ~= b.WASM.__indirect_function_table, "function table is shared")
        end)
    end

    suite:case("globals stay in their own VM", function(check)
        local a, b = LuauVM.new(), LuauVM.new()
        a:PushNumber(1)
        a:SetGlobal("value")
        check.eq(b:GetGlobal("value"), LuauVM.LuaTypes.LUA_TNIL)
        check.eq(a:GetGlobal("value"), LuauVM.LuaTypes.LUA_TNUMBER)
    end)

    suite:case("callbacks stay in their own VM", function(check)
        local vms = { Harness.NewVM(), Harness.NewVM() }
        for value, vm in vms do
            vm:PushCFunction(function(self)
                self:PushNumber(value)
                return 1
            end, "callback")
            vm:SetGlobal("callback")
        end
        for value, vm in vms do
            Harness.Load(vm, "return callback()")
            vm:Call(0, 1)
            check.eq(vm:ToNumber(-1), value)
        end
    end)

    suite:case("closing a VM leaves the others usable", function(check)
        local a, b = LuauVM.new(), LuauVM.new()
        b:PushString("alive")
        a:Close()
        check.eq(a.State, 0)
        check.eq(b:ToString(-1), "alive")
    end)

    suite:case("child threads share memory and globals with their parent", function(check)
        local vm    = LuauVM.new()
        local child = vm:NewThread()
        check.that(child.Memory == vm.Memory, "child has its own memory")
        child:PushString("shared")
        child:SetGlobal("value")
        vm:GetGlobal("value")
        check.eq(vm:ToString(-1), "shared")
    end)
end)
