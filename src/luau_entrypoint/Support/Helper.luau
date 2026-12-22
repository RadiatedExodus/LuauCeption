--!strict
local WasmModuleType = require("./WasmModuleType")

--// Spider can return internal state after the call result
local function WasmClosureCall(closure: WasmModuleType.Closure, ...: any): any
    return (closure[1](closure, ...))
end

return function(module: WasmModuleType.WasmModule)
    local memory = (module.memory[1] :: {buffer})[1]
    local malloc, free, strlen = module.malloc, module.free, module.strlen

    local function CreateString(str: string): number
        local strPtr = WasmClosureCall(malloc, #str + 1)
        buffer.writestring(memory, strPtr, str)
        buffer.writei8(memory, strPtr + #str, 0)
        return strPtr
    end

    local function CreateStringArray(array: {string}): number
        local arrayLength = #array
        local arrayPtr = WasmClosureCall(malloc, (arrayLength + 1) * 4)

        for idx = 0, (arrayLength - 1) do
            local strVal = array[idx + 1]
            local strLen = #strVal
            local strPtr = WasmClosureCall(malloc, strLen + 1)
            buffer.writestring(memory, strPtr, strVal)
            buffer.writei8(memory, strPtr + strLen, 0)
            buffer.writei32(memory, arrayPtr + (idx * 4), strPtr)
        end

        buffer.writei32(memory, arrayPtr + (arrayLength * 4), 0)
        return arrayPtr
    end

    local function CreateVectorFloatArray(array: {number}): number
        local arrayPtr = WasmClosureCall(malloc, 12)
        buffer.writef32(memory, arrayPtr,     array[1])
        buffer.writef32(memory, arrayPtr + 4, array[2])
        buffer.writef32(memory, arrayPtr + 8, array[3])
        return arrayPtr
    end

    local function CreateStub(ret: number, name: string): (...any) -> (number)
        return function(...)
            print(`stub: {name} called -> {ret}`)
            return ret
        end
    end

    local function FreeStringArray(arrayPtr: number)
        local position = 0
        while true do
            local strPtr = buffer.readi32(memory, arrayPtr + position)
            if (strPtr == 0) then break end
            WasmClosureCall(free, strPtr)
            position += 4
        end
        WasmClosureCall(free, arrayPtr)
        return
    end

    local function ReadString(ptr: number): string
        return buffer.readstring(memory, ptr, WasmClosureCall(strlen, ptr))
    end

    local function ReadStringArray(arrayPtr: number): {string}
        local parsed   = {} :: {string}
        local position = 0
        while true do
            local strPtr = buffer.readi32(memory, arrayPtr + position)
            if (strPtr == 0) then break end
            table.insert(parsed, ReadString(strPtr))
            position += 4
        end
        return parsed
    end

    local function ReadVectorFloatArray(arrayPtr: number): {number}
        return {
            buffer.readf32(memory, arrayPtr),
            buffer.readf32(memory, arrayPtr + 4),
            buffer.readf32(memory, arrayPtr + 8),
        }
    end

    local function GetTaskLibrary(): typeof(require("@lune/task"))?
        if (task) then return task end
        local ok, res = pcall(require, "@lune/task")
        if (ok) then return res end
        return nil
    end

    local function ExtractZone(timezoneOffset: number): string
    local sign      = if (timezoneOffset >= 0) then "-" else "+"
    local absOffset = math.abs(timezoneOffset)
    local hours     = string.format("%02d", math.floor(absOffset / 60))
    local minutes   = string.format("%02d", absOffset % 60)
    return `UTC{sign}{hours}{minutes}`
end

    return {
        WasmClosureCall        = WasmClosureCall,
        CreateString           = CreateString,
        CreateStringArray      = CreateStringArray,
        CreateVectorFloatArray = CreateVectorFloatArray,
        CreateStub             = CreateStub,
        FreeStringArray        = FreeStringArray,
        ReadString             = ReadString,
        ReadStringArray        = ReadStringArray,
        ReadVectorFloatArray   = ReadVectorFloatArray,
        GetTaskLibrary         = GetTaskLibrary,
        ExtractZone            = ExtractZone,
    }
end
