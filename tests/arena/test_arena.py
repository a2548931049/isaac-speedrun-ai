"""Offline tests for level setup, accounting and the standalone bundle."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import csv
import json
import sys
import tempfile
import unittest
from zipfile import ZipFile
from lupa.lua53 import LuaRuntime

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools"))
import arena
import train_orbit


LOG="""[Arena] begin v=2 stage=2a room=1.121 enemies=10.0.0x1 count=1 rounds=2 speed=7 limit=900 seed=10 fixed=0
[Arena] spawn i=1 j=1 npc=10.0.2 pos=80,160 seed=10
[Arena] reject i=1 try=1 j=1 actual=10.0.2 expected=10.0.0
[Arena] spawn i=1 j=1 npc=10.0.0 pos=80,160 seed=10
[Arena] start i=1 run=1234ABCD room=1.121 stage=2.1 count=1 seed=10 pos=320,280 hp=6 removed=2 tick=9
[Arena] round i=1 result=clear frames=135 ms=900 hits=0 lost=0 hp=6 requests=1 decisions=135
[Arena] spawn i=2 j=1 npc=10.0.0 pos=80,160 seed=4109
[Arena] start i=2 run=4321BCDA room=1.121 stage=2.1 count=1 seed=4109 pos=320,280 hp=6 removed=2 tick=9
[Arena] loss i=2 frame=48 amount=2 hp=4 source=9.0
[Arena] round i=2 result=timeout frames=900 ms=9500 hits=1 lost=2 hp=4 requests=1 decisions=900
[Arena] end n=2 clear=1 dead=0 timeout=1 hits=1 lost=2 clean=1 rate=50.00 mean=4.500 median=4.500 p95=4.500 wall=15700 rejected=1 reason=complete
"""


class LoopTests(unittest.TestCase):
    def test_lifecycle(self):
        self.assertTrue(LuaRuntime().globals().dofile("tests/arena/smoke.lua"))

    def test_bundle_and_configuration(self):
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(StringIO()):
            out=Path(tmp)/"test.zip"
            args=arena.parser().parse_args(["build","--zip",str(out),"--enemy","10x3","--enemy","12.0.0x2",
                                            "--room","1.121","--player","80,280","--rounds","6"])
            arena.build(args)
            with ZipFile(out) as z:
                self.assertIsNone(z.testzip())
                lua=LuaRuntime(unpack_returned_tuples=True)
                compile_lua=lua.eval("function(s) assert(load(s)) end")
                for name in z.namelist():
                    if name.endswith(".lua"):
                        compile_lua(z.read(name))
                self.assertEqual(z.read("IsaacArena/speedrun_ai/pilot.lua"),(arena.AI/"pilot.lua").read_bytes())
                cfg=lua.execute(z.read("IsaacArena/arena_settings.lua"))
                logic=lua.execute(z.read("IsaacArena/arena_logic.lua"))
                self.assertFalse(cfg.autoStart)
                self.assertEqual(cfg.player[1],80)
                self.assertEqual(cfg.rounds,6)
                self.assertEqual(logic.validate(cfg).label,"10.0.0x3,12.0.0x2")
            with self.assertRaises(ValueError):
                arena.build(args)
            args.auto_start=True
            with self.assertRaises(ValueError):
                arena.build(args)

    def test_reject_bad_options(self):
        for value in ["10x-2","9x2","10x0","20.1.1.1","10;restart","10x65","1000x1"]:
            with self.assertRaises(ValueError):
                arena.group(value)
        for key,value in [("--speed","61"),("--stage","12d"),("--room","1.121;restart"),
                          ("--rounds","0"),("--timeout","0"),("--player","12,3.3")]:
            with self.assertRaises(ValueError):
                arena.settings(arena.parser().parse_args(["build",key,value]))

    def test_replay_kit(self):
        args=arena.parser().parse_args(["build","--ai",str(ROOT/"dist/IsaacSpeedrunAI-1.1.14.zip"),
            "--stage","4","--room","1.19","--player","238,266","--enemy","27x1",
            "--spawn","358,262","--track-npcs"])
        files=arena.contents(args)
        lua=LuaRuntime()
        cfg=lua.execute(files["arena_settings.lua"])
        logic=lua.execute(files["arena_logic.lua"])
        self.assertEqual((cfg.aiVersion,cfg.trackNpcs,cfg.spawns[1][2]),("1.1.14",True,262))
        self.assertEqual(logic.validate(cfg).roomCommand,"goto d.19")
        with ZipFile(args.ai) as z:
            for name,body in files.items():
                if name.startswith("speedrun_ai/"):
                    self.assertEqual(body,z.read("isaac_speedrun_ai/"+name))
        args.spawn=["320,280","400,280"]
        with self.assertRaises(ValueError):
            arena.settings(args)
        args.spawn=["300,250;restart"]
        with self.assertRaises(ValueError):
            arena.settings(args)

    def test_confirmed_health_and_rejections(self):
        result,=arena.parse_log(LOG)
        self.assertEqual((result["rate"],result["clean"],result["lost"],result["hits"]),(50,1,2,1))
        self.assertEqual((result["mean"],result["median"],result["p95"]),(4.5,4.5,4.5))
        self.assertEqual(result["rejected"],1)
        self.assertEqual(result["rounds"][0]["spawns"],"80,160")
        self.assertEqual(result["rounds"][1]["losses"][0]["frame"],48)
        self.assertNotIn("flags",result["rounds"][1]["losses"][0])
        flagged,=arena.parse_log(LOG.replace("source=9.0","source=55.2 flags=4"))
        self.assertEqual(flagged["rounds"][1]["losses"][0]["flags"],4)

    def test_incomplete_or_inconsistent_log(self):
        for good,bad in [("hp=6 removed","hp=5 removed"),("i=2 run=","i=3 run="),("rate=50.00","rate=100"),
                         ("hits=1 lost=2 hp","hits=2 lost=2 hp"),("rejected=1","rejected=2"),
                         ("amount=2","amount=1"),("npc=10.0.0","npc=10.1.0"),("end n=","abort n="),
                         ("frames=900","frames=899"),("mean=4.500","mean=4.600")]:
            with self.assertRaises(ValueError,msg=good):
                arena.parse_log(LOG.replace(good,bad))
        with self.assertRaises(ValueError):
            arena.parse_log(LOG.rsplit("[Arena] end",1)[0])

    def test_reports(self):
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(StringIO()):
            log=Path(tmp)/"game.log"
            log.write_text(LOG,encoding="utf8")
            out=Path(tmp)/"reports"
            args=arena.parser().parse_args(["report",str(log),"--out",str(out)])
            arena.report(args)
            self.assertEqual(json.loads((out/"report.json").read_text())[0]["timeout"],1)
            with (out/"rounds.csv").open(encoding="utf-8-sig") as f:
                rows=list(csv.DictReader(f))
            self.assertEqual([r["result"] for r in rows],["clear","timeout"])
            self.assertNotIn("__BATCHES__",(out/"index.html").read_text(encoding="utf8"))
            args.logs*=2
            with self.assertRaises(ValueError):
                arena.report(args)


class OrbitTests(unittest.TestCase):
    def test_vector_fit(self):
        data=[(complex(1,2),complex(x,1),complex(2+3*x,7),0j) for x in range(-50,50)]
        self.assertEqual(train_orbit.fit(data),(2,3))
        self.assertEqual(train_orbit.evaluate(data,2,(2,3))[2],0)
        with self.assertRaises(ValueError):
            train_orbit.fit([(1+2j,2+4j,3+6j,0j)]*100)

    def test_continuous_tracks(self):
        def track(i,t):
            actors=f"55.2,10,{100+t},200,1,0,13,0,s,4|96.0,11,{100+t},{210+t},0,0,13,10,p,2"
            return f"[Arena] track i={i} t={t} data={actors}\n"
        text=LOG
        for i in (1,2):
            start=f"[Arena] round i={i}"
            times=(0,1,2,3,5,6,7) if i==1 else (0,1,2)
            text=text.replace(start,"".join(track(i,t) for t in times)+start)
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/"data.log"
            path.write_text(text,encoding="utf8")
            seen=set()
            rows=train_orbit.samples([path],seen)
            self.assertEqual(rows[2],[(1+0j,1j,2+2j,0j)])
            self.assertFalse(rows[4])
            with self.assertRaisesRegex(ValueError,"Repeated game seed"):
                train_orbit.samples([path],seen)
            for bad in ("13,10,s,2","13,12,p,2","13,10,p,0"):
                path.write_text(text.replace("13,10,p,2",bad),encoding="utf8")
                self.assertFalse(train_orbit.samples([path],set())[2])
            path.write_text(LOG,encoding="utf8")
            with self.assertRaisesRegex(ValueError,"No NPC tracks"):
                train_orbit.samples([path],set())


if __name__=="__main__":
    unittest.main()
