"""Prepare a local, self-contained view of a verified run's recorded positions."""
import json
from pathlib import Path
import re


def marker(value, pos):
    parts = value.split(",")
    if len(parts) <= pos + 1:
        return None
    return [parts[0], int(float(parts[pos])), int(float(parts[pos+1]))]


def render(data, result, run):
    if not result.get("verified"):
        raise ValueError("A verified no-hit run is required")
    names = dict(re.findall(r"Adding collectible (\d+) \((.*?)\) to player 0", data))
    visits = []
    for s in run["segments"]:
        # Keep display data only. In particular, no local paths, pointers,
        # console history or unrelated log messages enter the HTML.
        frames = [[t["tick"], *t["pos"], t["action"], marker(t["target"], 2),
                   marker(t["near"], 1), t["count"], t["clear"]] for t in s["trace"]]
        items = [names.get(str(x["id"]), str(x["id"])) for x in run["acquired"] if x["visit"] == s["id"]]
        visits.append(dict(floor=int(s["room"].split("/")[0]), layout=s["layout"], start=s["start"],
                           end=s["end"], combat=s["combat"], damage=s["dmg"], speed=s["speed"], delay=s["delay"],
                           terrain=s.get("terrain"), items=items, frames=frames))
    clock = re.search(r"\[Training\] total frames=\d+ ms=(\d+)", data)
    cutscene = re.search(r"playing cutscene \d+ \(([^)]+)\)", data)
    end = {"Cathedral": "教堂", "Sheol": "阴间"}.get(cutscene[1] if cutscene else "", "第十层")
    payload = dict(**result, ending=end, wall_ms=int(clock[1]) if clock else None, rooms=visits)
    value = json.dumps(payload, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    return Path(__file__).with_name("no_hit.html").read_text(encoding="utf-8").replace(
        "__AUDITED_RUN__", value.replace("<", "\\u003c"))
