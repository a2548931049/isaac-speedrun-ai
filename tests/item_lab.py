"""Paired, offline item valuations. Synthetic checks and observations have separate denominators."""
import argparse
from collections import Counter
import csv
import json
import math
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
from time import perf_counter

from benchmark import LAB_BASE, snapshot
from runtime import ROOT, TESTS, runtime

PACK = TESTS / "fixtures/item-lab.json"
TAG = "[Speedrun AI] "
MARKER = TAG.encode("ascii")
EVENTS = tuple((TAG+event+" ").encode("ascii") for event in ("Seed", "Visit", "Offer1"))
FIELDS = set(("id price score eligible detour info stage room route goal treasure autoActive autoBomb deals "
              "red maxRed soul bone canSoul canBlack coins keys bombs active paper guppy char kind flags fly "
              "luck damage delay speed shotSpeed range held").split())


def parse_offer(line):
    """Never evaluate log text as code. Refuse incomplete snapshots instead of inventing stats."""
    event, tick, *parts = line.split()
    raw = dict(v.split("=", 1) for v in parts)
    if (event != "Offer1" or not re.fullmatch(r"t\d+", tick)
            or raw.keys() != FIELDS or len(parts) != len(FIELDS)):
        raise ValueError("Invalid Offer1 fields")
    x = {}
    for key, value in raw.items():
        if key in ("kind", "route"):
            if not value.isascii() or not value.isalpha():
                raise ValueError(f"Invalid {key}")
            x[key] = value
        elif key in ("info", "held"):
            x[key] = [] if value == "-" else [int(v) for v in value.split(",")]
        elif key in ("detour", "damage", "delay", "speed", "shotSpeed", "range", "luck"):
            x[key] = float(value)
            if not math.isfinite(x[key]):
                raise ValueError(f"Invalid {key}")
        else:
            x[key] = int(value)
    if len(x["info"]) != 8 or x["eligible"] not in (0, 1) or x["delay"] <= 0 or x["id"] <= 0:
        raise ValueError("Invalid Offer1 values")
    return tick, (bool(x.pop("eligible")), x.pop("score")), x


def read_logs(paths):
    """Legacy Visit lines supply measured stats for hypothetical detours, never pickup labels."""
    unique = {}
    replay = []
    files = [file.resolve() for p in paths for file in (sorted(p.glob("*.log")) if p.is_dir() else [p])]
    for path in dict.fromkeys(files):
        seed = path.stem
        # Most lines are movement traces. Decode only relevant events,
        # retaining file line numbers for malformed snapshots.
        with path.open("rb") as source:
            for number, line in enumerate(source, 1):
                start = line.find(MARKER)
                if start < 0 or not line.startswith(EVENTS, start):
                    continue
                line = line[start+len(MARKER):].decode("utf-8", errors="replace").strip()
                if re.match(r"Seed [A-Z0-9]{4} [A-Z0-9]{4} ",line):
                    seed = line[5:14]
                elif line.startswith("Offer1 "):
                    try:
                        tick, observed, x = parse_offer(line)
                    except ValueError as exc:
                        raise ValueError(f"{path.name} line {number}: {exc}") from exc
                    replay.append(("实录回放", f"{seed} {tick}", x, None, observed))
                elif line.startswith("Visit "):
                    d = dict(re.findall(r"(\w+)=([^ ]+)", line))
                    if d.get("build") == "tears" and {"dmg", "delay", "room"} <= d.keys():
                        key = int(d["room"].split("/")[0]), float(d["dmg"]), float(d["delay"])
                        if all(math.isfinite(v) and v > 0 for v in key):
                            unique.setdefault(key, seed)
    return replay, unique


def cases(pack, paths=()):
    offers = {int(k): v for k,v in pack["offers"].items()}
    for name, item, changes, rule in pack["checks"]:
        if rule not in {"take", "skip", "higher", "lower"}:
            raise ValueError(f"Unknown check {rule}")
        x = dict(id=item, info=offers[item], detour=0)
        x.update(changes)
        yield "策略检查", name, x, rule, None
    replay, stats = read_logs(paths)
    # Keep declared tests immutable. New observed item metadata can expand
    # the scan, never silently change expected outcomes across machines.
    observed_info = {}
    for _,_,x,_,_ in replay:
        observed_info.setdefault((x["id"],tuple(x["info"])), x["info"])
    for name, profile in pack["profiles"].items():
        for item, info in offers.items():
            for price in (0, 15, -1):
                x = dict(coins=15, keys=1)
                x.update(profile)
                x.update(id=item, info=info, price=price, detour=20, room={0:4,15:2,-1:14}[price])
                yield "组合扫描", name, x, None, None
        for (item,_), info in observed_info.items():
            if offers.get(item) != info:
                x = dict(coins=15, keys=1)
                x.update(profile)
                x.update(id=item, info=info, price=0, detour=20)
                yield "实录道具试算", name, x, None, None
    yield from replay
    for (stage, damage, delay), seed in stats.items():
        for item in (1, 7, 32, 50, 51, 341, 345, 708):
            if item not in offers:
                continue
            x = dict(id=item, info=offers[item], stage=stage, damage=damage, delay=delay, detour=40)
            yield "属性试算", f"{seed} · 伤害{damage:g} 间隔{delay:g}", x, None, None


class Policy:
    def __init__(self, game, source, dest):
        self.digest = snapshot(source, dest)
        self.lua = runtime(game, dest)
        self.lua.execute((TESTS / "00_environment.lua").read_bytes())
        self.rate = self.lua.execute((TESTS / "bench/item_lab.lua").read_bytes())
        self.names = {n:k[12:] for k,n in self.lua.globals().CollectibleType.items() if k.startswith("COLLECTIBLE_")}

    def evaluate(self, x, rule):
        take, score, why, net = self.rate(self.lua.table_from(x, recursive=True))
        ok, control = None, None
        if rule in ("take", "skip"):
            ok = take == (rule == "take")
        elif rule in ("higher", "lower"):
            ref = {k:v for k,v in x.items() if k not in ("held", "fly", "paper")}
            control = self.rate(self.lua.table_from(ref, recursive=True))[1]
            ok = (score is not None and control is not None and
                  (score > control if rule == "higher" else score < control))
        return dict(eligible=take, score=score, reason=why, net=net, control=control, ok=ok)


def compare(policies, inputs, item=None):
    rows = []
    for group, label, x, rule, observed in inputs:
        if item and x["id"] != item:
            continue
        old, new = [p.evaluate(x, rule) for p in policies]
        status = "不变"
        if new["ok"] is False:
            status = "退步" if old["ok"] else "未过"
        elif old["ok"] is False:
            status = "修复"
        elif old["eligible"] != new["eligible"]:
            status = "取舍变化"
        elif old != new:
            status = "估值变化"
        rows.append(dict(group=group, label=label, id=x["id"], name=policies[1].names.get(x["id"], "?"),
                         stage=x.get("stage", 2), price=x.get("price", 0), rule=rule,
                         old=old, new=new, status=status, observed=observed, inputs=x))
    if not rows:
        raise ValueError("No matching cases")
    return rows


def summary(rows):
    checks = [r for r in rows if r["rule"]]
    samples = [r for r in rows if r["observed"] is not None]
    def mismatch(side):
        return sum((r[side]["eligible"], r[side]["score"]) != tuple(r["observed"]) for r in samples)
    return dict(rows=len(rows), items=len({r["id"] for r in rows}), groups=dict(Counter(r["group"] for r in rows)),
                status=dict(Counter(r["status"] for r in rows)), checks=len(checks),
                recorded=len(samples), old_mismatch=mismatch("old"), new_mismatch=mismatch("new"),
                before=sum(r["old"]["ok"] for r in checks), after=sum(r["new"]["ok"] for r in checks),
                changed_ids=sorted({r["id"] for r in rows if r["old"]["eligible"] != r["new"]["eligible"]}))


def write_report(folder, versions, rows, stats):
    folder.mkdir(parents=True, exist_ok=True)
    data = dict(versions=versions, summary=stats, cases=rows)
    encoded = json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    (folder/"report.json").write_text(encoded, encoding="utf-8")
    with (folder/"decisions.csv").open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.writer(stream)
        writer.writerow(["来源","场景","编号","道具","楼层","价格","状态","预期","旧可选","旧分","旧理由","旧净帧",
                         "新可选","新分","新理由","新净帧","记录可选","记录分"])
        for r in rows:
            values = [r[side][k] for side in ("old","new") for k in ("eligible","score","reason","net")]
            writer.writerow([r[k] for k in ("group","label","id","name","stage","price","status","rule")]
                            +values+list(r["observed"] or ("","")))
    template = (TESTS / "item_lab.html").read_text(encoding="utf-8")
    payload = encoded.replace("<","\\u003c")
    (folder/"index.html").write_text(template.replace("/*RESULTS*/",payload),encoding="utf-8")


def main(argv=None):
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("game", type=Path)
    p.add_argument("base", nargs="?", type=Path, default=LAB_BASE)
    p.add_argument("candidate", nargs="?", type=Path, default=ROOT/"isaac_speedrun_ai")
    p.add_argument("--logs", nargs="+", type=Path, default=[], help="Logs or directories containing *.log files")
    p.add_argument("--pack", type=Path, default=PACK)
    p.add_argument("--item", type=int)
    p.add_argument("--verify-log",action="store_true",help="Require candidate eligibility and score to match captured Offer1 records")
    p.add_argument("--out", type=Path, default=ROOT/".offline/results/items")
    p.add_argument("--gate", choices=["strict","regressions","off"],default="strict")
    args=p.parse_args(argv)
    started=perf_counter()
    pack=json.loads(args.pack.read_text(encoding="utf-8-sig"))
    with TemporaryDirectory(prefix="isaac-items-") as tmp:
        paths=(args.base,args.candidate)
        policies=[Policy(args.game,src,Path(tmp)/str(i)) for i,src in enumerate(paths)]
        versions=[{"name":src.name,"hash":policy.digest} for src,policy in zip(paths,policies)]
        inputs=list(cases(pack,args.logs))
        before=perf_counter()
        rows=compare(policies,inputs,args.item)
        elapsed=perf_counter()-before
    stats=summary(rows)
    write_report(args.out,versions,rows,stats)
    print(" → ".join(v["name"]+" "+v["hash"][:10] for v in versions))
    print(f"{stats['items']} 种道具，{stats['rows']} 对输入，配对估值 {elapsed:.3f} 秒，"
          f"含读取和写报告 {perf_counter()-started:.3f} 秒")
    print(stats["groups"],stats["status"])
    print(f"策略检查 {stats['before']} → {stats['after']} / {stats['checks']}，其余只观测差异")
    if stats["recorded"] or args.verify_log:
        print(f"实录 {stats['recorded']} 条，与记录不一致  旧版 {stats['old_mismatch']}  新版 {stats['new_mismatch']}")
    for r in rows:
        if r["new"]["ok"] is False:
            print("  ",r["status"],r["id"],r["label"],r["new"]["reason"])
    print(args.out/"index.html")
    return int((args.verify_log and (not stats["recorded"] or stats["new_mismatch"]>0)) or
               (args.gate=="strict" and stats["after"]!=stats["checks"]) or
               (args.gate=="regressions" and "退步" in stats["status"]))


if __name__=="__main__":
    try:
        sys.exit(main())
    except (ValueError,OSError,KeyError) as exc:
        sys.exit(f"Item lab error: {exc}")
