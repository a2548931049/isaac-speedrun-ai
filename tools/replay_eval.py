"""Short, fixed-enemy-path movement trials on captured IR2 decisions."""
import argparse
from collections import Counter
import csv
from dataclasses import dataclass
import json
from math import hypot
from pathlib import Path
import re
from statistics import median
from tempfile import TemporaryDirectory

if __package__:
    from .combat_replay import API, BASE, ROOT, Player, open_log, packets
else:
    from combat_replay import API, BASE, ROOT, Player, open_log, packets


def cases(path):
    """Yield a sequence without letting the recorded verdict reach the policy."""
    # The beam can appear after the last command but before the hit. Only
    # actual engine rays on the damage tick may supply a scoring axis.
    rays = {}
    with open_log(path) as f:
        for line in f:
            if " rays=" not in line:
                continue
            match = re.search(r"\[Speedrun AI\] Trace t(\d+) .*? rays=(\S+)",line)
            if match:
                observed = [tuple(map(float, v.split(","))) for v in match[2].split("|")]
                rays[int(match[1])] = [v[1:6] for v in observed if len(v)==8 and v[0] and v[6]>0 and v[7]==0]
    with open_log(path) as f:
        seed = None
        for line in f:
            match = (re.search(r"\[Speedrun AI\] Seed ([A-Z0-9]{4} [A-Z0-9]{4}) continued=false",line)
                     or re.fullmatch(r"\[IR2_CLIP\] ([A-Z0-9]{4} [A-Z0-9]{4})",line.strip()))
            if match:
                seed = match[1]
                break
        if not seed:
            raise ValueError(f"Expected a new game in {path.name}")
        for event in packets(f):
            hit=event["hit"]
            if int(hit["flags"])==8 and "ex" in hit:
                def anchored(v):
                    x,y,dx,dy,_=v
                    # Reap Creep's downward beam starts four units below its
                    # body. Check origin and direction without widening it.
                    offset=4 if hit["type"]==900 and dy>0 and abs(dx)<1 else 0
                    return hypot(x-hit["ex"],y-hit["ey"]-offset)<2
                matches=[v for v in rays.get(hit["time"],[]) if anchored(v)]
                if len(matches)==1:
                    hit["ray"]=matches[0]
            yield seed,event


def kind(hit):
    """No inferred radii for lasers, bomb blasts, paid hearts or missing entities."""
    if not all(k in hit for k in ("ex","ey","id","r")) or hit["r"] <= 0:
        return None
    t = hit["type"]
    if int(hit["flags"]) == 0 and 10 <= t < 1000:
        return "body"
    if t == 9 and int(hit["flags"]) == 0:
        return "shot"
    if int(hit["flags"]) == 8 and "ray" in hit:
        return "beam"
    if t == 1000 and hit["variant"] in (22,23,24) and int(hit["flags"]) == 16:
        return "pool"
    if t == 1000 and hit["variant"] == 19 and int(hit["flags"]) == 0:
        # A recorded strike supplies one known active instant. The visual
        # warning on previous frames has no assumed contact interval.
        return "strike"
    return None


def distance(x,y,u,v,dx,dy):
    k=min(1,max(0,((x-u)*dx+(y-v)*dy)/max(1e-9,dx*dx+dy*dy)))
    return hypot(x-u-k*dx,y-v-k*dy)


def final_gap(hit,x,y,r):
    if "ray" in hit:
        u,v,dx,dy,radius=hit["ray"]
        return distance(x,y,u,v,dx,dy)-radius-r
    return hypot(x-hit["ex"],y-hit["ey"])-hit["r"]-r


def target_window(event, horizon):
    """No missing last command, unrelated room, teleport or skipped game tick."""
    hit, frames = event["hit"], event["rows"]
    if not kind(hit):
        return None,"unsupported_source"
    if len(frames)<2 or frames[len(frames)]["s"]["time"] != hit["time"]-1:
        return None,"missing_input"
    rows = [frames[i] for i in range(max(1,len(frames)-horizon+1),len(frames)+1)]
    if any(r["mode"] != "combat" or not r["s"]["fight"] for r in rows):
        return None,"noncombat"
    if any(r["s"]["p"]["inv"] > 0 for r in rows):
        return None,"invulnerable"
    if any((r["arena"]["x0"],r["arena"]["y0"]) != (40,120) for r in rows):
        return None,"unsupported_grid"
    if any("sightQueries" in f for r in rows for f in r["s"]["foes"].values()):
        return None,"live_visibility"
    original = [(r["s"]["p"]["x"],r["s"]["p"]["y"]) for r in rows]+[(hit["x"],hit["y"])]
    if any(hypot(x-u,y-v)>25 for (x,y),(u,v) in zip(original,original[1:])):
        return None,"jump"
    if final_gap(hit,hit["x"],hit["y"],rows[-1]["s"]["p"]["r"]) >= 0:
        return None,"unmatched_radius"
    return rows,None


@dataclass
class Outcome:
    gap: float
    other: float
    end_error: float
    first: int
    shots: int


def evaluate(player, rows, hit, traces=None, *, measured=False):
    # The controller sees no hit metadata. Its path is committed before scoring.
    state = player.lua.table(simulate=True, measured=measured)
    moves = [player.decide(row,state) for row in rows]
    if traces is not None:
        traces.extend(moves)
    source, other, change, shots = float("inf"),float("inf"),None,0
    for row,m in zip(rows,moves):
        s,exp = row["s"],row["expected"]
        if change is None and hypot(m["mx"]-exp["mx"],m["my"]-exp["my"])>1e-6:
            change=s["time"]
        if s["p"]["fireDelay"]<1 and (m["sx"] or m["sy"]):
            shots+=1
        # Other observed bodies, projectiles and pools are vetoes. No delayed
        # virtual strikes, invulnerable frames, or unobserved off-screen claims.
        for h in s["hazards"].values():
            if h["hazard"] not in ("body","shot","pool","beam") or h.get("safeFor",0)>0:
                continue
            if h["hazard"]=="beam" and not h.get("id"):
                continue
            d=distance(m["x"],m["y"],h["x"],h["y"],h.get("dx",0),h.get("dy",0))-s["p"]["r"]-h["r"]
            if "ray" not in hit and (h.get("id"),h.get("type"),h.get("variant"))==(hit["id"],hit["type"],hit["variant"]):
                source=min(source,d)
            else:
                other=min(other,d)
    x,y=moves[-1]["nextX"],moves[-1]["nextY"]
    source=min(source,final_gap(hit,x,y,rows[-1]["s"]["p"]["r"]))
    return Outcome(round(source,5),round(other,5) if other!=float("inf") else None,
                   round(hypot(x-hit["x"],y-hit["y"]),4),change,shots)


def view(scene,rows,hit,tracks):
    """Reduce a captured window to positions and commands for the local viewer."""
    def pos(p):
        return [round(p["x"],2),round(p["y"],2)]

    def path(moves):
        return [pos(m) for m in moves]+[[round(moves[-1][k],2) for k in ("nextX","nextY")]]

    room=rows[0]["arena"]
    grid="".join("#" if c["wall"] else "x" if c["blocked"] else "s" if c["spikes"] else "."
                 for c in (room["cells"][i] for i in range(room["size"])))
    paths=[[pos(r["s"]["p"]) for r in rows]+[pos(hit)],*(path(m) for m in tracks)]
    threats=[]
    for row in rows:
        hazards=[]
        for h in row["s"]["hazards"].values():
            if h["hazard"] not in ("body","pool","shot","beam","landing"):
                continue
            if h["hazard"]=="landing" and h.get("type")!=1000:
                continue
            hazards.append([*pos(h),round(h["r"],2),h["hazard"],round(h.get("dx",0),2),
                            round(h.get("dy",0),2),int(h.get("id")==hit["id"])])
        threats.append(hazards)
    x,y,u,v,r=hit.get("ray",[hit["ex"],hit["ey"],0,0,hit["r"]])
    threats.append([[round(x,2),round(y,2),round(r,2),scene["kind"],u,v,1]])
    return dict(result=scene,grid=grid,width=room["width"],radius=rows[-1]["s"]["p"]["r"],
                paths=paths,threats=threats)


def paired(seed, event, old, new, horizon, scenes=None, *, measured=False):
    hit=event["hit"]
    r=dict(seed=seed, event=event.get("original",event["event"]), tick=hit["time"], source=f'{hit["type"]}.{hit["variant"]}',
           kind=kind(hit),horizon=horizon)
    rows,skip=target_window(event,horizon)
    r["skip"]=skip
    if skip:
        return r
    r["frames"]=len(rows)
    tracks=[]
    for name,player in (("old",old),("new",new)):
        moves=[] if scenes is not None else None
        v=evaluate(player,rows,hit,moves,measured=measured)
        tracks.append(moves)
        for field in ("gap","other","end_error","first","shots"):
            r[name+"_"+field]=getattr(v,field)
        r[name+"_source"]=v.gap<0
        r[name+"_contact"]=v.gap<0 or (v.other is not None and v.other<0)
    # Require reproduction of the recorded source, not just any overlap.
    r["resolved"]=r["old_source"] and not r["new_contact"]
    r["regression"]=not r["old_contact"] and r["new_contact"]
    if scenes is not None:
        scenes.append(view(r,rows,hit,tracks))
    return r


def totals(records):
    sample=[r for r in records if not r["skip"]]
    result=dict(events=len(records),eligible=len(sample),seeds=len({r["seed"] for r in sample}),
                skipped=dict(Counter(r["skip"] for r in records if r["skip"])))
    for k in ("old_source","new_source","old_contact","new_contact","resolved","regression","old_shots","new_shots"):
        result[k]=sum(r[k] for r in sample)
    result["old_median_endpoint_error"]=median(r["old_end_error"] for r in sample) if sample else None
    return result


def trials(logs, base, candidate, api, horizon, scenes=None, *, measured=False):
    from benchmark import snapshot
    if not 2<=horizon<=60:
        raise ValueError("Expected 2 to 60 observed frames")
    rows,seen=[],set()
    with TemporaryDirectory(prefix="ir2-eval-") as tmp:
        mods=[Path(tmp)/str(i) for i in range(2)]
        a,b=[snapshot(source,d) for source,d in zip((base,candidate),mods)]
        old,new=[Player(api,d) for d in mods]
        for path in logs:
            for seed,event in cases(path):
                if event["policy"]!=a:
                    raise ValueError("Baseline does not match the observed policy")
                key=seed,event.get("original",event["event"])
                if key in seen:
                    raise ValueError("Duplicate trial")
                seen.add(key)
                rows.append(paired(seed,event,old,new,horizon,scenes,measured=measured))
    if not rows:
        raise ValueError("No recorded damage events")
    return dict(base=a,candidate=b,horizon=horizon,measured_motion=measured,summary=totals(rows),records=rows)


def write(report,out,scenes=None):
    out.mkdir(parents=True,exist_ok=True)
    (out/"rollout.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n",encoding="utf-8")
    with (out/"rollout.csv").open("w",encoding="utf-8-sig",newline="") as f:
        keys=list(dict.fromkeys(k for r in report["records"] for k in r))
        writer=csv.DictWriter(f,fieldnames=keys)
        writer.writeheader()
        writer.writerows(report["records"])
    if scenes is not None:
        template=Path(__file__).with_name("replay_view.html").read_text(encoding="utf8")
        payload=json.dumps(dict(scenes=scenes,base=report["base"][:10],candidate=report["candidate"][:10],
                               summary=report["summary"]),ensure_ascii=False,allow_nan=False,separators=(",",":"))
        (out/"index.html").write_text(template.replace("__REPLAY_JSON__",payload.replace("<","\\u003c")),encoding="utf8")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs",type=Path,nargs="+")
    parser.add_argument("--base",type=Path,default=BASE)
    parser.add_argument("--candidate",type=Path,default=ROOT/"isaac_speedrun_ai")
    parser.add_argument("--game",type=Path,default=API)
    parser.add_argument("--horizon",type=int,default=24)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--view",action="store_true",help="Include an interactive offline trajectory viewer")
    parser.add_argument("--measured-motion",action="store_true",
                        help="Check sensitivity to the fitted acceleration and outer wall slide model")
    args=parser.parse_args()
    try:
        scenes=[] if args.view else None
        data=trials(args.logs,args.base,args.candidate,args.game,args.horizon,scenes,measured=args.measured_motion)
        write(data,args.out,scenes)
        print(json.dumps(data["summary"],indent=2))
    except (ValueError,TypeError,KeyError,RuntimeError,OSError,EOFError) as exc:
        parser.error(str(exc))
