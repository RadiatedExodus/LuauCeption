--!strict
local WasmModule      = require("./Support/WasmModuleType")
local HelperInit      = require("./Support/Helper")
local ImportTableInit = require("./Support/ImportTable")
local IFTHelper       = require("./Support/IFTHelper")
local SpiderRuntime   = require("./Support/SpiderRuntime")

local LuauCompiler = {}
LuauCompiler.__index = LuauCompiler

export type LuauCompileOptions = {
    OptimizationLevel: number?,
    DebugLevel:        number?,
    TypeInfoLevel:     number?,
    CoverageLevel:     number?,

    VectorLibName:        string?,
    VectorLibConstructor: string?,
    VectorType:           string?,
    VectorPrecision:      number?,

    MutableGlobals:   { string }?,
    UserdataTypes:    { string }?,

    LibrariesWithKnownMembers:     { string }?,
    LibraryMemberTypeCallback:     number?, --// int (*lua_LibraryMemberTypeCallback)(const char* library, const char* member);
    LibraryMemberConstantCallback: number?, --// void (*lua_LibraryMemberConstantCallback)(const char* library, const char* member, lua_CompileConstant* constant);

    DisabledBuiltins: { string }?,
}

export type LuauCompiler = typeof(setmetatable({} :: {
    IndirectFunctions: IFTHelper.IFTHelper,
    ConstantStrings: { number },
    WASM:            WasmModule.WasmModule,
    Memory:          buffer,
    ImportTable:     WasmModule.Imports,
    Helper:          typeof(HelperInit(nil :: any)),
}, LuauCompiler))

function LuauCompiler.Compile(self: LuauCompiler, source: string, options: LuauCompileOptions | number | nil): string
    local srcPtr = self.Helper.CreateString(source)
    local bcsPtr = self.Helper.WasmClosureCall(self.WASM.malloc, 8)
    
    local compileOptsPtr: number?
    local freeCompOpts:   () -> ()
    if (typeof(options) == "table") then
        compileOptsPtr, freeCompOpts = self:ConstructCompileOptions(options)
    else
        compileOptsPtr = options
    end

    local bcPtr        = self.Helper.WasmClosureCall(self.WASM.luau_compile, srcPtr, #source, compileOptsPtr or 0, bcsPtr)
    local bytecodeSize = buffer.readi32(self.Memory, bcsPtr)
    local bytecode     = buffer.readstring(self.Memory, bcPtr, bytecodeSize)
    
    for _, ptr in self.ConstantStrings do
        self.Helper.WasmClosureCall(self.WASM.free, ptr)
    end
    table.clear(self.ConstantStrings)
    
    self.Helper.WasmClosureCall(self.WASM.free, srcPtr)
    self.Helper.WasmClosureCall(self.WASM.free, bcsPtr)
    self.Helper.WasmClosureCall(self.WASM.free, bcPtr)
    if (freeCompOpts) then freeCompOpts() end
    return bytecode
end

function LuauCompiler.ConstructCompileOptions(self: LuauCompiler, options: LuauCompileOptions): (number, () -> ())
    local ptr   = self.Helper.WasmClosureCall(self.WASM.malloc, 56)
    local freed = false

    local vlnPtr = if (options.VectorLibName) then        self.Helper.CreateString(options.VectorLibName)        else 0
    local vlcPtr = if (options.VectorLibConstructor) then self.Helper.CreateString(options.VectorLibConstructor) else 0
    local vtPtr  = if (options.VectorType) then           self.Helper.CreateString(options.VectorType)           else 0

    local mgPtr   = if (options.MutableGlobals)            then self.Helper.CreateStringArray(options.MutableGlobals)            else 0
    local utPtr   = if (options.UserdataTypes)             then self.Helper.CreateStringArray(options.UserdataTypes)             else 0
    local lwkmPtr = if (options.LibrariesWithKnownMembers) then self.Helper.CreateStringArray(options.LibrariesWithKnownMembers) else 0
    local dbPtr   = if (options.DisabledBuiltins)          then self.Helper.CreateStringArray(options.DisabledBuiltins)          else 0

    --// struct lua_CompileOptions (see luau/Compiler/include/luacode.h)
    buffer.writei32(self.Memory, ptr + 0,  options.OptimizationLevel or 1)             --// int optimizationLevel
    buffer.writei32(self.Memory, ptr + 4,  options.DebugLevel        or 1)             --// int debugLevel
    buffer.writei32(self.Memory, ptr + 8,  options.TypeInfoLevel     or 0)             --// int typeInfoLevel
    buffer.writei32(self.Memory, ptr + 12, options.CoverageLevel     or 0)             --// int coverageLevel
    buffer.writei32(self.Memory, ptr + 16, vlnPtr)                                     --// const char* vectorLib
    buffer.writei32(self.Memory, ptr + 20, vlcPtr)                                     --// const char* vectorCtor
    buffer.writei32(self.Memory, ptr + 24, vtPtr)                                      --// const char* vectorType
    buffer.writei32(self.Memory, ptr + 28, options.VectorPrecision   or 0)             --// int vectorPrecision
    buffer.writei32(self.Memory, ptr + 32, mgPtr)                                      --// const char* const* mutableGlobals
    buffer.writei32(self.Memory, ptr + 36, utPtr)                                      --// const char* const* userdataTypes
    buffer.writei32(self.Memory, ptr + 40, lwkmPtr)                                    --// const char* const* librariesWithKnownMembers
    buffer.writei32(self.Memory, ptr + 44, options.LibraryMemberTypeCallback     or 0) --// lua_LibraryMemberTypeCallback libraryMemberTypeCb
    buffer.writei32(self.Memory, ptr + 48, options.LibraryMemberConstantCallback or 0) --// lua_LibraryMemberConstantCallback libraryMemberConstantCb
    buffer.writei32(self.Memory, ptr + 52, dbPtr)                                      --// const char* const* disabledBuiltins

    local function freeCompileOptions()
        assert(not freed, "compile options already freed")
        freed = true
        self.Helper.WasmClosureCall(self.WASM.free, ptr)
        self.Helper.WasmClosureCall(self.WASM.free, vlnPtr)
        self.Helper.WasmClosureCall(self.WASM.free, vlcPtr)
        self.Helper.WasmClosureCall(self.WASM.free, vtPtr)
        if mgPtr ~= 0 then self.Helper.FreeStringArray(mgPtr) end
        if utPtr ~= 0 then self.Helper.FreeStringArray(utPtr) end
        if lwkmPtr ~= 0 then self.Helper.FreeStringArray(lwkmPtr) end
        if dbPtr ~= 0 then self.Helper.FreeStringArray(dbPtr) end
        return
    end

    return ptr, freeCompileOptions
end

function LuauCompiler.SetCompileConstantNil(self: LuauCompiler, constant: number)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_nil, constant)
    return
end

function LuauCompiler.SetCompileConstantBoolean(self: LuauCompiler, constant: number, b: boolean)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_boolean, constant, if b then 1 else 0)
    return
end

function LuauCompiler.SetCompileConstantNumber(self: LuauCompiler, constant: number, n: number)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_number, constant, n)
    return
end

function LuauCompiler.SetCompileConstantVector(self: LuauCompiler, constant: number, x: number, y: number, z: number, w: number)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_vector, constant, SpiderRuntime.into_bits_f32(x), SpiderRuntime.into_bits_f32(y), SpiderRuntime.into_bits_f32(z), SpiderRuntime.into_bits_f32(w))
    return
end

function LuauCompiler.SetCompileConstantVectord(self: LuauCompiler, constant: number, x: number, y: number, z: number, w: number)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_vectord, constant, x, y, z, w)
    return
end

function LuauCompiler.SetCompileConstantString(self: LuauCompiler, constant: number, s: string)
    local sPtr = self.Helper.CreateString(s)
    table.insert(self.ConstantStrings, sPtr)
    self.Helper.WasmClosureCall(self.WASM.luau_set_compile_constant_string, constant, sPtr, #s)
    return
end

return {
    new = function(): LuauCompiler
        local importOk: boolean, init: WasmModule.Init = pcall(require, "./Modules/CompilerModule")
        assert(importOk, `failed to import webassembly module: {init}`)

        local module, helper, importTable = ImportTableInit(init)

        return setmetatable({
            IndirectFunctions = IFTHelper.new(module),
            ConstantStrings   = {},
            WASM              = module,
            Memory            = (module.memory[1] :: {buffer})[1],
            ImportTable       = importTable,
            Helper            = helper,
        }, LuauCompiler)
    end
}