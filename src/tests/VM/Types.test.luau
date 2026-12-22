--!strict
local test    = require("@std/test")
local Harness = require("../Harness")
local LuauVM  = require("../../../output/LuauVM")

local LuaTypes = LuauVM.LuaTypes

local PUSHES: { { name: string, type: number, push: (LuauVM.LuauVM) -> () } } = {
    { name = "nil",      type = LuaTypes.LUA_TNIL,           push = function(vm) vm:PushNil() end },
    { name = "boolean",  type = LuaTypes.LUA_TBOOLEAN,       push = function(vm) vm:PushBoolean(true) end },
    { name = "userdata", type = LuaTypes.LUA_TLIGHTUSERDATA, push = function(vm) vm:PushLightUserdata(1) end },
    { name = "number",   type = LuaTypes.LUA_TNUMBER,        push = function(vm) vm:PushNumber(1) end },
    { name = "vector",   type = LuaTypes.LUA_TVECTOR,        push = function(vm) vm:PushVector(1, 2, 3) end },
    { name = "string",   type = LuaTypes.LUA_TSTRING,        push = function(vm) vm:PushString("a") end },
    { name = "table",    type = LuaTypes.LUA_TTABLE,         push = function(vm) vm:NewTable() end },
    { name = "function", type = LuaTypes.LUA_TFUNCTION,      push = function(vm) vm:PushCFunction(function() return 0 end, "f") end },
    { name = "userdata", type = LuaTypes.LUA_TUSERDATA,      push = function(vm) vm:NewUserdata(4) end },
    { name = "thread",   type = LuaTypes.LUA_TTHREAD,        push = function(vm) vm:PushThread() end },
    { name = "buffer",   type = LuaTypes.LUA_TBUFFER,        push = function(vm) vm:NewBuffer(4) end },
}

test.suite("VM.Types", function(suite)
    for _, entry in PUSHES do
        suite:case(`type tag {entry.type} is {entry.name}`, function(check)
            local vm = LuauVM.new()
            entry.push(vm)
            check.eq(vm:Type(1), entry.type)
            check.eq(vm:TypeName(entry.type), entry.name)
            check.eq(vm:LTypeName(1), entry.name)
        end)
    end

    suite:case("numbers", function(check)
        local vm = LuauVM.new()
        for _, value in { 0, -5, 0.1, 1e308, math.huge, -math.huge, 2 ^ 53 } do
            vm:PushNumber(value)
            check.eq(vm:ToNumber(-1), value)
        end
        vm:PushNumber(0 / 0)
        local nan = vm:ToNumber(-1)
        check.that(nan ~= nan, "expected nan")
        vm:PushInteger(-5)
        check.eq(vm:ToNumber(-1), -5)
        vm:PushUnsigned(4294967295)
        check.eq(vm:ToUnsigned(-1), 4294967295)
    end)

    suite:case("number conversion", function(check)
        local vm = LuauVM.new()
        vm:PushString("12.5")
        vm:PushString("abc")
        local ok, value = vm:ToNumberX(1)
        check.that(ok, "expected a conversion")
        check.eq(value, 12.5)
        check.that(not vm:ToNumberX(2), "expected no conversion")
        check.that(vm:IsNumber(1) and not vm:IsNumber(2), "IsNumber")
    end)

    suite:case("booleans", function(check)
        local vm = LuauVM.new()
        vm:PushBoolean(true)
        vm:PushBoolean(false)
        vm:PushNil()
        vm:PushNumber(0)
        check.eq({ vm:ToBoolean(1), vm:ToBoolean(2), vm:ToBoolean(3), vm:ToBoolean(4) }, { true, false, false, true })
    end)

    suite:case("strings", function(check)
        local vm = LuauVM.new()
        for _, value in { "", "hello", "äö", string.rep("x", 10000) } do
            vm:PushString(value)
            check.eq(vm:ToString(-1), value)
            check.eq(vm:StringLength(-1), #value)
        end
        vm:PushLiteral("a\0b")
        check.eq(vm:ToString(-1), "a\0b")
    end)

    suite:case("LToLString formats every value", function(check)
        local vm = LuauVM.new()
        vm:PushNil()
        check.eq(vm:LToLString(-1), "nil")
        vm:PushBoolean(true)
        check.eq(vm:LToLString(-1), "true")
        vm:PushNumber(1.5)
        check.eq(vm:LToLString(-1), "1.5")
        vm:PushVector(1, 2, 3)
        check.eq(vm:LToLString(-1), "1, 2, 3")
    end)

    suite:case("vectors", function(check)
        local vm = LuauVM.new()
        vm:PushVector(1.5, -2, 0)
        check.eq({ vm:ToVector(1) }, { 1.5, -2, 0 })
    end)

    suite:case("buffers", function(check)
        local vm      = Harness.NewVM()
        local pointer = vm:NewBuffer(4)
        buffer.writei32(vm.Memory, pointer, 1234)
        check.eq({ vm:ToBuffer(1) }, { pointer, 4 })
        vm:SetGlobal("data")
        Harness.Load(vm, "return buffer.readi32(data, 0)")
        vm:Call(0, 1)
        check.eq(vm:ToNumber(-1), 1234)
    end)

    suite:case("tagged userdata", function(check)
        local vm      = LuauVM.new()
        local pointer = vm:NewUserdataTagged(8, 5)
        check.that(vm:IsUserdata(1), "IsUserdata")
        check.eq(vm:ToUserdata(1), pointer)
        check.eq(vm:UserdataTag(1), 5)
        check.eq(vm:ToUserdataTagged(1, 5), pointer)
        check.eq(vm:ToUserdataTagged(1, 6), 0)
        vm:SetUserdataTag(1, 6)
        check.eq(vm:UserdataTag(1), 6)
    end)

    suite:case("tagged light userdata", function(check)
        local vm = LuauVM.new()
        vm:PushLightUserdataTagged(0x1234, 7)
        check.eq(vm:LightUserdataTag(1), 7)
        check.eq(vm:ToLightUserdataTagged(1, 7), 0x1234)
        check.eq(vm:ToLightUserdataTagged(1, 8), 0)
        vm:SetLightUserdataName(7, "handle")
        check.eq(vm:GetLightUserdataName(7), "handle")
    end)

    suite:case("comparison", function(check)
        local vm = LuauVM.new()
        vm:PushNumber(1)
        vm:PushNumber(2)
        vm:PushNumber(1)
        check.that(vm:Equal(1, 3) and vm:RawEqual(1, 3), "equal")
        check.that(not vm:Equal(1, 2) and not vm:RawEqual(1, 2), "not equal")
        check.that(vm:LessThan(1, 2) and not vm:LessThan(2, 1), "less than")
    end)

    suite:case("argument helpers", function(check)
        local vm = LuauVM.new()
        vm:PushNumber(1)
        vm:PushString("b")
        check.eq(vm:LCheckNumber(1), 1)
        check.eq(vm:LCheckLString(2), "b")
        check.eq(vm:LCheckOption(2, "a", { "a", "b" }), 1)
        check.eq(vm:LOptionalNumber(3, 9), 9)
        check.eq(vm:LOptionalLString(3, "default"), "default")
        check.eq(vm:LOptionalBoolean(3, true), true)
        check.eq({ vm:LOptionalVector(3, 1, 2, 3) }, { 1, 2, 3 })
    end)

    --// wasm i32 results are unsigned in Luau and these bindings do not convert them back
    suite:case("Type is LUA_TNONE past the top", function(check)
        check.eq(LuauVM.new():Type(1), LuaTypes.LUA_TNONE)
    end)

    suite:case("IsTypeNoneOrNil past the top", function(check)
        check.that(LuauVM.new():IsTypeNoneOrNil(1), "expected true")
    end)

    suite:case("ToInteger keeps the sign", function(check)
        local vm = LuauVM.new()
        vm:PushInteger(-5)
        check.eq(vm:ToInteger(1), -5)
    end)

    suite:case("LCheckInteger keeps the sign", function(check)
        local vm = LuauVM.new()
        vm:PushInteger(-5)
        check.eq(vm:LCheckInteger(1), -5)
    end)

    suite:case("UserdataTag is -1 for other types", function(check)
        local vm = LuauVM.new()
        vm:PushNil()
        check.eq(vm:UserdataTag(1), -1)
    end)
end)
