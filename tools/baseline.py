"""Summarize consecutive, original-speed Repentance test logs. Runs offline."""
import argparse
from collections import Counter
import csv
import gzip
from hashlib import sha256
from html import escape
import json
from math import sqrt
from pathlib import Path
import re
from statistics import median

if __package__:
    from .run_audit import FPS, audit_run, no_hit, summarize, training
    from .natural_report import duration
else:
    from run_audit import FPS, audit_run, no_hit, summarize, training
    from natural_report import duration


OUTCOME = {"Win": "通关", "Game over": "阵亡", "timeout": "确认停滞",
           "limit": "达到上限", "interrupted": "中断"}
COLUMNS = ("attempt split version seed result reason floor ticks seconds last_tick visits combat_visits "
           "no_loss_visits first_tick first_floor first_layout first_source first_loss_tick "
           "clean_to_four verified_no_hit damage_callbacks hits losses payments unknown "
           "takeovers replay_windows last_room sha256").split()


def read(path):
    """Hash the uncompressed source. Keep raw data and account paths out of exports."""
    opener = gzip.open if path.suffix.lower() == ".gz" else open
    digest, keep = sha256(), []
    with opener(path, "rb") as src:
        for raw in src:
            digest.update(raw)
            if b"[IR2] DATA " not in raw and b"[IR2S] DATA " not in raw:
                keep.append(raw.decode("utf-8-sig", "replace"))
    return "".join(keep), digest.hexdigest()


def clean_four(run):
    """No damage request or health loss before first entry to stage 4."""
    hp = None
    changes = {}
    for h in run["health"]:
        changes.setdefault(h["visit"], []).append(h)
    for s in run["segments"]:
        now = list(map(int, s["hp"].split(",")))
        if hp and (sum(now[:2]) < sum(hp[:2]) or now[2] < hp[2]):
            return False
        if s["room"].startswith("4/"):
            return not any(e["tick"] < s["start"] for e in run["damage"] + run["losses"])
        if not s.get("end") or s.get("reason") not in ("room","level"):
            return False
        hp = now
        for h in changes.get(s["id"], []):
            if h["before"] != hp:
                return False
            hp = h["after"]
    return False


def attempt(data, label=None):
    """Only compare new game starts. Do not remove deaths or late interruptions."""
    runs = summarize(data.splitlines())
    if (len(runs) != 1 or data.count("[Speedrun AI] Seed ") != 1 or "[Training]" in data
            or "[Arena]" in data or "[ITEST]" in data
            or len(re.findall(r"\[Speedrun AI\] \d+\.\d+\.\d+ loaded\b", data)) != 1):
        raise ValueError("Expected one real-time natural game per file, without reloads or training")
    run, = runs
    rooms = run["segments"]
    if (not rooms or not run.get("version") or run["continued"] or not rooms[0]["room"].startswith("1/")
            or rooms[0]["start"] not in (1,2) or int(rooms[0]["frame"]) not in (1,2)):
        raise ValueError("Expected a new floor-1 start controlled from tick 1 or 2")
    row = audit_run(run)
    last = rooms[-1]
    outcome, why = row["result"], row["excluded"]
    if training.ERROR.search(data) or why in ("incomplete", "interrupted"):
        outcome, why = "interrupted", why or "error"
    elif outcome == "timeout":
        outcome, why = "timeout", "no_progress"
    elif outcome == "exit" and (last["active"] >= 12600 or label in ("room_limit","limit","stalled")):
        outcome, why = "limit", label or "room_limit"
    elif why or outcome not in ("Win","Game over"):
        outcome, why = "interrupted", why or "no_end"
    elif not row["ticks"] or row["ticks"] <= 0 or len(re.findall(r"\[Speedrun AI\] (?:Win|Game over) at tick ",data)) != 1:
        raise ValueError("Invalid end timer")
    if outcome not in ("Win","Game over"):
        row["ticks"] = None
    first = next(iter(run["damage"]), {})
    visit = rooms[first["visit"]-1] if first.get("visit") else None
    stages = {}
    for s in rooms:
        floor = int(s["room"].split("/")[0])
        item = stages.setdefault(floor,dict(floor=floor,visits=0,battles=0,combat=0,active=0,losses=0))
        item["visits"] += 1
        item["battles"] += int(s["combat"]>0)
        item["combat"] += s["combat"]
        item["active"] += s["active"]
    for h in run["losses"]:
        stages[int(h["room"].split("/")[0])]["losses"] += 1
    # Strict certification is independent of the less restrictive loss statistic.
    clean = (outcome=="Win" and not run["damage"] and not row["losses"] and no_hit(data)["verified"])
    row.update(result=outcome,reason=why,visits=len(rooms),last_room=last["layout"],stages=list(stages.values()),
               seconds=round(row["ticks"]/FPS,3) if row["ticks"] else None,
               damage_callbacks=len(run["damage"]),first_tick=first.get("tick"),first_source=first.get("source"),
               first_floor=int(visit["room"].split("/")[0]) if visit else None,
               first_layout=visit["layout"] if visit else None,
               first_loss_tick=run["losses"][0]["tick"] if run["losses"] else None,
               clean_to_four=clean_four(run),verified_no_hit=clean,
               replay_windows=data.count("[IR2] END "),replay_error="[IR2] ERROR" in data,
               readonly=("Setting PersistentGameData ReadOnly to True" in data
                         and "SteamCloud is either not available or disabled" in data))
    return row


def interval(k,n):
    # Wilson score interval, one trial per seed, never per frame.
    z=1.95996398454
    q=k/n
    a=q+z*z/(2*n)
    b=z*sqrt(q*(1-q)/n+z*z/(4*n*n))
    return [max(0,(a-b)/(1+z*z/n)), min(1,(a+b)/(1+z*z/n))]


def report(paths, development=20):
    seen, rows = set(), []
    for path in paths:
        data, digest = read(path)
        info = path.with_name("status.json")
        label = None
        if path.name=="game.log.gz" and info.is_file():
            status=json.loads(info.read_text(encoding="utf-8-sig"))
            if status.get("label")!=path.parent.name or not status.get("checked"):
                raise ValueError(f"{path.parent.name}: not an isolated start")
            label=status.get("reason")
        row = attempt(data,label)
        if row["seed"] in seen:
            raise ValueError("Duplicate seed "+row["seed"])
        if rows and row["version"] != rows[0]["version"]:
            raise ValueError("Each baseline must use a single version")
        seen.add(row["seed"])
        row.update(attempt=len(rows)+1, split="development" if len(rows)<development else "holdout", sha256=digest)
        rows.append(row)
    if not rows:
        raise ValueError("No attempts")
    counts=Counter(r["result"] for r in rows)
    wins=[r["ticks"] for r in rows if r["result"]=="Win"]
    first=Counter(r["first_source"] for r in rows if r["first_source"])
    total=len(rows)
    summary=dict(attempts=total, outcomes={k:counts[k] for k in OUTCOME}, win_rate=len(wins)/total,
                 win_interval=interval(len(wins),total), median_win_seconds=median(wins)/FPS if wins else None,
                 mean_win_seconds=sum(wins)/len(wins)/FPS if wins else None,
                 clean_to_four=sum(r["clean_to_four"] for r in rows),
                 verified_no_hit=sum(r["verified_no_hit"] for r in rows), first_sources=dict(first.most_common()),
                 first_three=sum(0 < (r["first_floor"] or 0) < 4 for r in rows),
                 combat_visits=sum(r["combat_visits"] for r in rows),
                 no_loss_visits=sum(r["no_loss_visits"] for r in rows),
                 windows=sum(r["replay_windows"] for r in rows),
                 damage_callbacks=sum(r["damage_callbacks"] for r in rows))
    return dict(version=rows[0]["version"], summary=summary, records=rows)


def render(model):
    s=model["summary"]
    n=s["attempts"]
    lo,hi=s["win_interval"]
    result=s["outcomes"]
    template=Path(__file__).with_name("baseline.html").read_text(encoding="utf8")
    heading=(f'AI {escape(model["version"])}　·　普通以撒　·　{n} 个随机种子')
    stats=[("自动通关",f'{result["Win"]} / {n}',f'{s["win_rate"]:.1%}　95% 区间 {lo:.0%}–{hi:.0%}'),
           ("胜局中位用时",duration(s["median_win_seconds"]),f'平均 {duration(s["mean_win_seconds"])}'),
           ("无伤进入第四层",f'{s["clean_to_four"]} / {n}',f'前三层首伤 {s["first_three"]} 局'),
           ("严格无伤通关",f'{s["verified_no_hit"]} / {n}',f'{s["windows"]} 段受伤前记录')]
    cards="".join(f'<section><small>{label}</small><strong>{val}</strong><small>{note}</small></section>'
                  for label,val,note in stats)
    totals="".join(f'<span class="result {k.split()[0].lower()}">{OUTCOME[k]} {v}</span>' for k,v in result.items())
    body=[]
    for r in model["records"]:
        mark=r["result"].split()[0].lower()
        source=escape(r["first_source"] or "—")
        floor=f'第 {r["first_floor"]} 层' if r["first_floor"] else "—"
        stage="".join(f'<tr><td>{p["floor"]}</td><td>{p["visits"]}</td><td>{p["battles"]}</td>'
                      f'<td>{duration(p["combat"]/FPS)}</td><td>{p["losses"]}</td></tr>' for p in r["stages"])
        sources="、".join(f'{escape(k)} × {v}' for k,v in r["sources"].items()) or "无"
        first=duration(r["first_tick"]/FPS) if r["first_tick"] else "—"
        body.append(f'<details data-result="{mark}"><summary><b>{r["attempt"]:02}　{escape(r["seed"])}</b>'
                    f'<span class="result {mark}">{OUTCOME[r["result"]]}</span><span>第 {r["floor"]} 层</span>'
                    f'<span>用时 {duration(r["seconds"])}</span><span>掉血 {r["losses"]} 次</span>'
                    f'<span>首伤 {first}</span></summary><article><p>首个受伤回调　{floor}　{source}　'
                    f'房型 {escape(r["first_layout"] or "—")}　·　末房 {escape(r["last_room"])}　·　'
                    f'无掉血战斗段 {r["no_loss_visits"]}/{r["combat_visits"]}</p><table>'
                    '<tr><th>楼层</th><th>进房</th><th>战斗段</th><th>战斗时间</th><th>掉血</th></tr>'
                    f'{stage}</table><p>确认来源　{sources}　·　未确认 {r["unknown"]}　·　生命支付 {r["payments"]}　·　'
                    f'受伤回调 {r["damage_callbacks"]}　·　回放窗口 {r["replay_windows"]}</p></article></details>')
    return (template.replace("{{heading}}",heading).replace("{{cards}}",cards)
            .replace("{{totals}}",totals).replace("{{body}}","".join(body)))


def write(model, out):
    out.mkdir(parents=True,exist_ok=True)
    with (out/"runs.csv").open("w",encoding="utf-8-sig",newline="") as stream:
        writer=csv.DictWriter(stream,fieldnames=COLUMNS,extrasaction="ignore")
        writer.writeheader()
        writer.writerows(model["records"])
    (out/"report.json").write_text(json.dumps(model,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf8")
    (out/"index.html").write_text(render(model),encoding="utf8")


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs",type=Path,nargs="+",help="One .log or .log.gz per start, in acquisition order")
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--development",type=int,default=20)
    args=parser.parse_args()
    try:
        if args.development<0:
            raise ValueError("Invalid split")
        if any((args.out/name).resolve() in {p.resolve() for p in args.logs}
               for name in ("runs.csv","index.html","report.json")):
            raise ValueError("A report would overwrite an input")
        model=report(args.logs,args.development)
        write(model,args.out)
        print(json.dumps(model["summary"],ensure_ascii=False,indent=2))
    except (ValueError,TypeError,KeyError,OSError,EOFError) as exc:
        parser.error(str(exc))
