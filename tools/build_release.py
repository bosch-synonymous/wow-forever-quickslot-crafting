"""Build a local CurseForge submission kit and test the packaged addon. No network access."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
ADDON = "QuickslotCrafting"
TITLE = "Quickslot Crafting"
AUTHOR = "Synonymous_Bosch"
TOC = ADDON + ".toc"
RUNTIME = (TOC, "Recipes.lua", "Profession.lua", "Bar.lua", "Icon.tga", "README.md")
DOCUMENTS = ("LICENSE", "CHANGELOG.md")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(root, relative):
    path = root / relative
    require(path.is_file() and not path.is_symlink() and path.resolve() == path,
            f"Missing or linked input: {relative}")
    data = path.read_bytes()
    require(data, f"Empty input: {relative}")
    return data


def collect(root):
    source = root / "src" / ADDON
    require({p.name for p in source.iterdir()} == set(RUNTIME), "Unexpected addon file, folder or casing")
    files = {name: read(root, Path("src") / ADDON / name) for name in RUNTIME}
    files.update({name: read(root, name) for name in DOCUMENTS})
    lines = files[TOC].decode("utf-8-sig").splitlines()
    headers = [line for line in lines if line.startswith("##")]
    meta = dict(line[3:].split(": ", 1) for line in headers)
    require(len(meta) == len(headers), "Duplicate TOC key")
    require([line for line in lines if line and not line.startswith("#")] == ["Recipes.lua", "Profession.lua", "Bar.lua"],
            "Unexpected load order or TOC path")
    expected = {"Title": TITLE, "Author": AUTHOR, "Interface": "16001", "X-License": "MIT",
                "X-Flavor": "Forever", "IconTexture": rf"Interface\AddOns\{ADDON}\Icon.tga",
                "SavedVariablesPerCharacter": ADDON + "DB"}
    require(meta.keys() == expected.keys() | {"Notes", "Version"} and meta.items() >= expected.items(),
            "TOC metadata or dependencies changed")
    version = meta["Version"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Invalid release version")
    require(f'local version = "{version}"' in files["Bar.lua"].decode().splitlines(), "Lua version mismatch")
    require(f"Version {version} for WoW Forever." in files["README.md"].decode(), "Guide version mismatch")
    require(files["CHANGELOG.md"].decode().splitlines()[2] == f"## {version}", "Changelog heading mismatch")
    require(files["LICENSE"].startswith(b"MIT License") and AUTHOR.encode() in files["LICENSE"],
            "License or author mismatch")
    icon = files["Icon.tga"]
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, 128, 128, 32, 8)
    require(icon.startswith(header) and len(icon) == 18 + 128 * 128 * 4, "Invalid 128px BGRA icon")
    return version, files


def verify_zip(path, files):
    expected = {f"{ADDON}/{name}": data for name, data in files.items()}
    with ZipFile(path) as archive:
        require(sorted(archive.namelist()) == sorted(expected), "Unexpected ZIP contents or duplicate path")
        require(archive.testzip() is None, "ZIP CRC failure")
        contents = {name: archive.read(f"{ADDON}/{name}") for name in files}
    require(contents == files, "ZIP differs from source")
    return contents


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")


def build(root, output):
    version, files = collect(root)
    logo = read(root, "assets/CurseForge-icon.png")
    require(logo[:8] == b"\x89PNG\r\n\x1a\n" and logo[12:16] == b"IHDR"
            and struct.unpack(">II", logo[16:24]) == (400, 400), "Expected a 400px square PNG")
    require(output.resolve().is_relative_to((root / "scratch").resolve()), "Use a fresh directory under scratch")
    output.mkdir(parents=True, exist_ok=False)
    stage = output / "stage" / ADDON
    stage.mkdir(parents=True)
    kit = output / "submission"
    kit.mkdir()
    archive = kit / f"{ADDON}-{version}.zip"
    with ZipFile(archive, "x") as package:
        for name, data in sorted(files.items()):
            path = stage / name
            path.write_bytes(data)
            entry = ZipInfo(f"{ADDON}/{name}", date_time=(1980, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            package.writestr(entry, path.read_bytes(), compress_type=ZIP_DEFLATED, compresslevel=9)
    verify_zip(archive, files)
    require({p.name: p.read_bytes() for p in stage.iterdir()} == files, "Staging differs from source")
    result = subprocess.run([sys.executable, "-B", str(root / "tests/run.py"), str(archive)],
                            check=True, stdout=subprocess.PIPE, text=True)
    require(collect(root) == (version, files), "Source changed during verification")
    for name in DOCUMENTS:
        (kit / name).write_bytes(files[name])
    (kit / "CurseForge-icon.png").write_bytes(logo)
    description, footer, _ = files["README.md"].decode().rpartition("\nBy **")
    require(footer and "](LICENSE)" not in description and "](CHANGELOG.md)" not in description,
            "Review the project description for repository-only links")
    (kit / "description.md").write_text(description.rstrip() + "\n", encoding="utf-8", newline="\n")
    write_json(kit / "project-fields.json", {
        "name": TITLE, "suggestedSlug": "quickslot-crafting", "author": AUTHOR, "license": "MIT",
        "summary": "Drag recipes onto empty action buttons, see how many crafts your bags can supply and click to craft.",
        "game": "World of Warcraft", "class": "Addons", "suggestedCategories": ["Professions", "Action Bars"],
        "flavor": "Forever", "gameVersion": "1.60.1", "dependencies": [], "commentsEnabled": True,
        "displayName": f"{TITLE} {version}", "suggestedReleaseType": "Beta",
        "sourceUrl": None, "published": False,
    })
    write_json(output / "verification.json", {
        "version": version, "automated": result.stdout.strip(), "nativeAcceptance": "pending",
        "members": {f"{ADDON}/{k}": digest(v) for k, v in sorted(files.items())},
        "submission": {p.name: digest(p.read_bytes()) for p in sorted(kit.iterdir())},
    })
    print(result.stdout.strip())
    print(archive)
    print("SHA-256", digest(archive.read_bytes()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New directory under this checkout's scratch folder")
    build(ROOT, parser.parse_args().output)
