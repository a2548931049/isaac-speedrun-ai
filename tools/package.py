"""Build the AI and optionally the independent observer and training ZIPs."""
import argparse
from hashlib import sha256
from pathlib import Path
from re import findall, search
from xml.etree import ElementTree
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--probe", action="store_true", help="Also package the standalone IsaacProbe observer")
parser.add_argument("--training", action="store_true", help="Also package the standalone training clock")
args = parser.parse_args()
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


def bundle(filename, folder, contents):
    out = ROOT / "dist" / filename
    out.parent.mkdir(exist_ok=True)
    with ZipFile(out, "w") as archive:
        for name, body in sorted(contents.items()):
            entry = ZipInfo(f"{folder}/{name}", (2026, 12, 13, 0, 0, 0))
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, body, compress_type=ZIP_DEFLATED)
    with ZipFile(out) as archive:
        assert archive.testzip() is None
        for name, body in contents.items():
            assert archive.read(f"{folder}/{name}") == body
    print(f"{out.name} ({len(contents)} files), SHA-256 {sha256(out.read_bytes()).hexdigest()}")


bundle(f"IsaacSpeedrunAI-{version}.zip", SOURCE.name, files)
if args.probe:
    probe = ROOT / "IsaacProbe"
    probe_meta = ElementTree.parse(probe / "metadata.xml")
    probe_version = probe_meta.findtext("version")
    assert probe_meta.findtext("directory")==probe.name and search(r"^\d+\.\d+\.\d+$", probe_version)
    observer = {name:(probe/name).read_bytes() for name in ("main.lua","ip_probe.lua","metadata.xml")}
    if any(b"Isaac.ExecuteCommand" in data or b"Isaac.Spawn" in data for data in observer.values()):
        raise ValueError("Unexpected debug command in observer")
    bundle(f"IsaacProbe-{probe_version}.zip", probe.name, observer)
if args.training:
    training = ROOT / "IsaacTraining"
    meta = ElementTree.parse(training / "metadata.xml")
    release = meta.findtext("version")
    assert meta.findtext("directory") == training.name and search(r"^\d+\.\d+\.\d+$", release)
    contents = {name:(training/name).read_bytes() for name in ("main.lua","training_config.lua","metadata.xml")}
    if any(token in data for data in contents.values()
           for token in (b"Isaac.ExecuteCommand", b":Spawn(", b"Isaac.Spawn(", b"[ITEST]", b"startEnabled = true")):
        raise ValueError("Unexpected test fixture or auto-start in training package")
    bundle(f"IsaacTraining-{release}.zip", training.name, contents)
