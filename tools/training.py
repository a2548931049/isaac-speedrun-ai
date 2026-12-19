"""Stage isolated test copies and compare Isaac Training logs. Never starts the game."""
import argparse
from collections import defaultdict
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
from statistics import median

ROOT = Path(__file__).resolve().parents[1]
LAB = ROOT / "tests" / "training"
SWEEPS = ("chase", "barrage")
EDGE_CASES = ("wall", "along", "rock", "slide", "pit", "corner", "turn", "coast", "fast", "flight")
DEFAULT = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 15, 18, 20, 24, 30]
ERROR = re.compile(r"Lua (?:error|Exception)|Error in callback|Disabled after error|Recording stopped|"
                   r"\[Training\] error|\[Speedrun AI\] OFF\s*$", re.M)


def stage(folder, mode, rates):
    """Make a new staging directory. Never overwrite an installation or an old run."""
    if not rates or any(not 1 <= n <= 60 for n in rates):
        raise ValueError("Each rate must be between 1 and 60")
    if mode not in SWEEPS and len(rates) != 1:
        raise ValueError("Use exactly one rate per parity or natural run")
    ai_source = ROOT / "isaac_speedrun_ai"
    if (folder.resolve() == ai_source or ai_source in folder.resolve().parents
            or (ROOT / "IsaacTraining") in folder.resolve().parents):
        raise ValueError("Stage outside the two mod folders")
    folder.mkdir(parents=True, exist_ok=False)
    training = folder / "IsaacTraining"
    training.mkdir()
    for name in ("metadata.xml", "main.lua", "training_config.lua"):
        shutil.copyfile(ROOT / "IsaacTraining" / name, training / name)
    cfg = training / "training_config.lua"
    settings = cfg.read_text(encoding="utf-8").replace("startEnabled = false", "startEnabled = true")
    settings = re.sub(r"speed = \d+", f"speed = {rates[0]}", settings)
    cfg.write_text(settings, encoding="utf-8")
    if mode not in ("keys","edges"):
        ai = folder / "isaac_speedrun_ai"
        shutil.copytree(ai_source, ai)
        config = ai / "speedrun_ai/config.lua"
        source = config.read_bytes()
        for flag in (b"startEnabled", b"logDecisions"):
            if flag + b" = false" not in source:
                raise ValueError("Unexpected AI configuration")
            source = source.replace(flag + b" = false", flag + b" = true")
        config.write_bytes(source)
    if mode != "run":
        if mode=="edges":
            fixture, args = "edges", ""
        elif mode in SWEEPS:
            fixture = "sweep"
            args = "{" + ",".join(map(str, rates)) + "}," + str(mode == "barrage").lower()
        else:
            fixture, args = "parity", {"keys":"true", "ai":"false", "dodge":"false,true"}[mode]
        shutil.copyfile(LAB / (fixture + ".lua"), training / "trial.lua")
        with (training / "main.lua").open("a", encoding="utf-8") as f:
            f.write(f'\ninclude("trial")(clock{"," + args if args else ""})\n')
    print(f"Test copies only: {folder}")


def fields(row):
    return dict(v.split("=", 1) for v in row.split())


def natural(data, *, confirmed_timeout=False):
    """A timeout is only accepted after run_audit verified the stalled trace."""
    starts = re.findall(r"\[Training\] begin speed=(\d+) continued=(\w+)", data)
    totals = re.findall(r"\[Training\] total (.+)", data)
    rates = re.findall(r"\[Training\] rate=(\d+) tick=(\d+)", data)
    ends = re.findall(r"\[Speedrun AI\] (Win|Game over) at tick (\d+)", data)
    seeds = re.findall(r"\[Speedrun AI\] Seed ([A-Z0-9 ]+) continued=false", data)
    if confirmed_timeout:
        if ends or data.count("[Speedrun AI] Exit")!=1:
            raise ValueError("Expected one confirmed timeout without a game result")
        ends=[("timeout",None)]
    if (len(starts)!=1 or starts[0][1]!="false" or len(totals)!=1 or len(ends)!=1
            or rates != [(starts[0][0], "0")] or len(seeds)!=1 or "[Speedrun AI] Visit t1 " not in data):
        raise ValueError("Expected one complete automatic run at a constant setting")
    stats = fields(totals[0])
    frames,ms,extra,grid = (int(stats[k]) for k in ("frames","ms","extra","grid"))
    if ms <= 0 or not 0 <= extra < frames or grid < 0:
        raise ValueError("Invalid run totals")
    return dict(mode="run",rate=int(starts[0][0]),seed=seeds[0],outcome=ends[0][0],
                game_timer=None if confirmed_timeout else int(ends[0][1]),frames=frames,ms=ms,extra=extra,grid=grid,
                actual=round(1000*frames/(30*ms),3),
                fingerprint=sha256((seeds[0]+totals[0]).encode()).hexdigest()[:16])


def read_log(path):
    data = path.read_text(encoding="utf-8-sig", errors="replace")
    if ERROR.search(data):
        raise ValueError(f"{path.name}: game or mod error, or AI switched off")
    events = re.findall(r"\[ITEST\] (.+)", data)
    if not events and "[Training] begin" in data:
        return natural(data)
    if not events or not events[0].startswith("start ") or events[-1] != "done complete":
        raise ValueError(f"{path.name}: missing trial or incomplete log")
    if sum(e.startswith("start ") for e in events) != 1:
        raise ValueError("Use one trial per file")
    start = events[0].split(" ", 1)[1]
    if start in SWEEPS:
        blocks = []
        last = 60
        for row in events[1:-1]:
            block = fields(row.removeprefix("block "))
            if block.pop("mode") != start:
                raise ValueError("Mixed trial types")
            b = {k: int(v) for k, v in block.items()}
            n = b["ticks"]
            if (not 1 <= b["rate"] <= 60 or b["first"] != last or b["last"]-last != n
                    or b["id"] != len(blocks)+1 or b["ms"] <= 0 or n != 60*b["rate"]
                    or b["gap"] or b["half"] != n or b["effect"] != n or b["player"] != 2*n
                    or b["tears"] == 0 or (start == "barrage" and b["shots"] < 24*b["rate"])):
                raise ValueError(f"{path.name}: invalid sample {b['id']}")
            last = b["last"]
            blocks.append(b)
        if not blocks:
            raise ValueError("Empty sweep")
        trial = dict(mode=start, blocks=blocks)
    elif start.startswith("mode=edges "):
        rate = int(fields(start)["rate"])
        n = 48*len(EDGE_CASES)
        if (len(events)!=n+3 or not events[-2].startswith("window ") or not 1<=rate<=60
                or any(not e.startswith("state ") for e in events[1:-2])):
            raise ValueError("Incomplete edge trial")
        states = [fields(e[6:]) for e in events[1:-2]]
        for t, row in enumerate(states,1):
            if (row["case"]!=EDGE_CASES[(t-1)//48] or int(row["t"])!=t or int(row["n"])!=2*t
                    or int(row["h"])!=t or int(row["e"])!=t
                    or row["hold"]!="0" or row["control"]!="1"
                    or int(row["fly"])!=int(row["case"]=="flight")):
                raise ValueError(f"Invalid edge state at {t}")
        window = fields(events[-2][7:])
        ms, extra = int(window["ms"]), int(window["extra"])
        if int(window["ticks"])!=n or ms<=0 or not 0<=extra<n or (rate==1 and extra):
            raise ValueError("Invalid edge timing")
        trial = dict(mode="edges", rate=rate, states=states, ms=ms, extra=extra, actual=round(n*1000/(30*ms),3))
    else:
        info = fields(start)
        states = [fields(e[6:]) for e in events if e.startswith("state ")]
        last = 150
        if info["mode"] not in ("keys", "ai", "dodge") or len(states) != last:
            raise ValueError(f"{path.name}: expected a 150-frame trial")
        for t, state in enumerate(states, 1):
            if int(state["t"]) != t:
                raise ValueError(f"{path.name}: discontinuity at {t}")
        trial = dict(mode=info["mode"], rate=int(info["rate"]), states=states,
                     events=[e for e in events if e.startswith(("hurt ", "tear "))])
    if trial["mode"] not in ("keys","edges"):
        samples = [tuple(map(int, x)) for x in re.findall(
            r"\[Speedrun AI\] Trace t(\d+) active=(\d+) uncleared=\d+ combat=(\d+)", data)]
        points = [row for row in samples if row[0] <= last]
        if (not points or points[0][0] != 1 or last-points[-1][0] > 2 or
                any(t != active or combat == 0 for t, active, combat in points) or
                any(b[0]-a[0] > 3 for a,b in zip(points,points[1:]))):
            raise ValueError(f"{path.name}: no continuous AI recording")
    trial["fingerprint"] = sha256("\n".join(events).encode()).hexdigest()[:16]
    return trial


def summarize_sweep(trials):
    groups = defaultdict(list)
    for trial in trials:
        for b in trial["blocks"]:
            groups[b["rate"]].append(b["ms"])
    result = []
    for rate, times in sorted(groups.items()):
        x = [2000*rate/ms for ms in times]
        # Require all windows to be within 10 percent, including slow outliers.
        good = len(x) >= 3 and all(0.9 <= v/rate <= 1.1 for v in x)
        result.append(dict(rate=rate, windows_ms=times, minimum=round(min(x),3),
                           median=round(median(x),3), maximum=round(max(x),3), stable=good))
    return result


def compare(ref, trial):
    if trial.get("mode")=="edges":
        differences={}
        for a,b in zip(ref["states"],trial["states"]):
            for key in ("p","v","cd","hp","size","fly","grid"):
                if a[key]!=b[key]:
                    item=differences.setdefault(key,dict(first=int(b["t"]),case=b["case"],count=0))
                    item["count"]+=1
        return {**{k:v for k,v in trial.items() if k!="states"}, "differences":differences}
    def track(state, kind):
        entities = state["entities"].split("|")
        return [s for s in entities if s and s.split(".")[0] == kind]
    def diff(key, get):
        ticks = [i for i,(a,b) in enumerate(zip(ref["states"],trial["states"]),1) if get(a)!=get(b)]
        if ticks:
            differences[key] = dict(count=len(ticks), first=ticks[0])
    differences = {}
    for k in ref["states"][0]:
        if k != "entities":
            diff(k, lambda s: s[k])
    for k,code in (("tear","2"),("pickup","5"),("projectile","9"),("gaper","10"),("head","11"),("horf","12"),("host","27")):
        diff(k, lambda s: track(s,code))
    diff("projectile_xy",lambda s:[e.rsplit("/",1)[0] for e in track(s,"9")])
    diff("all_entities",lambda s:s["entities"])
    return dict(rate=trial["rate"], fingerprint=trial["fingerprint"], differences=differences,
                tear_ticks=[int(fields(e[5:])["t"]) for e in trial["events"] if e.startswith("tear ")],
                damage=[e[5:] for e in trial["events"] if e.startswith("hurt ")],
                same_events=ref["events"] == trial["events"])


def report(paths):
    modes = defaultdict(list)
    fingerprints = set()
    for path in paths:
        trial = read_log(path)
        if trial["fingerprint"] in fingerprints:
            raise ValueError("Duplicate trial content")
        fingerprints.add(trial["fingerprint"])
        modes[trial["mode"]].append(trial)
    result = {}
    for mode,trials in modes.items():
        if mode == "run":
            result[mode] = trials
        elif mode in SWEEPS:
            totals = {k:sum(b[k] for t in trials for b in t["blocks"])
                      for k in ("ticks","ms","player","half","effect","tears","shots","damage","gap")}
            result[mode] = dict(fingerprints=[t["fingerprint"] for t in trials], totals=totals,
                                rates=summarize_sweep(trials))
        else:
            ref = next((r for r in trials if r["rate"]==1),None)
            if ref is None:
                raise ValueError(f"Include a 1x {mode} log")
            result[mode] = [compare(ref,t) for t in trials]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="cmd",required=True)
    make = commands.add_parser("stage")
    make.add_argument("mode",choices=["keys","edges","ai","dodge","run",*SWEEPS])
    make.add_argument("folder",type=Path)
    make.add_argument("--rates",nargs="+",type=int)
    review = commands.add_parser("report")
    review.add_argument("logs",type=Path,nargs="+")
    args = parser.parse_args()
    try:
        if args.cmd == "stage":
            stage(args.folder,args.mode,args.rates or (DEFAULT if args.mode in SWEEPS else [1]))
        else:
            print(json.dumps(report(args.logs),indent=2))
    except (OSError,ValueError,KeyError) as e:
        parser.error(str(e))


if __name__ == "__main__":
    main()
