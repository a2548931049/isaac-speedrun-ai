"""Deterministic case sets and isolated Lua workers for the offline benchmarks."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import sys
from tempfile import NamedTemporaryFile
from threading import local
from time import perf_counter
from zipfile import ZipFile

import lupa
from runtime import ROOT, TESTS, runtime

COMBAT = ("cross", "waves", "curve", "after", "sidestep", "pursuit", "cover", "swarm", "shell")
ROUTES = {"entrance": 16, "spikes": 48, "spikes-back": 48, "budget": 24, "patrol": 64}
EXPLORE = {"spike-lab": 296, "key-lab": 56, "lanes": 48, "gear": 72}
BOSSES = {"gemini": 132, "monstro2": 48, "landing": 36, "twin": 96}
WINDOWS = {"eye": 144, "recovery": 72, "reinforcements": 36}
MECHANICS = {"bloat": 54, "guts": 24, "alcove": 24, "charge": 36, "curtain": 232}
LOADOUTS = {"choice": 96, "volley": 96, "coast": 64, "bundle": 144, "finish": 32, "charm": 48}
ESCAPE = {"cohort": 48, "evac": 96, "chase": 72, "blocked": 96, "arc": 96, "fuse": 48}
PASSES = ("famine", "famine-jolt", "rider", "dangle", "turdling", "queen", "tether", "globin", "skinny", "column",
          "dirt", "hoppers", "gurgling", "whistle", "pooter", "little-haunt", "dead-end",
          "whistle-wall", "pooter-wall", "little-haunt-wall", "dangle-wall", "puff", "hop-mix", "lane-fight")
MAW = ("maw-spiral", "maw-wave", "maw-fast", "maw-reverse", "maw-pair")
PRESSURE = ("fly-ring", "fly-block", "swarm-wall", "gaper-wall", "fatty-wall", "spider-run")
PURSUIT = tuple(s+"-fight" for s in PRESSURE) + ("spike-loop",)
SCENES = (*PASSES, *PRESSURE, *PURSUIT, *COMBAT, *ROUTES, "hunter", "sky", "host-edge", "islands", "bridge", *MAW, "gallery", "pincer", "chest", "bends", "gush", "worm", "steering", "crowd", "windup", "detour", "angel", "chain", "push", "dash", "twins", "twins-long", "twins-60", "twins-entry", "twins-slide", "twins-pulse", *EXPLORE, *BOSSES, *WINDOWS, *MECHANICS, *LOADOUTS, *ESCAPE)
LAB_SUITES = ("loadouts", "bosses", "mechanics", "windows", "explore", "full", "holdout", "escape")
LAB_BASE = ROOT / "dist/IsaacSpeedrunAI-1.1.12.zip"
SUITES = ("smoke", "routes", "cycle", *LAB_SUITES, "lab")
CACHE = ROOT / ".offline" / "cache"


def cases(suite):
    if suite == "lab":
        return ([case for group in LAB_SUITES for case in cases(group)]
                + [("volley", n) for n in range(LOADOUTS["volley"]+1, 289)]
                + [("sky", n) for n in range(1, 49)])
    if suite == "smoke":
        selected = {"entrance": [5, 7, 8], "spikes": [13], "spikes-back": [1, 13, 25, 37],
                    "budget": [1, 2, 3], "patrol": [13, 16], "hunter": [103, 104],
                    "waves": [1002], "pursuit": [1017]}
        return [(name, n) for name, ids in selected.items() for n in ids]
    if suite == "cycle":
        return [(name, n) for name in ("spikes", "spikes-back") for n in range(1, 481)]
    if suite == "holdout":
        return [(name, n) for name in COMBAT for n in range(2001, 2025)]
    groups = {"explore": EXPLORE, "bosses": BOSSES, "windows": WINDOWS, "mechanics": MECHANICS,
              "loadouts": LOADOUTS, "escape": ESCAPE}
    if suite in groups:
        sizes = groups[suite]
        return [(name, n) for name, count in sizes.items() for n in range(1, count + 1)]
    routes = [(name, n) for name, count in ROUTES.items() for n in range(1, count + 1)]
    if suite == "routes":
        return routes
    if suite == "full":
        return routes + [("hunter", n) for n in range(1, 145)] + [
            (name, n) for name in COMBAT for n in range(1001, 1097)]
    raise ValueError(f"Unknown suite {suite}")


def snapshot(source, dest):
    """Freeze only Lua inputs. Two archives with the same basename stay separate."""
    if source.is_dir():
        files = {p.relative_to(source).as_posix(): p.read_bytes() for p in source.rglob("*.lua")}
    else:
        with ZipFile(source) as archive:
            prefix = "isaac_speedrun_ai/"
            files = {p[len(prefix):]: archive.read(p) for p in archive.namelist()
                     if p.startswith(prefix) and p.endswith(".lua")}
    if "main.lua" not in files or "speedrun_ai/pilot.lua" not in files:
        raise ValueError(f"Expected the mod directory or a packaged ZIP: {source}")
    digest = sha256()
    for name, data in sorted(files.items()):
        path = PurePosixPath(name)
        if path.is_absolute() or ".." in path.parts or "\\" in name or ":" in name:
            raise ValueError(f"Invalid Lua file path: {name}")
        target = dest / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        digest.update(name.encode() + b"\0" + sha256(data).digest())
    return digest.hexdigest()


def environment_key(game, samples, legacy):
    info = [sys.version, lupa.__version__, "lua53", samples, legacy]
    digest = sha256(json.dumps(info, sort_keys=True).encode())
    for p in [game / "resources/scripts/enums.lua", TESTS / "00_environment.lua",
              TESTS / "runtime.py", TESTS / "samples.py", Path(__file__),
              *sorted((TESTS / "bench").glob("*.lua"))]:
        digest.update(p.name.encode() + b"\0" + sha256(p.read_bytes()).digest())
    return digest.hexdigest()


def save_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = NamedTemporaryFile("w", dir=path.parent, encoding="utf-8", delete=False)
    try:
        with temp:
            json.dump(value, temp, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
        os.replace(temp.name, path)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def run(game, mod, inputs, samples, jobs=1, legacy=False, trace=False):
    # Every worker owns a Lua runtime. map preserves the case order.
    worker = local()

    def simulate(case):
        name, seed = case
        if not hasattr(worker, "lua"):
            lua = worker.lua = runtime(game, mod, samples)
            lua.execute((TESTS / "00_environment.lua").read_bytes())
            if trace:
                lua.globals().print = lambda *args: print(*args, sep="\t")
                lua.execute((TESTS / "bench/trace.lua").read_bytes())
            worker.bench = lua.execute((TESTS / "bench/scenes.lua").read_bytes())
        if trace:
            print(f"\n{name} #{seed}", flush=True)
            worker.lua.execute("TRACE={}")
        start = perf_counter()
        try:
            row = dict(worker.bench(name, seed, trace, legacy))
        except Exception as error:
            raise RuntimeError(f"{name} #{seed}: {error}") from error
        row.update(scene=name, ms=(perf_counter() - start) * 1000)
        if trace:
            frames = worker.lua.globals().TRACE
            row["trace"] = [dict(frames[i]) for i in range(1, len(frames)+1)]
            if name == "bundle":
                # The fight reuses the standard fixture's local clock.
                # Present one continuous timeline, split at the room change.
                for tick, frame in enumerate(row["trace"], 1):
                    frame.update(tick=tick, part="shop" if tick <= row["buyTicks"] else "battle")
        return row

    if trace or jobs == 1 or len(inputs) == 1:
        return list(map(simulate, inputs))
    with ThreadPoolExecutor(max_workers=min(jobs, len(inputs))) as pool:
        return list(pool.map(simulate, inputs))


def benchmark(args, mod, inputs, samples, identity):
    # Only cache the comparison baseline. Always execute the candidate.
    key = sha256(json.dumps([identity, inputs]).encode()).hexdigest()
    path = CACHE / ("baseline-" + key + ".json")
    cacheable = args.audit and identity and not args.trace
    if cacheable and not args.fresh and path.is_file():
        try:
            rows = json.loads(path.read_text(encoding="utf-8"))
            if [(r["scene"], r["seed"]) for r in rows] == inputs:
                return rows, True
        except (ValueError, KeyError, TypeError):
            pass
    rows = run(args.game, mod, inputs, samples, args.jobs, args.legacy, args.trace)
    if cacheable:
        save_json(path, rows)
        files = sorted(CACHE.glob("baseline-" + "?" * 64 + ".json"),
                       key=lambda f: f.stat().st_mtime, reverse=True)
        for old in files[12:]:
            if all(c in "0123456789abcdef" for c in old.stem[9:]):
                old.unlink(missing_ok=True)
    return rows, False
