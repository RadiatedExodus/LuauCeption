--!strict
local test   = require("@std/test")
local LuauVM = require("../../../output/LuauVM")

local LuaTypes          = LuauVM.LuaTypes
local LuaReferenceMacro = LuauVM.LuaReferenceMacro

test.suite("VM.References", function(suite)
    suite:case("references keep values alive", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        vm:PushString("kept")
        vm:SetField(1, "value")
        local ref = vm:Ref(1)
        vm:SetTop(0)
        vm:GarbageCollector(LuauVM.LuaGCOp.LUA_GCCOLLECT, 0)
        check.eq(vm:GetRef(ref), LuaTypes.LUA_TTABLE)
        vm:GetField(1, "value")
        check.eq(vm:ToString(-1), "kept")
    end)

    suite:case("references are distinct and reused after Unref", function(check)
        local vm = LuauVM.new()
        vm:PushNumber(1)
        vm:PushNumber(2)
        local first, second = vm:Ref(1), vm:Ref(2)
        check.neq(first, second)
        check.eq(vm:Unref(first), LuaReferenceMacro.LUA_NOREF)
        check.eq(vm:Ref(1), first)
        vm:GetRef(second)
        check.eq(vm:ToNumber(-1), 2)
    end)

    suite:case("nil has a fixed reference", function(check)
        local vm = LuauVM.new()
        vm:PushNil()
        check.eq(vm:Ref(1), LuaReferenceMacro.LUA_REFNIL)
    end)
end)
