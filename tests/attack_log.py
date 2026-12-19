"""Turn short, confirmed loss windows into editable attack hypotheses."""
from collections import defaultdict
from hashlib import sha256
import math
from pathlib import Path
import sys

from attack_cases import validate

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from run_summary import summarize


class Skip(ValueError):
    """An observation is insufficient or unsupported. Keep it out of the denominator."""


def tail(points):
    """Never bridge a disappearance or fill more than two missing updates."""
    start = len(points)-1
    while start > 0 and points[start][0]-points[start-1][0] <= 3:
        start -= 1
    return points[start:]


def extend(path, end):
    # Use the last measured displacement for *position*, preserving even
    # misleading engine velocity values (e.g. KW07 3KY3, t22007..22009).
    if path[-1][0] == end-1 and len(path) >= 2:
        a, b = path[-2:]
        xy = [round(b[i]+(b[i]-a[i])/(b[0]-a[0]), 3) for i in (1, 2)]
        path.append([end, *xy, *b[3:]])


def actors_from_rows(rows, offset):
    near, targets, rays = defaultdict(list), defaultdict(list), defaultdict(list)
    for row in rows:
        t = row["tick"]-offset
        if row["near"] != "-" and int(row.get("nearId", 0)):
            label, *data = row["near"].split(",")
            kind, code = label.split(":")
            near[kind, code, int(row["nearId"])].append([t, *map(float, data)])
        if row["target"] != "-" and int(row.get("targetId", 0)):
            code, hp, *data = row["target"].split(",")
            if data[4] == "1":
                targets[code, int(row["targetId"])].append([t, *map(float, data[:4]), float(hp)])
        for line in row.get("rays", "").split("|"):
            if not line:
                continue
            key, x, y, dx, dy, radius, timeout, safe = line.split(",")
            # ID zero denotes the old controller's own prediction.
            if int(key) and int(safe) == 0:
                rays[int(key), float(radius)].append([t, *map(float, (x,y,dx,dy,timeout))])
    return near, targets, rays


def beam_tracks(rays, end, code):
    for (key, radius), points in rays.items():
        path = tail(points)
        if path[-1][0] < end-1:
            continue
        # The first observation can have endpoint (0,0). Retain this input
        # for the AI but don't grade it as a ray to the corner of the map.
        valid = [p for p in path if (p[1]+p[3], p[2]+p[4]) != (0,0)]
        if not valid or valid[-1] != path[-1]:
            continue
        a = dict(kind="beam", id=key, r=radius, variant=1, path=path, active=[valid[0][0], end])
        if code in ("39.1", "49.0") and all(p[4] == -20 for p in valid):
            a["axis"] = [valid[0][3], 0]
        yield a


def primary_tracks(code, flags, end, near, rays):
    typ, variant = map(int, code.split("."))
    if flags == "8":
        return "激光", list(beam_tracks(rays, end, code))
    if flags == "16" and typ == 1000 and variant in (22, 23):
        pools = [dict(kind="pool", id=key, r=20, variant=variant, path=[points[0]])
                 for (kind, label, key), points in near.items() if kind == "pool" and label == code]
        return "地面残留", pools
    if flags != "0" or not 9 <= typ < 1000:
        raise Skip("未建模的来源或伤害标记")
    kind = "shot" if typ == 9 else "body"
    candidates = []
    for (k, label, key), points in near.items():
        path = tail(points)
        if k == kind and label == code and path[-1][0] >= end-1 and len(path) >= 2:
            extend(path, end)
            candidates.append(dict(kind=kind, id=key, type=typ, variant=variant,
                                   r=6 if typ == 9 else 12, path=path))
    if len(candidates) != 1:
        raise Skip("末段同一实体的连续位置不足或不唯一")
    return ("弹体" if typ == 9 else "接触"), candidates


def clearance(actor, pos):
    _, x, y, u, v, *_ = actor["path"][-1]
    dx, dy = pos[0]-x, pos[1]-y
    if actor["kind"] == "beam":
        u, v = actor.get("axis", (u, v))
        k = min(1, max(0, (dx*u+dy*v)/max(1, u*u+v*v)))
        dx, dy = dx-k*u, dy-k*v
    return math.hypot(dx, dy)-actor["r"]-10


def extract(run, loss):
    code = loss.get("nearby_source")
    if not code:
        raise Skip("缺少同段唯一伤害请求")
    seg = run["segments"][loss["visit"]-1]
    damage = next(d for d in reversed(run["damage"]) if d["visit"] == seg["id"]
                  and 0 <= loss["tick"]-d["tick"] <= 2 and d["source"] == code)
    tick = damage["tick"]
    terrain = seg.get("terrain")
    if not terrain or terrain["origin"] != "40,120" or terrain["width"] not in (15,28):
        raise Skip("缺少支持的房间网格")
    width, cells = terrain["width"], terrain["cells"]
    if len(cells) not in (width*9, width*16) or "t" in cells:
        raise Skip("网格不完整或含未知周期机关")
    # Log symbols for fire and exits do not encode an active hit time.
    cells = cells.replace("e", ".").replace("f", ".")
    rows = []
    for r in reversed(seg["trace"]):
        if r["tick"] > tick:
            continue
        if (tick-r["tick"] > 15 or (r["inv"] and r["tick"] < tick)
                or rows and rows[-1]["tick"]-r["tick"] > 3):
            break
        rows.append(r)
    rows.reverse()
    if not rows or tick-rows[0]["tick"] < 4 or rows[-1]["tick"] < tick-1:
        raise Skip("受击前采样太短或存在中断")
    first = rows[0]
    offset = first["tick"]-1
    end = tick-offset
    near, targets, rays = actors_from_rows(rows, offset)
    title, actors = primary_tracks(code, loss["flags"], end, near, rays)
    pos = list(map(int, (damage.get("at") or loss["at"]).split(",")))
    if not actors:
        raise Skip("未记录可判定的实体")
    gap = min(clearance(a, pos) for a in actors)
    if gap >= 0:
        raise Skip("假设几何未覆盖记录的接触点")
    # Keep a continuously observed combat target as context. Do not add a
    # second copy of the same NPC as both target and nearest entity.
    for (label, key), entries in targets.items():
        points = tail(entries)
        if len(points) < 2 or points[-1][0] < end-1 or any(a["id"] == key for a in actors):
            continue
        typ, variant = map(int, label.split("."))
        path = [p[:5] for p in points]
        extend(path, end)
        actors.append(dict(kind="body", type=typ, variant=variant, id=key, r=12, path=path,
                           hp=points[0][-1], boss=seg["layout"].startswith("5.")))
    note = "固定截取的实体轨迹，未观测的敌人与道具组合省略。"
    if title == "激光":
        note += " 终点 (0,0) 仅作观测。"
        if any("axis" in a for a in actors):
            note += " 水平光束按去掉 20 单位画面偏移的轴线判定。"
    elif title == "地面残留":
        note += " 每处残留从首次看见起保留到段尾，半径假设为 20。"
    else:
        note += " 接触半径假设为 12，弹体为 6。缺末帧时按末段位移外推一帧。"
    observed = [[r["tick"]-offset, *r["pos"]] for r in rows if r["tick"] < tick]
    observed.append([end, *pos])
    s = dict(id=f"{run['seed'].replace(' ', '').lower()}-{tick}", name=f"{title} · {code}",
             origin=f"{run['seed']}  t{tick}  /  {seg['layout']}  /  {run['version'] or '?'}",
             note=note, start=first["tick"], ticks=end, group=title, observed=observed,
             roomFrame=int(seg["frame"])+first["tick"]-seg["start"],
             stage=int(seg["room"].split("/")[0]), room=int(seg["layout"].split(".")[0]),
             grid=[cells[i:i+width] for i in range(0, len(cells), width)],
             player=[*first["pos"], *map(float, first["vel"].split(","))],
             speed=float(seg["speed"]), delay=float(seg["delay"]), damage=float(seg["dmg"]),
             hearts=sum(loss["before"][:2])+2*loss["before"][2], fly=seg["fly"] == "1",
             build=seg["build"], cooldown=float(first.get("cooldown", 0)), actors=actors)
    validate(s)
    return s


def import_logs(paths):
    files = sorted({f.resolve() for p in paths for f in (p.glob("*.log") if p.is_dir() else [p])})
    if not files:
        raise ValueError("No .log files found")
    scenes, skipped, seen = {}, [], set()
    for file in files:
        data = file.read_bytes()
        digest = sha256(data).digest()
        if digest in seen:
            continue
        seen.add(digest)
        for run in summarize(data.decode("utf-8-sig", errors="replace").splitlines()):
            for loss in run["losses"]:
                try:
                    s = extract(run, loss)
                    if s["id"] in scenes:
                        raise Skip("重复种子与帧号")
                    scenes[s["id"]] = s
                except (KeyError, ValueError, IndexError, StopIteration) as exc:
                    skipped.append(dict(seed=run["seed"], version=run["version"], visit=loss["visit"],
                                        tick=loss["tick"], source=loss.get("nearby_source"),
                                        flags=loss.get("flags"),
                                        reason=str(exc) if isinstance(exc, Skip) else "字段缺失或格式不支持"))
    return list(scenes.values()), skipped
