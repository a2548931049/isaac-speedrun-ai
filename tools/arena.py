"""Build an isolated Isaac Arena kit, or audit a completed game log."""
import argparse
import csv
from hashlib import sha256
from datetime import datetime
import json
from math import ceil
from pathlib import Path
import re
from statistics import median
import sys
import webbrowser
from xml.etree import ElementTree
from zipfile import BadZipFile, ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
ARENA = ROOT / "IsaacArena"
AI = ROOT / "isaac_speedrun_ai/speedrun_ai"
CLOCK = ROOT / "IsaacTraining"


def group(value):
    match = re.fullmatch(r"(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:[xX*](\d+))?",value)
    if not match:
        raise ValueError("Expected TYPE.VARIANT.SUBTYPExCOUNT, e.g. 10.0.0x3")
    t,v,s,n = match.groups()
    row = (int(t),int(v or 0),int(s or 0),int(n or 1))
    if not (10<=row[0]<=999 and row[1]<=65535 and row[2]<=65535 and 1<=row[3]<=64):
        raise ValueError("Invalid enemy type, variant, subtype or count")
    return row


def coordinate(value):
    if not re.fullmatch(r"[0-9]+,[0-9]+",value) or max(map(int,value.split(",")))>2000:
        raise ValueError("Position must be X,Y in 0..2000")
    return "{"+value+"}"


def settings(args):
    text = (ARENA / "arena_settings.lua").read_text(encoding="utf8")
    changes = {}
    for name,maximum in (("speed",60),("timeout",1800),("seed",2_000_000_000),("rounds",10000)):
        value = getattr(args,name)
        if value is not None:
            if not 1<=value<=maximum:
                raise ValueError(f"{name} must be in 1..{maximum}")
            changes[name] = str(value)
    if args.stage is not None:
        if not re.fullmatch(r"[1-6][abcd]?|[78][ab]?|(?:9|1[0-2])a?",args.stage):
            raise ValueError("Invalid stage")
        changes["stage"] = f'"{args.stage}"'
    if args.room is not None:
        if args.room != "start" and (not re.fullmatch(r"[156]\.(0|[1-9]\d{0,4})",args.room)
                                     or int(args.room[2:])>65535):
            raise ValueError("Room must be start or TYPE.ID, e.g. 1.121")
        changes["room"] = f'"{args.room}"'
    if args.player is not None:
        changes["player"] = coordinate(args.player)
    if args.spawn:
        if not args.enemy or len(args.spawn)!=sum(group(e)[3] for e in args.enemy):
            raise ValueError("Provide --enemy and one --spawn per individual enemy")
        changes["spawns"]="{"+",".join(map(coordinate,args.spawn))+"}"
    if args.track_npcs:
        changes["trackNpcs"]="true"
    if args.fixed:
        changes["fixed"] = "true"
    if args.auto_start:
        changes["autoStart"] = "true"
    for key,value in changes.items():
        text,count = re.subn(r"(?m)^    "+key+r" = [^,]+,",f"    {key} = {value},",text)
        if count!=1:
            raise ValueError(f"Missing setting: {key}")
    if args.enemy:
        rows = [group(x) for x in args.enemy]
        if sum(row[3] for row in rows)>64:
            raise ValueError("At most 64 enemies per room")
        groups = "".join("        {"+", ".join(map(str,row))+"},\n" for row in rows)
        text,count = re.subn(r"(?ms)^    enemies = \{.*?^    \},","    enemies = {\n"+groups+"    },",text)
        if count!=1:
            raise ValueError("Missing enemy list")
    return text.encode("utf8")


def contents(args):
    files = {n:(ARENA/n).read_bytes() for n in (
        "main.lua","arena_logic.lua","arena_pilot.lua","arena_hud.lua","metadata.xml")}
    files["arena_settings.lua"] = settings(args)
    files["arena_clock.lua"] = (CLOCK / "main.lua").read_bytes()+b"\nreturn clock\n"
    files["training_config.lua"] = (CLOCK / "training_config.lua").read_bytes().replace(
        b"showHud = true",b"showHud = false").replace(b"logStats = true",b"logStats = false")
    if args.ai:
        with ZipFile(args.ai) as z:
            prefix="isaac_speedrun_ai/"
            meta=ElementTree.fromstring(z.read(prefix+"metadata.xml"))
            modules={name[len(prefix):]:z.read(name) for name in z.namelist()
                     if re.fullmatch(prefix+r"speedrun_ai/\w+\.lua",name)}
    else:
        meta=ElementTree.parse(AI.parent/"metadata.xml")
        modules={"speedrun_ai/"+p.name:p.read_bytes() for p in AI.glob("*.lua")}
    version=meta.findtext("version") or ""
    require(re.fullmatch(r"\d+\.\d+\.\d+",version),"Invalid AI version")
    files["arena_settings.lua"]=files["arena_settings.lua"].replace(
        b"return {",f'return {{\n    aiVersion = "{version}",'.encode(),1)
    files.update({k:v for k,v in modules.items() if k not in ("speedrun_ai/recorder.lua","speedrun_ai/hud.lua")})
    for item in files.values():
        for module in re.findall(rb'include\("([\w.]+)"\)',item):
            if module.decode().replace(".","/")+".lua" not in files:
                raise ValueError(f"Missing Lua dependency: {module}")
    return files


def build(args):
    files = contents(args)
    if args.folder:
        dest = args.folder / "IsaacArena"
        dest.mkdir(parents=True,exist_ok=False)
        for name,body in files.items():
            target = dest / name
            target.parent.mkdir(exist_ok=True)
            target.write_bytes(body)
        print(dest)
        return
    if args.auto_start:
        raise ValueError("--auto-start requires --folder for an isolated test copy")
    version = ElementTree.fromstring(files["metadata.xml"]).findtext("version")
    out = args.zip or ROOT / "dist" / f"IsaacArena-{version}.zip"
    if not args.zip and (args.fixed or args.track_npcs or args.ai or any(getattr(args,k) is not None for k in
                            ("speed","timeout","seed","rounds","stage","room","player","enemy","spawn"))):
        raise ValueError("Choose --zip or --folder for custom settings")
    if out.suffix.lower()!=".zip" or (args.zip and out.exists()):
        raise ValueError("Choose a new .zip path for a custom kit")
    out.parent.mkdir(parents=True,exist_ok=True)
    with ZipFile(out,"w") as archive:
        for name,body in sorted(files.items()):
            entry=ZipInfo("IsaacArena/"+name,(2026,12,15,0,0,0))
            entry.external_attr=0o100644<<16
            archive.writestr(entry,body,compress_type=ZIP_DEFLATED)
    with ZipFile(out) as archive:
        assert archive.testzip() is None
        assert all(archive.read("IsaacArena/"+k)==v for k,v in files.items())
    print(f"{out.name}: {len(files)} files, SHA-256 {sha256(out.read_bytes()).hexdigest()}")


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def validate_batch(config, rows, total):
    """Recompute the on-screen totals from the individual rounds."""
    n = len(rows)
    require(n == int(config["rounds"]) > 0 and total["reason"] == "complete","Incomplete batch")
    clears = [r for r in rows if r["result"] == "clear"]
    frames = sorted(r["frames"] for r in clears)
    clean = sum(not r["hits"] for r in clears)
    counts = dict(n=n,clear=len(clears),clean=clean,
                  dead=sum(r["result"]=="dead" for r in rows),
                  timeout=sum(r["result"]=="timeout" for r in rows),
                  hits=sum(r["hits"] for r in rows),lost=sum(r["lost"] for r in rows))
    require(all(int(total[k]) == v for k,v in counts.items()),"Inconsistent totals")
    timing = dict(rate=round(100*clean/n,2),
                  mean=round(sum(frames)/(30*len(clears)),3) if frames else None,
                  median=round(median(frames)/30,3) if frames else None,
                  p95=round(frames[ceil(.95*len(frames))-1]/30,3) if frames else None)
    for key,value in timing.items():
        require(total[key]=="-" if value is None else abs(float(total[key])-value)<0.0001,
                f"Inconsistent {key}")
    return dict(config=config,**counts,**timing,wall_ms=int(total["wall"]),
                rejected=int(total.get("rejected",0)),rounds=rows)


def parse_log(text):
    batches, config, current = [], None, None
    rows, losses = [], []
    for line in text.splitlines():
        if config and re.search(r"Lua (error|Exception)|Error in callback|\[Training\] error",line):
            raise ValueError("Game or clock error during batch")
        if "[Arena] " not in line:
            continue
        tag,*parts=line.split("[Arena] ",1)[1].split()
        if tag in ("abort","error"):
            raise ValueError("Trial interrupted: "+line.split("[Arena] ",1)[1])
        if tag not in ("begin","spawn","reject","start","loss","round","end"):
            continue
        fields=dict(v.split("=",1) for v in parts)
        if tag=="begin":
            require(config is None and fields["v"] in ("1","2"),"Missing end marker or wrong version")
            config,rows,spawns,rejected=fields,[],[],0
            expected=[]
            for label in fields["enemies"].split(","):
                a,b,c,count=group(label)
                expected.extend([f"{a}.{b}.{c}"]*count)
            require(len(expected)==int(fields["count"]),"Enemy list does not match total")
            continue
        require(config is not None,"Missing begin marker")
        if tag=="end":
            require(current is None and not spawns,"Missing round result")
            require(rejected==int(fields.get("rejected",0)),"Inconsistent rejected starts")
            batches.append(validate_batch(config,rows,fields))
            config=None
            continue
        index=int(fields["i"])
        require(index==len(rows)+1,"Missing or duplicated round")
        if tag=="spawn":
            require(current is None and int(fields["j"])==len(spawns)+1,"Unexpected spawn sequence")
            require(re.fullmatch(r"\d+,\d+",fields["pos"]),"Invalid NPC position")
            spawns.append((fields["npc"],fields["pos"]))
        elif tag=="reject":
            require(current is None and spawns and spawns[-1][0]==fields["actual"],"Unexpected rejection")
            spawns=[]
            rejected+=1
        elif tag=="start":
            require(config["v"]=="1" or [kind for kind,_ in spawns]==expected,"Spawn roster does not match settings")
            positions=" ".join(pos for _,pos in spawns)
            spawns=[]
            require(current is None and fields["count"]==config["count"] and int(fields["hp"])==6,
                    "Invalid initial state")
            require(re.fullmatch(r"[A-Z0-9]{8}",fields["run"]) and
                    re.fullmatch(r"\d+,\d+",fields["pos"]) and
                    re.fullmatch(r"\d+\.\d+",fields["room"]) and
                    re.fullmatch(r"\d+\.\d+",fields["stage"]),"Invalid room metadata")
            require(config["room"] in ("start",fields["room"]),"Wrong room")
            require(int(fields["seed"])==int(config["seed"])+(0 if config["fixed"]=="1" else 4099*(index-1)),
                    "Unexpected spawn seed")
            current,losses=fields,[]
        elif tag=="loss":
            require(current is not None and int(fields["amount"])>0,"Unexpected health change")
            loss=dict(frame=int(fields["frame"]),amount=int(fields["amount"]),source=fields["source"])
            if fields.get("flags","-")!="-":
                loss["flags"]=int(fields["flags"])
            losses.append(loss)
        else:
            require(current is not None and fields["result"] in ("clear","dead","timeout"),"Invalid round")
            values={key:int(fields[key]) for key in ("frames","ms","hits","lost","hp","requests","decisions")}
            require(min(values.values())>=0 and values["decisions"]>0 and values["frames"]>0,
                    "Missing AI decisions or invalid counters")
            require(values["hits"]==len({loss["frame"] for loss in losses}) and
                    values["lost"]==sum(loss["amount"] for loss in losses),"Inconsistent damage")
            require(fields["result"]!="timeout" or values["frames"]>=int(config["limit"]),"Early timeout")
            rows.append(dict(i=index,run=current["run"],room=current["room"],stage=current["stage"],
                             seed=int(current["seed"]),pos=current["pos"],spawns=positions,count=int(current["count"]),
                             result=fields["result"],seconds=round(values["frames"]/30,3),**values,losses=losses))
            current=None
    require(config is None and batches,"Missing or incomplete arena batch")
    return batches


def report(args):
    batches=[]
    for path in args.logs:
        text=path.read_text(encoding="utf-8-sig",errors="replace")
        runs=re.split(r"(?=\[Arena\] begin )",text)[1:]
        require(runs,f"No arena data in {path.name}")
        for i,run in enumerate(runs,1):
            if "[Arena] end " not in run:
                print(f"{path.name} #{i}: incomplete or interrupted, excluded",file=sys.stderr)
                continue
            end=run.find("\n",run.index("[Arena] end "))
            batches.extend(parse_log(run if end<0 else run[:end]))
    require(batches,"No completed batches")
    seen=set()
    flat=[]
    for i,b in enumerate(batches,1):
        identity=tuple((r["run"],r["ms"],r["frames"]) for r in b["rounds"])
        require(identity not in seen,"Duplicate log")
        seen.add(identity)
        c=b["config"]
        times=["-" if b[key] is None else str(b[key]) for key in ("mean","median","p95")]
        print(f'#{i} AI {c.get("ai","-")} {c["stage"]}/{c["room"]} {c["enemies"]} {c["speed"]}x  '
              f'clear={b["clear"]}/{b["n"]} dead={b["dead"]} timeout={b["timeout"]} '
              f'hits={b["hits"]} clean={b["clean"]}/{b["n"]} ({b["rate"]:.2f}%) '
              f'mean_s={times[0]} median_s={times[1]} p95_s={times[2]}')
        for row in b["rounds"]:
            flat.append(dict(batch=i,ai=c.get("ai","-"),enemies=c["enemies"],speed=c["speed"],
                             **{k:v for k,v in row.items() if k!="losses"}))
    if args.open and not args.out:
        args.out=ROOT/".offline/results"/datetime.now().strftime("arena-%Y%m%d-%H%M%S-%f")
    if args.out:
        args.out.mkdir(parents=True,exist_ok=False)
        (args.out/"report.json").write_bytes((json.dumps(batches,indent=2,ensure_ascii=False)+"\n").encode())
        with (args.out/"rounds.csv").open("w",encoding="utf-8-sig",newline="") as f:
            writer=csv.DictWriter(f,fieldnames=list(flat[0]))
            writer.writeheader()
            writer.writerows(flat)
        template=(ROOT/"tools/arena_report.html").read_text(encoding="utf8")
        doc=args.out/"index.html"
        payload=json.dumps(batches,ensure_ascii=False,separators=(",",":")).replace("<","\\u003c")
        doc.write_bytes(template.replace("__BATCHES__",payload).encode())
        print(doc)
        if args.open:
            webbrowser.open(doc.resolve().as_uri())


def parser():
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="command",required=True)
    pack = commands.add_parser("build")
    paths = pack.add_mutually_exclusive_group()
    paths.add_argument("--folder",type=Path)
    paths.add_argument("--zip",type=Path)
    pack.add_argument("--stage")
    pack.add_argument("--room",help="start or type.variant, e.g. 1.121")
    pack.add_argument("--enemy",action="append",help="Repeatable TYPE.VARIANT.SUBTYPExCOUNT")
    pack.add_argument("--player",help="X,Y")
    pack.add_argument("--spawn",action="append",help="Repeat X,Y once per enemy in roster order")
    pack.add_argument("--ai",type=Path,help="Use a packaged Speedrun AI ZIP for a controlled comparison")
    pack.add_argument("--track-npcs",action="store_true",help="Log per-frame NPC motion and parent IDs")
    for name in ("speed","timeout","rounds","seed"):
        pack.add_argument("--"+name,type=int)
    pack.add_argument("--auto-start",action="store_true")
    pack.add_argument("--fixed",action="store_true")
    review=commands.add_parser("report")
    review.add_argument("logs",type=Path,nargs="+")
    review.add_argument("--out",type=Path,help="New folder for index.html, rounds.csv and report.json")
    review.add_argument("--open",action="store_true",help="Save and open the local report")
    return cli


def main():
    cli=parser()
    args=cli.parse_args()
    try:
        if args.command=="build":
            build(args)
        else:
            report(args)
    except (ValueError,KeyError,OSError,BadZipFile,ElementTree.ParseError) as e:
        cli.error(str(e))


if __name__=="__main__":
    main()
