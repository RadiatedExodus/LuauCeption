foreach(module Compiler VM Analysis)
    set(wasm "${module_dir}/Luau.LuauCeption.${module}.wasm")

    # latest Spider (as of 22/12/2026) has a bug around traps that breaks pcalls
    # this is a temp fix that replaces unreachable with inf loop
    if(unreachable_workaround)
        set(patched "${module_dir}/${module}.patched")
        execute_process(COMMAND "${WASM_DIS}" "${wasm}" -o "${patched}.wat" COMMAND_ERROR_IS_FATAL ANY)
        file(READ "${patched}.wat" wat)
        string(REGEX REPLACE "\\(unreachable\\)(\r?\n)" "(loop $unreachable (br $unreachable))\\1" wat "${wat}")
        file(WRITE "${patched}.wat" "${wat}")
        execute_process(COMMAND "${WASM_AS}" --enable-bulk-memory --enable-bulk-memory-opt --enable-call-indirect-overlong --enable-multivalue --enable-mutable-globals --enable-nontrapping-float-to-int --enable-reference-types --enable-sign-ext "${patched}.wat" -o "${patched}.wasm" COMMAND_ERROR_IS_FATAL ANY)
        set(wasm "${patched}.wasm")
    endif()

    execute_process(COMMAND "${SPIDER_CLI}" compile -O2 "${wasm}" OUTPUT_VARIABLE code COMMAND_ERROR_IS_FATAL ANY)
    string(TOLOWER "${module}" name)
    file(WRITE "${module_dir}/${module}Module.luau" "--!nocheck\n--// LuauCeption - module: ${name}\n--// Luau ${luau_tag} (${luau_commit})\n\n" "${code}" [=[

return function(imports)
    rt_import_map.env = imports
    rt_import_map.wasi_snapshot_preview1 = imports
    module()
    local exports = rt_export_map
    rt_export_map = {}
    table.clear(rt_import_map)
    return exports
end]=])
endforeach()
