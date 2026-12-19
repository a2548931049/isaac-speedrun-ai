"""Paired offline tests of short attack timelines against the actual Lua controller."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
from hashlib import sha256
import json
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from threading import local
from time import perf_counter
from zipfile import BadZipFile

from attack_cases import compile_scene, sweep, variants
from attack_log import import_logs
from benchmark import ROOT, TESTS, save_json, snapshot
from results import ps_path
from runtime import runtime

LAB = TESTS / "attacks"
BASE = ROOT / "dist/IsaacSpeedrunAI-1.1.14.zip"
OUTPUT = ROOT / ".offline/results"


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def select(args):
    skipped, todo = [], None
    if args.rerun:
        previous = read(args.rerun)
        pack = previous["pack"]
        todo = {(r["id"], r["variant"]): r for r in previous["cases"] if r["new"]["contact"]}
        if not todo:
            return [], [], []
    elif args.logs:
        pack, skipped = import_logs(args.logs)
    else:
        pack = read(args.pack or LAB / "cases.json")
    if not isinstance(pack, list) or len({s["id"] for s in pack}) != len(pack):
        raise ValueError("Use a JSON array of scenes with distinct IDs")
    if args.case:
        pack = [s for s in pack if s["id"] == args.case]
    if args.shift:
        pack = [v for s in pack for v in sweep(s, args.shift)]
    if todo is not None:
        keep = {key for key, _ in todo}
        pack = [s for s in pack if s["id"] in keep]
    trials = [v for s in pack for v in variants(s)
              if (todo is None or (v["id"], v["variant"]) in todo)
              and (not args.quick or v["variant"] == 1)
              and (args.variant is None or v["variant"] == args.variant)]
    if not trials or (todo is not None and len(trials) != len(todo)):
        if skipped:
            write_skipped(args.out, skipped)
        raise ValueError(f"No matching cases or invalid variant. Skipped: {Counter(r['reason'] for r in skipped)}")
    if todo is not None:
        for v in trials:
            original = todo[v["id"], v["variant"]]
            if any(original[k] != value for k, value in v.items()):
                raise ValueError("Variant parameters changed since this report was generated")
    return pack, trials, skipped


def series(table):
    result = []
    for i in range(1, len(table)+1):
        row = table[i]
        result.append([round(x, 5) if isinstance(x, float) else x
                       for x in (row[j] for j in range(1, len(row)+1))])
    return result


def unpack(data):
    row = dict(contact=data.contact, cause=data.cause, exposure=data.exposure,
               gap=round(data.gap, 4), trace=series(data.trace))
    if data.escape:
        alt = dict(data.escape)
        alt["path"] = series(alt["path"])
        row["escape"] = alt
    return row


def simulate(game, mods, scenes, trials, jobs):
    """A worker owns a separate Lua state for each version. Group by timeline."""
    tasks = defaultdict(list)
    for trial in trials:
        tasks[trial["scene"]].append(trial)
    worker = local()
    env = (TESTS / "00_environment.lua").read_bytes()
    sim = (LAB / "sim.lua").read_bytes()

    def execute(item):
        index, batch = item
        if not hasattr(worker, "engines"):
            worker.engines = []
            for mod in mods:
                lua = runtime(game, mod)
                lua.execute(env)
                worker.engines.append((lua, lua.execute(sim)))
        states = [(lua, run, lua.table_from(scenes[index], recursive=True))
                  for lua, run in worker.engines]
        rows = []
        for trial in batch:
            try:
                old, new = [unpack(run(scene, lua.table_from(trial), i == 1))
                            for i, (lua, run, scene) in enumerate(states)]
            except Exception as exc:
                raise RuntimeError(f"{trial['id']} #{trial['variant']}: {exc}") from exc
            change = next((t for t, (a, b) in enumerate(zip(old["trace"], new["trace"]), 1)
                           if a[4:7] != b[4:7] or a[10:] != b[10:]), None)
            visible = next((t for t, shapes in enumerate(scenes[index]["frames"], 1)
                            if any(h["i"] == new["cause"] for h in shapes)), None) if new["cause"] else None
            rows.append(dict(**trial, old=old, new=new, change=change, firstSeen=visible,
                             regression=bool(new["contact"] and not old["contact"]),
                             gained=bool(old["contact"] and not new["contact"])))
        return rows

    with ThreadPoolExecutor(max_workers=min(jobs, len(tasks))) as pool:
        return [row for group in pool.map(execute, tasks.items()) for row in group]


def statistics(rows):
    return dict(n=len(rows), before=sum(not r["old"]["contact"] for r in rows),
                after=sum(not r["new"]["contact"] for r in rows),
                gained=sum(r["gained"] for r in rows), lost=sum(r["regression"] for r in rows),
                witnesses=sum("escape" in r["new"] for r in rows),
                changed=sum(bool(r["change"]) for r in rows),
                ticks=sum(len(r["new"]["trace"]) for r in rows))


def blocked(gate, stats):
    return (gate == "regressions" and stats["lost"] > 0 or
            gate == "strict" and stats["n"] != stats["after"])


def write_skipped(folder, rows):
    folder.mkdir(parents=True, exist_ok=True)
    with (folder / "skipped.csv").open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, ["seed", "version", "visit", "tick", "source", "flags", "reason"])
        writer.writeheader()
        writer.writerows(rows)


def write_report(folder, report):
    save_json(folder / "scenes.json", report["pack"])
    save_json(folder / "report.json", report)
    if report["skipped"]:
        write_skipped(folder, report["rejected"])
    with (folder / "cases.csv").open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["用例", "编号", "移速", "镜像", "横向惯性增量", "纵向惯性增量", "基线首触", "当前首触",
                         "基线最小余量", "当前最小余量", "当前接触帧数", "决策分歧", "可改向帧", "接触对象首见", "新增接触", "消除接触"])
        for r in report["cases"]:
            a, b = r["old"], r["new"]
            writer.writerow([r[k] for k in ("id","variant","speed","mirror","driftX","driftY")] +
                            [a["contact"], b["contact"], a["gap"], b["gap"], b["exposure"], r["change"],
                             b.get("escape", {}).get("start"), r["firstSeen"], r["regression"], r["gained"]])
    template = (LAB / "report.html").read_text(encoding="utf-8")
    data = json.dumps(report, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    (folder / "index.html").write_text(template.replace("/*RESULTS*/", data.replace("<", "\\u003c")),
                                       encoding="utf-8")


def parse_args(argv=None):
    p = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    p.add_argument("game", type=Path)
    p.add_argument("base", type=Path, nargs="?", default=BASE)
    p.add_argument("candidate", type=Path, nargs="?", default=ROOT / "isaac_speedrun_ai")
    source = p.add_mutually_exclusive_group()
    source.add_argument("--logs", type=Path, nargs="+", help="Extract attack hypotheses from .log files or directories")
    source.add_argument("--pack", type=Path, help="Edited scenes.json")
    source.add_argument("--rerun", type=Path, help="Only the candidate contacts in a previous report.json")
    p.add_argument("--case", help="Only the given attack ID")
    p.add_argument("--shift", nargs="+", type=int, help="Shift explicit contact windows of --case by N ticks")
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--variant", type=int, help="One variant of --case")
    mode.add_argument("--quick", action="store_true", help="Original starting conditions only")
    p.add_argument("--out", type=Path)
    p.add_argument("--jobs", default=min(4, os.cpu_count() or 1), type=int)
    p.add_argument("--gate", choices=["off", "regressions", "strict"], default="regressions")
    args = p.parse_args(argv)
    if args.jobs < 1 or (args.variant is not None and not args.case):
        p.error("Use positive --jobs and supply --case with --variant")
    if args.shift and (not args.case or len(set(args.shift)) != len(args.shift)):
        p.error("--shift requires --case and distinct integer offsets")
    if args.rerun and (args.case or args.quick):
        p.error("--rerun already selects a frozen set. Use --pack scenes.json to filter.")
    if not args.out:
        group = ("attack-rerun" if args.rerun else "attack-timing" if args.shift else "attack-case" if args.case else
                 "attack-import" if args.logs else "attack-custom" if args.pack else
                 "attack-quick" if args.quick else "attacks")
        args.out = OUTPUT / group
    return args


def main(argv=None):
    started = perf_counter()
    args = parse_args(argv)
    pack, trials, rejected = select(args)
    skipped = dict(Counter(r["reason"] for r in rejected))
    if not trials:
        print("上一批没有待复测的接触。")
        return 0
    if skipped:
        print(f"保留 {len(pack)} 段，跳过 {sum(skipped.values())} 段", skipped)
    indices, scenes = {}, []
    sources = {s["id"]: s for s in pack}
    for trial in trials:
        key = (trial["id"], trial["mirror"])
        if key not in indices:
            indices[key] = len(scenes)
            scenes.append(compile_scene(sources[key[0]], key[1]))
        trial["scene"] = indices[key]
    with TemporaryDirectory(prefix="isaac-attacks-") as temp:
        mods = [Path(temp) / str(i) for i in range(2)]
        versions = [dict(name=p.name, hash=snapshot(p, mod)) for p, mod in zip((args.base, args.candidate), mods)]
        print(" → ".join(v["name"]+" "+v["hash"][:10] for v in versions), flush=True)
        repeat = versions[0]["hash"] == versions[1]["hash"]
        if repeat:
            print("两份 Lua 相同，本次检查可重复性。", flush=True)
        before = perf_counter()
        rows = simulate(args.game, mods, scenes, trials, args.jobs)
        seconds = perf_counter()-before
    stats = statistics(rows)
    stats.update(seconds=round(seconds, 3), fps=round(2*stats["ticks"]/seconds))
    failed = blocked(args.gate, stats)
    if repeat and any(r["old"] != {k:v for k,v in r["new"].items() if k != "escape"} for r in rows):
        raise RuntimeError("Identical Lua snapshots gave different results")
    prefix = [r".\Run-AttackLab.cmd", ps_path(args.base), ps_path(args.candidate),
              "--pack", ps_path(args.out / "scenes.json")]
    if args.game.resolve() != ROOT / ".offline/api":
        prefix.extend(["--game", ps_path(args.game)])
    report = dict(versions=versions, repeat=repeat, summary=stats, pack=pack, scenes=scenes, cases=rows,
                  replay=" ".join(prefix), skipped=skipped, rejected=rejected, gate=args.gate, failed=failed,
                  inputHash=sha256(json.dumps([pack,trials], sort_keys=True).encode()).hexdigest())
    write_report(args.out, report)
    print(f"{len(pack)} 段，{stats['n']} 对，无接触 {stats['before']} → {stats['after']}，"
          f"新增 {stats['lost']}，消除 {stats['gained']}，找到可避方向 {stats['witnesses']} 例")
    print(f"双版模拟 {seconds:.3f} 秒，合计 {stats['fps']} 逻辑帧/秒，含读写 {perf_counter()-started:.2f} 秒")
    print(f"门槛 {args.gate}  {'FAIL' if failed else 'OK'}")
    print(args.out / "index.html")
    return int(failed)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyError, TypeError, ValueError, OSError, RuntimeError, BadZipFile) as exc:
        sys.exit(f"Attack lab error: {exc}")
