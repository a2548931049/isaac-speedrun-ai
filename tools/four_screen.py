"""Read-only validation of a fixed two-version, first-hit/floor-four screen.

Consume one archived game.log.gz and status.json per independent start.
Do not infer a win from a partial log or silently replace a failed attempt.
"""
import argparse
import csv
import json
from math import comb, hypot, isfinite
from pathlib import Path
import re

if __package__:
    from . import baseline, run_audit, training
else:
    import baseline, run_audit, training


def require(ok, message):
    if not ok:
        raise ValueError(message)


def clock(data, tick, rate):
    begins = re.findall(r"\[Training\] begin speed=(\d+) continued=(\w+)", data)
    rates = re.findall(r"\[Training\] rate=(\d+) tick=(\d+)", data)
    totals = re.findall(r"\[Training\] total (.+)", data)
    require(begins == [(str(rate), "false")] and len(totals) == 1 and rates
            and rates[0] == (str(rate), "0")
            and all(v == "1" and int(t) >= tick for v, t in rates[1:]), "Clock interrupted")
    values = training.fields(totals[0])
    frames, ms = int(values["frames"]), int(values["ms"])
    require(frames >= tick > 0 and ms > 0 and int(values["extra"]) > 0, "Clock did not advance")
    require(abs(frames * 1000 / (30 * ms) - float(values["x"])) < .001, "Inconsistent timing")
    return frames, ms


def endpoint(run, room_cap=9000):
    """Order events by game time. An exit can be logged after the stopping frame."""
    events = [(d["tick"], 0, "first_hit") for d in run["damage"]]
    events.extend((d["tick"], 1, "health_loss") for d in run["losses"])
    for visit in run["segments"]:
        if visit["room"].startswith("4/"):
            events.append((visit["start"], 2, "floor4"))
        # A regenerating target may reset dry repeatedly without dying.
        # The independently chosen hard limit still counts as a failure.
        crossed = next((r for r in visit["trace"] if r["active"] > room_cap), None)
        if crossed:
            events.append((crossed["tick"], 3, "room_limit"))
    if run.get("end_tick"):
        events.append((run["end_tick"], 4, "end"))
    require(events, "No observed stopping event")
    tick, _, reason = min(events)
    return tick, reason


def health_review(run, data):
    """Keep strict results intact. Flag a fully documented Strength expiry separately."""
    if baseline.clean_four(run):
        return "clean"
    if run["damage"] or run["losses"]:
        return "damage"
    cards = [(int(t), g) for t, g in re.findall(r"\[Review\] card t(\d+) id=12 grid=(-?\d+)\b", data)]
    caps = [(int(t), g, int(cap)) for t, g, cap in re.findall(
        r"\[Review\] health t(\d+) grid=(-?\d+) hp=\d+,\d+,\d+ max=(\d+)\b", data)]
    prior = bonus = None
    expired = False
    for v in run["segments"]:
        now = list(map(int, v["hp"].split(",")))
        if prior and (sum(now[:2]) < sum(prior[:2]) or now[2] < prior[2]):
            if not bonus or prior != bonus[1] or now != bonus[0]:
                return "unverified"
            if not any(t == v["start"] and g == v["grid"] and cap == bonus[2] for t, g, cap in caps):
                return "unverified"
            expired = True
        if v["room"].startswith("4/"):
            return "strength_expired" if expired else "unverified"
        if not v.get("end") or v["reason"] not in ("room", "level"):
            return "unverified"
        bonus = None
        prior = now
        for h in run["health"]:
            if h["visit"] != v["id"]:
                continue
            if h["before"] != prior:
                return "unverified"
            prior = h["after"]
            if (prior == [now[0]+2, *now[1:]] and h["before"] == now
                    and any(v["start"] <= t <= h["tick"] <= t+2 and g == v["grid"] for t, g in cards)):
                before = [cap for t, g, cap in caps if v["start"] <= t < h["tick"] and g == v["grid"]]
                if before and any(t == h["tick"] and g == v["grid"] and cap == before[-1]+2
                                  for t, g, cap in caps):
                    bonus = now, prior, before[-1]
    return "unverified"


def attempt(data, status, rate=7):
    require(not training.ERROR.search(data) and "[Arena]" not in data and "[ITEST]" not in data
            and data.count("[Speedrun AI] Seed ") == 1
            and len(re.findall(r"\[Speedrun AI\] \d+\.\d+\.\d+ loaded\b", data)) == 1, "Unexpected session")
    require("Setting PersistentGameData ReadOnly to True" in data and
            "SteamCloud is either not available or disabled" in data, "Missing isolation evidence")
    run, = run_audit.summarize(data.splitlines())
    visits = run["segments"]
    require(visits and visits[0]["room"].startswith("1/") and visits[0]["start"] == 1
            and int(visits[0]["frame"]) == 1 and not run["continued"] and run["version"], "Invalid start")
    audit = run_audit.audit_run(run)
    require(not audit["takeovers"] and audit["excluded"] in (None, "unfinished")
            and not run.get("incomplete") and not run.get("recording_error"), "Interrupted AI")
    for tag, count in (("Visit", len(visits)), ("Leave", len(visits)), ("Health", len(run["health"])),
                       ("Damage", len(run["damage"])), ("Trace", sum(len(v["trace"]) for v in visits))):
        require(data.count("[Speedrun AI] "+tag+" ") == count, "Lost "+tag+" records")
    tick, reason = endpoint(run)
    require(status.get("checked") is True and (tick, reason) == (status["lastTick"], status["reason"]),
            "Stop reason or tick mismatch")
    wall = float(status["seconds"])
    require(isfinite(wall) and wall > 0, "Invalid wall time")
    frames, ms = clock(data, tick, rate)
    at = [v for v in visits if v["start"] <= tick]
    for v in at:
        trace = v["trace"]
        require(trace and trace[0]["active"] == 1 and trace[0]["tick"] == v["start"]
                and 0 <= v["active"]-trace[-1]["active"] <= 2 and
                all(0 < b["active"]-a["active"] <= 3 and a["tick"] < b["tick"]
                    for a, b in zip(trace, trace[1:])), "Non-contiguous decisions")
    review = health_review(run, data) if reason == "floor4" else "failed"
    if reason == "floor4":
        require(not audit["payments"] and not run["damage"] and not run["losses"], "Unsafe floor-four claim")
    return dict(version=run["version"], seed=run["seed"], outcome=reason, tick=tick,
                room=at[-1]["room"], layout=at[-1]["layout"], health=review,
                clean_four=int(review == "clean"), reviewed=int(review in ("clean", "strength_expired")),
                callbacks=len(run["damage"]), losses=len(run["losses"]), payments=audit["payments"],
                target_speed=rate, frames=frames, ms=ms, seconds=wall)


def comparison(a, m, b, n):
    """Two-sided Fisher test and independent Wilson/Newcombe risk difference."""
    require(0 <= a <= m and 0 <= b <= n and min(m, n) > 0, "Invalid denominators")
    total = a+b
    weights = [comb(m, i)*comb(n, total-i) if 0 <= total-i <= n else 0 for i in range(m+1)]
    p = sum(w for w in weights if w <= weights[a]) / sum(weights)
    x, y = a/m, b/n
    lo, hi = baseline.interval(a, m)
    low, high = baseline.interval(b, n)
    return dict(base=a, base_n=m, candidate=b, candidate_n=n, difference=y-x,
                lower=y-x-hypot(y-low, hi-x), upper=y-x+hypot(high-y, x-lo), fisher_two_sided=p)


def compare(groups, count, rate=7):
    require(count > 0 and 2 <= rate <= 60, "Invalid count or speed")
    seen, rows, versions = set(), [], []
    for paths in groups:
        require(len(paths) == count, "Wrong number of attempts")
        batch = []
        for folder in paths:
            data, _ = baseline.read(folder / "game.log.gz")
            status = json.loads((folder / "status.json").read_text(encoding="utf-8-sig"))
            require(status["label"] == folder.name, "Mislabelled session")
            row = attempt(data, status, rate)
            require(row["seed"] not in seen, "Repeated seed")
            seen.add(row["seed"])
            batch.append(dict(run=folder.name, **row))
        require(len({r["version"] for r in batch}) == 1, "Mixed versions in one group")
        versions.append(batch[0]["version"])
        rows.append(batch)
    require(len(versions) == 2 and versions[0] != versions[1], "Need two different versions")
    stats = {"versions": versions}
    for name in ("clean_four", "reviewed"):
        stats[name] = comparison(sum(r[name] for r in rows[0]), count, sum(r[name] for r in rows[1]), count)
    return rows[0]+rows[1], stats


def folders(root, prefix, count):
    require(re.fullmatch(r"[A-Za-z0-9_-]+",prefix), "Invalid batch prefix")
    expected = [root / f"{prefix}_{i:02}" for i in range(1, count+1)]
    found = {d for d in root.iterdir() if d.is_dir() and re.fullmatch(re.escape(prefix)+r"_\d+", d.name)}
    require(found == set(expected), "Missing or extra attempts in "+prefix)
    return expected


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", type=Path, help="Parent directory containing per-attempt folders")
    parser.add_argument("--base", required=True, help="Old run prefix, e.g. r58")
    parser.add_argument("--candidate", required=True, help="New run prefix, e.g. r59")
    parser.add_argument("--count", type=int, required=True, help="Predeclared number per version")
    parser.add_argument("--rate", type=int, default=7)
    parser.add_argument("--csv", type=Path, help="New summary file, never overwrite a log")
    args = parser.parse_args()
    if not 1 <= args.count <= 10000 or not 2 <= args.rate <= 60:
        parser.error("Invalid count or speed")
    try:
        groups = [folders(args.runs, prefix, args.count) for prefix in (args.base, args.candidate)]
        results, stats = compare(groups, args.count, args.rate)
        if args.csv:
            with args.csv.open("x", encoding="utf-8", newline="") as f:
                writer = csv.DictWriter(f, fieldnames=list(results[0]), lineterminator="\n")
                writer.writeheader()
                writer.writerows(results)
        print(json.dumps(stats, indent=2))
    except (OSError, KeyError, TypeError, ValueError, EOFError) as exc:
        parser.error(str(exc))
