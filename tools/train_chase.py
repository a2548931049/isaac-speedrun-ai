"""Fit short NPC displacement, with equal weight per independent game seed.

This estimates position near recorded damage requests. It does not estimate
damage probability, choose a movement input or change a running mod.
"""
import argparse
from collections import defaultdict, Counter
from dataclasses import dataclass
import json
from math import isfinite, sqrt
from pathlib import Path
import re

if __package__:
    from .combat_replay import open_log, packets
else:
    from combat_replay import open_log, packets

TIMES = (2,4,6,8,11,14,21)


@dataclass(frozen=True)
class Sample:
    seed: str
    velocity: complex
    bearing: complex
    actual: complex


def observations(event, seed, seen):
    """Only current visible features; the later measurement is a label."""
    rows=event["rows"]
    history={}
    for i in range(1,len(rows)+1):
        frame=rows[i]
        s=frame["s"]
        counts=Counter(a["id"] for a in frame["actors"].values())
        current={}
        for a in frame["actors"].values():
            if (counts[a["id"]]!=1 or a["dead"] or not a.get("collision") or a["type"]<10
                    or a["type"]>=1000 or "age" not in a):
                continue
            key=(a["id"],a["type"],a["variant"],a["sub"])
            pos=complex(a["x"],a["y"])
            prev=history.get(key,[])
            if prev and (a["age"]!=prev[-1][0]+1 or abs(pos-prev[-1][1])>24):
                prev=[]
            current[key]=prev[-max(TIMES):]+[(a["age"],pos,None)]
            for t in TIMES:
                if len(prev)<t:
                    break
                start=prev[-t][2]
                if not start:
                    continue
                tick,vel,bearing=start
                unique=seed,tick,key,t
                if unique not in seen:
                    seen.add(unique)
                    yield f'{a["type"]}.{a["variant"]}',t,Sample(seed,vel,bearing,pos-prev[-t][1])
        for f in s["hazards"].values():
            # A larger safety buffer (erratic) is not a position model.
            # Keep fast spiders in the trial; exclude explicit forecasts.
            if (f.get("hazard")!="body" or not f.get("chaser") or f.get("leech")
                    or f.get("pathX") or f.get("orbit")):
                continue
            key=(f["id"],f["type"],f["variant"],f["sub"])
            if key not in current:
                continue
            age,pos,_=current[key][-1]
            delta=complex(s["p"]["x"],s["p"]["y"])-pos
            vel=complex(f["vx"],f["vy"])
            if not 1 <=abs(delta)<=240 or not 0.5<=abs(vel)<=12:
                continue
            current[key][-1]=age,pos,(s["time"],vel,delta/abs(delta))
        history=current


def load(paths, used_seeds, source):
    groups=defaultdict(lambda:defaultdict(list))
    for path in paths:
        with open_log(path) as f:
            for line in f:
                match=(re.search(r"\[Speedrun AI\] Seed ([A-Z0-9]{4} [A-Z0-9]{4}) continued=false",line)
                       or re.fullmatch(r"\[IR2_CLIP\] ([A-Z0-9]{4} [A-Z0-9]{4})",line.strip()))
                if match:
                    break
            else:
                raise ValueError(f"No new-game seed for {path.name}")
            seed=match[1]
            if seed in used_seeds:
                raise ValueError("Repeated seed across model inputs: "+seed)
            used_seeds.add(seed)
            seen=set()
            for event in packets(f):
                source.add(event["policy"])
                if len(source)>1:
                    raise ValueError("Use a single capture policy")
                for name,horizon,sample in observations(event,seed,seen):
                    groups[name][horizon].append(sample)
    return groups


def dot(a,b):
    return a.real*b.real+a.imag*b.imag


def fit(samples,horizon):
    # Regularize toward the existing constant-velocity forecast. Every
    # seed has total weight one even if it produced many overlapping clips.
    counts=Counter(x.seed for x in samples)
    vv,bb,vb,vt,bt=0.5,0.5,0.0,0.5*horizon,0.0
    for x in samples:
        v,b= x.velocity,x.bearing
        weight=1/counts[x.seed]
        vv+=weight*dot(v,v)
        bb+=weight*dot(b,b)
        vb+=weight*dot(v,b)
        vt+=weight*dot(v,x.actual)
        bt+=weight*dot(b,x.actual)
    det=vv*bb-vb*vb
    if det<=1e-10:
        raise ValueError("Singular displacement fit")
    a=(vt*bb-bt*vb)/det
    b=(bt*vv-vt*vb)/det
    if not isfinite(a+b):
        raise ValueError("Non-finite sample")
    return round(min(horizon*1.35,max(0,a)),5),round(min(horizon*5,max(0,b)),5)


def evaluate(samples,horizon,coeff):
    errors=defaultdict(list)
    for x in samples:
        errors[x.seed].append((abs(x.actual-x.velocity*horizon)**2,
                               abs(x.actual-x.velocity*coeff[0]-x.bearing*coeff[1])**2))
    if not errors:
        return dict(seeds=0,pairs=0,before=None,after=None,improved=0)
    mse=[(sum(a for a,b in group)/len(group),sum(b for a,b in group)/len(group))
         for group in errors.values()]
    before,after=[round(sqrt(sum(values)/len(mse)),4) for values in zip(*mse)]
    return dict(seeds=len(errors),pairs=len(samples),before=before,after=after,
                improved=sum(b<a for a,b in mse))


def train(training,validation):
    groups={}
    for name in sorted(training):
        steps={}
        for t in TIMES:
            points=training[name][t]
            coeff=fit(points,t)
            a=evaluate(points,t,coeff)
            b=evaluate(validation.get(name,{}).get(t,[]),t,coeff)
            # This eligibility check only promotes a model to paired
            # controller tests. It does not approve a game-side change.
            supported=a["seeds"]>=3 and b["seeds"]>=2 and a["pairs"]>=80 and b["pairs"]>=40
            better=(supported and b["before"]>0 and b["after"]<=0.95*b["before"]
                    and 2*b["improved"]>b["seeds"])
            steps[t]=dict(coeff=coeff,training=a,validation=b,supported=supported,better=better)
        groups[name]=dict(steps=steps,qualified=all(item["better"] for item in steps.values()))
    return groups


def render(groups):
    lines=["-- Generated by tools/train_chase.py. Velocity and normalized player bearing.","return {"]
    for name,group in sorted(groups.items()):
        if group["qualified"]:
            lines.append(f'    ["{name}"]={{')
            for t in TIMES:
                a,b=group["steps"][t]["coeff"]
                lines.append(f"        [{t}]={{{a},{b}}},")
            lines.append("    },")
    return "\n".join(lines+["}",""])


def calibrate(train_paths,validation_paths):
    used,policies=set(),set()
    training=load(train_paths,used,policies)
    fit_seeds=sorted(used)
    validation=load(validation_paths,used,policies)
    if not training or not validation:
        raise ValueError("Need recording windows with continuous chaser tracks in each group")
    groups=train(training,validation)
    return dict(policy=next(iter(policies)),training=fit_seeds,validation=sorted(used-set(fit_seeds)),
                qualified=[name for name,g in groups.items() if g["qualified"]],groups=groups)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train",nargs="+",type=Path,required=True)
    parser.add_argument("--validate",nargs="+",type=Path,required=True)
    parser.add_argument("--out",type=Path,required=True,help="Empty experiment directory, outside the mod")
    args=parser.parse_args()
    try:
        if args.out.exists() and any(args.out.iterdir()):
            raise ValueError("Choose a new output directory")
        result=calibrate(args.train,args.validate)
        args.out.mkdir(parents=True,exist_ok=True)
        (args.out/"fit.json").write_text(json.dumps(result,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf8")
        if result["qualified"]:
            (args.out/"chase.lua").write_text(render(result["groups"]),encoding="utf8")
        print("Groups:",len(result["groups"]),"Eligible for control tests:",result["qualified"])
    except (ValueError,TypeError,KeyError,OSError,EOFError) as exc:
        parser.error(str(exc))
