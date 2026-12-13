"""Pair benchmark results by case and make the failures directly reproducible."""
from collections import defaultdict
import csv
from itertools import zip_longest
import json
import math

from benchmark import ROOT, TESTS, save_json


def clean(row):
    return row["clear"] and not row["damage"]


def summary(rows):
    ticks = sorted(r["ticks"] for r in rows)
    n = len(rows)
    return dict(n=n, passed=sum(r["clear"] for r in rows), unhurt=sum(map(clean, rows)),
                damage=sum(r["damage"] for r in rows), timeouts=sum(r.get("timeout", False) for r in rows),
                mean=round(sum(ticks)/n, 2), p95=ticks[math.ceil(.95*n)-1],
                shots=sum(r["shots"] for r in rows), hits=sum(r["hits"] for r in rows))


def grouped(rows, field):
    groups = defaultdict(list)
    for row in rows:
        groups[row[field]].append(row)
    return groups


def show(rows):
    print("scene         passed   unhurt   damage   avg ticks   p95  timeouts   hit/shot    ms/tick")
    for name, group in grouped(rows, "scene").items():
        s = summary(group)
        print(f"{name:12} {s['passed']:4}/{s['n']:<4} {s['unhurt']:4}/{s['n']:<4} {s['damage']:4}"
              f"     {s['mean']:7.1f}   {s['p95']:3}    {s['timeouts']:4}    {s['hits']:5}/{s['shots']:<4}"
              f"    {sum(r['ms'] for r in group)/sum(r['ticks'] for r in group):6.3f}")


def first_change(left, right):
    for a, b in zip_longest(left, right):
        if a is None or b is None:
            return (a or b)["tick"]
        if any(a[k] != b[k] for k in ("tick", "action", "target", "goal", "use")) or any(
                abs(a[k] - b[k]) > 1e-6 for k in ("mx", "my", "sx", "sy")):
            return a["tick"]
    return None


def ps_path(path):
    try:
        path = path.resolve().relative_to(ROOT)
    except ValueError:
        pass
    return "'" + path.as_posix().replace("'", "''") + "'"


def replay_prefix(args):
    parts = [r".\Run-OfflineTests.cmd", "compare", *map(ps_path, args.versions)]
    if args.game.resolve() != ROOT / ".offline/api":
        parts.extend(["--game", ps_path(args.game)])
    if args.legacy:
        parts.append("--legacy")
    for option, path in [("--spikes-log", args.spikes_log), ("--exit-log", args.exit_log)]:
        if path:
            parts.extend([option, ps_path(path)])
    return " ".join(parts)


def index(rows):
    data = {(r["scene"], r["seed"]): r for r in rows}
    if len(rows) != len(data):
        raise ValueError("Duplicate scene and case ID")
    return data


def pair(before, after, args):
    a, b = index(before), index(after)
    if a.keys() != b.keys():
        raise ValueError("Missing or extra cases between versions")
    result = []
    prefix = replay_prefix(args)
    for (scene, seed), old in a.items():
        new = b[scene, seed]
        if old["speed"] != new["speed"]:
            raise ValueError(f"Mismatched speed for {scene} #{seed}")
        delta = new["ticks"] - old["ticks"]
        regressions = []
        if old["clear"] and not new["clear"]:
            regressions.append("failed")
        if new.get("timeout") and not old.get("timeout"):
            regressions.append("timeout")
        if new["damage"] > old["damage"]:
            regressions.append("damage")
        if new.get("returns", 0) > old.get("returns", 0):
            regressions.append("return")
        issues = []
        if new.get("reason"):
            issues.append(new["reason"])
        elif new.get("timeout"):
            issues.append("timeout")
        if new.get("returns"):
            issues.append("return")
        if not issues and not new["clear"]:
            issues.append("failed")
        if new["damage"]:
            issues.append("damage")
        slower = bool(old["clear"] and new["clear"] and delta >= args.slow)
        row = dict(scene=scene, seed=seed, speed=new["speed"], before=old["ticks"], after=new["ticks"],
                   delta=delta, oldDamage=old["damage"], damage=new["damage"], oldClear=old["clear"],
                   clear=new["clear"], regression=",".join(regressions), issues=",".join(issues),
                   lost=bool(clean(old) and not clean(new)), gained=bool(not clean(old) and clean(new)),
                   slower=slower, replay=f"{prefix} --scenes {scene} --start {seed} --count 1 --trace")
        for key in ("phase", "variant", "wait", "contact", "returns", "bombsSpent", "keysSpent"):
            if key in new:
                row[key] = new[key]
        if "trace" in new:
            row["firstChange"] = first_change(old["trace"], new["trace"])
        result.append(row)
    return result


def breakdown(before, after, diffs):
    a, b, changes = (grouped(rows, "scene") for rows in (before, after, diffs))
    groups = []
    for scene in a:
        for speed in [None, *sorted({r["speed"] for r in a[scene]})]:
            left, right, rows = ([r for r in data[scene] if speed is None or r["speed"] == speed]
                                 for data in (a, b, changes))
            groups.append(dict(scene=scene, speed=speed, old=summary(left), new=summary(right),
                               lost=sum(r["lost"] for r in rows), gained=sum(r["gained"] for r in rows),
                               regressions=sum(bool(r["regression"]) for r in rows),
                               slower=sum(r["slower"] for r in rows)))
    return groups


def fails(gate, rows):
    return any((gate != "off" and row["regression"]) or
               (gate == "strict" and row["issues"]) or
               (gate == "performance" and row["slower"]) for row in rows)


def write_csv(path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    fields = sorted(set().union(*(row.keys() for row in rows)) - {"trace", "ms"})
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fields, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def report(directory, args, versions, environment, before, after, diffs):
    groups = breakdown(before, after, diffs)
    report = dict(versions=versions, environment=environment, slow=args.slow,
                  gate=args.gate, failed=fails(args.gate, diffs), groups=groups, cases=diffs)
    if args.trace:
        report["traces"] = [dict(old=a["trace"], new=b["trace"]) for a,b in zip(before, after)]
    write_csv(directory / "diff.csv", diffs)
    save_json(directory / "report.json", report)
    template = (TESTS / "report.html").read_text(encoding="utf-8")
    data = json.dumps(report, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    (directory / "index.html").write_text(template.replace("__REPORT__", data.replace("<", "\\u003c")),
                                          encoding="utf-8")
    print(f"Report: {directory / 'index.html'}")


def show_changes(diffs):
    regressions = [r for r in diffs if r["regression"]]
    slower = sorted((r for r in diffs if r["slower"]), key=lambda r: -r["delta"])
    issues = [r for r in diffs if r["issues"]]
    print(f"Paired {len(diffs)} | new regressions {len(regressions)} | unhurt gained "
          f"{sum(r['gained'] for r in diffs)} / lost {sum(r['lost'] for r in diffs)}"
          f" | slower {len(slower)} | candidate issues {len(issues)}")
    for row in diffs:
        if "firstChange" in row:
            print(f"{row['scene']} #{row['seed']} first differing decision: {row['firstChange']}")
    shown = set()
    for row in regressions + slower + issues:
        key = row["scene"], row["seed"]
        if key in shown or len(shown) >= 4:
            continue
        shown.add(key)
        print(f"  {key[0]} #{key[1]} {row['issues'] or 'slower'}"
              f"  ticks {row['before']} -> {row['after']}  damage {row['oldDamage']} -> {row['damage']}")
        print("  " + row["replay"])
