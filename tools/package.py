"""Build an installable ZIP with one top-level mod folder and no test files."""
from hashlib import sha256
from pathlib import Path
from re import findall, search
from xml.etree import ElementTree
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "isaac_speedrun_ai"
meta = ElementTree.parse(SOURCE / "metadata.xml")
assert meta.findtext("directory") == SOURCE.name
version = meta.findtext("version")
assert version and search(r"^\d+\.\d+\.\d+$", version)

files = {"metadata.xml": (SOURCE / "metadata.xml").read_bytes()}
queue = ["main.lua"]
while queue:
    relative = queue.pop()
    if relative in files:
        continue
    source = (SOURCE / relative).read_bytes()
    code = source.decode("utf-8")
    if search(r"Isaac\.(?:ExecuteCommand|Spawn)|[.:](?:SetActiveCharge|ChangeRoom|TakeDamage|UseActiveItem)\(|PilotTest|labstep", code):
        raise ValueError(f"Unexpected manipulation or debug instrumentation in {relative}")
    files[relative] = source
    for name in findall(r'include\("([\w.]+)"\)', code):
        if not name.startswith("speedrun_ai.") or ".." in name:
            raise ValueError(f"Unexpected module {name}")
        queue.append(name.replace(".", "/") + ".lua")

if {f.relative_to(SOURCE).as_posix() for f in SOURCE.rglob("*.lua")} != set(files) - {"metadata.xml"}:
    raise ValueError("Unexpected or unreachable Lua file in mod directory")
out = ROOT / "dist" / f"IsaacSpeedrunAI-{version}.zip"
out.parent.mkdir(exist_ok=True)
with ZipFile(out, "w") as archive:
    for name, body in sorted(files.items()):
        entry = ZipInfo(f"{SOURCE.name}/{name}", (2026, 12, 13, 0, 0, 0))
        entry.external_attr = 0o100644 << 16
        archive.writestr(entry, body, compress_type=ZIP_DEFLATED)
with ZipFile(out) as archive:
    assert archive.testzip() is None
    for name, body in files.items():
        assert archive.read(f"{SOURCE.name}/{name}") == body
print(f"{out.name} ({len(files)} files), SHA-256 {sha256(out.read_bytes()).hexdigest()}")
