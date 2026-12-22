--!strict
export type LuaGCOp = number
local LuaGCOp = table.freeze({
    LUA_GCSTOP = 0,
    LUA_GCRESTART = 1,
    LUA_GCCOLLECT = 2,
    LUA_GCCOUNT = 3,
    LUA_GCCOUNTB = 4,
    LUA_GCISRUNNING = 5,
    LUA_GCSTEP = 6,
    LUA_GCSETGOAL = 7,
    LUA_GCSETSTEPMUL = 8,
    LUA_GCSETSTEPSIZE = 9,
    LUA_GCISPAUSED = 10,
})
return LuaGCOp