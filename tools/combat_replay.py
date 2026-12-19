"""Stage an observation-only test copy, or check recorded Motion decisions offline."""
import argparse
from collections import Counter
import gzip
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
BASE = ROOT / "dist/IsaacSpeedrunAI-1.1.27.zip"
API = ROOT / ".offline/api"
SENSOR = Path(__file__).with_name("replay_capture.lua")
if str(TESTS) not in sys.path:
    sys.path.insert(0, str(TESTS))


def lua_hash(files):
    digest = sha256()
    for name, data in sorted(files.items()):
        if name.endswith(".lua"):
            digest.update(name.encode() + b"\0" + sha256(data).digest())
    return digest.hexdigest()


def stage(source, directory):
    """Write an isolated copy only. Never launch the game or edit its installation."""
    if directory.exists():
        raise ValueError(f"Output directory already exists: {directory}")
    files = {}
    with ZipFile(source) as z:
        for member in z.namelist():
            if not re.fullmatch(r"isaac_speedrun_ai/(?:main\.lua|metadata\.xml|speedrun_ai/[a-z0-9_]+\.lua)", member):
                raise ValueError(f"Unexpected package entry: {member}")
            name = member.split("/", 1)[1]
            if name in files:
                raise ValueError(f"Duplicate input {name}")
            files[name] = z.read(member)
    policy = lua_hash(files)
    original = dict(files)

    def replace(name, old, new):
        if files[name].count(old) != 1:
            raise ValueError(f"Cannot identify recording hook in {name}")
        files[name] = files[name].replace(old, new)

    replace("metadata.xml", b"<directory>isaac_speedrun_ai</directory>",
            b"<directory>IsaacNaturalTest</directory>")
    for key in (b"startEnabled", b"logDecisions"):
        replace("speedrun_ai/config.lua", key + b" = false", key + b" = true")
    # Only two hook sites. No edits to the controller functions or their outputs.
    replace("speedrun_ai/pilot.lua", b"return Pilot",
            b'Pilot.capture=include("replay_capture").attach(Motion,"' + policy.encode() + b'")\nreturn Pilot')
    hook = b'record("damage",game,e,amount,flags,source,state.pilot)'
    replace("main.lua", hook, hook + b"\n            Pilot.capture(game:GetFrameCount(),e,source,flags,state.pilot)")
    files["replay_capture.lua"] = SENSOR.read_bytes()
    if b"IsaacTraining" in files["main.lua"] or b"test_clock" in files["main.lua"]:
        raise ValueError("Recording requires a normal-speed AI package")
    directory.mkdir(parents=True)
    for key, data in files.items():
        dst = directory / key
        dst.parent.mkdir(parents=True, exist_ok=True)
        with dst.open("xb") as fh:
            fh.write(data)
    return dict(policy=policy, package=sha256(source.read_bytes()).hexdigest(),
                capture=sha256(files["replay_capture.lua"]).hexdigest(),
                different=sorted(k for k, v in files.items() if original.get(k) != v),
                files={k: sha256(v).hexdigest() for k, v in files.items()})


def graph(payload):
    """Decode data without evaluating code from a log or losing array holes."""
    groups = json.loads(payload)
    if not isinstance(groups, list) or not groups or len(groups) > 300000:
        raise ValueError("Invalid capture graph")
    nodes = [{} for _ in groups]
    for node, fields in zip(nodes, groups):
        if not isinstance(fields, list) or len(fields) % 2:
            raise ValueError("Invalid capture fields")
        for key, value in zip(fields[::2], fields[1::2]):
            if type(key) not in (str, int) or key in node:
                raise ValueError("Invalid or duplicate table key")
            if isinstance(value, list):
                if value == ["+"]:
                    value = math.inf
                elif value == ["-"]:
                    value = -math.inf
                elif len(value) == 1 and type(value[0]) is int and 1 <= value[0] <= len(nodes):
                    value = nodes[value[0]-1]
                else:
                    raise ValueError("Invalid capture reference")
            elif type(value) not in (str, int, bool, float) or (type(value) is float and not math.isfinite(value)):
                raise ValueError("Invalid capture value")
            node[key] = value
    return nodes[0]


def open_log(path):
    opener = gzip.open if path.suffix == ".gz" else open
    return opener(path, "rt", encoding="utf-8-sig", errors="replace")


def encode(data):
    """Serialize a portable test fragment. Drop recording-only pointer labels."""
    nodes, ids = [], {}

    def ref(value):
        if isinstance(value, dict):
            identity=id(value)
            if identity not in ids:
                ids[identity]=len(nodes)+1
                fields=[]
                nodes.append(fields)
                for key, item in value.items():
                    if key not in ("probeKey","aimKey","focusKey"):
                        fields.extend([key,ref(item)])
            return [ids[identity]]
        if isinstance(value,float) and math.isinf(value):
            return ["+" if value>0 else "-"]
        return value

    ref(data)
    return json.dumps(nodes,ensure_ascii=True,allow_nan=False,separators=(",",":"))


def extract(path, output, events, tail=60):
    """Copy selected contiguous windows, never a synthetic full-run log."""
    if __package__:
        from .replay_eval import cases
    else:
        from replay_eval import cases
    if not 2<=tail<=60 or not events or len(set(events))!=len(events):
        raise ValueError("Need distinct events and 2..60 frames")
    if output.exists() or not output.name.endswith(".ir2.gz"):
        raise ValueError("Use a new .ir2.gz path")
    parts=[]
    count=0
    for seed,event in cases(path):
        if event["event"] not in events:
            continue
        if not parts:
            parts.append(f"[IR2_CLIP] {seed}")
        count+=1
        event["original"]=event.get("original",event["event"])
        event["event"]=count
        n=len(event["rows"])
        event["rows"]={i+1:event["rows"][k] for i,k in enumerate(range(max(1,n-tail+1),n+1))}
        if "ray" in event["hit"]:
            event["hit"]["ray"] = dict(enumerate(event["hit"]["ray"],1))
        payload=encode(event)
        parts.append(f'[IR2] BEGIN {count} {event["hit"]["time"]} {len(event["rows"])} '
                     f'{len(payload)} {(len(payload)+719)//720}')
        for i in range(0,len(payload),720):
            parts.append(f"[IR2] DATA {count} {i//720+1} "+payload[i:i+720])
        parts.append(f"[IR2] END {count}")
    if count != len(events):
        raise ValueError("Requested capture not found")
    if sum(1 for _ in packets(parts))!=count:
        raise ValueError("Could not verify the extracted fragment")
    output.parent.mkdir(parents=True,exist_ok=True)
    with output.open("xb") as stream:
        stream.write(gzip.compress(("\n".join(parts)+"\n").encode("ascii"),mtime=0))
    return count


def packets(lines, stalls=False):
    """One complete, contiguous event at a time. Detect missing or mixed chunks."""
    current = None
    seq = 0
    prefix = "[IR2S] " if stalls else "[IR2] "
    trigger = "stall" if stalls else "hit"
    for line in lines:
        if stalls and "[IR2] ERROR" in line:
            raise ValueError("Capture failed before the stall was recorded")
        _, tag, body = line.partition(prefix)
        if not tag:
            continue
        body = body.rstrip("\r\n")
        if body.startswith("ERROR"):
            raise ValueError("Capture failed: " + body[5:180])
        if body.startswith("BEGIN "):
            if current is not None:
                raise ValueError("Missing event end")
            event, tick, size, length, count = map(int, body.split()[1:])
            if event != seq+1 or not 0 <= size <= 60 or not 1 <= length <= 64*1024*1024 or count != (length+719)//720:
                raise ValueError("Invalid capture header or event order")
            current = []
        elif body.startswith("DATA ") and current is not None:
            _, e, i, part = body.split(" ", 3)
            if int(e) != event or int(i) != len(current)+1 or int(i) > count:
                raise ValueError("Missing or misordered capture chunk")
            current.append(part)
        elif body.startswith("END ") and current is not None:
            text = "".join(current)
            if int(body[4:]) != event or len(current) != count or len(text.encode()) != length:
                raise ValueError("Truncated capture")
            obj = graph(text)
            rows = obj["rows"]
            if (obj["version"] != 2 or obj["event"] != event or obj[trigger]["time"] != tick or
                    sorted(rows) != list(range(1, size+1)) or not re.fullmatch(r"[0-9a-f]{64}", obj["policy"])):
                raise ValueError("Event metadata mismatch")
            if rows:
                last = rows[size]["s"]["time"]
                if tick-last not in (0, 1) or any(rows[i]["s"]["time"] != last-size+i for i in rows):
                    raise ValueError("Non-contiguous decision window")
            if not stalls and "ray" in obj["hit"]:
                ray=obj["hit"]["ray"]
                if not isinstance(ray,dict) or sorted(ray)!=[1,2,3,4,5]:
                    raise ValueError("Malformed ray")
                obj["hit"]["ray"]=[ray[i] for i in range(1,6)]
            seq = event
            current = None
            yield obj
        else:
            raise ValueError("Unexpected capture line")
    if current is not None:
        raise ValueError("Truncated capture at end of log")


class Player:
    """Replay each observed decision with its own pre-decision memory."""
    def __init__(self, api, mod):
        from runtime import runtime
        self.lua = runtime(api, mod)
        self.lua.execute((TESTS / "00_environment.lua").read_bytes())
        self.lua.globals().REPLAY_FORECAST = (mod / "speedrun_ai/forecast.lua").is_file()
        self.run = self.lua.execute((TESTS / "replay/play.lua").read_bytes())

    def inputs(self, row):
        # Lupa's generic recursive conversion can leave an empty table for
        # the second reference. A target must also be the same hazard.
        seen = {}

        def convert(value):
            key = id(value)
            if key not in seen:
                obj = seen[key] = self.lua.table_from({k: v for k, v in value.items() if not isinstance(v, dict)})
                for k, v in value.items():
                    if isinstance(v, dict):
                        obj[k] = convert(v)
            return seen[key]

        return convert({k: v for k, v in row.items() if k != "expected"})

    def decide(self, row, state=None):
        return dict(self.run(self.inputs(row), state))


def compare(player, event, carry=False):
    result = []
    state = player.lua.table() if carry else None
    for i in range(1, len(event["rows"])+1):
        row = event["rows"][i]
        s, exp = row["s"], row["expected"]
        cmd = player.decide(row, state)
        movement = math.hypot(*(cmd[k]-exp[k] for k in ("mx","my")))
        shot = math.hypot(*(cmd.get(k,0)-exp.get(k,0) for k in ("sx","sy")))
        different = [k for k in ("action", "focus", "aim") if cmd.get(k) != exp.get(k)]
        if movement > 1e-6:
            different.append("move")
        if shot > 1e-6:
            different.append("fire")
        result.append(dict(tick=s["time"], mode=row["mode"], foes=len(s["foes"]), hazards=len(s["hazards"]),
                           dry=row["mem"].get("dry",0), movement=movement, shot=shot, differences=different,
                           expected=exp, computed=cmd))
    return result


def verify(logs, source, api, detail=False, candidate=False, carry=False, stalls=False):
    from benchmark import snapshot
    with TemporaryDirectory(prefix="isaac-ir2-") as folder:
        mod = Path(folder) / "ai"
        policy = snapshot(source, mod)
        player = Player(api, mod)
        records = []
        for path in logs:
            with open_log(path) as fh:
                events = 0
                for event in packets(fh,stalls=stalls):
                    events += 1
                    if not candidate and event["policy"] != policy:
                        raise ValueError(f"{path.name}: use the recorded policy for verification")
                    rows = compare(player, event, carry=carry)
                    diffs = [r for r in rows if r["differences"]]
                    record = dict(file=path.name, event=event.get("original",event["event"]),
                                  recorded=event["policy"], frames=len(rows), different=len(diffs),
                                  first=diffs[0] if diffs else None, modes=dict(Counter(r["mode"] for r in rows)))
                    trigger = "stall" if stalls else "hit"
                    record[trigger] = event[trigger]
                    if detail:
                        record["decisions"] = rows
                    records.append(record)
                if not events:
                    raise ValueError(f"No IR2{'S' if stalls else ''} capture in {path}")
    return dict(policy=policy, carry=carry, events=len(records), empty=sum(not r["frames"] for r in records),
                frames=sum(r["frames"] for r in records), different=sum(r["different"] for r in records),
                records=records)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    cmd = p.add_subparsers(dest="mode", required=True)
    setup = cmd.add_parser("stage", help="Create a fresh test-only recording copy")
    setup.add_argument("directory", type=Path)
    setup.add_argument("--ai", type=Path, default=BASE)
    clip = cmd.add_parser("extract", help="Export selected windows without unrelated game log lines")
    clip.add_argument("log", type=Path)
    clip.add_argument("output", type=Path)
    clip.add_argument("--events", nargs="+", type=int, required=True)
    clip.add_argument("--tail", type=int, default=60, help="At most this many decisions from each window")
    for mode in ("verify", "compare"):
        v = cmd.add_parser(mode, help="Check the recorded policy" if mode=="verify" else "Observe candidate differences")
        v.add_argument("logs", nargs="+", type=Path)
        v.add_argument("--ai", type=Path, default=BASE if mode=="verify" else ROOT/"isaac_speedrun_ai")
        v.add_argument("--game", type=Path, default=API)
        v.add_argument("--carry", action="store_true", help="Carry controller memory forward from the first frame")
        v.add_argument("--stalls", action="store_true", help="Use IR2S no-progress windows instead of damage events")
        v.add_argument("--json", type=Path)
    args = p.parse_args(argv)
    if args.mode == "stage":
        print(json.dumps(stage(args.ai, args.directory), indent=2))
        return 0
    if args.mode == "extract":
        print(f"{extract(args.log,args.output,args.events,args.tail)} windows: {args.output}")
        return 0
    out = verify(args.logs, args.ai, args.game, args.json is not None, args.mode=="compare", args.carry,args.stalls)
    print(f'{out["policy"][:10]} | {out["events"]} events, {out["empty"]} empty, '
          f'{out["frames"]} frames, {out["different"]} different')
    for row in out["records"]:
        if row["first"]:
            print(row["file"], row["event"], row["first"]["tick"], row["first"]["differences"])
    if args.json:
        if args.json.resolve() in {path.resolve() for path in [*args.logs,args.ai]} or args.json.suffix.lower()!=".json":
            p.error("Use a separate .json file")
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(out, ensure_ascii=False, allow_nan=False, indent=2), encoding="utf8")
    return int(args.mode=="verify" and (out["different"] or out["empty"]) > 0)


if __name__=="__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, RuntimeError, BadZipFile, TypeError) as exc:
        sys.exit(f"Replay error: {exc}")
