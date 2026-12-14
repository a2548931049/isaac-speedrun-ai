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
              f"    {sum(r['ms'] for r in group)/sum(r.get('simTicks',r['ticks']) for r in group):6.3f}")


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
    if args.slow != 15:
        parts.extend(["--slow", str(args.slow)])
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
        for field in ("speed", "room", "loadout", "mutation", "phase", "period", "safe", "radius"):
            if old.get(field) != new.get(field):
                raise ValueError(f"Mismatched {field} for {scene} #{seed}")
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
        if new.get("keyViolation") and not old.get("keyViolation"):
            regressions.append("keyViolation")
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
        both = old["clear"] and new["clear"]
        row = dict(scene=scene, seed=seed, speed=new["speed"], before=old["ticks"], after=new["ticks"],
                   room=new.get("room", scene), loadout=new.get("loadout", "standard"),
                   delta=delta, oldDamage=old["damage"], damage=new["damage"], oldClear=old["clear"],
                   clear=new["clear"], regression=",".join(regressions), issues=",".join(issues),
                   newFailure=bool(old["clear"] and not new["clear"]),
                   newDamage=old["damage"] == 0 and new["damage"] > 0,
                   lost=bool(clean(old) and not clean(new)), gained=bool(not clean(old) and clean(new)),
                   slower=bool(both and delta >= args.slow), increased=bool(both and delta > 0),
                   faster=bool(both and delta < 0), tied=bool(both and delta == 0),
                   replay=f"{prefix} --scenes {scene} --start {seed} --count 1 --trace")
        for key in ("phase", "variant", "wait", "contact", "returns", "bombsSpent", "keysSpent",
                    "mutation", "radius", "period", "safe", "referenceClear", "keyViolation", "lane"):
            if key in new:
                row[key] = new[key]
        if "expected" in new:
            row.update(expected=new["expected"], taken=new["taken"], oldTaken=old["taken"])
        if "buyTicks" in new:
            row.update(buyTicks=new["buyTicks"], oldBuyTicks=old["buyTicks"],
                       fightTicks=new["fightTicks"], oldFightTicks=old["fightTicks"])
        if "trace" in new:
            row["firstChange"] = first_change(old["trace"], new["trace"])
        result.append(row)
    return result


def counts(rows):
    return {field: sum(r[field] for r in rows) for field in
            ("newFailure", "newDamage", "lost", "gained", "slower", "faster", "increased", "tied")}


def breakdown(before, after, diffs):
    a, b = index(before), index(after)
    groups = []
    for scene, cases in grouped(diffs, "scene").items():
        for field in (None, "speed", "room", "loadout"):
            buckets = grouped(cases, field) if field else {None: cases}
            for value, rows in sorted(buckets.items()):
                ids = [(r["scene"], r["seed"]) for r in rows]
                groups.append(dict(scene=scene, dimension=field, value=value,
                                   speed=value if field=="speed" else None,
                                   old=summary([a[i] for i in ids]), new=summary([b[i] for i in ids]),
                                   regressions=sum(bool(r["regression"]) for r in rows), **counts(rows)))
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
    # Preserve the original scene / speed rows for consumers that select
    # the totals via speed == null.
    report = dict(versions=versions, environment=environment, slow=args.slow, totals=counts(diffs),
                  gate=args.gate, failed=fails(args.gate, diffs), cases=diffs,
                  groups=[g for g in groups if g["dimension"] in (None,"speed")],
                  categories=[g for g in groups if g["dimension"] in ("room","loadout")])
    if args.trace:
        left, right = index(before), index(after)
        report["traces"] = [dict(old=left[k]["trace"], new=right[k]["trace"]) for k in index(diffs)]
    write_csv(directory / "diff.csv", diffs)
    save_json(directory / "report.json", report)
    template = (TESTS / "report.html").read_text(encoding="utf-8")
    data = json.dumps(report, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    (directory / "index.html").write_text(template.replace("__REPORT__", data.replace("<", "\\u003c")),
                                          encoding="utf-8")
    print(f"Report: {directory / 'index.html'}")


def show_changes(diffs):
    regressions = [r for r in diffs if r["regression"]]
    ranked = sorted((r for r in diffs if r["increased"]), key=lambda r: -r["delta"])
    issues = [r for r in diffs if r["issues"]]
    print(f"Paired {len(diffs)} | new regressions {len(regressions)} | unhurt gained "
          f"{sum(r['gained'] for r in diffs)} / lost {sum(r['lost'] for r in diffs)}"
          f" | slower (threshold) {sum(r['slower'] for r in diffs)} | candidate issues {len(issues)}")
    for name, group in grouped(diffs, "scene").items():
        c = counts(group)
        print(f"  {name}: new failures {c['newFailure']}, new damage {c['newDamage']}, "
              f"unhurt +{c['gained']}/-{c['lost']}, faster/slower/tied "
              f"{c['faster']}/{c['increased']}/{c['tied']}")
    for row in diffs:
        if "firstChange" in row:
            print(f"{row['scene']} #{row['seed']} first differing decision: {row['firstChange']}")
    shown = set()
    for title, rows, deduplicate in (("New failures", [r for r in diffs if r["newFailure"]], False),
                                    ("New damage", [r for r in diffs if r["newDamage"]], False),
                                    ("Largest slowdowns", ranked, False),
                                    ("Other regressions", regressions, True),
                                    ("Other candidate issues", issues, True)):
        remaining = [r for r in rows if not deduplicate or (r["scene"], r["seed"]) not in shown]
        if not remaining:
            continue
        print(f"{title} ({min(5,len(remaining))} of {len(remaining)}):")
        for r in remaining[:5]:
            shown.add((r["scene"], r["seed"]))
            print(f"  {r['scene']} #{r['seed']} {r['issues'] or 'slower'} | {r['room']} "
                  f"{r['loadout']} speed {r['speed']} | ticks {r['before']} -> {r['after']} "
                  f"({r['delta']:+}) damage {r['oldDamage']} -> {r['damage']}")
            print("  " + r["replay"])
