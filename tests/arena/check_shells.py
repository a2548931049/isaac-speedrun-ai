"""Check Arena's real command parser and movement driver without starting Isaac.

Optional --kits builds manual-start ZIPs. No game process or installed mod is touched.
"""
import argparse
import csv
from contextlib import nullcontext
from hashlib import sha256
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tests"), str(ROOT / "tools")]
import arena
from runtime import runtime

# ID, floor, layout, roster, precise player and NPC positions. 1.89 is
# offset from the original 86-unit gap because Arena requires at least 100.
CASES = (
    ("host-edge", "4", "1.19", "27x1", "238,266", ("358,262",)),
    ("host-pit", "4", "1.89", "27x1", "240,400", ("320,320",)),
    ("worm-center", "8b", "1.187", "221x1", "192,280", ("320,280",)),
    ("worm-edge", "7b", "1.188", "221x1", "208,281", ("80,280",)),
    ("gush", "5b", "1.1298", "309x2", "190,370", ("320,360", "320,200")),
)
VERSIONS = ("1.1.27", "1.1.28")


def build_args(case, version, speed, output):
    name, stage, layout, roster, player, spawns = case
    args = ["build", "--stage", stage, "--room", layout, "--enemy", roster, "--player", player,
            "--rounds", "3", "--speed", str(speed), "--timeout", "30",
            "--seed", "210054" if name=="host-edge" else "171403", "--track-npcs",
            "--zip", str(output)]
    if version is not None:
        args += ["--ai", str(ROOT / f"dist/IsaacSpeedrunAI-{version}.zip")]
    for point in spawns:
        args += ["--spawn", point]
    return arena.parser().parse_args(args)


def check_case(case, version, speed, folder, api):
    name, stage, room, roster, player, spawns = case
    path = folder / f"{name}-{version or 'workspace'}-{speed}x.zip"
    args = build_args(case, version, speed, path)
    arena.build(args)
    expected_wake = version != "1.1.27"
    if version is None:
        version = ElementTree.parse(arena.AI.parent / "metadata.xml").findtext("version")
    command = f"{stage} {room} {roster} 3 {speed} 30"
    with TemporaryDirectory(prefix="isaac-room-") as temp:
        mod = Path(temp)
        with ZipFile(path) as z, (ZipFile(args.ai) if args.ai else nullcontext()) as release:
            if z.testzip() is not None:
                raise ValueError("Bad kit checksum")
            for member in z.namelist():
                rel = member.removeprefix("IsaacArena/")
                target = (mod / rel).resolve()
                if not member.startswith("IsaacArena/") or not target.is_relative_to(mod.resolve()):
                    raise ValueError("Unexpected kit member")
                content = z.read(member)
                if rel.startswith("speedrun_ai/"):
                    expected = (release.read("isaac_speedrun_ai/"+rel) if release
                                else (arena.AI.parent / rel).read_bytes())
                    if content != expected:
                        raise ValueError("Embedded AI mismatch")
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(content)
        lua = runtime(api, mod)
        lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
        for script in mod.rglob("*.lua"):
            lua.compile(script.read_bytes(), name=script.name)
        check = lua.execute(Path(__file__).with_name("check_shells.lua").read_bytes())
        result = dict(check(command, version, speed, expected_wake))
    return dict(case=name, version=version, speed=speed, room=room, stage=stage,
                player=player, spawns=" ".join(spawns), console="arena "+command,
                sha256=sha256(path.read_bytes()).hexdigest(), **result)


def audit(folder, api):
    folder.mkdir(exist_ok=True, parents=True)
    if any(folder.iterdir()):
        raise ValueError("Output directory must be empty")
    results = [check_case(case, version, speed, folder, api)
               for case in CASES for version in VERSIONS for speed in (7,1)]
    with (folder/"checks.csv").open("w", encoding="utf-8-sig", newline="") as out:
        writer=csv.DictWriter(out,fieldnames=list(results[0]))
        writer.writeheader()
        writer.writerows(results)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kits", type=Path, help="Keep manual-start kits and checks.csv in a new directory")
    parser.add_argument("--api", type=Path, default=ROOT/".offline/api")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="isaac-shells-") as tmp:
        results = audit(args.kits or Path(tmp),args.api)
    for r in results:
        print(r["case"],r["version"],r["speed"],"first command",r["firstFire"])
    print(f"Validated {len(results)} configurations offline. No engine trials.")


if __name__=="__main__":
    main()
