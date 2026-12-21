--!strict
type Imports = { [string]: { [string]: (...any) -> ...any } }

-- Spider passes each closure as the first argument to its own function.
local function wrap(fn: (...any) -> ...any)
    return { function(_, ...) return fn(...) end }
end

local function bind(closure: {any})
    return function(...) return (closure[1](closure, ...)) end
end

return function(module: () -> (), importMap: {[string]: any}, exportMap: {[string]: any})
    return function(imports: Imports)
        for namespace, functions in imports do
            importMap[namespace] = setmetatable({}, { __index = function(_, name: string)
                return wrap(functions[name])
            end })
        end
        module()

        local exports: {[string]: any} = {}
        for name, value in exportMap do
            if name == "memory" then
                exports.memory = value[1]
            elseif name == "__indirect_function_table" then
                local entries: {[any]: any} = {}
                for index, closure in value do
                    entries[index] = if type(closure) == "table" then bind(closure) else closure
                end
                -- Keep callbacks added by IFTHelper visible to WASM indirect calls.
                exports[name] = setmetatable(entries, { __newindex = function(t, index: number, fn)
                    value[index] = wrap(fn)
                    value.minimum = math.max(value.minimum, index + 1)
                    value.maximum = math.max(value.maximum, value.minimum)
                    t.minimum, t.maximum = value.minimum, value.maximum
                    rawset(t, index, fn)
                end })
            else
                exports[name] = bind(value)
            end
        end
        table.clear(importMap)
        table.clear(exportMap)
        return exports
    end
end
