--!strict
local test    = require("@std/test")
local Harness = require("../Harness")
local LuauVM  = require("../../../output/LuauVM")

local LuaStatus = LuauVM.LuaStatus

local FAILURES = {
    { name = "error with a string",      source = "error('message', 0)",          message = "message" },
    { name = "error with a position",    source = "\nerror('message')",           message = "test:2: message" },
    { name = "failed assert",            source = "assert(false, 'message')",     message = "message" },
    { name = "indexing nil",             source = "local x = nil return x.field", message = "attempt to index nil with 'field'" },
    { name = "calling nil",              source = "missing()",                    message = "attempt to call a nil value" },
    { name = "arithmetic on nil",        source = "local x = nil return x + 1",   message = "attempt to perform arithmetic (add) on nil and number" },
    { name = "missing method",           source = "return ('x'):missing()",       message = "attempt to call missing method 'missing' of string" },
    { name = "invalid library argument", source = "return math.floor('x')",       message = "invalid argument #1 to 'floor'" },
    { name = "writing a frozen table",   source = "table.freeze({}).x = 1",       message = "attempt to modify a readonly table" },
    { name = "stack overflow",           source = "local function f() return 1 + f() end f()", message = "stack overflow" },
}

test.suite("VM.Errors", function(suite)
    for _, failure in FAILURES do
        suite:case(`ProtectedCall catches {failure.name}`, function(check)
            local vm = Harness.NewVM()
            Harness.Load(vm, failure.source)
            check.eq(vm:ProtectedCall(0, 0), LuaStatus.LUA_ERRRUN)
            check.strContains(vm:ToString(-1), failure.message)
        end)
    end

    suite:case("ProtectedCall catches error with a table", function(check)
        local vm = Harness.NewVM()
        Harness.Load(vm, "error({ code = 7 })")
        check.eq(vm:ProtectedCall(0, 0), LuaStatus.LUA_ERRRUN)
        vm:GetField(-1, "code")
        check.eq(vm:ToNumber(-1), 7)
    end)

    suite:case("ProtectedCall runs the error handler", function(check)
        local vm = Harness.NewVM()
        vm:PushCFunction(function(self)
            self:PushString("handled " .. self:ToString(1))
            return 1
        end, "handler")
        Harness.Load(vm, "error('message', 0)")
        check.eq(vm:ProtectedCall(0, 0, 1), LuaStatus.LUA_ERRRUN)
        check.eq(vm:ToString(-1), "handled message")
    end)

    suite:case("pcall catches errors", function(check)
        check.eq(Harness.Run("return pcall(error, 'message')"), { "false", "message" })
    end)

    suite:case("coroutine errors reach the resumer", function(check)
        check.eq(Harness.Run("return coroutine.resume(coroutine.create(function() error('message', 0) end))"), { "false", "message" })
    end)

    suite:case("host functions can raise with Error", function(check)
        local vm = Harness.NewVM()
        vm:PushCFunction(function(self)
            self:PushString("message")
            self:Error()
            return 0
        end, "fail")
        check.eq(vm:ProtectedCall(0, 0), LuaStatus.LUA_ERRRUN)
        check.eq(vm:ToString(-1), "message")
    end)

    suite:case("argument checks raise", function(check)
        local vm = Harness.NewVM()
        vm:PushCFunction(function(self)
            self:LCheckNumber(1)
            return 0
        end, "fail")
        check.eq(vm:ProtectedCall(0, 0), LuaStatus.LUA_ERRRUN)
        check.strContains(vm:ToString(-1), "missing argument #1")
    end)

    suite:case("nested host stack usage", function(check)
        check.eq(Harness.Run([[
            local function f(n) return if n == 0 then "done" else (("a"):gsub("a", function() return f(n - 1) end)) end
            return f(150)
        ]]), { "done" })

        local vm = Harness.NewVM()
        Harness.Load(vm, "local function f() return (('a'):gsub('a', f)) end return f()")
        check.eq(vm:ProtectedCall(0, 0), LuaStatus.LUA_ERRRUN)
        check.strContains(vm:ToString(-1), "stack overflow")
    end)

    suite:case("pcall and xpcall pass results through", function(check)
        check.eq(Harness.Run("return pcall(function(...) return ... end, 1, 2)"), { "true", "1", "2" })
        check.eq(Harness.Run("return xpcall(function() return 1 end, function() return 2 end)"), { "true", "1" })
    end)

    suite:case("errors thrown by host functions reach the host", function(check)
        local vm = Harness.NewVM()
        vm:PushCFunction(function(): number
            error("host failure", 0)
        end, "fail")
        local ok, err = pcall(vm.ProtectedCall, vm, 0, 0, 0)
        check.eq(ok, false)
        check.eq(err, "host failure")
    end)

    suite:case("LTraceback includes the message and position", function(check)
        local vm = Harness.NewVM()
        vm:PushCFunction(function(self)
            self:LTraceback(self, "message", 0)
            return 1
        end, "traced")
        vm:SetGlobal("traced")
        Harness.Load(vm, "local trace = traced()\nreturn trace")
        vm:Call(0, 1)
        check.strContains(vm:ToString(-1), "message\n")
        check.strContains(vm:ToString(-1), "test:1")
    end)
end)
