"""Compare whole-game AI logs. Supply one original or filtered log per attempt."""
import argparse
from collections import Counter, defaultdict
import csv
import gzip
import json
from pathlib import Path
import re
from statistics import mean, median

if __package__:
    from .run_summary import FPS, summarize
    from . import training, natural_report
else:
    from run_summary import FPS, summarize
    import training, natural_report

# Repentance DamageFlag.DAMAGE_DEVIL and DAMAGE_IV_BAG. Unattributed
# changes remain visible instead of assuming that they were enemy hits.
PAYMENT = (1 << 10) | (1 << 18)


def door_loop(trace, limit):
    """A clear room can still trap the pilot between two open doorways."""
    end = previous = trace[-1]
    stopped = Counter()
    for row in reversed(trace):
        if previous["tick"] - row["tick"] > 3 or not row["clear"] or row["count"]:
            return False
        goal = row["goal"]
        if goal.startswith("d:"):
            if row["move"] == "0.00,0.00":
                try:
                    x, y = map(float, row["via"].split(","))
                except ValueError:
                    return False
                if (row["pos"][0]-x)**2 + (row["pos"][1]-y)**2 <= 16**2:
                    stopped[goal] += 1
        elif goal != "-" or row["action"] not in ("dodge", "replan"):
            return False
        if end["active"] - row["active"] >= limit:
            # Require repeated abandoned attempts AND substantial stationary
            # evidence at two different doors. A long clear alone is not a stall.
            return end["replans"]-row["replans"] >= 6 and sum(n >= 20 for n in stopped.values()) >= 2
        previous = row
    return False


def stationary_target(trace):
    """Distinguish a blocked movement input from waiting on a closed enemy."""
    end=trace[-1]
    limit=180*FPS
    target=end.get("targetId")
    idle=end["move"]=="0.00,0.00"
    if (not target or target=="0" or end["dry"]<limit or (not idle and end["stuck"]<limit)):
        return False
    previous=end
    for row in reversed(trace):
        if (previous["tick"]-row["tick"]>3 or row["clear"] or not row["count"]
                or row["pos"]!=end["pos"] or row["move"]!=end["move"] or row.get("targetId")!=target
                or not row["dry"] or row["dry"]>previous["dry"]):
            return False
        if idle:
            if (row["count"]!=1 or row["action"]!="fight" or row["fire"]!="0.00,0.00"
                    or row["target"]!=end["target"] or not row["target"].endswith(",0,1")):
                return False
        elif (row["action"]!="flank" or not row["target"].endswith(",1,0")
              or not row["stuck"] or row["stuck"]>previous["stuck"]):
            return False
        if end["active"]-row["active"]>=limit:
            return True
        previous=row
    return False


def stalled_exit(visit):
    """Keep confirmed combat, idle and doorway timeouts in the denominator."""
    trace = visit["trace"]
    limit = 90*FPS
    if visit.get("reason")!="exit" or not trace or visit["last"]-trace[-1]["tick"]>3:
        return False
    end = trace[-1]
    if end["clear"]:
        return door_loop(trace, limit)
    if stationary_target(trace):
        return True
    if end["action"]=="wait" and not end["count"]:
        # 2BZB RRR9, 1.703. No target means the combat dry counter stays
        # at zero. Require three continuous minutes of neutral decisions.
        previous=end
        for row in reversed(trace):
            if (previous["tick"]-row["tick"]>3 or row["clear"] or row["count"]
                    or row["pos"]!=end["pos"] or row["action"]!="wait" or row["goal"]!="-"
                    or row["move"]!="0.00,0.00" or row["fire"]!="0.00,0.00"):
                return False
            if end["active"]-row["active"]>=180*FPS:
                return True
            previous=row
        return False
    if end["dry"]<limit:
        return False
    previous = end
    for row in reversed(trace):
        if (previous["tick"]-row["tick"]>3 or row["pos"]!=end["pos"] or not row["count"]
                or row["action"]!="flank" or row["move"]!="0.00,0.00"
                or not row["target"].endswith(",1,0")):
            return False
        if end["active"]-row["active"]>=limit:
            return True
        previous = row
    return False


def audit_run(run):
    visits = run["segments"]
    start = visits[0] if visits else None
    result = run["result"]
    excluded = None
    if run["continued"]:
        excluded = "continued"
    elif not start or not start["room"].startswith("1/") or start["start"] > FPS or int(start["frame"]) > FPS:
        excluded = "late_start"
    elif run["toggles"].get("OFF") or run["toggles"].get("ON", 0) > 1 or any(
            s.get("reason") == "off" for s in visits):
        excluded = "interrupted"
    elif run.get("incomplete") or run.get("recording_error"):
        excluded = "incomplete"
    elif result=="exit" and stalled_exit(visits[-1]):
        result = "timeout"
    elif result not in ("Win", "Game over") or visits[-1].get("reason") != "end":
        excluded = "unfinished"
    losses = run["losses"]
    payments = [h for h in losses if int(h.get("flags") or 0) & PAYMENT]
    unknown = sum("nearby_source" not in h for h in losses)
    hits = [h for h in losses if "nearby_source" in h and not (int(h.get("flags") or 0) & PAYMENT)]
    sources = Counter(h["nearby_source"] for h in hits)
    # T9AJ FS0A: a free pickup can itself become hostile. Older logs
    # only timestamp the room of acquisition, so omit that visit.
    puppy = next((a["visit"] for a in run["acquired"] if a["id"]==565 and a["visit"]), None)
    risk = [h["tick"] for h in losses if puppy and h["visit"]>puppy
            and h.get("nearby_source") in ("802.0","802.1")]
    rooms = [s for s in visits if s["layout"].startswith("1.") and s["combat"]]
    # Count visits, not map IDs. Charge the entire visit, including
    # residual shots and an escape after the last active enemy dies.
    combat = {s["id"] for s in visits if s["combat"]}
    late = {s["id"] for s in visits if s["combat"] and int(s["room"].split("/")[0]) >= 7}
    lost = {h["visit"] for h in losses}
    return dict(seed=run["seed"], version=run["version"], result=result, excluded=excluded,
                last_tick=visits[-1].get("last") if visits else None,
                ticks=run.get("end_tick"), floor=visits[-1]["room"].split("/")[0] if visits else None,
                active=sum(s["active"] for s in visits), combat=sum(s["combat"] for s in visits),
                combat_visits=len(combat), no_loss_visits=len(combat-lost),
                late_visits=len(late), late_no_loss_visits=len(late-lost),
                hits=len(hits), sources=dict(sources), payments=len(payments), unknown=unknown,
                hit_half_hearts=sum(max(0,h["lost"]) for h in hits),
                rejected_acquisitions=[o["id"] for o in run["item_review"] if o["outcome"]=="acquired"
                                       and o.get("action")=="REJECT"],
                item_loss_ticks={"565":risk} if risk else {},
                losses=len(losses), half_hearts=sum(max(0,h["lost"]) for h in losses),
                bones=sum(max(0,h["bones_lost"]) for h in losses), takeovers=run["toggles"].get("OFF",0),
                dry_rooms=sum(s["peakDry"]>=3*FPS for s in rooms),
                peak_dry=max((s["peakDry"] for s in rooms),default=0),
                peak_exposed=max((s["peakExposed"] for s in rooms if "peakExposed" in s),default=None),
                review=sorted({o["id"] for o in run["item_review"] if o["outcome"] in ("review","threshold")}))


def timed_run(data):
    """Match one full decision trace to one uninterrupted training clock."""
    runs=summarize(data.splitlines())
    if len(runs)!=1 or training.ERROR.search(data) or "[ITEST]" in data or "[Arena] begin " in data:
        raise ValueError("Expected one natural AI game without trial commands or errors")
    run=runs[0]
    row=audit_run(run)
    if row["excluded"] or not row["version"]:
        raise ValueError(f"Not a complete timed attempt: {row['excluded'] or 'missing version'}")
    clock=training.natural(data,confirmed_timeout=row["result"]=="timeout")
    if (row["seed"],row["result"],row["ticks"])!=(clock["seed"],clock["outcome"],clock["game_timer"]):
        raise ValueError("AI and clock records do not match")
    seen=sum(any(r["target"].startswith("55.2,") or r["near"].startswith("body:55.2,")
                 for r in s["trace"]) for s in run["segments"])
    stages={}
    for visit in run["segments"]:
        stage=int(visit["room"].split("/")[0])
        part=stages.setdefault(stage,dict(floor=stage,visits=0,combat=0,active=0))
        part["visits"]+=1
        part["combat"]+=visit["combat"]
        part["active"]+=visit["active"]
    longest=sorted((s for s in run["segments"] if s["combat"]),key=lambda s:-s["combat"])[:3]
    row["battles"]=[dict(floor=int(s["room"].split("/")[0]),layout=s["layout"],start=s["start"],
                         seconds=round(s["combat"]/FPS,3)) for s in longest]
    row.update(rate=clock["rate"],frames=clock["frames"],actual=clock["actual"],grid_stops=clock["grid"],
               seconds=round(row["ticks"]/FPS,3) if row["ticks"] is not None else None,
               wall_seconds=clock["ms"]/1000,leech_visits=seen,leech_hits=row["sources"].get("55.2",0),
               orbit_hits=row["sources"].get("96.0",0),stages=list(stages.values()),
               last_room=run["segments"][-1]["layout"])
    return row


def timed_runs(paths):
    rows=[]
    seen=set()
    for path in paths:
        row=timed_run(path.read_text(encoding="utf-8-sig",errors="replace"))
        key=row["version"],row["seed"]
        if key in seen:
            raise ValueError("Duplicate version and seed")
        if rows and row["rate"]!=rows[0]["rate"]:
            raise ValueError("Use the same speed setting for all compared runs")
        seen.add(key)
        rows.append(row)
    return rows


def no_hit(data, *, accelerated=False):
    """Strict evidence check for the ordinary floor 1 to 10 route.

    The aggregate no-loss statistic intentionally tolerates a cancelled
    damage callback. Here even one request (or an unaccounted decrease
    across room boundaries) prevents certification.
    """
    runs = summarize(data.splitlines())
    if len(runs) != 1 or data.count("[Speedrun AI] Seed ") != 1:
        raise ValueError("需要且只接受一局的完整日志")
    run = runs[0]
    visits = run["segments"]
    row = audit_run(run)
    issues = []
    if row["excluded"] or not row["version"] or row["result"] != "Win":
        issues.append("没有从第一层开始并连续接管到胜利的记录")
    if (training.ERROR.search(data) or "[ITEST]" in data or "[Arena]" in data
            or len(re.findall(r"\[Speedrun AI\] \d+\.\d+\.\d+ loaded\b", data)) != 1
            or data.count("[Speedrun AI] Win at tick ") != 1
            or "[Speedrun AI] Game over at tick " in data
            or data.count("[Speedrun AI] Visit ") != len(visits)
            or data.count("[Speedrun AI] Leave ") != len(visits)
            or data.count("[Speedrun AI] Health ") != len(run["health"])
            or data.count("[Speedrun AI] Trace ") != sum(len(s["trace"]) for s in visits)):
        issues.append("发现报错、受控训练、重复加载或日志缺失")
    if accelerated:
        timed_run(data)
    elif "[Training]" in data:
        issues.append("含训练时钟，原速验收不通过")
    if run["damage"] or "[Speedrun AI] Damage " in data or run["losses"]:
        issues.append("出现受伤回调或掉血")

    stages = []
    bosses = set()
    previous = None
    hp = None
    changes = defaultdict(list)
    for change in run["health"]:
        changes[change["visit"]].append(change)
    for s in visits:
        stage = int(s["room"].split("/")[0])
        if not stages or stages[-1] != stage:
            stages.append(stage)
        if s["layout"].startswith("5.") and s["combat"] and s.get("clear"):
            bosses.add(stage)
        trace = s["trace"]
        if (not trace or s.get("reason") not in ("level", "room", "end")
                or trace[0]["active"] != 1 or trace[0]["tick"] != s["start"]
                or not 0 <= s["active"]-trace[-1]["active"] <= 2
                or any(not 1 <= b["active"]-a["active"] <= 3 or b["tick"] <= a["tick"]
                       for a, b in zip(trace, trace[1:]))
                or (previous is not None and (previous.get("reason") == "end"
                    or not 0 < s["start"]-previous.get("end", 0) <= FPS))):
            issues.append("进房或逐帧记录不连续")
        now = list(map(int, s["hp"].split(",")))
        if len(now) != 3:
            raise ValueError("进房血量记录不完整")
        if hp and (sum(now[:2]) < sum(hp[:2]) or now[2] < hp[2]):
            issues.append("换房期间出现生命减少")
        hp = now
        for change in changes[s["id"]]:
            if change["before"] != hp:
                issues.append("房间内血量记录不连续")
            hp = change["after"]
        previous = s
    if (stages != [1, 2, 3, 4, 5, 6, 7, 8, 10] or not {6, 8, 10}.issubset(bosses)
            or visits[0]["start"] > 2 or visits[-1].get("reason") != "end"
            or not 0 <= (row["ticks"] or 0)-visits[-1].get("end", 0) <= FPS):
        issues.append("缺少普通主线楼层、关键首领清房或完整结局")
    return dict(version=row["version"], seed=row["seed"], result=row["result"],
                ticks=row["ticks"], accelerated=accelerated, stages=stages, bosses=sorted(bosses),
                visits=len(visits), combat_visits=row["combat_visits"], damage_callbacks=len(run["damage"]),
                losses=row["losses"], payments=row["payments"], takeovers=row["takeovers"],
                verified=not issues, issues=list(dict.fromkeys(issues)))


def aggregate(records):
    groups = defaultdict(list)
    for row in records:
        groups[row["version"] or "?"].append(row)
    totals = {}
    for version, rows in groups.items():
        attempts = [r for r in rows if not r["excluded"]]
        completed = [r for r in attempts if r["result"]!="timeout"]
        wins = [r for r in completed if r["result"]=="Win"]
        counts = {key: sum(r[key] for r in attempts) for key in
                  ("combat_visits", "no_loss_visits", "late_visits", "late_no_loss_visits")}
        totals[version] = dict(
            **counts,
            logs=len(rows), excluded=len(rows)-len(attempts), completed=len(completed), wins=len(wins),
            attempts=len(attempts), timeouts=len(attempts)-len(completed),
            win_rate=len(wins)/len(attempts) if attempts else None,
            no_loss_wins=sum(not r["losses"] for r in wins),
            mean_hits=mean(r["hits"] for r in attempts) if attempts else None,
            mean_seconds=mean(r["ticks"] for r in completed)/FPS if completed else None,
            win_seconds=mean(r["ticks"] for r in wins)/FPS if wins else None)
        if attempts and all("wall_seconds" in r for r in attempts):
            totals[version].update(
                median_win_seconds=median(r["ticks"] for r in wins)/FPS if wins else None,
                win_wall_seconds=mean(r["wall_seconds"] for r in wins) if wins else None,
                deaths=sum(r["result"]=="Game over" for r in completed),
                wall_seconds=sum(r["wall_seconds"] for r in attempts))
    return totals


def display(records, totals):
    def fmt(number):
        return "—" if number is None else f"{number:.1f}"
    for r in records:
        duration = r["ticks"]/FPS if r["ticks"] is not None else None
        skip = f'  排除 {r["excluded"]}' if r["excluded"] else ""
        elapsed = f'观测到第 {r["last_tick"]} 帧' if r["result"]=="timeout" else f"{fmt(duration)} 秒"
        print(f'{r["version"]}  {r["seed"]}  {r["result"]}  第 {r["floor"]} 层  {elapsed}'
              f'  受伤 {r["hits"]}  支付 {r["payments"]}  待确认 {r["unknown"]}  接管中断 {r["takeovers"]}'
              f'  普通房最长停滞 {r["peak_dry"]} 帧  有可攻击目标 {fmt(r["peak_exposed"])} 帧{skip}')
        if "wall_seconds" in r:
            print(f'  实耗 {r["wall_seconds"]:.3f} 秒  实际 {r["actual"]:.2f} 倍  55.2 出现在记录中的房间段 {r["leech_visits"]}')
        if r["review"]:
            print("  需复查的免费道具编号  " + "、".join(map(str, r["review"])))
        if r["rejected_acquisitions"]:
            print("  拒绝后仍入包的道具编号  " + "、".join(map(str,r["rejected_acquisitions"])))
        if r["item_loss_ticks"]:
            print(f'  取得 565 后，后续房间有 {len(r["item_loss_ticks"]["565"])} 次掉血与 802.0 或 802.1 回调相邻')
    for version, row in totals.items():
        rate = f'{row["win_rate"]:.1%}' if row["win_rate"] is not None else "—"
        print(f'{version}  自动通关 {row["wins"]}/{row["attempts"]}（{rate}）  超时 {row["timeouts"]}  排除 {row["excluded"]}'
              f'  未掉血通关 {row["no_loss_wins"]}  平均受伤 {fmt(row["mean_hits"])}'
              f'  有结局局次平均 {fmt(row["mean_seconds"])} 秒  成功局平均 {fmt(row["win_seconds"])} 秒')
        if "win_wall_seconds" in row:
            print(f'  成功局游戏时间中位数 {fmt(row["median_win_seconds"])} 秒  成功局平均实耗 {fmt(row["win_wall_seconds"])} 秒')
        for label, clean, total in (("战斗进房段","no_loss_visits","combat_visits"),
                                    ("第七层起","late_no_loss_visits","late_visits")):
            if row[total]:
                print(f'  {label}未掉血 {row[clean]}/{row[total]}（{row[clean]/row[total]:.1%}）')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--training",action="store_true",help="Verify one complete AI and clock log per natural attempt")
    parser.add_argument("--no-hit", action="store_true", help="Verify one unbroken, damage-free floor 1–10 victory")
    parser.add_argument("--csv",type=Path,help="Export per-game records for --training")
    parser.add_argument("--html",type=Path,help="Write the standalone --training comparison report")
    args = parser.parse_args()
    if args.no_hit:
        if len(args.logs) != 1 or args.csv:
            parser.error("--no-hit accepts one log and optional --html")
        path = args.logs[0]
        if args.html and (args.html.resolve() == path.resolve() or args.html.suffix.lower() != ".html"):
            parser.error("Use a separate .html report path")
        try:
            opener = gzip.open if path.suffix == ".gz" else open
            with opener(path, "rt", encoding="utf-8-sig", errors="replace") as src:
                data = src.read()
            result = no_hit(data, accelerated=args.training)
            if args.html and result["verified"]:
                if __package__:
                    from .no_hit_report import render
                else:
                    from no_hit_report import render
                args.html.write_text(render(data, result, summarize(data.splitlines())[0]), encoding="utf-8")
        except (OSError, EOFError, ValueError, KeyError, IndexError) as error:
            parser.error(str(error))
        print(json.dumps(result, indent=2, ensure_ascii=False))
        raise SystemExit(0 if result["verified"] else 1)
    records = []
    outputs=[p.resolve() for p in (args.csv,args.html) if p]
    if outputs and not args.training:
        parser.error("--csv and --html require --training")
    if len(outputs)!=len(set(outputs)) or set(outputs).intersection(p.resolve() for p in args.logs):
        parser.error("Use separate output and log paths")
    if args.training:
        try:
            records=timed_runs(args.logs)
        except (OSError,ValueError,KeyError) as error:
            parser.error(str(error))
        if args.csv:
            with args.csv.open("w",encoding="utf-8-sig",newline="") as out:
                cols=("version seed result floor last_room seconds wall_seconds rate actual ticks frames grid_stops hits "
                      "payments unknown combat_visits no_loss_visits leech_visits leech_hits orbit_hits "
                      "takeovers peak_dry peak_exposed").split()
                writer=csv.DictWriter(out,fieldnames=cols,extrasaction="ignore")
                writer.writeheader()
                writer.writerows(records)
    else:
        for path in dict.fromkeys(p.resolve() for p in args.logs):
            opener = gzip.open if path.suffix.lower() == ".gz" else open
            with opener(path,"rt",encoding="utf-8-sig", errors="replace") as src:
                runs = summarize(src)
            if not runs:
                parser.error(f"No AI run in {path.name}")
            records.extend(audit_run(run) for run in runs)
    totals = aggregate(records)
    if args.html:
        args.html.write_bytes(natural_report.render(records,totals,FPS).encode("utf-8"))
    if args.json:
        print(json.dumps(dict(records=records, totals=totals), indent=2))
    else:
        display(records, totals)
