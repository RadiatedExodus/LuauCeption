--!strict

export type Closure = { any }
export type Imports = { [string]: Closure }
export type FunctionTable = { minimum: number, maximum: number, [number]: Closure }
export type Memory = { { buffer } | { number } | number } -- { { buffer }, { currentSize }, maximumSize }
export type WasmModule = {
    __indirect_function_table: FunctionTable,
    memory: Memory,
    [string]: Closure,
}
export type Init = (Imports) -> WasmModule

return true
