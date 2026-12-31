"""Exercise the release builder against disposable inputs under scratch."""
from pathlib import Path
from shutil import copyfile, copytree
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from build_release import ADDON, DOCUMENTS, TOC, build, collect, verify_zip


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        (ROOT / "scratch").mkdir(exist_ok=True)
        tmp = TemporaryDirectory(dir=ROOT / "scratch")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.folder = self.root / "src" / ADDON
        copytree(ROOT / "src" / ADDON, self.folder)
        for name in DOCUMENTS:
            copyfile(ROOT / name, self.root / name)
        copytree(ROOT / "assets", self.root / "assets")

    def test_only_runtime_and_player_files(self):
        _, files = collect(self.root)
        self.assertEqual(set(files), {TOC, "Recipes.lua", "Profession.lua", "Bar.lua", "Icon.tga", "README.md",
                                     "LICENSE", "CHANGELOG.md"})

    def test_no_accidental_extra_files(self):
        (self.folder / "debug.log").write_text("do not ship")
        with self.assertRaises(ValueError):
            collect(self.root)

    def test_toc_is_not_a_path_input(self):
        path = self.folder / TOC
        text = path.read_text()
        for bad in ("../Recipes.lua", "recipes.lua", "Bar.lua", "Recipes.lua\nRecipes.lua"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                path.write_text(text.replace("Recipes.lua", bad))
                collect(self.root)

    def test_version_drift(self):
        path = self.folder / "Bar.lua"
        path.write_text(path.read_text(encoding="utf-8").replace('local version = "', 'local version = "9.'),
                        encoding="utf-8")
        with self.assertRaises(ValueError):
            collect(self.root)

    def test_truncated_icon(self):
        (self.folder / "Icon.tga").write_bytes(b"invalid")
        with self.assertRaises(ValueError):
            collect(self.root)

    def test_damaged_or_misplaced_archive_member(self):
        _, files = collect(self.root)
        for bad in ("LICENSE", f"{ADDON}/LICENSE"):
            archive = self.root / "test.zip"
            with ZipFile(archive, "w") as z:
                for name, data in files.items():
                    if name != "LICENSE":
                        z.writestr(f"{ADDON}/{name}", data)
                z.writestr(bad, b"modified")
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                verify_zip(archive, files)

    def test_refuse_existing_or_non_scratch_output(self):
        destination = self.root / "scratch" / "existing"
        destination.mkdir(parents=True)
        with self.assertRaises(FileExistsError):
            build(self.root, destination)
        with self.assertRaises(ValueError):
            build(self.root, self.folder / "output")
        self.assertFalse(any(destination.iterdir()))


if __name__ == "__main__":
    unittest.main()
