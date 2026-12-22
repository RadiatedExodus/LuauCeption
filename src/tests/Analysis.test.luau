--!strict
local fs           = require("@std/fs")
local test         = require("@std/test")
local LuauAnalysis = require("../../output/LuauAnalysis")

local MISMATCH = "local x: number = 'a' return x"
local VALID    = "local x: number = 1 return x"

type Files = { [string]: string }

--// new analysis with builtin globals and strict mode, containing files
local function create(newSolver: boolean, files: Files): LuauAnalysis.LuauAnalysis
    local analysis = LuauAnalysis.new()
    analysis:SetStrictMode(true)
    analysis:SetNewSolverMode(newSolver)
    analysis:RegisterDefaultGlobals()
    for name, source in files do
        analysis:AddFile(name, source)
    end
    return analysis
end

for solver, newSolver in { ["old solver"] = false, ["new solver"] = true } :: { [string]: boolean } do
    test.suite(`Analysis ({solver})`, function(suite)
        local function analyze(files: Files): string
            local analysis = create(newSolver, files)
            local result   = analysis:Check("main")
            analysis:Destroy()
            return result
        end

        suite:case("accepts valid source", function(check)
            check.eq(analyze({ main = VALID }), "")
        end)

        suite:case("knows builtin globals", function(check)
            check.eq(analyze({ main = "return math.floor(1.5), string.rep('a', 2)" }), "")
        end)

        suite:case("reports syntax errors", function(check)
            check.strContains(analyze({ main = "local x = " }), "1: Expected identifier")
        end)

        suite:case("reports type mismatches", function(check)
            local result = analyze({ main = MISMATCH })
            check.strContains(result, "number")
            check.strContains(result, "string")
        end)

        suite:case("reports unknown globals", function(check)
            check.strContains(analyze({ main = "return foo" }), "Unknown global 'foo'")
        end)

        suite:case("reports every error with its line", function(check)
            local result = analyze({ main = "local a: number = ''\n\nlocal b: string = 1\nreturn a, b" })
            check.strContains(result, "1: ")
            check.strContains(result, "\n3: ")
        end)

        --// VirtualFileResolver resolves requires written as a global: require(name)
        --// the global itself is still reported as unknown
        suite:case("resolves types across modules", function(check)
            local dependency = "return { value = 1 }"
            local matching   = analyze({ main = "local m = require(dep) local v: number = m.value return v", dep = dependency })
            local mismatched = analyze({ main = "local m = require(dep) local v: string = m.value return v", dep = dependency })
            check.strNotContains(matching, "Unknown require")
            check.strNotContains(matching, "Expected this to be")
            check.strContains(mismatched, "Expected this to be 'string', but got 'number'")
        end)

        suite:case("reports missing modules", function(check)
            check.strContains(analyze({ main = "return require(dep)" }), "Unknown require: dep")
        end)

        suite:case("reports cyclic modules", function(check)
            local result = analyze({
                main = "local dep = require(dep) return { dep = dep }",
                dep  = "local main = require(main) return { main = main }",
            })
            check.strContains(result, "Cyclic")
        end)

        suite:case("reports code that is too complex", function(check)
            local analysis = create(newSolver, { main = `return {string.rep("(", 600)}1{string.rep(")", 600)}`, other = MISMATCH })
            check.strContains(analysis:Check("main"), "too complex")
            check.strContains(analysis:Check("other"), "string")
            analysis:Destroy()
        end)

        suite:case("checks a large program", function(check)
            local result = analyze({ main = fs.readFileToString("extern/luau/bench/tests/chess.lua") })
            check.strContains(result, "Unknown global 'script'")
        end)

        suite:case("rechecks changed source after a reset", function(check)
            local analysis = create(newSolver, { main = MISMATCH })
            check.neq(analysis:Check("main"), "")
            analysis:AddFile("main", VALID)
            analysis:ResetFrontend()
            check.eq(analysis:Check("main"), "")
            analysis:Destroy()
        end)
    end)
end

test.suite("Analysis", function(suite)
    suite:case("has no globals until they are registered", function(check)
        local analysis = LuauAnalysis.new()
        analysis:SetStrictMode(true)
        analysis:AddFile("main", "return math.floor(1)")
        check.strContains(analysis:Check("main"), "Unknown global 'math'")
        analysis:Destroy()
    end)

    suite:case("strict mode reports more than nonstrict mode", function(check)
        local analysis = create(false, { main = "local x = 1 x = 'a' return x" })
        check.neq(analysis:Check("main"), "")
        analysis:SetStrictMode(false)
        analysis:ResetFrontend()
        check.eq(analysis:Check("main"), "")
        analysis:Destroy()
    end)

    suite:case("manages virtual files", function(check)
        local analysis = LuauAnalysis.new()
        check.eq(#analysis:ListFileNames(), 0)
        analysis:AddFile("a", "return 1")
        analysis:AddFile("b", "return 2")
        local names = analysis:ListFileNames()
        table.sort(names)
        check.eq(names, { "a", "b" })
        check.eq(analysis:GetFileSource("a"), "return 1")

        analysis:AddFile("a", "return 3")
        check.eq(analysis:GetFileSource("a"), "return 3")
        analysis:DeleteFile("a")
        check.eq(analysis:ListFileNames(), { "b" })
        analysis:ClearFiles()
        check.eq(#analysis:ListFileNames(), 0)
        analysis:Destroy()
    end)
end)
