"""Read 1.1 decision logs locally. Output selected game metrics, never raw log lines."""
import argparse
import json
import re
from collections import Counter
from pathlib import Path


def summarize(lines):
    """Start a new record at each seed, not every time F7 is toggled."""
    tag = "[Speedrun AI] "
    summaries = []
    run = None
    rooms = {}
    visits = []
    for line in lines:
        if tag not in line:
            continue
        message = line.split(tag, 1)[1].strip()
        seed = re.fullmatch(r"Seed ([A-Z0-9]{4} [A-Z0-9]{4}) continued=(true|false)", message)
        if seed:
            rooms, visits = {}, []
            run = dict(seed=seed[1], continued=seed[2] == "true", result="no_end_event",
                       toggles=Counter(), uses=Counter(), visits=visits, damage=[], offers=[], rooms=rooms)
            summaries.append(run)
            continue
        if not run:
            continue
        if message in ("ON", "OFF"):
            run["toggles"][message] += 1
        elif message.startswith("Disabled after error"):
            run["result"] = "error"
        elif m := re.fullmatch(r"(Win|Game over) at tick (\d+)", message):
            run["result"], run["end_tick"] = m[1], int(m[2])
        elif m := re.match(r"Damage t(\d+) amount ([\d.]+) source (\d+\.\d+)(?: flags (\d+))?", message):
            run["damage"].append(dict(tick=int(m[1]), amount=float(m[2]), source=m[3], flags=m[4]))
        elif m := re.match(r"Item (\d+) price (-?\d+) score (\d+) (blocked|eligible|skip)", message):
            run["offers"].append(dict(id=int(m[1]), price=int(m[2]), score=int(m[3]), decision=m[4]))
        elif m := re.match(r"(\d+) / (-?\d+)\s+(\w+)", message):
            key = f"{m[1]}/{m[2]}"
            if not visits or visits[-1] != key:
                visits.append(key)
            fields = message.split()
            if len(fields) >= 5 and fields[-1] in ("bomb", "item", "pocket"):
                run["uses"][fields[-1]] += 1
        elif m := re.match(r"t(\d+) floor(\d+) room(-?\d+) .*?count(\d+) stuck(\d+) dry(\d+)", message):
            key = f"{m[2]}/{m[3]}"
            obs = rooms.setdefault(key, dict(samples=0, fighting=0, stuck=0, dry=0))
            obs["samples"] += 1
            if int(m[4]):
                obs["fighting"] += 1
                obs["dry"] = max(obs["dry"], int(m[6]))
            obs["stuck"] = max(obs["stuck"], int(m[5]))
            run["last_sample"] = int(m[1])
    return summaries


def present(run):
    print(f'{run["seed"]}   {run["result"]}   {len(run["visits"])} 次房间记录'
          f'   受击回调 {len(run["damage"])} 次   开关 {dict(run["toggles"])}')
    print(f'操作请求 {dict(run["uses"])}')
    print("战斗采样最多的房间（楼层/房间序号，每 90 帧采样一次）")
    ranked = sorted(run["rooms"].items(), key=lambda pair: pair[1]["fighting"], reverse=True)
    for key, entry in ranked[:5]:
        print(f'  {key:<8} 战斗采样 {entry["fighting"]:>3} 次'
              f'  采样内连续无伤害输出最长 {entry["dry"]:>4} 帧  移动受阻计数最高 {entry["stuck"]:>3}')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    with args.log.open(encoding="utf-8-sig", errors="replace") as source:
        records = summarize(source)
    if not records:
        parser.error("No 1.1 run seed found. Enable logDecisions before starting a new run.")
    if args.json:
        print(json.dumps(records, indent=2))
    else:
        for record in records:
            present(record)
