"""Offline Lua 5.3 harness. Reads only enums.lua from an installed copy."""
import argparse
import re
from pathlib import Path

from runtime import ROOT, runtime

GROUPS = {
    "all": None,
    "quick": {10, 15, 40, 45, 46, 75},
    "combat": {10, 15, 50, 52, 53, 54, 56, 57, 58, 59, 61, 62, 64, 66, 67, 68, 69, 72, 73, 80},
    "navigation": {20, 40, 60, 63, 64, 66, 67, 70, 71, 85, 86},
    "resources": {15, 45, 46, 55, 59, 65, 66, 75, 80, 86},
    "transitions": {85},
    "campaign": {30},
}
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("game", type=Path)
parser.add_argument("mod", type=Path, nargs="?", default=ROOT / "isaac_speedrun_ai")
parser.add_argument("--group", choices=GROUPS, default="all")
args = parser.parse_args()
MOD = args.mod.resolve()
lua = runtime(args.game, MOD)
checks = 0
for source in sorted(MOD.rglob("*.lua")):
    code = source.read_text(encoding="utf-8")
    lua.compile(code, name=source.name)
    for prefix, field in re.findall(r"\b([A-Z]\w*)\.([A-Z][A-Z0-9_]+)\b", code):
        namespaces = [prefix] if lua.globals()[prefix] is not None else (
            "CollectibleType Card EffectVariant EntityType ButtonAction InputHook PlayerType "
            "RoomType GridCollisionClass GridEntityType PillEffect TrinketType PickupVariant "
            "TearFlags HeartSubType EntityFlag WeaponType PickupPrice"
        ).split()
        assert any(lua.globals()[ns][field] is not None for ns in namespaces), (source, prefix, field)
        checks += 1
lua.execute("include('speedrun_ai.pilot'); include('speedrun_ai.hud')")
print(f"{checks} enum references checked, Lua 5.3 modules compiled and loaded.", flush=True)
for suite in sorted(Path(__file__).parent.glob("*.lua")):
    group = GROUPS[args.group]
    number = int(suite.name.split("_")[0])
    if number and group is not None and number not in group:
        continue
    print(f"Running {suite.name}", flush=True)
    lua.execute(suite.read_text(encoding="utf-8"), name=suite.name)
assert lua.globals().testCount() > 0
print(f"All {lua.globals().testCount()} assertions passed.")
