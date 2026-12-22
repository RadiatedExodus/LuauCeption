--!strict
local ExceptionInfo  = require("./ExceptionInfo")
local SpiderRuntime  = require("./SpiderRuntime")
local WasmModuleType = require("./WasmModuleType")

local HelperInit = require("./Helper")

return function(init: WasmModuleType.Init)
    local module:   WasmModuleType.WasmModule
    local memory:   buffer
    local helper:   typeof(HelperInit(nil :: any))
    local task:     typeof(helper.GetTaskLibrary())
    
    --// longjmp/c++ exception stuff
    local cppError: string?
    local ljmp_sign          = newproxy(false)
    local exceptionLast      = 0
    local exceptionCaught    = {} :: { ExceptionInfo.ExceptionInfo }
    local uncaughtExceptions = 0

    local function invoke(_, index: number, ...): any
        local stackPtr = helper.WasmClosureCall(module.emscripten_stack_get_current)
        local ok, err = pcall(helper.WasmClosureCall, module.__indirect_function_table[index], ...)
        if ok then return err end
        helper.WasmClosureCall(module._emscripten_stack_restore, stackPtr)
        if (err ~= ljmp_sign) and (err ~= cppError) then error(err, 0) end
        helper.WasmClosureCall(module.setThrew, 1, 0)
        return 0
    end

    local fd_files           = { {}, {} } :: { { string } }
    local timers             = {}         :: { { thread: thread, timeoutMs: number } }
    local exitStatus         = nil        :: number?
    local aborted            = false      :: boolean
    local noExitRt           = true       :: boolean
    local rtKeepaliveCounter = 0          :: number
    local startClock         = os.clock()
    local nowTime            = os.time() * 1000

    local function fd_flush(file: {string}): number
        local final = table.concat(file)
        local last = 1
        for index, data in string.gmatch(final, '()([^\n]*)\n') do
            if (not data) then continue end
            last = index + #data
            print(data)
        end
        table.clear(file)
        file[1] = string.sub(final, last + 1)
        return 0
    end

    local function fd_close(_, fd: number): number
        local file = fd_files[fd]
        if not file then return 8 end
        if #file > 0 then print(table.concat(file)) end
        fd_files[fd] = nil
        return 0
    end
    
    local function fd_read(_): number
        return 8
    end

    local function fd_seek(_, fd: number): number
        --// SPIPE = 70, BADF = 8
        return if fd_files[fd] then 70 else 8
    end

    local function fd_write(_, fd: number, list: number, count: number, retPtr: number): number
        local file = fd_files[fd]
        if not file then return 8 end
        local total = 0
        for pointer = list, list + (count - 1) * 8, 8 do
            local start = buffer.readi32(memory, pointer)
            local len   = buffer.readi32(memory, pointer + 4)
            local read  = buffer.readstring(memory, start, len)
            table.insert(file, read)
            total = total + #read
        end
        buffer.writei32(memory, retPtr, total)
        fd_flush(file)
        return 0
    end

    local function environ_get(_): number
        return 0
    end

    local function environ_sizes_get(_, countPtr: number, sizePtr: number): number
        buffer.writeu32(memory, countPtr, 0)
        buffer.writeu32(memory, sizePtr, 0)
        return 0
    end

    local function _mmap_js(_, len: number, prot: number, flags: number, fd: number, offset: number, allocated: number, addr: number): number
        return -52
    end

    local function _munmap_js(_, addr: number, len: number, prot: number, flags: number, fd: number, offset: number): number
        return 0
    end

    local function throwException(info: ExceptionInfo.ExceptionInfo): never
        exceptionLast = info:GetExceptionPtr()
        cppError = `exception occured in c: {info:GetUndecoratedName(helper.ReadString)} ({exceptionLast})`
        error(cppError, 0)
    end

    local function raiseException(info: ExceptionInfo.ExceptionInfo): never
        uncaughtExceptions += 1
        --// only exists in modules which can catch exceptions
        if module.__cxa_increment_exception_refcount then
            helper.WasmClosureCall(module.__cxa_increment_exception_refcount, info:GetExceptionPtr())
        end
        return throwException(info)
    end

    local function __cxa_throw(_, ptr: number, type: number, destructor: number): never
        local info = ExceptionInfo.new(memory, ptr)
        info:Initialize(type, destructor)
        return raiseException(info)
    end

    local function __cxa_rethrow(_): never
        local info = assert(exceptionCaught[#exceptionCaught], "no exception to throw")
        info:SetRethrown(true)
        info:SetCaught(false)
        return raiseException(info)
    end

    local function __cxa_rethrow_primary_exception(_, ptr: number)
        if (ptr == 0) then return end
        local info = ExceptionInfo.new(memory, ptr)
        info:SetRethrown(true)
        info:SetCaught(false)
        raiseException(info)
    end

    local function __resumeException(_, ptr: number): never
        return throwException(ExceptionInfo.new(memory, if exceptionLast ~= 0 then exceptionLast else ptr))
    end

    local function __cxa_begin_catch(_, ptr: number): number
        local info = ExceptionInfo.new(memory, ptr)
        if (not info:GetCaught()) then
            info:SetCaught(true)
            uncaughtExceptions -= 1
        end
        info:SetRethrown(false)
        table.insert(exceptionCaught, info)
        return helper.WasmClosureCall(module.__cxa_get_exception_ptr, ptr)
    end

    local function __cxa_end_catch(_)
        helper.WasmClosureCall(module.setThrew, 0, 0)
        local info = assert(table.remove(exceptionCaught), "no exception to end")
        helper.WasmClosureCall(module.__cxa_decrement_exception_refcount, info:GetExceptionPtr())
        exceptionLast = 0
        return
    end

    local function __cxa_uncaught_exceptions(_): number
        return uncaughtExceptions
    end

    local function llvm_eh_typeid_for(_, type: number): number
        return type
    end

    local function findMatchingCatch(caughtTypes: { number }): number
        local caughtType = 0
        if exceptionLast ~= 0 then
            local info = ExceptionInfo.new(memory, exceptionLast)
            info:SetAdjustedPtr(exceptionLast)
            caughtType = info:GetType()
            for _, type in caughtTypes do
                if (type == 0) or (type == caughtType) then break end
                if (helper.WasmClosureCall(module.__cxa_can_catch, type, caughtType, info.Pointer + 16) ~= 0) then
                    caughtType = type
                    break
                end
            end
        end
        helper.WasmClosureCall(module._emscripten_tempret_set, caughtType)
        return exceptionLast
    end

    local function _abort_js(_, reason: any): never
        error(`Aborted({reason})`, 0)
    end

    local function proc_exit(_, code: number): never
        exitStatus = code
        if (not (noExitRt or rtKeepaliveCounter > 0)) then
            aborted = true
        end
        error(`ExitStatus: Program exited with code ${code}`, 0)
    end

    local function _emscripten_throw_longjmp(_): never
        return error(ljmp_sign, 0)
    end

    local function _emscripten_runtime_keepalive_clear(_): number
        noExitRt           = false
        rtKeepaliveCounter = 0
        return 0
    end

    local function emscripten_resize_heap(_, _requestedSize: number)
        error("OOM", 0)
    end

    local function emscripten_get_now(_): number
        return os.clock() - startClock
    end

    local function emscripten_date_now(_): number
        return nowTime + emscripten_get_now(nil) * 1000
    end

    local function _setitimer_js(_, which: number, timeoutMs: number): number | never
        if (not task) then
            print("program is using _setitimer_js but task library not found, timers will NOT work.")
            return 0
        end

        if (timers[which]) then
            task.cancel(timers[which].thread)
            timers[which] = nil
        end

        if (not timeoutMs or timeoutMs == 0) then
            return 0
        end

        local thread = task.delay(timeoutMs / 1000, function()
            timers[which] = nil
            if (aborted) then
                return
            end

            local success, result = pcall(function()
                helper.WasmClosureCall(module._emscripten_timeout, which, os.clock())
                if (noExitRt or rtKeepaliveCounter > 0) then return nil end

                --// dear luau, where is my (boolean, string?) ????????????????????????
                local exitOk: boolean, exitResult: string = (pcall :: any)(proc_exit, nil, exitStatus :: number)
                if exitOk then return nil end

                if (string.match(exitResult, "ExitStatus:") ~= nil) or (exitResult == "unwind") then
                    return exitStatus
                end

                error(exitResult, 0)
            end :: () -> (number | string | nil))

            if (not success) then
                if ((typeof(result) == "string") and (string.match(result, "ExitStatus:") ~= nil)) or (result == "unwind") then
                    return 0
                end
                error(result, 0)
            end
        end)

        timers[which] = { thread = thread, timeoutMs = timeoutMs }
        return 0
    end

    local function _localtime_js(_, time: number, tmPtr: number): number
        time = SpiderRuntime.rt_convert_s64_to_f64(time)
        local now = os.time()
        local localData = os.date("*t", time)
        local gmtOffset = os.difftime(now, os.time(os.date("!*t", time)))

        --// reference: https://en.cppreference.com/w/cpp/chrono/c/tm
        buffer.writei32(memory, tmPtr + 0,  localData.sec)                      --// int tm_sec
        buffer.writei32(memory, tmPtr + 4,  localData.min)                      --// int tm_min
        buffer.writei32(memory, tmPtr + 8,  localData.hour)                     --// int tm_hour
        buffer.writei32(memory, tmPtr + 12, localData.day)                      --// int tm_mday
        buffer.writei32(memory, tmPtr + 16, localData.month - 1)                --// int tm_mon
        buffer.writei32(memory, tmPtr + 20, localData.year - 1900)              --// int tm_year
        buffer.writei32(memory, tmPtr + 24, localData.wday - 1)                 --// int tm_wday
        buffer.writei32(memory, tmPtr + 28, localData.yday - 1)                 --// int tm_yday
        buffer.writei32(memory, tmPtr + 32, if (localData.isdst) then 1 else 0) --// int tm_isdst
        buffer.writei32(memory, tmPtr + 36, gmtOffset)                          --// long tm_gmtoff

        return 0
    end

    local function _gmtime_js(_, time: number, tmPtr: number): number
        time = SpiderRuntime.rt_convert_s64_to_f64(time)
        local now = os.time()
        local utcData = os.date("!*t", time)
        local gmtOffset = os.difftime(now, os.time(utcData))

        --// reference: https://en.cppreference.com/w/cpp/chrono/c/tm
        buffer.writei32(memory, tmPtr + 0,  utcData.sec)                      --// int tm_sec
        buffer.writei32(memory, tmPtr + 4,  utcData.min)                      --// int tm_min
        buffer.writei32(memory, tmPtr + 8,  utcData.hour)                     --// int tm_hour
        buffer.writei32(memory, tmPtr + 12, utcData.day)                      --// int tm_mday
        buffer.writei32(memory, tmPtr + 16, utcData.month - 1)                --// int tm_mon
        buffer.writei32(memory, tmPtr + 20, utcData.year - 1900)              --// int tm_year
        buffer.writei32(memory, tmPtr + 24, utcData.wday - 1)                 --// int tm_wday
        buffer.writei32(memory, tmPtr + 28, utcData.yday - 1)                 --// int tm_yday
        buffer.writei32(memory, tmPtr + 32, if (utcData.isdst) then 1 else 0) --// int tm_isdst
        buffer.writei32(memory, tmPtr + 36, gmtOffset)                        --// long tm_gmtoff

        return 0
    end

    local function _tzset_js(_, timezone: number, daylight: number, stdName: number, dstName: number): number
        local currentYear       = os.date("*t").year
        local winter            = os.time({ year = currentYear, month = 1, day = 1, hour = 0, min = 0, sec = 0 })
        local summer            = os.time({ year = currentYear, month = 7, day = 1, hour = 0, min = 0, sec = 0 })
        local winterOffset      = math.round(os.difftime(os.time(os.date("!*t", winter)), os.time(os.date("*t", winter))) / 60)
        local summerOffset      = math.round(os.difftime(os.time(os.date("!*t", summer)), os.time(os.date("*t", summer))) / 60)
        local stdTimezoneOffset = math.max(winterOffset, summerOffset)
        local winterName        = helper.ExtractZone(winterOffset)
        local summerName        = helper.ExtractZone(summerOffset)

        buffer.writeu32(memory, bit32.rshift(timezone, 2), stdTimezoneOffset * 60)
        buffer.writei32(memory, bit32.rshift(daylight, 2), if (winterOffset ~= summerOffset) then 1 else 0)

        if (summerOffset < winterOffset) then
            buffer.writestring(memory, stdName, winterName.."\0")
            buffer.writestring(memory, dstName, summerName.."\0")
        else
            buffer.writestring(memory, dstName, summerName.."\0")
            buffer.writestring(memory, stdName, winterName.."\0")
        end
        
        return 0
    end

    local function clock_time_get(_, clkId: number, ignoredPrecision: boolean, pTime: number): number
        if (not (clkId >= 0 and clkId <= 3)) then return 28 end

        local now: number
        if (clkId == 0) then
            now = emscripten_date_now(nil)
        else
            now = emscripten_get_now(nil)
        end

        local nsec = SpiderRuntime.rt_truncate_f64_to_u64(math.round(now * 1000 * 1000))
        SpiderRuntime.rt_store_i64(memory, pTime, nsec)
        return 0
    end

    local imports: WasmModuleType.Imports = {
        fd_close   = { fd_close },
        fd_read    = { fd_read },
        fd_seek    = { fd_seek },
        fd_write   = { fd_write },
        _mmap_js   = { _mmap_js },
        _munmap_js = { _munmap_js },

        environ_get       = { environ_get },
        environ_sizes_get = { environ_sizes_get },

        __cxa_throw                     = { __cxa_throw },
        __cxa_rethrow                   = { __cxa_rethrow },
        __cxa_rethrow_primary_exception = { __cxa_rethrow_primary_exception },
        __cxa_begin_catch               = { __cxa_begin_catch },
        __cxa_end_catch                 = { __cxa_end_catch },
        __cxa_uncaught_exceptions       = { __cxa_uncaught_exceptions },
        __resumeException               = { __resumeException },
        llvm_eh_typeid_for              = { llvm_eh_typeid_for },

        _abort_js = { _abort_js },
        proc_exit = { proc_exit },

        _emscripten_throw_longjmp           = { _emscripten_throw_longjmp },
        _emscripten_runtime_keepalive_clear = { _emscripten_runtime_keepalive_clear },
        emscripten_resize_heap              = { emscripten_resize_heap },
        emscripten_get_now                  = { emscripten_get_now },
        emscripten_date_now                 = { emscripten_date_now },

        _setitimer_js  = { _setitimer_js },
        _localtime_js  = { _localtime_js },
        _gmtime_js     = { _gmtime_js },
        _tzset_js      = { _tzset_js },
        clock_time_get = { clock_time_get },
    }

    --// now in metatable to handle dynamic names automatically
    setmetatable(imports :: any, {
        __index = function(_, name: string): WasmModuleType.Closure?
            if string.find(name, "^invoke_") then return { invoke } end

            local count = tonumber(string.match(name, "^__cxa_find_matching_catch_(%d+)$"))
            if (not count) then return nil end
            
            return { function(_, ...) return findMatchingCatch({ table.unpack({ ... }, 1, count - 2) }) end }
        end
    })

    module = init(imports)
    memory = (module.memory[1] :: {buffer})[1]
    helper = HelperInit(module)
    task = helper.GetTaskLibrary()

    --// normally ctors is eliminated during linking optimization
    --// so if it exists then it wasn't eliminated entirely for this module
    if module.__wasm_call_ctors then
        helper.WasmClosureCall(module.__wasm_call_ctors)
    end

    return module, helper, imports
end
