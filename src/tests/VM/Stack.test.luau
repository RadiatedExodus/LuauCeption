--!strict
local test   = require("@std/test")
local LuauVM = require("../../../output/LuauVM")

--// new vm with the numbers 1..count on the stack
local function filled(count: number): LuauVM.LuauVM
    local vm = LuauVM.new()
    for value = 1, count do
        vm:PushNumber(value)
    end
    return vm
end

local function contents(vm: LuauVM.LuauVM): { number }
    local values = {}
    for idx = 1, vm:GetTop() do
        values[idx] = vm:ToNumber(idx)
    end
    return values
end

test.suite("VM.Stack", function(suite)
    suite:case("push and pop", function(check)
        local vm = filled(3)
        check.eq(vm:GetTop(), 3)
        vm:Pop(2)
        check.eq(contents(vm), { 1 })
    end)

    suite:case("SetTop shrinks and fills with nil", function(check)
        local vm = filled(3)
        vm:SetTop(1)
        vm:SetTop(2)
        check.eq(vm:GetTop(), 2)
        check.that(vm:IsTypeNil(2), "expected nil")
    end)

    suite:case("negative indices", function(check)
        local vm = filled(3)
        check.eq(vm:ToNumber(-1), 3)
        check.eq(vm:ToNumber(-3), 1)
        check.eq(vm:AbsIndex(-1), 3)
        check.eq(vm:AbsIndex(2), 2)
    end)

    suite:case("PushValue", function(check)
        local vm = filled(3)
        vm:PushValue(1)
        check.eq(contents(vm), { 1, 2, 3, 1 })
    end)

    suite:case("Insert", function(check)
        local vm = filled(3)
        vm:Insert(1)
        check.eq(contents(vm), { 3, 1, 2 })
    end)

    suite:case("Remove", function(check)
        local vm = filled(3)
        vm:Remove(1)
        check.eq(contents(vm), { 2, 3 })
    end)

    suite:case("Replace", function(check)
        local vm = filled(3)
        vm:Replace(1)
        check.eq(contents(vm), { 3, 2 })
    end)

    suite:case("CheckStack grows the stack within its limit", function(check)
        local vm = LuauVM.new()
        check.eq(vm:CheckStack(1000), 1)
        for value = 1, 1000 do
            vm:PushNumber(value)
        end
        check.eq(vm:ToNumber(1000), 1000)
        check.eq(vm:CheckStack(LuauVM.LuaConfigConstants.LUAI_MAXCSTACK + 1), 0)
    end)

    suite:case("XMove and XPush between threads", function(check)
        local vm    = LuauVM.new()
        local child = vm:NewThread()
        vm:PushNumber(2)
        vm:PushNumber(3)
        child:XMove(vm, 1)
        check.eq(vm:GetTop(), 2)
        check.eq(contents(child), { 3 })
        child:XPush(vm, 2)
        check.eq(vm:GetTop(), 2)
        check.eq(contents(child), { 3, 2 })
    end)

    suite:case("pseudo indices", function(check)
        local vm = LuauVM.new()
        check.that(vm:IsPsuedo(LuauVM.LuaStack.LUA_REGISTRYINDEX), "registry")
        check.that(vm:IsPsuedo(vm:UpvalueIndex(1)), "upvalue")
        check.that(not vm:IsPsuedo(-1), "stack index")
    end)
end)
