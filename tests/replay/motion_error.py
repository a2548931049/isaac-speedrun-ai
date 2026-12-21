"""Measure position drift under exactly the recorded inputs, without calling either AI.

Windows overlap. Counts describe prediction errors on the recorded motion, never the
number of independent games, damage events prevented or new clearances.
"""
import argparse
import csv
from pathlib import Path
from statistics import median
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT/"tests"), str(ROOT/"tools")]
from combat_replay import API, open_log, packets
from runtime import runtime

SCORE = """
local motion=dofile(TEST_ROOT.."/bench/movement.lua")
return function(arena,rows,n,measured)
    local room={w=arena.width,h=arena.size/arena.width,blocks={},measured=measured}
    for j=0,arena.size-1 do
        local c=arena.cells[j]
        if c.blocked then room.blocks[#room.blocks+1]=Vector(c.x,c.y) end
    end
    local errors,edge={},{}
    for i=1,#rows-n do
        local p=rows[i]
        local sim={Position=Vector(p.x,p.y),Velocity=Vector(p.vx,p.vy)}
        local gap=math.huge
        for j=i,i+n-1 do
            local q=rows[j]
            gap=math.min(gap,q.x-60-q.r,q.y-140-q.r,40*room.w-20-q.r-q.x,
                120+40*(room.h-1)-20-q.r-q.y)
            sim.MoveSpeed,sim.Size=q.speed,q.r
            motion.step(sim,q,room)
        end
        local nextRow=rows[i+n]
        errors[i]=math.sqrt((nextRow.x-sim.Position.X)^2+(nextRow.y-sim.Position.Y)^2)
        edge[i]=gap<=10
    end
    return errors,edge
end
"""


class Check:
    def __init__(self):
        self.lua = runtime(API, ROOT/"isaac_speedrun_ai")
        self.lua.execute((ROOT/"tests/00_environment.lua").read_bytes())
        self.score = self.lua.execute(SCORE)

    def errors(self, event, windows):
        data = [event["rows"][i] for i in range(1, len(event["rows"])+1)]
        if not data:
            return
        grid = data[0]["arena"]
        if (grid["x0"],grid["y0"]) != (40,120):
            raise ValueError("Unsupported arena coordinates")
        arena = self.lua.table(width=grid["width"],size=grid["size"])
        arena.cells = self.lua.table_from({
            i: self.lua.table(x=c["x"],y=c["y"],blocked=c.get("blocked",False))
            for i,c in grid["cells"].items()})
        rows = self.lua.table()
        for i,r in enumerate(data,1):
            p, cmd = r["s"]["p"], r["expected"]
            if r["s"]["time"] != data[0]["s"]["time"] + i-1:
                raise ValueError("Nonconsecutive frames")
            rows[i] = self.lua.table(x=p["x"], y=p["y"], vx=p["vx"], vy=p["vy"], r=p["r"],
                                     speed=r["s"]["build"]["moveSpeed"]/8.7, mx=cmd["mx"], my=cmd["my"])
        for n in windows:
            if n < 1:
                raise ValueError("Positive horizons required")
            if n >= len(data):
                continue
            old, near = self.score(arena,rows,n,False)
            new, _ = self.score(arena,rows,n,True)
            for i in range(1,len(old)+1):
                yield dict(horizon=n, edge=bool(near[i]), old=old[i], measured=new[i])


def report(files, windows=(1,6,12,24)):
    check = Check()
    rows, seen = [], set()
    for path in files:
        with open_log(path) as stream:
            for event in packets(stream):
                hit = event["hit"]
                key = (event["policy"],hit["time"],hit.get("id"),hit["x"],hit["y"])
                if key in seen:
                    raise ValueError("Repeated recording")
                seen.add(key)
                rows.extend(dict(event=key, **x) for x in check.errors(event,windows))
    if not rows:
        raise ValueError("No continuous positions to check")
    result = []
    for n in windows:
        for tag, edge in (("all",None), ("edge",True), ("other",False)):
            part = [x for x in rows if x["horizon"] == n and (edge is None or x["edge"] == edge)]
            if not part:
                continue
            out = dict(horizon=n, area=tag, events=len({x["event"] for x in part}), windows=len(part))
            for k in ("old","measured"):
                values = sorted(x[k] for x in part)
                out[k+"_median"] = round(median(values),4)
                out[k+"_p90"] = round(values[int(.9*(len(values)-1))],4)
                out[k+"_over10"] = sum(v > 10 for v in values)
            result.append(out)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    parser.add_argument("--csv", type=Path)
    args = parser.parse_args()
    try:
        result = report(args.logs)
        for row in result:
            print(row)
        if args.csv:
            with args.csv.open("x", encoding="utf-8", newline="") as f:
                writer = csv.DictWriter(f, list(result[0]), lineterminator="\n")
                writer.writeheader()
                writer.writerows(result)
    except (OSError, EOFError, KeyError, ValueError) as exc:
        parser.error(str(exc))
