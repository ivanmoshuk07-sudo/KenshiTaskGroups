"""Run the Lua tests for TaskGroups.lua under LuaJIT (needs: pip install lupa)."""
import os
import sys

from lupa.luajit21 import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, 'KenshiTaskGroups', 'scripts', 'init', 'TaskGroups.lua')
TESTS = ['tests/mock_ui.lua', 'tests/fuzz_sort.lua']

failed = False
for test in TESTS:
    lua = LuaRuntime(unpack_returned_tuples=True)
    run = lua.eval('function(t, p) local c = assert(loadfile(t)); return c(p) end')
    try:
        run(os.path.join(ROOT, test), SCRIPT)
        print('PASS', test)
    except Exception as exc:  # Lua errors arrive as LuaError
        failed = True
        print('FAIL', test, exc)
sys.exit(1 if failed else 0)
