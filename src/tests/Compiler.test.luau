--!strict
local test         = require("@std/test")
local Harness      = require("./Harness")
local LuauCompiler = require("../../output/LuauCompiler")

local SOURCE = "local function add(a, b) return a + b end return add(40, 2)"

--// loads bytecode on a new vm and returns its first result
local function execute(bytecode: string): string
    local vm = Harness.NewVM()
    assert(vm:Load(bytecode), "failed to load bytecode")
    vm:Call(0, 1)
    return vm:LToLString(-1)
end

test.suite("Compiler", function(suite)
    local compiler = LuauCompiler.new()

    suite:case("compiles valid source", function(check)
        check.eq(execute(compiler:Compile(SOURCE)), "42")
    end)

    suite:case("compiles empty source", function(check)
        local bytecode = compiler:Compile("")
        check.neq(string.byte(bytecode), 0)
        check.eq(execute(bytecode), "nil")
    end)

    --// bytecode of a failed compilation is a zero byte followed by the message
    suite:case("reports syntax errors with their line", function(check)
        local result = compiler:Compile("local a = 1\nlocal b = = 2")
        check.eq(string.byte(result), 0)
        check.strContains(result, ":2:")
    end)

    suite:case("recovers after a syntax error", function(check)
        compiler:Compile("local =")
        check.eq(execute(compiler:Compile(SOURCE)), "42")
    end)

    for name, source in {
        ["nested parentheses"] = `return {string.rep("(", 1500)}1{string.rep(")", 1500)}`,
        ["nested tables"]      = `return {string.rep("{", 300)}{string.rep("}", 300)}`,
    } do
        suite:case(`reports code that is too complex: {name}`, function(check)
            check.eq(string.byte(compiler:Compile(source)), 0)
            check.eq(execute(compiler:Compile(SOURCE)), "42")
        end)
    end

    suite:case("is deterministic", function(check)
        local first = compiler:Compile(SOURCE)
        check.eq(compiler:Compile(SOURCE), first)
        check.eq(LuauCompiler.new():Compile(SOURCE), first)
    end)

    for optimization = 0, 2 do
        for debug = 0, 2 do
            suite:case(`compiles with optimization {optimization} and debug {debug}`, function(check)
                check.eq(execute(compiler:Compile(SOURCE, { OptimizationLevel = optimization, DebugLevel = debug })), "42")
            end)
        end
    end

    suite:case("optimization level changes the bytecode", function(check)
        check.neq(compiler:Compile(SOURCE, { OptimizationLevel = 0 }), compiler:Compile(SOURCE, { OptimizationLevel = 2 }))
    end)

    suite:case("debug level controls local names", function(check)
        local source = "local distinctive = ... return function() return distinctive end"
        check.strNotContains(compiler:Compile(source, { DebugLevel = 0 }), "distinctive")
        check.strContains(compiler:Compile(source, { DebugLevel = 2 }), "distinctive")
    end)

    suite:case("coverage level adds instructions", function(check)
        check.that(#compiler:Compile(SOURCE, { CoverageLevel = 2 }) > #compiler:Compile(SOURCE), "no coverage instructions")
    end)

    suite:case("accepts vector options", function(check)
        local bytecode = compiler:Compile("return vector.create(1, 2, 3)", {
            VectorLibName        = "vector",
            VectorLibConstructor = "create",
            VectorType           = "vector",
        })
        check.eq(execute(bytecode), "1, 2, 3")
    end)

    suite:case("accepts string array options", function(check)
        --// members of a mutable global can not be imported at load time
        local source = "return library.member"
        check.neq(compiler:Compile(source, { MutableGlobals = { "other", "library" } }), compiler:Compile(source))
        --// calls to a disabled builtin can not be folded
        source = "return math.abs(-1)"
        check.neq(
            compiler:Compile(source, { OptimizationLevel = 2, DisabledBuiltins = { "math.abs" } }),
            compiler:Compile(source, { OptimizationLevel = 2 })
        )
    end)

    suite:case("keeps null bytes in strings", function(check)
        check.eq(execute(compiler:Compile('return "a\\0b"')), "a\0b")
    end)

    suite:case("compile options can only be freed once", function(check)
        local pointer, free = compiler:ConstructCompileOptions({ OptimizationLevel = 2 })
        check.eq(buffer.readi32(compiler.Memory, pointer), 2)
        free()
        check.throws(free)
    end)
end)
