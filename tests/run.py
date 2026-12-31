"""Run with Python and lupa. Optionally pass a packaged zip to test its contents."""
from pathlib import Path
import sys
from zipfile import ZipFile
from lupa.lua51 import LuaRuntime

tests = Path(__file__).resolve().parent
name = "QuickslotCrafting"
folder = tests.parent / "src" / name
files = {f.name: f.read_bytes() for f in folder.iterdir() if f.is_file()}
toc = files[name + ".toc"].decode().splitlines()
assert "## Interface: 16001" in toc
assert "## SavedVariablesPerCharacter: QuickslotCraftingDB" in toc
sources = [line for line in toc if line and not line.startswith("#")]
assert sources == ["Recipes.lua", "Bar.lua"]
assert set(files) == {name + ".toc", *sources}
if len(sys.argv) > 1:
    with ZipFile(sys.argv[1]) as archive:
        assert sorted(archive.namelist()) == sorted(f"{name}/{f}" for f in files)
        contents = {f: archive.read(f"{name}/{f}") for f in files}
        assert contents == files
        files = contents
lua = LuaRuntime()
ns = lua.table()
lua.globals().recipes = ns
lua.globals().linen = lua.execute((tests / "bolt_of_linen.lua").read_bytes())
lua.globals().loadAddon = lua.eval("function(chunks, n, ns) for _, f in ipairs(chunks) do f(n, ns) end end")
lua.globals().chunks = lua.table_from([lua.compile(files[f], name="@" + f) for f in sources])
lua.execute((tests / "quickslot_spec.lua").read_bytes(), name="@quickslot_spec.lua")
