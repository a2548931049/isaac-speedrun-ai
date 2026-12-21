"""Score several possible detonation times on each existing pincer trajectory."""
import argparse
import csv
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/"tests"))
from benchmark import snapshot
from runtime import runtime

AGES = (46, 50, 53, 57, 61, 67, 74, 80, 84)


def trajectories(mod):
    lua = runtime(ROOT / ".offline/api", mod)
    lua.execute((ROOT/"tests/00_environment.lua").read_bytes())
    pincer = lua.execute((ROOT/"tests/bench/escape.lua").read_bytes()).pincer
    result = {}
    # Four speeds x two directions x three accelerations. In each block
    # take the 84-tick trace. The fuse is only a scoring deadline.
    for block in range(3):
        for seed in range(17+24*block, 25+24*block):
            path = {}

            def sample(tick, action, x, y, gap):
                path[tick] = (x, y, gap)

            lua.globals().print = sample
            row = pincer(seed, True)
            if row.phase != 84 or set(path) != set(range(1,85)):
                raise ValueError("Incomplete pincer trace")
            start = path[1][:2]
            first = next((t for t, (x,y,_) in path.items() if (x,y) != start), None)
            result[seed] = dict(speed=row.speed, side=row.mutation, first_motion=first,
                                gap={t: z[2] for t,z in path.items()})
    return result


def measure(versions):
    with TemporaryDirectory(prefix="isaac-pincer-") as tmp:
        tracks = []
        for i, source in enumerate(versions):
            dst = Path(tmp)/str(i)
            digest = snapshot(source,dst)
            samples = trajectories(dst)
            print(source.name, digest[:10], "trajectories", len(samples))
            tracks.append(samples)
    rows = []
    for seed, old in tracks[0].items():
        new = tracks[1][seed]
        if old["speed"] != new["speed"] or old["side"] != new["side"]:
            raise ValueError("Mismatched starting conditions")
        for t in AGES:
            x, y = old["gap"][t], new["gap"][t]
            rows.append(dict(seed=seed, speed=old["speed"], direction=old["side"], age=t,
                             old_first_motion=old["first_motion"], new_first_motion=new["first_motion"],
                             old_distance=round(x,3), new_distance=round(y,3),
                             old_inside=int(x < 90), new_inside=int(y < 90)))
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--csv", type=Path)
    args = parser.parse_args()
    rows = measure([args.base,args.candidate])
    for t in AGES:
        group = [r for r in rows if r["age"] == t]
        print(t, "inside 90", sum(r["old_inside"] for r in group),
              "->", sum(r["new_inside"] for r in group), "of", len(group))
    if args.csv:
        with args.csv.open("x",encoding="utf-8",newline="") as f:
            w = csv.DictWriter(f, list(rows[0]), lineterminator="\n")
            w.writeheader()
            w.writerows(rows)
