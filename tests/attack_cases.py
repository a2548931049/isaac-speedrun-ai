"""Declarative, one-based attack tracks. Position and reported velocity are independent."""
from copy import deepcopy
import math
import re

DEFAULT_GRID = ["#" * 15] + ["#.............#"] * 7 + ["#" * 15]
TYPES = {"shot": 9, "beam": 7, "ring": 7, "sky": 1000, "pool": 1000,
         "bomb": 4, "spike": 0, "blast": 0}


def check_numbers(v, n):
    if len(v) != n or any(type(x) not in (int, float) or not math.isfinite(x) for x in v):
        raise ValueError(f"Expected {n} finite numbers, got {v}")


def validate(s):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", s["id"]):
        raise ValueError(f"Invalid attack ID: {s['id']}")
    n = s["ticks"]
    if type(n) is not int or not 2 <= n <= 300 or not 0 < s["speed"] <= 3:
        raise ValueError("Need 2..300 ticks and positive speed <= 3")
    check_numbers(s["player"], 4)
    grid = s.get("grid", DEFAULT_GRID)
    if (not grid or not 3 <= len(grid) <= 16 or not 3 <= len(grid[0]) <= 28
            or any(len(row) != len(grid[0]) or not re.fullmatch(r"[.#x~ps!+]+", row)
                   or row[0] != "#" or row[-1] != "#" for row in grid)
            or set(grid[0]+grid[-1]) != {"#"}):
        raise ValueError("Expected rectangular grid with a wall border")
    if s.get("drift", "x") not in ("x", "y"):
        raise ValueError("Expected x or y drift")
    if not s["actors"]:
        raise ValueError("Missing actors")
    ids = set()
    for i, a in enumerate(s["actors"], 1):
        key = a.get("id", 2000+i)
        if type(key) is not int or key in ids:
            raise ValueError("Actors must have distinct integer IDs")
        ids.add(key)
        k = a["kind"]
        if k == "body":
            if not 10 <= a["type"] < 1000:
                raise ValueError("Invalid NPC type")
            if not all(isinstance(a.get(key, False), bool) for key in ("passive", "invulnerable")):
                raise ValueError("Invalid body flags")
        elif k not in TYPES:
            raise ValueError(f"Unknown track kind {k}")
        if not 0 < a["r"] < 500 or not 0 < a.get("radius", a["r"]) < 500:
            raise ValueError("Invalid contact radius")
        if "flags" in a or "age" in a:
            if (k != "shot" or type(a.get("flags")) is not int or not 0 <= a["flags"] < 2**53
                    or type(a.get("age", 0)) is not int or a.get("age", 0) < 0):
                raise ValueError("Invalid projectile flags or starting age")
        if k == "ring" and not 0 < a["ring"] < 1500:
            raise ValueError("Invalid ring radius")
        if k == "sky" and not 10 <= a["source"] < 1000:
            raise ValueError("Missing hostile sky source")
        for field in ("target", "v1", "axis"):
            if field in a:
                check_numbers(a[field], 2)
        prev = 0
        for point in a["path"]:
            check_numbers(point, 6 if k == "beam" else 5)
            if type(point[0]) is not int or not prev < point[0] <= n:
                raise ValueError("Keyframes must increase within the scene")
            prev = point[0]
        if not prev or type(a.get("end", n)) is not int or not prev <= a.get("end", n) <= n:
            raise ValueError("Invalid track duration")
        last = 0
        for point in a.get("health", ()):
            check_numbers(point, 2)
            tick, hp = point
            if (k != "body" or type(tick) is not int or tick<=last or hp<=0
                    or not a["path"][0][0]<=tick<=a.get("end",n)):
                raise ValueError("Invalid health change")
            last = tick
        if "active" in a:
            lo, hi = a["active"]
            if type(lo) is not int or type(hi) is not int or not a["path"][0][0] <= lo <= hi <= a.get("end", n):
                raise ValueError("Contact window outside track")
    bodies = {a.get("id",2000+i) for i,a in enumerate(s["actors"],1) if a["kind"]=="body"}
    for i,a in enumerate(s["actors"],1):
        if "parent" in a and (a["kind"]!="body" or type(a["parent"]) is not int
                              or a["parent"] not in bodies or a["parent"]==a.get("id",2000+i)):
            raise ValueError("Invalid NPC parent")


def samples(path, end):
    """Linearly interpolate *observations*. Hold the last key through end."""
    for i, point in enumerate(path):
        next_point = path[i+1] if i+1 < len(path) else [end+1, *point[1:]]
        for t in range(point[0], next_point[0]):
            u = (t-point[0])/(next_point[0]-point[0])
            yield t, [x+(y-x)*u for x, y in zip(point[1:], next_point[1:])]


def compile_scene(source, mirror=False):
    validate(source)
    s = deepcopy(source)
    s.setdefault("grid", DEFAULT_GRID.copy())
    # The independent judge must also score any spikes visible in the grid.
    marked = {tuple(a["path"][0][1:3]) for a in s["actors"] if a["kind"] == "spike"}
    for j, row in enumerate(s["grid"]):
        for i, tile in enumerate(row):
            x, y = 40+40*i, 120+40*j
            if tile in "s!" and (x, y) not in marked:
                s["actors"].append(dict(kind="spike", r=22 if tile == "!" else 18, path=[[1,x,y,0,0]]))
    width = 40*(len(s["grid"][0])+1)
    if mirror:
        s["grid"] = [row[::-1] for row in s["grid"]]
        x, y, vx, vy = s["player"]
        s["player"] = [width-x, y, -vx, vy]
        if "observed" in s:
            s["observed"] = [[t, width-x, y] for t, x, y in s["observed"]]
    frames = [[] for _ in range(s["ticks"])]
    for i, a in enumerate(s["actors"], 1):
        kind = a["kind"]
        if kind != "body":
            a["type"] = TYPES[kind]
        if kind == "sky":
            a["variant"] = 19
        if mirror:
            if "v1" in a:
                x = a["v1"][0]
                if a["type"] == 60:
                    a["v1"][0] = (180-x) % 360
                elif a["type"] == 44 and a.get("variant") == 1:
                    # The Poky stores its home coordinate, not a direction.
                    a["v1"][0] = width-x
                else:
                    a["v1"][0] = -x
            if "target" in a:
                x = a["target"][0]
                a["target"][0] = -x if abs(x) <= 1 or a["type"] in (44, 99) else width-x
            if "turn" in a:
                a["turn"] *= -1
            if a.get("anim") in ("RightCharge", "LeftCharge"):
                a["anim"] = "LeftCharge" if a["anim"] == "RightCharge" else "RightCharge"
        path = a.pop("path")
        end = a.get("end", s["ticks"])
        lo, hi = a.get("active", (path[0][0], end))
        changes = dict(a.pop("health", ()))
        hp = a.get("hp")
        for t, values in samples(path, end):
            x, y, u, v = values[:4]
            active = (lo <= t <= hi and not (s.get("fly") and kind in ("pool", "spike"))
                      and not (kind == "body" and a.get("passive")))
            h = dict(i=i, age=t-path[0][0], x=x, y=y, u=u, v=v, active=active,
                     radius=a.get("radius", a["r"]))
            if changes:
                hp = changes.get(t, hp)
                h["hp"] = hp
            if kind == "beam":
                h["dx"], h["dy"] = a.get("axis", (u, v))
                h["timeout"] = round(values[4])
            elif kind == "ring":
                h["ring"] = a["ring"]
            if mirror:
                h.update(x=width-x, u=-u)
                if "dx" in h:
                    h["dx"] *= -1
                    if x+u == 0 and y+v == 0:
                        h["u"] = h["dx"] = -h["x"]
            frames[t-1].append(h)
    if not any(h["active"] for frame in frames for h in frame):
        raise ValueError(f"No active hazards in {source['id']}")
    s.update(frames=frames, mirror=mirror)
    return s


def variants(s):
    # 1 is always the unmodified case, independent of filtering or parallelism.
    speeds = dict.fromkeys([s["speed"], 0.8, 1.0, 1.3, 1.75])
    n = 0
    for mirror in (False, True):
        for speed in speeds:
            for drift in (0, -1.5, 1.5):
                n += 1
                vertical = s.get("drift") == "y"
                yield dict(id=s["id"], variant=n, mirror=mirror, speed=speed,
                           driftX=0 if vertical else drift*(-1 if mirror else 1),
                           driftY=drift if vertical else 0)


def sweep(s, offsets):
    """Shift only the scoring window. Current engine observations never change."""
    for offset in offsets:
        case = deepcopy(s)
        moved = 0
        for a in case["actors"]:
            if "active" in a:
                a["active"] = [t+offset for t in a["active"]]
                moved += 1
        if not moved:
            raise ValueError("--shift needs a scene with explicit active intervals")
        case["id"] += "-shift" + ("m" if offset < 0 else "p") + str(abs(offset))
        case["name"] = f"{s.get('name', s['id'])} · {offset:+d} 帧"
        case["note"] = f"仅把显式接触区间平移 {offset:+d} 帧，观测保持不变。原设定为 {s.get('note', '')}"
        validate(case)
        yield case
