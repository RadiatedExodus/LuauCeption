--!strict
local WasmModuleType = require("./WasmModuleType")

local IFTHelper = {}
IFTHelper.__index = IFTHelper

type Closure = WasmModuleType.Closure
type AnyFunction = (...any) -> ...any
export type IFTHelper = typeof(setmetatable({} :: {
    Module: WasmModuleType.WasmModule,
    IFT: WasmModuleType.FunctionTable,
    FirstCallback: number,
}, IFTHelper))

local function dispatch(closure: Closure, ...)
    return closure[2](...)
end

--// the calling state can be another thread than the one which pushed the function
local function dispatchVM(closure: Closure, state: number, ...)
    return closure[2](closure[3]:FromState(state), ...)
end

function IFTHelper.InsertFunction<A..., R...>(self: IFTHelper, fn: ((A...) -> R...), vm: { State: number }?): number
    local ift = self.IFT
    local index = ift.minimum
    ift[index] = { if vm then dispatchVM else dispatch, fn, vm }
    ift.minimum = index + 1
    ift.maximum = math.max(ift.maximum, ift.minimum)
    return index
end

function IFTHelper.GetIndexFromFunction<A..., R...>(self: IFTHelper, fn: ((A...) -> R...), vm: { State: number }?): number?
    for index = self.FirstCallback, self.IFT.minimum - 1 do
        local closure = self.IFT[index]
        if closure[2] == fn and closure[3] == vm then
            return index
        end
    end
    return nil
end

function IFTHelper.GetOrInsertFunction<A..., R...>(self: IFTHelper, fn: ((A...) -> R...) | number, vm: { State: number }?): number
    if typeof(fn) == "number" then return fn end
    return self:GetIndexFromFunction(fn, vm) or self:InsertFunction(fn, vm)
end

function IFTHelper.GetFunctionFromIndex(self: IFTHelper, index: number): AnyFunction?
    local closure = self.IFT[index]
    if closure and (closure[1] == dispatch or closure[1] == dispatchVM) then
        return closure[2]
    end
    return nil
end

return {
    new = function(module: WasmModuleType.WasmModule): IFTHelper
        local ift = module.__indirect_function_table
        return setmetatable({
            Module = module,
            IFT = ift,
            FirstCallback = ift.minimum,
        }, IFTHelper)
    end
}
