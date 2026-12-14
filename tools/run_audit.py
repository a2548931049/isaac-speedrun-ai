"""Compare whole-game AI logs. Supply one original or filtered log per attempt."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
from statistics import mean

if __package__:
    from .run_summary import FPS, summarize
else:
    from run_summary import FPS, summarize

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


def stalled_exit(visit):
    """Keep confirmed combat and doorway timeouts in the denominator."""
    trace = visit["trace"]
    limit = 90*FPS
    if visit.get("reason")!="exit" or not trace or visit["last"]-trace[-1]["tick"]>3:
        return False
    end = trace[-1]
    if end["clear"]:
        return door_loop(trace, limit)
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
        for label, clean, total in (("战斗进房段","no_loss_visits","combat_visits"),
                                    ("第七层起","late_no_loss_visits","late_visits")):
            if row[total]:
                print(f'  {label}未掉血 {row[clean]}/{row[total]}（{row[clean]/row[total]:.1%}）')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    records = []
    for path in dict.fromkeys(p.resolve() for p in args.logs):
        with path.open(encoding="utf-8-sig", errors="replace") as src:
            runs = summarize(src)
        if not runs:
            parser.error(f"No AI run in {path.name}")
        records.extend(audit_run(run) for run in runs)
    totals = aggregate(records)
    if args.json:
        print(json.dumps(dict(records=records, totals=totals), indent=2))
    else:
        display(records, totals)
