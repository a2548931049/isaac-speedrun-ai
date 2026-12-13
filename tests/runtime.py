"""Lua 5.3 test runtime shared by the regressions and the version comparison."""
from pathlib import Path

from lupa.lua53 import LuaRuntime

TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parent


def runtime(game: Path, mod: Path) -> LuaRuntime:
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute("""
        ItemConfig,RoomDescriptor = {},{}
        local meta = {}
        function BitSet128(l,h) return setmetatable({l=l or 0,h=h or 0},meta) end
        meta.__band = function(a,b) return BitSet128(a.l & b.l,a.h & b.h) end
        meta.__bor = function(a,b) return BitSet128(a.l | b.l,a.h | b.h) end
        meta.__eq = function(a,b) return a.l == b.l and a.h == b.h end
    """)
    lua.execute((game / "resources/scripts/enums.lua").read_bytes())
    lua.globals().MOD_ROOT = mod.resolve().as_posix()
    lua.globals().TEST_ROOT = TESTS.as_posix()
    lua.execute("function include(name) return dofile(MOD_ROOT..'/'..name:gsub('%.','/')..'.lua') end")
    return lua
