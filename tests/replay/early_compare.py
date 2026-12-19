"""Repeat the same unseen windup geometries at four forced release times."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import local
import sys

from windows import API, ROOT, Player, snapshot, write


def stress(mods):
    source = (ROOT/"tests/bench/windup.lua").read_bytes()
    worker = local()

    def compare(pair):
        if not hasattr(worker,"runs"):
            worker.runs = [Player(API,mod).lua.execute(source) for mod in mods]
        seed,early = pair
        a,b = (dict(run(seed,False,-early)) for run in worker.runs)
        assert a["phase"]==b["phase"]==-early
        assert a["variant"]==b["variant"] and a["variant"] in (267,68)
        return dict(seed=seed,early=early,variant=a["variant"],old_gap=round(a["gap"],6),
                    new_gap=round(b["gap"],6),old_contact=a["damage"],new_contact=b["damage"],
                    old_shots=a["shots"],new_shots=b["shots"])

    # IDs 6913..7560, skipping the unchanged Dingle. Each group reuses
    # the same 432 starts. Do not sum these as independent observations.
    pairs = [(k,t) for t in (4,5,6,7) for k in range(6913,7561) if k%3!=1]
    with ThreadPoolExecutor(max_workers=4) as pool:
        return list(pool.map(compare,pairs))


if __name__=="__main__":
    out = Path(sys.argv[1]) if len(sys.argv)>1 else ROOT/".offline/results/early-135"
    out.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory() as tmp:
        mods = [Path(tmp)/str(n) for n in (34,35)]
        for mod in mods:
            print(mod.name,snapshot(ROOT/f"dist/IsaacSpeedrunAI-1.1.{mod.name}.zip",mod))
        rows = stress(mods)
        write(out/"early.csv",rows)
        for t in (4,5,6,7):
            group = [r for r in rows if r["early"]==t]
            print(t,len(group),sum(r["old_contact"] for r in group),sum(r["new_contact"] for r in group),
                  "added",sum(r["old_contact"]<r["new_contact"] for r in group))
