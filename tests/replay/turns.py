"""Check whether a three-tick steering change can avoid a synthetic contact."""
import argparse
import csv
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests"))
from benchmark import snapshot
from runtime import runtime


# Intercept commands inside the offline fixture, after the AI has decided.
# The trial counter and the eventual score never enter the policy.
DRIVER = """
local load=include
local at,dx,dy
function include(name)
    local module=load(name)
    if name=="speedrun_ai.pilot" then
        local tick=module.tick
        function module:tick(game,p)
            local c=tick(self,game,p)
            if world.time>=at and world.time<at+3 then
                c.mx,c.my=dx,dy
                self.mem.mx,self.mem.my=dx,dy
            end
            return c
        end
    end
    return module
end
local run=dofile(TEST_ROOT.."/bench/scenes.lua")
return function(scene,seed,start,direction)
    at=start or math.huge
    dx,dy=0,0
    if direction and direction>=0 then
        dx,dy=math.cos(direction*math.pi/8),math.sin(direction*math.pi/8)
    end
    return run(scene,seed,false)
end
"""


def check(mod, case):
    scene, seed, contact = case
    lua = runtime(ROOT / ".offline/api", mod)
    lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
    trial = lua.execute(DRIVER)
    base = trial(scene, seed)
    if not base or base["contact"] != contact:
        raise ValueError(f"Expected {scene} #{seed} to first touch on tick {contact}")
    result = dict(scene=scene, seed=seed, contact=contact, gap=round(base["gap"], 5))
    for start in range(contact, 0, -1):
        for direction in range(-1, 16):
            row = trial(scene, seed, start, direction)
            if row["gap"] > 0:
                return dict(result, start=start, lead=contact-start, direction=direction,
                            alternate_gap=round(row["gap"], 5))
    return result


def main(out, inputs, source=ROOT / "dist/IsaacSpeedrunAI-1.1.52.zip"):
    cases = []
    for path in inputs:
        with path.open(encoding="utf-8-sig") as stream:
            for row in csv.DictReader(stream):
                if row["newDamage"] == "True":
                    cases.append((row["scene"], int(row["seed"]), int(row["contact"])))
    if not cases or len(cases) != len(set(cases)):
        raise ValueError("Expected distinct newly damaged cases from the paired comparisons")
    with TemporaryDirectory() as tmp:
        mod = Path(tmp) / "policy"
        snapshot(source, mod)
        with ThreadPoolExecutor(max_workers=3) as pool:
            rows = list(pool.map(lambda case: check(mod, case), cases))
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=[
            "scene","seed","contact","gap","start","lead","direction","alternate_gap"
        ], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(sum("start" in row for row in rows), "of", len(rows), "had a safe alternative")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument("--ai", type=Path, default=ROOT / "dist/IsaacSpeedrunAI-1.1.52.zip")
    args = parser.parse_args()
    main(args.out, args.inputs, args.ai)
