"""Run with Python and lupa. Optionally pass a packaged zip to test its contents."""
from pathlib import Path
import sys
from lupa.lua51 import LuaRuntime

tests = Path(__file__).resolve().parent
sys.path.insert(0, str(tests.parent / "tools"))
from build_release import ADDON as name, collect, verify_zip

version, files = collect(tests.parent)
if len(sys.argv) > 1:
    files = verify_zip(Path(sys.argv[1]), files)
toc = files[name + ".toc"].decode().splitlines()
sources = [line for line in toc if line and not line.startswith("#")]
lua = LuaRuntime()
ns = lua.table()
lua.globals().addonVersion = version
lua.globals().recipes = ns
lua.globals().linen = lua.execute((tests / "bolt_of_linen.lua").read_bytes())
lua.globals().loadAddon = lua.eval("function(chunks, n, ns) for _, f in ipairs(chunks) do f(n, ns) end end")
lua.globals().chunks = lua.table_from([lua.compile(files[f], name="@" + f) for f in sources])
lua.execute((tests / "quickslot_spec.lua").read_bytes(), name="@quickslot_spec.lua")
