"""Compare paired synthetic scenarios. No game launches or save files."""
import argparse
import json
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from time import perf_counter
from zipfile import BadZipFile

from benchmark import (COMBAT, LAB_BASE, ROOT, SCENES, SUITES, benchmark, cases, environment_key, snapshot)
from results import fails, pair, report, show, show_changes, write_csv
from samples import add_inputs, load_samples

OUTPUT = ROOT / ".offline/results"


def selection(args):
    if args.rerun:
        previous = json.loads(args.rerun.read_text(encoding="utf-8"))
        todo = [(r["scene"], r["seed"]) for r in previous["cases"]
                if r["issues"] or r["regression"] or r["slower"]]
        if any(name not in SCENES or type(n) is not int or n < 1 for name,n in todo):
            raise ValueError("Invalid cases in the report")
        return todo
    if args.suite or (args.audit and not args.scenes):
        return cases(args.suite or "smoke")
    return [(name, n) for name in args.scenes or COMBAT
            for n in range(args.start or 1, (args.start or 1)+(args.count or 24))]


def compare(args):
    inputs = selection(args)
    if not inputs:
        print("No unresolved cases to rerun.")
        return 0
    if len(set(inputs)) != len(inputs):
        raise ValueError("Duplicate cases. Specify each scene once.")
    samples = load_samples(args.spikes_log, args.exit_log)
    environment = environment_key(args.game, samples, args.legacy)
    directory = args.csv
    if args.audit and not directory:
        group = "custom" if args.scenes else args.suite or "smoke"
        directory = OUTPUT / ("trace" if args.trace else "rerun" if args.rerun else group)
    elif not directory and len(args.versions) == 2:
        directory = OUTPUT / ("trace" if args.trace else "compare")
    versions, groups = [], []
    started = perf_counter()
    with TemporaryDirectory(prefix="isaac-bench-") as temp:
        for i, source in enumerate(args.versions):
            mod = Path(temp) / str(i)
            digest = snapshot(source, mod)
            print(f"\n{source.name} {digest[:10]} | {len(inputs)} cases", flush=True)
            if i and digest == versions[0]["hash"]:
                print("Identical Lua content. This is a repeatability check, not an improvement.")
            rows, cached = benchmark(args, mod, inputs, samples, [environment, digest] if not i else None)
            versions.append(dict(name=source.name, hash=digest, cached=cached))
            groups.append(rows)
            show(rows)
            print("  baseline cache hit" if cached else "  simulated", flush=True)
            if directory:
                filename = source.stem
                if sum(v.stem.lower() == filename.lower() for v in args.versions)>1 or filename.lower()=="diff":
                    filename = str(i+1) + "-" + filename
                write_csv(directory / (filename + ".csv"), rows)
                if args.trace:
                    for r in rows:
                        write_csv(directory / f"{i+1}-{r['scene']}-{r['seed']}-trace.csv", r["trace"])
    if len(groups) != 2:
        return 0
    diffs = pair(*groups, args)
    show_changes(diffs)
    if directory:
        report(directory, args, versions, environment, *groups, diffs)
    failed = fails(args.gate, diffs)
    status = "FAIL" if failed else "observe" if args.gate == "off" else "OK"
    print(f"Gate {args.gate}: {status} | {perf_counter()-started:.2f}s")
    return int(failed)


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__,allow_abbrev=False)
    parser.add_argument("game", type=Path)
    parser.add_argument("versions", type=Path, nargs="*", help="baseline ZIP or folder, then candidate")
    parser.add_argument("--audit", action="store_true", help=argparse.SUPPRESS)
    select = parser.add_mutually_exclusive_group()
    select.add_argument("--suite", choices=SUITES, help="predefined case IDs")
    select.add_argument("--rerun", type=Path, help="retest unresolved cases from a report.json")
    select.add_argument("--scenes", nargs="+", choices=SCENES)
    parser.add_argument("--count", type=int, help="number per scene (24 by default)")
    parser.add_argument("--start", type=int, help="first case ID (1 by default)")
    parser.add_argument("--trace", action="store_true", help="serial trace, CSV and first decision change")
    parser.add_argument("--legacy", action="store_true", help="earlier drift/friction in combat")
    parser.add_argument("--csv", type=Path, help="directory for paired CSV, JSON and HTML")
    parser.add_argument("--jobs", type=int, default=min(os.cpu_count() or 1,4))
    parser.add_argument("--gate", choices=["off", "regressions", "performance", "strict"])
    parser.add_argument("--slow", type=int, default=15, help="flag successful cases slower by >= N ticks")
    parser.add_argument("--fresh", action="store_true", help="recompute and update the audit baseline")
    add_inputs(parser)
    args = parser.parse_args(argv)
    if any(i is not None and i<1 for i in (args.start, args.count, args.jobs, args.slow)):
        parser.error("start, count, jobs and slow must be positive")
    if (args.suite or args.rerun or args.audit and not args.scenes) and (args.start or args.count):
        parser.error("Use --scenes with --start/--count instead of a preset or --rerun")
    if not args.versions:
        base = "1.1.0" if args.audit else "1.0.0"
        baseline = LAB_BASE if args.suite == "lab" else ROOT / f"dist/IsaacSpeedrunAI-{base}.zip"
        args.versions = [baseline, ROOT / "isaac_speedrun_ai"]
    args.gate = args.gate or ("regressions" if args.audit else "off")
    if (args.audit or args.gate != "off") and len(args.versions) != 2:
        parser.error("Paired checks require exactly two versions")
    return args


if __name__ == "__main__":
    try:
        sys.exit(compare(parse_args()))
    except (ValueError, OSError, BadZipFile, RuntimeError, KeyError, TypeError) as error:
        sys.exit(f"Comparison error: {error}")
