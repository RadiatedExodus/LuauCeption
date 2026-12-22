--!strict
--// shared helpers for the *.test.luau files
local LuauCompiler = require("../../output/LuauCompiler")
local LuauVM       = require("../../output/LuauVM")

local compiler = LuauCompiler.new()

local Harness = {}

--// new vm with the standard libraries opened
function Harness.NewVM(): LuauVM.LuauVM
    local vm = LuauVM.new()
    vm:LOpenLibs()
    return vm
end

--// compiles source and pushes the resulting function
function Harness.Load(vm: LuauVM.LuauVM, source: string)
    assert(vm:Load(compiler:Compile(source), "=test"), "failed to load source")
    return
end

--// runs source on a new vm and returns every result converted with tostring
function Harness.Run(source: string): { string }
    local vm = Harness.NewVM()
    Harness.Load(vm, source)
    local status = vm:ProtectedCall(0, -1)
    assert(status == LuauVM.LuaStatus.LUA_OK, `call failed with status {status}`)
    local results = {}
    for idx = 1, vm:GetTop() do
        results[idx] = vm:LToLString(idx)
        vm:Pop(1)
    end
    return results
end

return Harness
