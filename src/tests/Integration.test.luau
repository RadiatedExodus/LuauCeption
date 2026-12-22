--!strict
local luau    = require("@std/luau")
local test    = require("@std/test")
local Harness = require("./Harness")
local LuauVM  = require("../../output/LuauVM")

--// each program runs on LuauCeption and natively, the results have to match
local PROGRAMS: { [string]: string } = {
    ["arithmetic"] = "return 7 // 2, -7 // 2, 7 % -3, 2 ^ 10, 1 / 3, 1 / 0, -1 / 0, 0.1 + 0.2, 1e300 * 1e10",
    ["comparison"] = "return 1 < 2, 'a' < 'b', 'Z' < 'a', 1 == 1.0, 'a' .. 1 == 'a1', not nil",
    ["recursion"] = "local function fib(n) return if n < 2 then n else fib(n - 1) + fib(n - 2) end return fib(18)",
    ["closures"] = [[
        local function counter() local n = 0 return function() n += 1 return n end end
        local a, b = counter(), counter()
        a() a()
        return a(), b()
    ]],
    ["varargs"] = [[
        local function f(...) return select("#", ...), select(-1, ...) end
        return f(1, nil, 3), (f(nil, nil)), table.pack(f(1)).n
    ]],
    ["metatables"] = [[
        local V = {}
        V.__index = V
        V.__add = function(a, b) return setmetatable({ x = a.x + b.x }, V) end
        V.__eq = function(a, b) return a.x == b.x end
        V.__lt = function(a, b) return a.x < b.x end
        V.__len = function() return 99 end
        V.__call = function(self, y) return self.x * y end
        V.__tostring = function(self) return `V({self.x})` end
        local a, b = setmetatable({ x = 1 }, V), setmetatable({ x = 2 }, V)
        return tostring(a + b), a == b, a < b, #a, b(21)
    ]],
    ["sorting"] = [[
        local t, seed = {}, 1
        for i = 1, 500 do seed = (seed * 16807) % 2147483647 t[i] = seed end
        table.sort(t, function(a, b) return a > b end)
        for i = 2, #t do if t[i - 1] < t[i] then return false end end
        return true, t[1], t[500]
    ]],
    ["generalized iteration"] = [[
        local sum, keys = 0, {}
        for k, v in { a = 1, b = 2, c = 3 } do sum += v table.insert(keys, k) end
        table.sort(keys)
        return sum, table.concat(keys)
    ]],
    ["strings"] = [[
        return ("hello world"):gsub("o", "0"), ("k=v"):match("(%w)=(%w)"), ("%5.2f|%x|%q"):format(3.14159, 255, "a\n"),
            ("abc"):rep(3, "-"), ("abc"):reverse(), ("a,b,c"):split(",")[2], ("äö"):len(), utf8.len("äö")
    ]],
    ["buffers"] = [[
        local b = buffer.create(16)
        buffer.writei32(b, 0, -5)
        buffer.writef64(b, 8, math.pi)
        return buffer.readi32(b, 0), buffer.readu32(b, 0), buffer.readf64(b, 8), buffer.readu8(b, 3)
    ]],
    ["bit operations"] = "return bit32.bxor(0xF0F0, 0xFFFF), bit32.lshift(1, 31), bit32.arshift(-8, 1), bit32.countlz(1), bit32.byteswap(0x01020304)",
    ["math"] = "return math.floor(-1.5), math.round(2.5), math.clamp(5, 1, 3), math.sqrt(2), math.sin(1), math.exp(1), math.log(8, 2), math.noise(0.5, 0.25)",
    ["vectors"] = "local v = vector.create(1, 2, 3) return v * 2 + vector.one, vector.dot(v, v), vector.cross(v, vector.one), vector.magnitude(v)",
    ["coroutines"] = [[
        local gen = coroutine.wrap(function(a) for i = 1, 3 do a += coroutine.yield(a * i) end return "done" end)
        return gen(1), gen(2), gen(3), gen(4)
    ]],
    ["large tables"] = [[
        local t = table.create(20000, 1)
        for i = 1, #t do t[i] = i end
        local sum = 0
        for _, v in t do sum += v end
        return #t, sum
    ]],
    ["large strings"] = "local s = string.rep('0123456789', 20000) return #s, s:sub(-5), #(s .. s), s:find('90', 1, true)",
}

test.suite("Integration", function(suite)
    for name, source in PROGRAMS do
        suite:case(`matches native Luau: {name}`, function(check)
            local native   = table.pack((luau.load(luau.compile(source)) :: any)())
            local expected = {}
            for idx = 1, native.n do
                expected[idx] = tostring(native[idx])
            end
            check.eq(Harness.Run(source), expected)
        end)
    end

    suite:case("survives creating and closing many VMs", function(check)
        for idx = 1, 25 do
            local vm = Harness.NewVM()
            Harness.Load(vm, "return ... + 1")
            vm:PushNumber(idx)
            vm:Call(1, 1)
            check.eq(vm:ToNumber(-1), idx + 1)
            vm:Close()
        end
    end)

    suite:case("survives thousands of host calls", function(check)
        local vm    = Harness.NewVM()
        local calls = 0
        vm:PushCFunction(function()
            calls += 1
            return 0
        end, "tick")
        vm:SetGlobal("tick")
        Harness.Load(vm, "for _ = 1, 5000 do tick() end")
        vm:Call(0, 0)
        check.eq(calls, 5000)
        check.eq(vm:GetTop(), 0)
    end)

    suite:case("memory returns to its baseline after garbage collection", function(check)
        local vm = Harness.NewVM()
        local function used(): number
            vm:GarbageCollector(LuauVM.LuaGCOp.LUA_GCCOLLECT, 0)
            return vm:TotalBytes(-1)
        end
        local function churn()
            Harness.Load(vm, "for i = 1, 2000 do local _ = { i, tostring(i) } end")
            vm:Call(0, 0)
        end
        churn()
        local baseline = used()
        for _ = 1, 5 do
            churn()
        end
        check.that(used() <= baseline + 1024, `grew from {baseline} to {used()} bytes`)
    end)
end)
