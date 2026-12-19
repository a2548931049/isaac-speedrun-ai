"""Offline timing and exit probes on three development clips. No inferred hits."""
import csv
from math import cos, sin, tau, hypot, inf
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT/"tests"), str(ROOT/"tools")]
from benchmark import run, snapshot
from combat_replay import API, Player
from replay_eval import cases, distance


def clip(name, count):
    (_, event), = cases(ROOT/f"tests/fixtures/decisions-{name}.ir2.gz")
    rows = event["rows"]
    window = [rows[i] for i in range(len(rows)-count+1, len(rows)+1)]
    assert [r["s"]["time"] for r in window] == list(range(event["hit"]["time"]-count, event["hit"]["time"]))
    return window, event["hit"]


def simulate(player, rows, visible=None):
    state = player.lua.table(simulate=True)
    moves = []
    for row in rows:
        inp = player.inputs(row)
        if visible is not None and inp.s.time not in visible:
            for a in inp.actors.values():
                if a.anim == "LaserNoSkin":
                    a.anim = "IdleNoSkin"
        cmd = dict(player.run(inp, state))
        cmd["warning"] = bool(inp.s.preparing)
        moves.append(cmd)
    return moves


def shots(rows, moves):
    return sum(r["s"]["p"]["fireDelay"] < 1 and bool(m["sx"] or m["sy"]) for r,m in zip(rows,moves))


def windup(directory):
    for version in ("1.1.32","1.1.33","1.1.34"):
        mod = directory/version
        snapshot(ROOT/f"dist/IsaacSpeedrunAI-{version}.zip",mod)
        for trial in run(API,mod,[("windup",n) for n in (923,1049)],None,trace=True):
            for frame in trial["trace"]:
                yield dict(seed=trial["seed"],version=version,tick=frame["tick"],
                           **{k:round(frame[k],6) for k in ("x","y","mx","my","vx","vy")})


def timing(player):
    rows, hit = clip("1yky", 17)
    start, end = rows[0]["s"]["time"], hit["time"]
    # Mask only the sprite cue, keeping the same start, inertia and observations.
    for mode in ("enable", "cancel"):
        for t in range(start, end+1):
            active = range(t,end) if mode=="enable" else range(start,t)
            moves = simulate(player, rows, active)
            yield dict(mode=mode, tick=t, warnings=sum(m["warning"] for m in moves),
                       right_input=next((start+i for i,m in enumerate(moves) if m["mx"]>0.025),None),
                       right_motion=next((start+i for i,m in enumerate(moves) if m["nextX"]>m["x"]),None),
                       x_gap=round(abs(moves[-1]["nextX"]-hit["ex"]),4), shots=shots(rows,moves))


def paths(player, row):
    # Static room and build in these clips. Integrate the same movement model
    # as play.lua. No actors or future observations enter the motion step.
    return player.lua.execute("""
        local row=...
        local a,p=row.arena,row.s.p
        local move=dofile(TEST_ROOT.."/bench/movement.lua")
        local room={w=a.width,h=a.size/a.width,blocks={}}
        for i=0,a.size-1 do
            local tile=a.cells[i]
            if tile.blocked then room.blocks[#room.blocks+1]=Vector(tile.x,tile.y) end
        end
        return function(inputs)
            local body={Position=Vector(p.x,p.y),Velocity=Vector(p.vx,p.vy),
                        MoveSpeed=row.s.build.moveSpeed/8.7,Size=p.r}
            local result={}
            for i,c in ipairs(inputs) do
                move.step(body,c,room)
                result[i]={x=body.Position.X,y=body.Position.Y}
            end
            return result
        end
    """, player.inputs(row))


def margins(rows, hit, path):
    # Sample visible bodies including ones culled from the near-hazard list.
    # Keep predicted beam space and the final blast reserve separate from contact.
    body, pool, warning, nearest = inf, inf, inf, inf
    for i,row in enumerate(rows):
        p = row["s"]["p"]
        x,y = (path[i].x,path[i].y) if i else (p["x"],p["y"])
        u,v = path[i+1].x,path[i+1].y
        following = {a["id"]:a for a in rows[i+1]["actors"].values()} if i+1<len(rows) else {}
        for a in row["actors"].values():
            b = following.get(a["id"],a)
            bx,by = b["x"],b["y"]
            if a["id"]==hit["id"] and i==len(rows)-1:
                bx,by = hit["ex"],hit["ey"]
            gap = distance(0,0,x-a["x"],y-a["y"],u-x-bx+a["x"],v-y-by+a["y"])
            if a["id"]==hit["id"]:
                nearest = min(nearest,gap)
            if 10<=a["type"]<1000 and a["damage"]>0 and a["collision"] and not a["dead"]:
                body = min(body,gap-p["r"]-a["r"])
        for h in row["s"]["hazards"].values():
            if h["hazard"]=="pool":
                pool = min(pool,distance(h["x"],h["y"],x,y,u-x,v-y)-p["r"]-h["r"])
            if h["hazard"]=="beam" and h.get("sourceId"):
                # Both ends of each move must stay below this horizontal warning.
                assert h["dy"]==0 and h["x"]<=min(x,u)<=max(x,u)<=h["x"]+h["dx"]
                warning = min(warning,min(y,v)-h["y"]-p["r"]-h["r"])
    end = path[len(rows)]
    center = hypot(end.x-hit["ex"], end.y-hit["ey"])
    if int(hit["flags"])==0:
        body = min(body,center-hit["r"]-p["r"])
    else:
        assert int(hit["flags"])==4
        reserve, = (h for h in rows[-1]["s"]["hazards"].values()
                    if h["hazard"]=="landing" and h.get("sourceId")==hit["id"])
        warning = center-reserve["r"]-p["r"]
    return body,pool,warning,center,nearest


def exits(player, name, count):
    rows, hit = clip(name,count)
    moves = simulate(player,rows)
    roll = paths(player,rows[0])
    controls = [player.lua.table(mx=m["mx"],my=m["my"]) for m in moves]
    actual = roll(player.lua.table_from(controls))
    assert all(hypot(actual[i].x-m["nextX"],actual[i].y-m["nextY"])<1e-6 for i,m in enumerate(moves,1))
    directions = [player.lua.table(mx=cos(i*tau/16),my=sin(i*tau/16)) for i in range(16)]
    half = count//2
    def record(prefix, turn, values, options, sustained):
        body,pool,warning,center,nearest = values
        return dict(clip=name,ticks=count,prefix=prefix,turn=turn,body=round(body,4),
                    pool=round(pool,4) if pool!=inf else None,warning=round(warning,4),
                    center=round(center,4),nearest=round(nearest,4),options=options,
                    sustained=sustained,shots=shots(rows,moves) if turn=="ai" else None)
    yield record("ai","ai",margins(rows,hit,actual),None,None)
    for i,first in enumerate([controls[:half]]+[[d]*half for d in directions]):
        trials = [margins(rows,hit,roll(player.lua.table_from(first+[d]*half))) for d in directions]
        best = max(range(16), key=lambda j:min(trials[j][:3]))
        valid = [v for v in trials if min(v[:3])>0]
        # For a burst, also ask if the *whole* path kept the final reserve.
        sustained = sum(v[4]>v[3]-v[2] for v in valid) if int(hit["flags"])==4 else None
        yield record("ai" if not i else i-1,best,trials[best],len(valid),sustained)


def write(path, rows):
    rows = list(rows)
    with path.open("w",encoding="utf8",newline="") as f:
        writer = csv.DictWriter(f,fieldnames=rows[0],lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


if __name__=="__main__":
    out = Path(sys.argv[1]) if len(sys.argv)>1 else ROOT/".offline/results/windows-134"
    out.mkdir(parents=True,exist_ok=True)
    with TemporaryDirectory() as tmp:
        mod = Path(tmp)/"mod"
        print(snapshot(ROOT/"dist/IsaacSpeedrunAI-1.1.34.zip",mod))
        player = Player(API,mod)
        write(out/"windup.csv",windup(Path(tmp)))
        write(out/"timing.csv",timing(player))
        write(out/"exits.csv",(row for name in ("qxsl","l197") for n in (12,24,36)
                              for row in exits(player,name,n)))
