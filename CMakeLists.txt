cmake_minimum_required(VERSION 3.19)
project(Luau.LuauCeption LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)

# as of latest emscripten at the time of writing this we need
# these for Luau to successfully build
string(APPEND CMAKE_CXX_FLAGS " -include stdlib.h -include cstdlib -include errno.h")

# program deps
find_package(Git REQUIRED)
find_program(LUTE NAMES lute PATHS ENV PATH NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH)
find_program(SPIDER_CLI NAMES spider-cli PATHS ENV PATH NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH REQUIRED)
message(STATUS "Found Spider: ${SPIDER_CLI}")

# spider bug involving traps that cause pcalls to fail
# TODO: reminder to self to check spider to see if its fixed or not later in the future
option(LUAUCEPTION_SPIDER_UNREACHABLE_WORKAROUND "Replace wasm unreachable instructions before running Spider" ON)
if(LUAUCEPTION_SPIDER_UNREACHABLE_WORKAROUND)
    find_program(WASM_DIS NAMES wasm-dis HINTS "${EMSCRIPTEN_ROOT_PATH}/../bin" NO_CMAKE_FIND_ROOT_PATH REQUIRED)
    find_program(WASM_AS NAMES wasm-as HINTS "${EMSCRIPTEN_ROOT_PATH}/../bin" NO_CMAKE_FIND_ROOT_PATH REQUIRED)
endif()

# get Luau version
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/extern/luau/.git/HEAD")
execute_process(COMMAND "${GIT_EXECUTABLE}" describe --abbrev=0 --tags WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/extern/luau" OUTPUT_VARIABLE luau_tag OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse HEAD WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/extern/luau" OUTPUT_VARIABLE luau_commit OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
message(STATUS "Luau ${luau_tag} (${luau_commit})")

# default install prefix
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT OR CMAKE_INSTALL_PREFIX STREQUAL EMSCRIPTEN_SYSROOT)
    set(CMAKE_INSTALL_PREFIX "${CMAKE_CURRENT_SOURCE_DIR}/output" CACHE PATH "LuauCeption install directory" FORCE)
endif()
message(STATUS "Install prefix: ${CMAKE_INSTALL_PREFIX}")

# optimized compiler flags for both luau and us
add_compile_options(-Os -flto)

# luau configuration
option(LUAU_BUILD_CLI "Build CLI" OFF)
option(LUAU_BUILD_TESTS "Build tests" OFF)
option(LUAU_BUILD_WEB "Build Web module" OFF)
option(LUAU_WERROR "Warnings as errors" OFF)
option(LUAU_STATIC_CRT "Link with the static CRT (/MT)" OFF)
option(LUAU_EXTERN_C "Use extern C for all APIs" OFF) # we need to handle it ourselves
option(LUAU_BUILD_SHARED "Build as a shared library" OFF)
add_subdirectory(extern/luau)

# luau processor configuration
set(EMSCRIPTEN_EXPORT "extern \"C\" __attribute__((used))")
target_compile_definitions(Luau.Compiler PUBLIC LUA_USE_LONGJMP=1 LUA_VECTOR_SIZE=3 LUACODE_API=${EMSCRIPTEN_EXPORT} LUACODEGEN_API=${EMSCRIPTEN_EXPORT})
target_compile_definitions(Luau.VM PUBLIC LUA_USE_LONGJMP=1 LUA_VECTOR_SIZE=3 LUA_API=${EMSCRIPTEN_EXPORT})
target_compile_definitions(Luau.Analysis PUBLIC LUA_USE_LONGJMP=1 LUA_VECTOR_SIZE=3)

# C++ exceptions need to be enabled for Compiler and Analysis as it turns out
# they are also enabled in our targets respectively
# (well because they don't support longjmp exceptions)
foreach(library Common Ast Bytecode Compiler Config Analysis)
    target_compile_options(Luau.${library} PRIVATE -fexceptions)
endforeach()

# linker flags
# DECLARE_ASM_MODULE_EXPORTS and EXPORTED_RUNTIME_METHODS is still needed so pure Release works
set(LUAUCEPTION_LN_OPTS -Os -flto -sINITIAL_MEMORY=67108864 -sSTACK_SIZE=1048576 -sEVAL_CTORS=2 -sEXPORTED_FUNCTIONS=['_strlen','_malloc','_free'] -sDECLARE_ASM_MODULE_EXPORTS=0 -sEXPORTED_RUNTIME_METHODS=['wasmTable'])

# compiler
add_executable(Luau.LuauCeption.Compiler)
target_sources(Luau.LuauCeption.Compiler PRIVATE src/glue/entrypoint_compiler.cpp src/glue/flags.cpp src/glue/flags.h)
target_link_libraries(Luau.LuauCeption.Compiler PUBLIC Luau.Compiler)
target_compile_features(Luau.LuauCeption.Compiler PUBLIC cxx_std_17)
target_compile_definitions(Luau.LuauCeption.Compiler PUBLIC LUAUCEPTION_API=${EMSCRIPTEN_EXPORT})
target_compile_options(Luau.LuauCeption.Compiler PUBLIC -fexceptions)
target_link_options(Luau.LuauCeption.Compiler PUBLIC ${LUAUCEPTION_LN_OPTS} -fexceptions)

# vm
add_executable(Luau.LuauCeption.VM)
target_sources(Luau.LuauCeption.VM PRIVATE src/glue/entrypoint_vm.cpp src/glue/flags.cpp src/glue/flags.h)
target_link_libraries(Luau.LuauCeption.VM PUBLIC Luau.Compiler Luau.VM)
target_compile_features(Luau.LuauCeption.VM PUBLIC cxx_std_17)
target_compile_definitions(Luau.LuauCeption.VM PUBLIC LUAUCEPTION_API=${EMSCRIPTEN_EXPORT})
target_link_options(Luau.LuauCeption.VM PUBLIC ${LUAUCEPTION_LN_OPTS})

# analysis
add_executable(Luau.LuauCeption.Analysis)
target_sources(Luau.LuauCeption.Analysis PRIVATE src/glue/entrypoint_analysis.cpp src/glue/flags.cpp src/glue/flags.h src/glue/file_resolver.cpp src/glue/file_resolver.h src/glue/config_resolver.cpp src/glue/config_resolver.h)
target_link_libraries(Luau.LuauCeption.Analysis PUBLIC Luau.Analysis)
target_compile_features(Luau.LuauCeption.Analysis PUBLIC cxx_std_17)
target_compile_definitions(Luau.LuauCeption.Analysis PUBLIC LUAUCEPTION_API=${EMSCRIPTEN_EXPORT})
target_compile_options(Luau.LuauCeption.Analysis PUBLIC -fexceptions)
target_link_options(Luau.LuauCeption.Analysis PUBLIC ${LUAUCEPTION_LN_OPTS} -fexceptions)

# install
install(CODE "
    set(SPIDER_CLI [[${SPIDER_CLI}]])
    set(unreachable_workaround [[${LUAUCEPTION_SPIDER_UNREACHABLE_WORKAROUND}]])
    set(WASM_DIS [[${WASM_DIS}]])
    set(WASM_AS [[${WASM_AS}]])
    set(luau_tag [[${luau_tag}]])
    set(luau_commit [[${luau_commit}]])
    set(module_dir [[$<TARGET_FILE_DIR:Luau.LuauCeption.Compiler>]])
")
install(SCRIPT cmake/CompileModule.cmake)
install(DIRECTORY src/luau_entrypoint/ DESTINATION . PATTERN "Modules" EXCLUDE)
foreach(module Compiler VM Analysis)
    install(FILES "$<TARGET_FILE_DIR:Luau.LuauCeption.${module}>/${module}Module.luau" DESTINATION Modules)
endforeach()

# tests
if(LUTE)
    message(STATUS "Found Lute: ${LUTE}")
    enable_testing()

    # tests require the package from output/, so refresh it regardless of the install prefix
    add_test(NAME Install COMMAND "${CMAKE_COMMAND}" --install "${CMAKE_CURRENT_BINARY_DIR}" --config $<CONFIG> --prefix "${CMAKE_CURRENT_SOURCE_DIR}/output")
    set_tests_properties(Install PROPERTIES FIXTURES_SETUP Package)

    file(GLOB_RECURSE test_files CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/src/tests" src/tests/*.test.luau)
    foreach(test_file IN LISTS test_files)
        string(REPLACE ".test.luau" "" test_name "${test_file}")
        string(REPLACE "/" "." test_name "${test_name}")
        add_test(NAME ${test_name} COMMAND "${LUTE}" test "src/tests/${test_file}" WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")
        set_tests_properties(${test_name} PROPERTIES FIXTURES_REQUIRED Package TIMEOUT 300)
    endforeach()
endif()
