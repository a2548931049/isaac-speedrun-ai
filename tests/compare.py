"""Run identical synthetic scenarios on two releases. No game launches or saves."""
import argparse
import csv
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from runtime import ROOT, TESTS, runtime


def run(game, mod, args):
    lua = runtime(game, mod)
    lua.execute((TESTS / "00_environment.lua").read_bytes())
    bench = lua.execute((TESTS / "bench/scenes.lua").read_bytes())
    for name in args.scenes:
        begin = time.perf_counter()
        results = []
        for seed in range(args.start, args.start + args.count):
            values = bench(name, seed, args.trace, args.legacy)
            results.append(dict(values))
        elapsed = time.perf_counter() - begin
        n = len(results)
        clear = sum(r["clear"] for r in results)
        clean = sum(r["clear"] and not r["damage"] for r in results)
        damage = sum(r["damage"] for r in results)
        frames = sum(r["ticks"] for r in results)
        shots = sum(r["shots"] for r in results)
        hits = sum(r["hits"] for r in results)
        print(f"{name:12}  {clear:3}/{n}  {clean:3}/{n}   {damage:4}   {frames/n:7.1f}"
              f"    {hits:4}/{shots:<4}  {elapsed*1000/frames:6.3f}", flush=True)
        for row in results:
            yield {"scene": name, **row}


def compare(args, directory):
    print("scene         passed  unhurt  damage  avg ticks   hit/shot    ms/tick")
    with TemporaryDirectory() as temp:
        for source in args.versions:
            print(source.name)
            mod = source
            if source.suffix == ".zip":
                mod = Path(temp) / source.stem / "isaac_speedrun_ai"
                with ZipFile(source) as archive:
                    archive.extractall(mod.parent)
            rows = list(run(args.game, mod, args))
            if directory:
                directory.mkdir(parents=True, exist_ok=True)
                with (directory / f"{source.stem}.csv").open("w", newline="") as f:
                    writer = csv.DictWriter(f, sorted(rows[0]))
                    writer.writeheader()
                    writer.writerows(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path)
    parser.add_argument("versions", nargs="*", type=Path, default=[
        ROOT / "dist/IsaacSpeedrunAI-1.0.0.zip", ROOT / "isaac_speedrun_ai"])
    parser.add_argument("--scenes", nargs="+", default=[
        "cross", "waves", "curve", "after", "sidestep", "pursuit", "cover", "swarm", "shell"])
    parser.add_argument("--count", type=int, default=24)
    parser.add_argument("--start", type=int, default=1)
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--legacy", action="store_true", help="use the earlier simplified drift and friction model")
    parser.add_argument("--csv", type=Path)
    options = parser.parse_args()
    if options.count < 1:
        parser.error("At least one seed is required.")
    compare(options, options.csv)
