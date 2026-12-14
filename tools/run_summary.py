"""Summarize Isaac Speedrun AI runs locally, including 1.1's sparse decision logs."""
import argparse
from bisect import bisect_right
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
if __package__:
    from .capture_run import ACQUIRED, OUTPUT, PROBE, SEED, TAG
else:
    from capture_run import ACQUIRED, OUTPUT, PROBE, SEED, TAG

FPS = 30
TOTALS = ("active", "uncleared", "combat", "peakDry", "peakStuck", "replans")
LABELS = {
    "blocked": "移动受阻", "replan": "放弃目标重算", "idle": "原地停留",
    "spikes": "等待地刺", "dry": "长时间未见敌人掉血", "loop": "两房反复折返",
    "slow": "清房耗时较长", "travel": "清场状态停留较久",
}


def analyze(run):
    """Flag review points, not verdicts. Use active ticks for every duration."""
    segments = run["segments"]
    loop = None
    for index, seg in enumerate(segments):
        hits = {}
        anchor = None
        limit = 30 if seg["layout"].startswith("5.") else 15
        for row in seg["trace"]:
            if row["peakStuck"] >= 15:
                hits.setdefault("blocked", row)
            if row["replans"]:
                hits.setdefault("replan", row)
            if row["peakDry"] >= 3 * FPS:
                hits.setdefault("dry", row)
            if row["uncleared"] >= limit * FPS:
                hits.setdefault("slow", row)
            if row["active"] - row["uncleared"] >= 8 * FPS:
                hits.setdefault("travel", row)
            # Waiting on a plate or spikes often has no movement input at all.
            if row["count"]:
                anchor = None
                continue
            x, y = row["pos"]
            if not anchor or (anchor["pos"][0]-x)**2 + (anchor["pos"][1]-y)**2 > 16**2:
                anchor = row
            elif row["active"] - anchor["active"] >= 3 * FPS:
                hits.setdefault("spikes" if row["action"] == "waitSpikes" else "idle", row)
        if "dry" in hits:
            # The per-tick peak can fall between two snapshots. Use only rows
            # actually observed in the longest sampled stretch for attribution.
            peak = max(seg["trace"], key=lambda row: row["dry"])
            window = [row for row in seg["trace"] if row["target"] != "-"
                      and 0 <= peak["active"] - row["active"] <= peak["dry"]]
            seg["dry_window"] = dict(tick=peak["tick"], samples=len(window),
                                     hidden=sum(row["target"].split(",")[-2:-1]==["0"] for row in window),
                                     blocked=sum(row["target"].endswith(",0") for row in window),
                                     flank=sum(row["action"] == "flank" for row in window))
        # Merge overlapping A-B-A-B-A windows. Restart after manual control,
        # even when the player returns to the very same door.
        if index >= 4 and seg["trace"]:
            recent = segments[index-4:index+1]
            a, b, c, d, e = [s["room"] for s in recent]
            if (a == c == e and b == d and a != b and
                    all(s.get("reason") == "room" and s["control"] == seg["control"] for s in recent[:-1])):
                if not loop or loop["last_visit"] != seg["id"] - 1:
                    loop = dict(kind="loop", visit=seg["id"], room=a, other=b, tick=seg["start"],
                                start=recent[1]["start"], last_visit=seg["id"], transitions=4)
                    run["issues"].append(loop)
                else:
                    loop.update(last_visit=seg["id"], transitions=loop["transitions"]+1)
                loop["until"] = seg["start"]
        for kind, row in hits.items():
            run["issues"].append(dict(kind=kind, visit=seg["id"], room=seg["room"],
                                      tick=row["tick"], action=row["action"], pos=row["pos"], goal=row["goal"]))
    run["issues"].sort(key=lambda item: item["tick"])


def parse_detail(run, seg, event, tick, fields):
    if event == "Visit":
        seg = {key: fields[key] for key in
               ("room", "grid", "layout", "frame", "hp", "build", "speed", "dmg", "delay", "fly")}
        for key in ("coins", "keys", "bombs"):
            if key in fields:
                seg[key] = int(fields[key])
        seg.update(id=len(run["segments"])+1, control=run["toggles"].get("ON", 0), start=tick, trace=[])
        seg.update(dict.fromkeys(TOTALS, 0))
        run["segments"].append(seg)
    elif seg and event == "Grid":
        seg["terrain"] = dict(width=int(fields["width"]), origin=fields["origin"], cells=fields["cells"])
    elif seg and event == "Health":
        before, after = [list(map(int, fields[key].split(","))) for key in ("before", "after")]
        lost = sum(before[:2]) - sum(after[:2])
        change = dict(visit=seg["id"], room=seg["room"], tick=tick, at=fields["at"],
                      before=before, after=after, lost=lost, bones_lost=before[2]-after[2])
        # A matching callback is evidence of timing, never proof of cause.
        if lost > 0 or change["bones_lost"] > 0:
            # A callback already preceding the last observed loss cannot
            # also explain another health drop in the same two-tick window.
            previous = run["losses"][-1]["tick"] if run["losses"] else -1
            recent = [d for d in run["damage"] if d.get("visit")==seg["id"]
                      and d["tick"]>previous and 0 <= tick-d["tick"] <= 2]
            if len(recent) == 1:
                change["nearby_source"] = recent[0]["source"]
                change["flags"] = recent[0]["flags"]
            run["losses"].append(change)
        run["health"].append(change)
    elif seg:
        if "peakExposed" in fields:
            seg["peakExposed"] = fields["peakExposed"] = int(fields["peakExposed"])
        for key in TOTALS:
            fields[key] = int(fields[key])
        if event == "Leave":
            seg.update(end=tick, reason=fields["reason"])
        else:
            if not {"action", "move", "fire", "target", "near", "goal", "via"} <= fields.keys():
                raise ValueError("Incomplete trace")
            for key in ("clear", "count", "dry", "stuck", "inv"):
                fields[key] = int(fields[key])
            x, y = map(int, fields["pos"].split(","))
            fields["pos"] = [x, y]
            seg["trace"].append(dict(tick=tick, **fields))
            seg["clear"] = bool(fields["clear"])
        seg.update({key: fields[key] for key in TOTALS})
        seg["last"] = tick
        if event == "Leave":
            return None
    return seg


def probe_event(run, message):
    fields = message.split("|")
    kind = fields[1]
    # Episodes and unlinked counts have no absolute clock. Leave these
    # in the log for IsaacProbe/tools/summarize.py.
    if kind in ("EP", "UNLINKED"):
        return
    index = 3 if kind == "ITEM" else 2
    if len(fields) <= index+1 or not fields[index].isdecimal():
        run["invalid_probe"] = run.get("invalid_probe", 0) + 1
        return
    if kind == "SHOT":
        if len(fields) != 9:
            run["invalid_probe"] = run.get("invalid_probe", 0) + 1
            return
        key, details = fields[-1], fields[3:-1]
    else:
        key, details = fields[index+1], fields[index+2:]
    if kind == "ITEM":
        details.insert(0, fields[2])
    run["probe"].append(dict(tick=int(fields[index]), event=kind, key=key, fields=details))


def link_probe(run):
    # Either mod's callback can run first. Assign after the complete visit
    # boundaries are known. Never guess the room of an event in a gap.
    segments = run["segments"]
    starts = [seg["start"] for seg in segments]
    by_visit = defaultdict(list)
    for row in run["probe"]:
        i = bisect_right(starts, row["tick"])-1
        if i >= 0 and row["tick"] <= segments[i].get("last", starts[i]):
            row["visit"] = segments[i]["id"]
            by_visit[i].append(row)
    for i, events in by_visit.items():
        windows = landing_windows(events)
        if windows:
            segments[i]["landings"] = windows


def landing_windows(events):
    """Measure observed transitions only. A tear and a later HP drop do not imply causation."""
    airborne, pending, windows = {}, {}, []
    last_tear = None
    # On the collision transition tick the callback order is unspecified.
    # Observe the transition first so the "before" tear is strictly earlier.
    for event in sorted(events, key=lambda r: (r["tick"], r["event"]!="NPC")):
        tag, tick, key, fields = (event[k] for k in ("event","tick","key","fields"))
        if tag == "TEAR" and len(fields)>=4 and fields[3].startswith("1."):
            last_tear = tick
        elif tag == "SPAWN" and len(fields)>=4:
            airborne.pop(key, None)
            pending.pop(key, None)
            parent = pending.get(fields[3])
            if parent and fields[0]=="61.0.0" and tick-parent["tick"]<=3:
                parent["adds"].append(dict(key=key, tick=tick, position=fields[1]))
        elif tag == "NPC" and len(fields)>=6:
            if fields[0]!="43.0.1" or fields[1]!="JumpDown":
                airborne.pop(key, None)
                if fields[0]!="43.0.1":
                    pending.pop(key, None)
            elif fields[4]=="0":
                pending.pop(key, None)
                airborne.setdefault(key, tick)
            elif fields[4] in ("1","2","3","4","5") and key in airborne:
                start = airborne.pop(key)
                window = dict(key=key, tick=tick, air=tick-start, frame=fields[2], position=fields[5],
                              tear_before=None, hp_after=None, adds=[])
                if last_tear is not None and start<=last_tear<tick:
                    window["tear_before"] = tick-last_tear
                windows.append(window)
                pending[key] = window
        elif tag == "HP" and fields and fields[0]=="43.0.1" and key in pending:
            window = pending[key]
            delay = tick-window["tick"]
            if delay<=36 and window["hp_after"] is None:
                window["hp_after"] = delay
    return windows


def review_offers(run):
    """Review a pedestal once per visit. 'eligible' alone does not mean missed."""
    acquired = Counter((a["visit"], a["id"]) for a in run["acquired"])
    seen = {}
    # Before 1.1.5 the Item line has no key. Match the observer only
    # when the visit and item identify one pedestal unambiguously.
    decisions = defaultdict(dict)
    for event in run["probe"]:
        fields = event["fields"]
        if event["event"]=="DECISION" and "visit" in event and len(fields)>=3 and fields[0].isdigit():
            decisions[event["visit"], int(fields[0])][event["key"]] = fields
    for offer in run["offers"]:
        visit, item = offer["visit"], offer["id"]
        attrs = dict(re.findall(r"\b(at|key|group)=([^ ]+)", offer["details"]))
        key = attrs.get("key")
        rows = decisions[visit,item]
        if not key and len(rows)==1:
            key = next(iter(rows))
        group = attrs.get("group", "0")
        if key in rows:
            _, action, data = rows[key][:3]
            offer["action"] = action
            if match := re.search(r"\bgroup=(\d+)\b", data):
                group = match[1]
        offer.update(group=group, at=attrs.get("at"), key=key)
        seen[visit,item,key or offer["at"]] = offer

    offers = list(seen.values())
    counts = Counter((o["visit"],o["id"]) for o in offers)
    picked_groups = set()
    for o in offers:
        pair = o["visit"],o["id"]
        if o["visit"] is not None and acquired[pair] >= counts[pair]:
            o["outcome"] = "acquired"
            if o["group"]!="0":
                picked_groups.add((o["visit"],o["group"]))
    for i,o in enumerate(offers):
        if "outcome" in o:
            continue
        if o["visit"] is None or acquired[o["visit"],o["id"]]:
            outcome = "unconfirmed"
        elif o.get("roll_requested") and o["at"] and any(
                u["visit"]==o["visit"] and u["at"]==o["at"] and u["id"]!=o["id"]
                for u in offers[i+1:]):
            outcome = "rerolled"
        elif (o["visit"],o["group"]) in picked_groups:
            outcome = "alternative"
        elif (o["decision"]=="skip" and o["price"]==0 and 20<=o["score"]<25
              and o["details"].startswith(("补充护心","补充钥匙","补充炸弹","商店预算","增加血量"))):
            # Inspect resource bonuses that still fell just below the
            # quality cutoff. These may never have become eligible.
            outcome = "threshold"
        elif o["decision"] != "eligible":
            outcome = o["decision"]
        elif o.get("action") in ("BLOCKED","WAIT","DISTANCE","BUDGET","COOLDOWN","REJECT","REROLL"):
            outcome = o["action"].lower()
        elif o["price"] in (0,-1000) and o["score"]>=48 and acquired:
            outcome = "review"
        else:
            outcome = "unconfirmed"
        o["outcome"] = outcome
    return offers


def summarize(lines):
    """Start a new record at each seed, not every time F7 is toggled."""
    summaries = []
    run = None
    version = seg = None
    rooms = {}
    visits = []
    for line in lines:
        if TAG not in line:
            if run and seg and (added := ACQUIRED.match(line)):
                run["acquired"].append(dict(id=int(added[1]), room=seg["room"], visit=seg["id"]))
            elif run and (event := PROBE.fullmatch(line.rstrip("\r\n"))):
                probe_event(run, event[1])
            continue
        message = line.split(TAG, 1)[1].strip()
        if loaded := re.fullmatch(r"(\d+\.\d+\.\d+) loaded", message):
            version = loaded[1]
            continue
        seed = SEED.fullmatch(message)
        if seed:
            rooms, visits = {}, []
            seg = None
            run = dict(seed=seed[1], continued=seed[2] == "true", result="no_end_event", version=version,
                       segments=[], issues=[], health=[], losses=[], acquired=[], probe=[],
                       toggles=Counter(), uses=Counter(), visits=visits, damage=[], offers=[], rooms=rooms)
            summaries.append(run)
            continue
        if not run:
            continue
        if PROBE.fullmatch(message):
            probe_event(run, message)
        elif message in ("ON", "OFF"):
            run["toggles"][message] += 1
        elif message == "Exit" and run["result"] == "no_end_event":
            run["result"] = "exit"
        elif message.startswith("Recording stopped"):
            run["recording_error"] = True
        elif message.startswith("Disabled after error"):
            run["result"] = "error"
        elif m := re.fullmatch(r"(Win|Game over) at tick (\d+)", message):
            run["result"], run["end_tick"] = m[1], int(m[2])
        elif seg and (m := re.fullmatch(r"BeforeLoss t(\d+) (.+)", message)):
            try:
                fields = dict(part.split("=", 1) for part in m[2].split())
                seg.setdefault("before_loss", []).append(dict(tick=int(m[1]), **fields))
            except ValueError:
                run["incomplete"] = True
        elif m := re.fullmatch(r"(Visit|Grid|Trace|Health|Leave) t(\d+) (.+)", message):
            try:
                fields = dict(part.split("=", 1) for part in m[3].split())
                seg = parse_detail(run, seg, m[1], int(m[2]), fields)
            except (KeyError, ValueError, IndexError):
                # The game may still be writing the last line.
                run["incomplete"] = True
        elif m := re.match(r"Damage t(\d+) amount (\d+(?:\.\d+)?) source (-?\d+\.-?\d+)"
                           r"(?: flags (-?\d+))?(?: at (-?\d+,-?\d+))?", message):
            run["damage"].append(dict(tick=int(m[1]), amount=float(m[2]), source=m[3], flags=m[4],
                                      at=m[5], visit=seg["id"] if seg else None,
                                      room=seg["room"] if seg else (visits[-1] if visits else None)))
        elif m := re.fullmatch(r"Acquired (\d+)", message):
            run["acquired"].append(dict(id=int(m[1]), room=seg["room"] if seg else None,
                                        visit=seg["id"] if seg else None))
        elif m := re.match(r"Item (\d+) price (-?\d+) score (\d+) (blocked|eligible|skip)(.*)", message):
            run["offers"].append(dict(id=int(m[1]), price=int(m[2]), score=int(m[3]), decision=m[4],
                                      room=seg["room"] if seg else None, visit=seg["id"] if seg else None,
                                      details=m[5].strip()))
        elif m := re.match(r"(\d+) / (-?\d+)\s+(\w+)", message):
            key = f"{m[1]}/{m[2]}"
            if not visits or visits[-1] != key:
                visits.append(key)
            fields = message.split()
            if len(fields) >= 5 and fields[-1] in ("bomb", "item", "pocket"):
                run["uses"][fields[-1]] += 1
                if seg and m[3]=="reroll":
                    for offer in run["offers"]:
                        if offer["visit"]==seg["id"]:
                            offer["roll_requested"] = True
        elif m := re.match(r"t(\d+) floor(\d+) room(-?\d+) .*?count(\d+) stuck(\d+) dry(\d+)", message):
            key = f"{m[2]}/{m[3]}"
            obs = rooms.setdefault(key, dict(samples=0, fighting=0, stuck=0, dry=0))
            obs["samples"] += 1
            if int(m[4]):
                obs["fighting"] += 1
                obs["dry"] = max(obs["dry"], int(m[6]))
            obs["stuck"] = max(obs["stuck"], int(m[5]))
            run["last_sample"] = int(m[1])
    for run in summaries:
        link_probe(run)
        run["item_review"] = review_offers(run)
        analyze(run)
    return summaries


def present(run):
    segments = run["segments"]
    print(f'{run["seed"]}   {run["result"]}   {len(segments or run["visits"])} 段房间记录'
          f'   受击回调 {len(run["damage"])} 次   开关 {dict(run["toggles"])}')
    print(f'操作请求 {dict(run["uses"])}')
    if run["probe"]:
        print("探针事件", dict(Counter(e["event"] for e in run["probe"] if "visit" in e)),
              "接管区间外", sum("visit" not in e for e in run["probe"]))
    if run.get("invalid_probe"):
        print("已跳过格式错误的探针事件", run["invalid_probe"])
    for seg in segments:
        for window in seg.get("landings", []):
            before = window["tear_before"] if window["tear_before"] is not None else "未知"
            after = window["hp_after"] if window["hp_after"] is not None else "未知"
            print(f'  t{window["tick"]} {seg["room"]} 二代肉山落地  腾空观测 {window["air"]} 帧'
                  f'  关联召唤 {len(window["adds"])}  落地前最近出弹间隔 {before}  落地后首次血量下降间隔 {after}')
    if run["acquired"]:
        print("游戏确认入包的道具编号  " + "、".join(str(a["id"]) for a in run["acquired"]))
    reasons = {"rerolled":"重置后出现其他道具", "alternative":"同组另选", "blocked":"受阻",
               "threshold":"免费资源低于门槛，需核查",
               "review":"免费高分候选，需核查", "unconfirmed":"未确认入包", "skip":"跳过"}
    for offer in run["item_review"]:
        status = offer["outcome"]
        if status=="acquired" and offer.get("action")=="REJECT":
            print(f'  {offer["room"] or "-"}  道具 {offer["id"]}  拒绝后仍入包，复查移动与价格  {offer["details"]}')
        elif status!="acquired":
            print(f'  {offer["room"] or "-"}  道具 {offer["id"]}  {reasons.get(status,status)}  {offer["details"]}')
    if run.get("recording_error") or run.get("incomplete"):
        print("采集发生错误或有不完整行，以下统计可能缺失。")
    if segments:
        print(f'观察到血量下降 {len(run["losses"])} 次（红心和魂心按半心计，骨心单列）')
        for loss in run["losses"]:
            print(f'  t{loss["tick"]}  {loss["room"]}  ({loss["at"]})  {loss["before"]} → {loss["after"]}'
                  f'  相邻受击来源 {loss.get("nearby_source", "未确定")}')
        for boss in (False, True):
            selected = [s for s in segments if s["uncleared"] and s["layout"].startswith("5.") == boss]
            if not selected:
                continue
            print(("首领房" if boss else "其他房间") + "未清场用时最长的记录（接管有效时间）")
            for s in sorted(selected, key=lambda v: -v["uncleared"])[:5]:
                status = "已清" if s.get("clear") else "未见清场"
                print(f'  t{s["start"]}  {s["room"]} 房型 {s["layout"]}  {status}'
                      f'  未清场 {s["uncleared"]/FPS:.1f}s  战斗 {s["combat"]/FPS:.1f}s'
                      f'  清场后 {(s["active"]-s["uncleared"])/FPS:.1f}s'
                      f'  最长无输出 {s["peakDry"]/FPS:.1f}s')
        print(f'待复查片段 {len(run["issues"])} 处（每段每类只列首次，可能包含正常等待）')
        for issue in run["issues"]:
            if issue["kind"] == "loop":
                print(f'  t{issue["start"]}–{issue["until"]}  {issue["room"]} ↔ {issue["other"]}'
                      f'  来回过门 {issue["transitions"]} 次')
                continue
            print(f'  t{issue["tick"]}  {issue["room"]}  {LABELS[issue["kind"]]}'
                  f'  {issue["pos"]}  {issue["action"]} {issue["goal"]}')
            if issue["kind"] == "dry":
                window = segments[issue["visit"]-1]["dry_window"]
                print(f'    最长一段截至采样 t{window["tick"]}，有目标 {window["samples"]} 次，'
                      f'不可攻击 {window["hidden"]} 次，射线受阻 {window["blocked"]} 次，绕行 {window["flank"]} 次')
                seg=segments[issue["visit"]-1]
                if "peakExposed" in seg:
                    print(f'    此段存在可攻击目标时，最长连续未观察到敌人掉血 {seg["peakExposed"]} 帧')
        return
    print("战斗采样最多的房间（楼层/房间序号，每 90 帧采样一次）")
    ranked = sorted(run["rooms"].items(), key=lambda pair: pair[1]["fighting"], reverse=True)
    for key, entry in ranked[:5]:
        print(f'  {key:<8} 战斗采样 {entry["fighting"]:>3} 次'
              f'  采样内连续无伤害输出最长 {entry["dry"]:>4} 帧  移动受阻计数最高 {entry["stuck"]:>3}')


def context(run, tick):
    for seg in run["segments"]:
        if not seg["start"] <= tick <= seg.get("last", seg["start"]) + 2:
            continue
        print(f'{run["seed"]}   t{tick}   {seg["room"]} 房型 {seg["layout"]}   地图 {seg["grid"]}')
        for hit in run["damage"]:
            if hit.get("visit") == seg["id"] and abs(hit["tick"]-tick) <= 2*FPS:
                print(f'  t{hit["tick"]} 受击回调 {hit["source"]}  位置 {hit["at"]}')
        for change in run["health"]:
            if change["visit"] == seg["id"] and abs(change["tick"]-tick) <= 2*FPS:
                print(f'  t{change["tick"]} 血量 {change["before"]} → {change["after"]}')
        for event in run["probe"]:
            if event.get("visit")==seg["id"] and abs(event["tick"]-tick)<=2*FPS:
                print(f'  t{event["tick"]} {event["event"]} {event["key"]} {" ".join(event["fields"])}')
        for row in seg.get("before_loss", []):
            if abs(row["tick"]-tick)<=2*FPS:
                print(f'  t{row["tick"]} 失血前 ' + " ".join(f"{k}={v}" for k,v in row.items() if k!="tick"))
        for row in seg["trace"]:
            if abs(tick-row["tick"]) <= 2*FPS:
                print(f'  t{row["tick"]} {row["pos"]}  {row["action"]}  移动 {row["move"]}'
                      f'  射击 {row["fire"]}  目标 {row["target"]}  导航 {row["goal"]} → {row["via"]}'
                      f'  附近 {row["near"]}  无输出 {row["dry"]}  受阻 {row["stuck"]}')
                if row.get("rays"):
                    print(f'    光束（编号、起点、方向向量、半径、剩余计数、预警帧） {row["rays"]}')
                if row.get("focusKey") and row.get("aimKey") != row["focusKey"]:
                    print(f'    跟随 {row["focusKey"]}  瞄准 {row["aimKey"]}')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, nargs="?", help="Default: latest local capture")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--json", action="store_true")
    mode.add_argument("--at", type=int, metavar="TICK", help="Show two seconds either side of the game tick")
    args = parser.parse_args()
    if not args.log:
        args.log = max(OUTPUT.glob("*.log"), key=lambda p: p.stat().st_mtime_ns, default=None)
        if not args.log:
            parser.error("No local capture found. Pass a log path.")
    with args.log.open(encoding="utf-8-sig", errors="replace") as source:
        records = summarize(source)
    if not records:
        parser.error("No 1.1 run seed found. Enable logDecisions before starting a new run.")
    if args.json:
        print(json.dumps(records, indent=2))
    elif args.at is not None:
        for record in records:
            context(record, args.at)
    else:
        for record in records:
            present(record)
