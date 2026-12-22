--!strict
local WasmModuleType = require("./WasmModuleType")

return function(module: WasmModuleType.WasmModule)
    local memory = (module.memory[1] :: {buffer})[1]
    local malloc, free, strlen = module.malloc, module.free, module.strlen
    
    local function WasmClosureCall(closure: WasmModuleType.Closure, ...: any): any
        return (closure[1](closure, ...)) --// Spider can return internal state after the call result
    end

    local function ToSigned(value: number): number
        return if value >= 0x80000000 then value - 0x100000000 else value
    end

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

    --// packs the arguments of a printf style format, C receives variadic arguments as a pointer to them
    local function CreateVariadicArguments(fmt: string, ...: any): (number, () -> ())
        local arguments = { ... }
        local argsPtr   = WasmClosureCall(malloc, #arguments * 8 + 8)
        local strings   = {} :: { number }
        local index     = 0
        local offset    = 0

        local function writeInteger(value: any)
            if typeof(value) == "string" then
                value = CreateString(value)
                table.insert(strings, value)
            end
            buffer.writei32(memory, argsPtr + offset, value)
            offset += 4
        end

        local function nextArgument(): any
            index += 1
            return assert(arguments[index], `missing argument #{index} for format string`)
        end

        for flags, length, conversion in string.gmatch(fmt, "%%([%-+ #%d%.%*]*)([hljzt]*)(.)") do
            if conversion == "%" then continue end
            assert(length ~= "ll" and length ~= "j", "64-bit integer formats are not supported")
            for _ in string.gmatch(flags, "%*") do
                writeInteger(nextArgument())
            end
            if string.find(conversion :: string, "[aAeEfFgG]") then
                offset = math.ceil(offset / 8) * 8
                buffer.writef64(memory, argsPtr + offset, nextArgument())
                offset += 8
            else
                writeInteger(nextArgument())
            end
        end

        return argsPtr, function()
            for _, strPtr in strings do
                WasmClosureCall(free, strPtr)
            end
            WasmClosureCall(free, argsPtr)
            return
        end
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
        WasmClosureCall         = WasmClosureCall,
        ToSigned                = ToSigned,
        CreateString            = CreateString,
        CreateStringArray       = CreateStringArray,
        CreateVectorFloatArray  = CreateVectorFloatArray,
        CreateVariadicArguments = CreateVariadicArguments,
        CreateStub              = CreateStub,
        FreeStringArray         = FreeStringArray,
        ReadString              = ReadString,
        ReadStringArray         = ReadStringArray,
        ReadVectorFloatArray    = ReadVectorFloatArray,
        GetTaskLibrary          = GetTaskLibrary,
        ExtractZone             = ExtractZone,
    }
end
