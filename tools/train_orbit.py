"""Fit Eternal Fly contact forecasts from completed Isaac Arena --track-npcs logs."""
import argparse
from collections import deque
from math import isfinite, sqrt
from pathlib import Path

if __package__:
    from .arena import parse_log
else:
    from arena import parse_log

HORIZONS = (2, 4, 6, 8, 11, 14, 21)


def pairs(data):
    """Return only unambiguous 96.0 / 55.2 parent pairs from this one frame."""
    actors = {}
    for item in data.split("|"):
        if not item:
            continue
        kind, key, x, y, vx, vy, _, owner, link, collision = item.split(",")
        values = tuple(map(float, (x, y, vx, vy)))
        if not all(map(isfinite, values)):
            raise ValueError("Invalid track coordinates")
        pos, vel = complex(*values[:2]), complex(*values[2:])
        actors[key] = (kind, pos, vel, owner, link, collision) if key not in actors else None
    for key, fly in actors.items():
        if not fly or fly[0] != "96.0" or fly[4] != "p" or fly[5] == "0":
            continue
        parent = actors.get(fly[3])
        if not parent or parent[0] != "55.2":
            continue
        offset = fly[1] - parent[1]
        if abs(offset) <= 64 and abs(parent[2]) <= 20:
            yield (key, fly[3]), (fly[1], fly[2], parent[2], offset)


def samples(paths, seen):
    result = {t: [] for t in HORIZONS}
    for path in paths:
        text = path.read_text(encoding="utf-8-sig", errors="replace")
        parse_log(text)  # Exclude aborted, partial or inconsistent trials.
        active = None
        for line in text.splitlines():
            if "[Arena] " not in line:
                continue
            tag, *parts = line.split("[Arena] ", 1)[1].split()
            if tag == "start":
                fields = dict(item.split("=", 1) for item in parts)
                if fields["run"] in seen:
                    raise ValueError("Repeated game seed across input rounds")
                seen.add(fields["run"])
                active, previous, tracks = fields["i"], -1, {}
            elif tag == "round":
                if previous < 0:
                    raise ValueError("No NPC tracks. Use --track-npcs")
                active = None
            elif tag == "track":
                fields = dict(item.split("=", 1) for item in parts)
                tick = int(fields["t"])
                if active != fields["i"] or tick <= previous:
                    raise ValueError("Unexpected track order")
                if tick != previous + 1:
                    tracks = {}
                previous, current = tick, {}
                for key, obs in pairs(fields["data"]):
                    history = tracks.get(key)
                    if not history or abs(obs[0]-history[-1][0]) > 24 or abs(obs[3]-history[-1][3]) > 16:
                        history = deque(maxlen=max(HORIZONS)+2)
                    history.append(obs)
                    current[key] = history
                    for t in HORIZONS:
                        if len(history) < t+2:
                            break
                        pos, vel, carrier, offset = history[-1-t]
                        drift = offset - history[-2-t][3]
                        result[t].append((carrier, drift, obs[0]-pos, vel))
                tracks = current
    return result


def dot(a, b):
    return a.real*b.real + a.imag*b.imag


def fit(rows):
    """One least-squares fit for both axes. No room position or seed features."""
    aa = ab = bb = ay = by = 0.0
    for a, b, y, _ in rows:
        aa += dot(a, a)
        ab += dot(a, b)
        bb += dot(b, b)
        ay += dot(a, y)
        by += dot(b, y)
    det = aa*bb-ab*ab
    if len(rows) < 100 or det <= 1e-9:
        raise ValueError("Insufficient independent movement samples")
    return round((ay*bb-by*ab)/det, 3), round((by*aa-ay*ab)/det, 3)


def evaluate(rows, t, coeff):
    if len(rows) < 100:
        raise ValueError("Insufficient validation samples")
    direct = parent = learned = 0.0
    for a, b, y, v in rows:
        direct += abs(y-t*v)**2
        parent += abs(y-t*a)**2
        learned += abs(y-coeff[0]*a-coeff[1]*b)**2
    return tuple(sqrt(v/len(rows)) for v in (direct, parent, learned))


def export(model):
    lines = ["-- tools/train_orbit.py: 55.2 velocity and change in 96.0 relative position.", "return {"]
    lines.extend(f"    [{t}]={{{a},{b}}}," for t, (a, b) in model.items())
    return "\n".join(lines+["}", ""])


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("train", type=Path, nargs="+")
    cli.add_argument("--validate", type=Path, nargs="+", required=True)
    cli.add_argument("--output", type=Path)
    args = cli.parse_args()
    try:
        seen = set()
        train = samples(args.train, seen)
        valid = samples(args.validate, seen)
        model = {t: fit(train[t]) for t in HORIZONS}
        print("ticks  train  valid  RMSE reported / parent / fitted  coefficients")
        passed = True
        for t, coeff in model.items():
            base, parent, learned = evaluate(valid[t], t, coeff)
            print(f"{t:5} {len(train[t]):6} {len(valid[t]):6} {base:10.2f} {parent:8.2f} {learned:8.2f}   {coeff}")
            passed &= learned < min(base, parent)
        if not passed:
            cli.error("Model does not improve both baselines at every horizon")
        if args.output:
            if args.output.resolve() in {p.resolve() for p in args.train+args.validate}:
                cli.error("Output cannot overwrite a log")
            args.output.write_bytes(export(model).encode("ascii"))
    except (OSError, ValueError, KeyError) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
