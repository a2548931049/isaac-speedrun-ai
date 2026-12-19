"""Re-evaluate the two YAEN blasts from the same recorded starting states."""
from math import hypot
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

from windows import ROOT, clip, simulate, write
from benchmark import snapshot
from combat_replay import API, Player


def measure(player, rows, hit):
    moves = simulate(player, rows)
    last = moves[-1]
    end = hypot(last["nextX"] - hit["ex"], last["nextY"] - hit["ey"])
    # Sample centres at input time. The final blast radius is unknown.
    other = min((hypot(m["x"] - h["x"], m["y"] - h["y"]) - row["s"]["p"]["r"] - h["r"]
                 for row, m in zip(rows, moves) for h in row["s"]["hazards"].values()
                 if h["hazard"] in ("shot", "pool", "body", "fire") and h.get("id") != hit["id"]),
                default=None)
    return round(end, 3), None if other is None else round(other, 3)


def distances(players):
    for name, duration in (("yaen", 60), ("yaen-end", 43)):
        rows, hit = clip(name, duration)
        for n in [*range(8, 21), 24, 30, 36, 42, duration]:
            record = dict(clip=name, tick=hit["time"], frames=n)
            for version, player in players.items():
                record[version + "_end"], record[version + "_other"] = measure(player, rows[-n:], hit)
            yield record


def chain_diagnostics(players, out):
    cases, path = [], []
    for version, player in players.items():
        trial = player.lua.execute((ROOT / "tests/bench/chain.lua").read_bytes())
        for seed in (2331, 2728, 3077, 3222, 3267, 3311, 3312, 3492, 5197):
            trace = player.lua.table()
            result = trial(seed, trace)
            frames = [trace[i] for i in range(1, len(trace) + 1)]
            first, hunter, third = (r for r in frames if r.blast)
            assert abs(min(r.separation for r in (first, hunter, third)) - 90 - result.gap) < 1e-6
            cases.append(dict(version=version, seed=seed, phase=result.phase, ticks=result.ticks,
                              first=round(first.separation, 4), hunter=round(hunter.separation, 4),
                              third=round(third.separation, 4), gap=round(result.gap, 4),
                              damage=result.damage, clear=result.clear))
            if seed == 3222:
                fields = ("frame", "x", "y", "mx", "my", "hx", "hy", "distance")
                for frame in frames[:hunter.frame]:
                    path.append(dict(version=version, **{k: round(frame[k], 4) for k in fields}))
    write(out / "cases.csv", cases)
    write(out / "3222.csv", path)


if __name__ == "__main__":
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".offline/results/yaen"
    out.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as tmp:
        players = {}
        for version in ("1.1.35", "1.1.37", "1.1.38", "1.1.39"):
            mod = Path(tmp) / version
            print(version, snapshot(ROOT / f"dist/IsaacSpeedrunAI-{version}.zip", mod))
            players[version] = Player(API, mod)
        chain_diagnostics(players, out)
        write(out / "distances.csv", distances(players))
