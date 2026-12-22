foreach(module Compiler VM Analysis)
    execute_process(COMMAND "${SPIDER_CLI}" compile -O2 "${module_dir}/Luau.LuauCeption.${module}.wasm" OUTPUT_VARIABLE code COMMAND_ERROR_IS_FATAL ANY)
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
