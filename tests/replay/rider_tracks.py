"""Estimate tear intersections along six fixed routes in 5.4014.

Arena logs contain NPC positions, not the full sprite history. The "moving"
pass uses only observed horizontal speed. Other passes reconstruct several
possible windup timings. None of these runs establish an in-game clear.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from threading import local

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "tests")]
from benchmark import snapshot
from combat_replay import API, Player, open_log
from arena import parse_log
from training import fields


def tracks(path):
    with open_log(path) as stream:
        data = stream.read()
    batch, = parse_log(data)
    if batch["config"]["room"] != "5.4014" or batch["config"]["enemies"] != "63.0.1x1":
        raise ValueError("Expected the single-rider room")
    groups = {row["i"]: [] for row in batch["rounds"]}
    for line in data.splitlines():
        if "[Arena] track " not in line:
            continue
        row = fields(line.split("[Arena] track ")[1])
        if not row["data"]:
            continue
        obj = row["data"].split(",")
        seq = groups[int(row["i"])]
        if (int(row["t"]) != len(seq) or len(obj) != 10 or obj[0] != "63.0"
                or float(obj[6]) != 25 or int(obj[-1]) != 4):
            raise ValueError("Unexpected track gap, actor, size or collision")
        seq.append(dict(zip(("x", "y", "vx", "vy"), map(float, obj[2:6]))))
    for row in batch["rounds"]:
        if row["pos"] != "560,280" or row["spawns"] != "320,280":
            raise ValueError("Different initial conditions")
        yield row["run"], groups[row["i"]]


def window(points, windup):
    rows = [dict(point) for point in points]
    starts = []
    for i, p in enumerate(rows):
        if abs(p["vx"]) > 8:
            p["dash"] = True
            if i and abs(rows[i-1]["vx"]) <= 8:
                starts.append(i)
    for at in starts:
        start = at - windup
        if start < 0:
            raise ValueError("Incomplete windup")
        for i in range(start, at):
            if not rows[i].get("dash"):
                rows[i].update(windup=i-start+1, x0=rows[start]["x"], y0=rows[start]["y"])
    return rows, len(starts)


DRIVER = r"""
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local min,max,abs,sqrt=math.min,math.max,math.abs,math.sqrt
local function distance(x,y,dx,dy)
    local t=min(1,max(0,-(x*dx+y*dy)/max(1e-9,dx*dx+dy*dy)))
    return sqrt((x+t*dx)^2+(y+t*dy)^2)
end
return function(route)
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local boss=fakeEntity(EntityType.ENTITY_FAMINE,320,280)
    boss.GetSprite=function(self) return self end
    boss.GetAnimation=function(self) return self.anim end
    boss.GetFrame=function(self) return self.frame end
    boss.IsBoss=function() return true end
    boss.Size,boss.SubType,boss.HitPoints=25,1,240
    p.Position,p.FireDelay=Vector(560,280),-1
    r.clear,r.kind=false,RoomType.ROOM_BOSS
    for _,tile in ipairs({{2,1},{1,2},{13,2},{1,6},{13,6},{12,7}}) do
        r:put(tile[1],tile[2],GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    end
    move.refresh(r)
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{boss},false
    local tears={}
    local attempts,hits,dashHits,first,low,touched=0,0,0,0,1e6,0
    for i=1,#route-1 do
        local now=route[i]
        world.time,r.frame,boss.FrameCount=i,i+8,i-1
        boss.Position,boss.Velocity=Vector(now.x,now.y),Vector(now.vx,now.vy)
        boss.TargetPosition=Vector(now.x0 or 0,now.y0 or 0)
        boss.anim=now.windup and "AttackDashStart" or now.dash and "AttackDash" or "FullFloat"
        boss.frame=now.windup or 1
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        local sx,sy=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (sx~=0 or sy~=0) then
            local u,w=0.54*v.X+0.66*p.Velocity.X,0.54*v.Y+0.66*p.Velocity.Y
            if u*sx<0 then u=0 end
            if w*sy<0 then w=0 end
            tears[#tears+1]={x=x,y=y,dx=10*sx+u,dy=10*sy+w,ttl=25}
            attempts,p.FireDelay=attempts+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        -- Only the scorer sees the next sample. Never sweep across the
        -- entire room on the frame in which the rider wraps around.
        local nextPoint=route[i+1]
        local dx,dy=nextPoint.x-now.x,nextPoint.y-now.y
        if abs(dx)>100 then dx,dy=now.vx,now.vy end
        local gap=distance(x-now.x,y-now.y,p.Position.X-x-dx,p.Position.Y-y-dy)-p.Size-boss.Size
        low=min(low,gap)
        if gap<0 then
            if first==0 then first=i end
            touched=touched+1
        end
        for j=#tears,1,-1 do
            local z=tears[j]
            local hit=distance(z.x-now.x,z.y-now.y,z.dx-dx,z.dy-dy)<boss.Size+5
            z.x,z.y,z.ttl=z.x+z.dx,z.y+z.dy,z.ttl-1
            if hit and now.x>=40 and now.x<=600 then
                hits=hits+1
                if now.dash then dashHits=dashHits+1 end
                table.remove(tears,j)
            elseif z.ttl==0 or not move.free(r,z.x,z.y,2) then table.remove(tears,j) end
        end
    end
    return {ticks=#route-1,shots=attempts,hits=hits,dash_hits=dashHits,
        first=first,contact_ticks=touched,gap=low}
end
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("versions", type=Path, nargs="+")
    parser.add_argument("--runs", type=Path, default=ROOT / ".offline/eval152/runs")
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    inputs = []
    for v in ("49", "52"):
        source = f"a{v}_4014"
        for i, (seed, track) in enumerate(tracks(args.runs / source / "game.log.gz"), 1):
            for lead in (0, 22, 24, 26):
                rows, n = window(track, lead)
                inputs.append((source, i, seed, lead, rows, n))
    worker = local()
    with TemporaryDirectory(prefix="rider-recordings-") as temp:
        mods = []
        for i, path in enumerate(args.versions):
            folder = Path(temp) / str(i)
            mods.append((folder, snapshot(path, folder)))

        def test(item):
            source, i, seed, lead, rows, n = item
            if not hasattr(worker, "engines"):
                worker.engines = []
                for mod, policy in mods:
                    lua = Player(API, mod).lua
                    worker.engines.append((policy, lua, lua.execute(DRIVER)))
            out = []
            for policy, lua, measure in worker.engines:
                score = dict(measure(lua.table_from(rows, recursive=True)))
                out.append(dict(batch=source, trial=i, seed=seed, assumed_windup=lead,
                                launches=n, policy=policy[:10], ticks=score["ticks"],
                                shots=score["shots"], hits=score["hits"], dash_hits=score["dash_hits"],
                                min_gap=round(score["gap"], 4), first=score["first"],
                                contact_ticks=score["contact_ticks"]))
            return out

        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            measured = [row for group in pool.map(test, inputs) for row in group]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8", newline="") as stream:
        output = csv.DictWriter(stream, fieldnames=list(measured[0]), lineterminator="\n")
        output.writeheader()
        output.writerows(measured)
    for _, policy in mods:
        for lead in (0, 22, 24, 26):
            batch = [r for r in measured if r["assumed_windup"] == lead and r["policy"] == policy[:10]]
            print(policy[:10], lead, {key: sum(r[key] for r in batch) for key in
                  ("ticks", "shots", "hits", "dash_hits", "contact_ticks")})


if __name__ == "__main__":
    main()
