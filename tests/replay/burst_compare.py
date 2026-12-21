"""Paired distance diagnostics. Do not register hypothetical blast radii as damage."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import local
import argparse
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT/"tests"), str(ROOT/"tools")]
from benchmark import snapshot
from combat_replay import API, Player
from windows import clip, margins, paths, shots, simulate, write


def paired(mods, seeds, jobs, partition=False):
    worker = local()
    source = (ROOT/"tests/bench/burst.lua").read_bytes()

    def compare(seed):
        if not hasattr(worker,"runs"):
            worker.runs = [Player(API,mod).lua.execute(source) for mod in mods]
        old,new = (dict(run(seed, partition)) for run in worker.runs)
        assert old["mode"]==new["mode"] and old["seed"]==new["seed"]==seed
        row = dict(seed=seed,mode=old["mode"])
        fields = ("nearest","finish","below","shots")
        for key in fields + (("fireGap",) if partition else ()):
            row["old_"+key] = round(old[key],6)
            row["new_"+key] = round(new[key],6)
        return row

    with ThreadPoolExecutor(max_workers=jobs) as pool:
        return list(pool.map(compare,seeds))


def recorded(mods):
    for n in (36,30,24,18,12):
        rows,hit = clip("l197",n)
        for label,mod in zip(("old","new"),mods):
            player = Player(API,mod)
            moves = simulate(player,rows)
            trajectory = paths(player,rows[0])(player.lua.table_from(moves,recursive=True))
            body,_,_,center,nearest = margins(rows,hit,trajectory)
            yield dict(ticks=n,version=label,nearest=round(nearest,4),finish=round(center,4),
                       body_gap=round(body,4),ready_inputs=shots(rows,moves))


def summarize(rows):
    for mode in (0,1,2,"all"):
        group = [r for r in rows if mode=="all" or r["mode"]==mode]
        if not group:
            continue
        stats = dict(mode=mode,n=len(group))
        for radius in (40,60,75,93):
            before = {r["seed"] for r in group if r["old_nearest"]<radius}
            after = {r["seed"] for r in group if r["new_nearest"]<radius}
            for key,ids in (("old",before),("new",after),("removed",before-after),("added",after-before)):
                stats[f"{key}_{radius}"] = len(ids)
        for key in ("old_below","new_below","old_shots","new_shots"):
            stats[key] = sum(r[key] for r in group)
        if "old_fireGap" in group[0]:
            for key in ("old_fireGap","new_fireGap"):
                stats[key] = sum(r[key] < 0 for r in group)
        yield stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("old",type=Path)
    parser.add_argument("new",type=Path)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--start",type=int,default=1)
    parser.add_argument("--count",type=int,default=300)
    parser.add_argument("--jobs",type=int,default=4)
    parser.add_argument("--partition",action="store_true",help="Probe approaches to a rock and fire divider")
    args = parser.parse_args()
    if min(args.start,args.count,args.jobs)<1:
        parser.error("start, count and jobs must be positive")
    args.out.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory() as tmp:
        mods = [Path(tmp)/k for k in ("old","new")]
        for src,mod in zip((args.old,args.new),mods):
            print(src.name,snapshot(src,mod))
        write(args.out/"l197.csv",recorded(mods))
        rows = paired(mods,range(args.start,args.start+args.count),args.jobs,args.partition)
        write(args.out/"burst.csv",rows)
        write(args.out/"summary.csv",summarize(rows))
        print(list(summarize(rows))[-1])


if __name__=="__main__":
    main()
