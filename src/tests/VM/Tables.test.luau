--!strict
local test   = require("@std/test")
local LuauVM = require("../../../output/LuauVM")

local LuaTypes = LuauVM.LuaTypes

test.suite("VM.Tables", function(suite)
    suite:case("fields", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        vm:PushNumber(1)
        vm:SetField(1, "a")
        vm:PushNumber(2)
        vm:RawSetField(1, "b")
        check.eq(vm:GetField(1, "a"), LuaTypes.LUA_TNUMBER)
        check.eq(vm:ToNumber(-1), 1)
        check.eq(vm:RawGetField(1, "b"), LuaTypes.LUA_TNUMBER)
        check.eq(vm:ToNumber(-1), 2)
        check.eq(vm:GetField(1, "missing"), LuaTypes.LUA_TNIL)
    end)

    suite:case("keys taken from the stack", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        for _, set in { vm.SetTable, vm.RawSet } do
            vm:PushBoolean(true)
            vm:PushString("value")
            set(vm, 1)
            for _, get in { vm.GetTable, vm.RawGet } do
                vm:PushBoolean(true)
                check.eq(get(vm, 1), LuaTypes.LUA_TSTRING)
                check.eq(vm:ToString(-1), "value")
            end
            vm:ClearTable(1)
            vm:SetTop(1)
        end
    end)

    suite:case("array elements", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        for idx = 1, 3 do
            vm:PushNumber(idx)
            vm:PushNumber(idx * 10)
            vm:RawSet(1)
        end
        check.eq(vm:ObjLen(1), 3)
        vm:RawGetI(1, 2)
        check.eq(vm:ToNumber(-1), 20)
    end)

    --// the binding does not take or forward the index parameter of lua_rawseti
    suite:case("RawSetI writes array elements", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        vm:PushNumber(10)
        local rawSetI = vm.RawSetI :: any
        rawSetI(vm, 1, 1)
        vm:RawGetI(1, 1)
        check.eq(vm:ToNumber(-1), 10)
    end)

    suite:case("pointer keys", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        vm:PushString("value")
        vm:RawSetP(1, 0x1234)
        check.eq(vm:RawGetP(1, 0x1234), LuaTypes.LUA_TSTRING)
        check.eq(vm:RawGetPtagged(1, 0x1234, 1), LuaTypes.LUA_TNIL)
    end)

    suite:case("Next visits every pair", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        for name, value in { a = 1, b = 2, c = 3 } :: { [string]: number } do
            vm:PushNumber(value)
            vm:SetField(1, name)
        end
        local seen = {}
        vm:PushNil()
        while vm:Next(1) == 1 do
            seen[vm:ToString(-2)] = vm:ToNumber(-1)
            vm:Pop(1)
        end
        check.eq(seen, { a = 1, b = 2, c = 3 })
        check.eq(vm:GetTop(), 1)
    end)

    --// wasm i32 results are unsigned in Luau and the binding does not convert them back
    suite:case("RawIter ends with -1", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        check.eq(vm:RawIter(1, 0), -1)
    end)

    suite:case("CloneTable copies and ClearTable empties", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        vm:PushNumber(1)
        vm:SetField(1, "a")
        vm:CloneTable(1)
        vm:ClearTable(1)
        check.eq(vm:GetField(1, "a"), LuaTypes.LUA_TNIL)
        check.eq(vm:GetField(2, "a"), LuaTypes.LUA_TNUMBER)
    end)

    suite:case("read-only flag", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        check.eq(vm:GetReadOnly(1), false)
        vm:SetReadOnly(1, true)
        check.eq(vm:GetReadOnly(1), true)
    end)

    suite:case("metatables", function(check)
        local vm = LuauVM.new()
        vm:NewTable()
        check.eq(vm:GetMetatable(1), 0)
        vm:NewTable()
        vm:PushCFunction(function(self)
            self:PushString("missing " .. self:ToString(2))
            return 1
        end, "index")
        vm:SetField(-2, "__index")
        vm:SetMetatable(1)
        vm:GetField(1, "key")
        check.eq(vm:ToString(-1), "missing key")
        check.eq(vm:RawGetField(1, "key"), LuaTypes.LUA_TNIL)
        check.eq(vm:GetMetatable(1), 1)
    end)

    suite:case("registered metatables", function(check)
        local vm = LuauVM.new()
        check.eq(vm:LNewMetatable("Thing"), true)
        check.eq(vm:LNewMetatable("Thing"), false)
        local pointer = vm:NewUserdata(4)
        check.eq(vm:LGetMetatable("Thing"), LuaTypes.LUA_TTABLE)
        vm:SetMetatable(-2)
        check.eq(vm:LCheckUserdata(-1, "Thing"), pointer)
    end)
end)
