"""Training kits and log checks. No Steam/game interaction."""
import contextlib
import io
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
import training
import run_audit


class TrialTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def test_stage(self):
        for mode in ("keys","edges","dodge","ai","barrage","chase","run"):
            folder = self.root / mode
            with contextlib.redirect_stdout(io.StringIO()):
                training.stage(folder, mode, [3])
            self.assertEqual((folder / "isaac_speedrun_ai").exists(),mode not in ("keys","edges"))
            mod = folder / "IsaacTraining"
            if mode=="edges":
                self.assertIn('include("trial")(clock)',(mod/"main.lua").read_text(encoding="utf-8"))
            self.assertEqual((mod / "trial.lua").exists(), mode!="run")
            self.assertIn("speed = 3", (mod / "training_config.lua").read_text(encoding="utf-8"))
            with self.assertRaises(FileExistsError):
                training.stage(folder,mode,[3])
        with self.assertRaises(ValueError):
            training.stage(self.root / "bad", "run", [61])

    def test_sweep(self):
        log = self.root / "trial.log"
        data = ("[ITEST] start chase\n" +
                "".join(f"[Speedrun AI] Trace t{t} active={t} uncleared=0 combat={t}\n"
                        for t in range(1,181,3)) +
                "[ITEST] block mode=chase id=1 rate=2 first=60 last=180 ms=2000 ticks=120 gap=0 "
                "player=240 half=120 effect=120 batches=60 tears=9 shots=0 damage=0 hp=6\n"
                "[ITEST] done complete\n")
        log.write_text(data,encoding="utf-8")
        row = training.read_log(log)
        self.assertFalse(training.summarize_sweep([row])[0]["stable"])
        self.assertTrue(training.summarize_sweep([row]*3)[0]["stable"])
        slow = dict(blocks=[dict(row["blocks"][0],ms=2250)])
        self.assertFalse(training.summarize_sweep([row,row,slow])[0]["stable"])
        with self.assertRaises(ValueError):
            training.report([log,log])
        for key,bad in (("done complete","interrupted"),("Trace t1 ","missing "),
                        ("effect=120","effect=121"),("gap=0","gap=1"),
                        ("half=120","half=119"),("ms=2000","ms=0")):
            log.write_text(data.replace(key,bad),encoding="utf-8")
            with self.assertRaises(ValueError):
                training.read_log(log)

    def test_parity(self):
        self.assertEqual(training.compare(self.sample(1),self.sample(2))["differences"],{})
        trial = self.sample(3)
        trial["states"][2]["inv"]="30"
        trial["states"][3]["entities"]="9.0/1/20,30/2,1/1/-13"
        delta = training.compare(self.sample(1),trial)["differences"]
        self.assertEqual(delta["inv"],dict(first=3,count=1))
        self.assertIn("projectile",delta)
        self.assertNotIn("projectile_xy",delta)

    def test_edges(self):
        def states():
            for t in range(1,481):
                key=training.EDGE_CASES[(t-1)//48]
                flying=int(key=="flight")
                yield (f"[ITEST] state t={t} case={key} p=200,280 v=0,0 cd=1 hp=6 fly={flying} "
                       f"grid={3 if flying else 5} size=10 n={2*t} h={t} e={t} hold=0 control=1\n")
        text=("[ITEST] start mode=edges rate=1\n"+"".join(states())+
              "[ITEST] window ticks=480 ms=16000 extra=0\n[ITEST] done complete\n")
        a,b=self.root/"base.log",self.root/"new.log"
        a.write_text(text,encoding="utf8")
        fast=text.replace("rate=1","rate=7").replace("16000 extra=0","4000 extra=365")
        b.write_text(fast.replace("case=slide p=200","case=slide p=201",1),encoding="utf8")
        ref,trial=training.report([a,b])["edges"]
        self.assertEqual((ref["actual"],trial["actual"]),(1,4))
        self.assertEqual(trial["differences"],{"p":{"first":145,"case":"slide","count":1}})
        for key,bad in (("control=1","control=0"),("hold=0","hold=1"),("h=7 ","h=8 "),
                        ("case=rock","case=wall"),("ticks=480","ticks=481"),("extra=365","extra=480")):
            b.write_text(fast.replace(key,bad,1),encoding="utf8")
            with self.assertRaises(ValueError):
                training.read_log(b)

    def test_natural(self):
        lines = ("[Training] rate=7 tick=0\n[Training] begin speed=7 continued=false\n"
                 "[Speedrun AI] Seed ABCD EFGH continued=false\n[Speedrun AI] Visit t1 room=1/7\n"
                 "[Speedrun AI] Win at tick 3001\n"
                 "[Training] total frames=3000 ms=25000 x=4.000 extra=2250 grid=100\n")
        self.assertEqual(training.natural(lines)["actual"],4)
        with self.assertRaises(ValueError):
            training.natural(lines+"[Training] rate=2 tick=10\n")
        with self.assertRaises(ValueError):
            training.natural(lines.replace("Win","Exit"))

    def test_compare_natural_runs(self):
        lines=("[Speedrun AI] 1.1.17 loaded\n[Speedrun AI] Seed ABCD EFGH continued=false\n"
               "[Training] rate=7 tick=0\n[Training] begin speed=7 continued=false\n"
               "[Speedrun AI] Visit t1 room=1/1 grid=21 layout=1.703 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0\n"
               "[Speedrun AI] Leave t300 reason=end active=300 uncleared=280 combat=240 peakDry=45 peakStuck=0 replans=0\n"
               "[Speedrun AI] Win at tick 300\n[Training] total frames=300 ms=5000 x=2.0 extra=150 grid=1\n")
        a,b=self.root/"a.log",self.root/"b.log"
        a.write_text(lines,encoding="utf8")
        other=lines.replace("ABCD","BCDE").replace("Win at tick 300","Game over at tick 301").replace("5000","6000")
        b.write_text(other,encoding="utf8")
        runs=run_audit.timed_runs([a,b])
        result=run_audit.aggregate(runs)["1.1.17"]
        self.assertEqual((result["win_rate"],result["deaths"],result["win_seconds"],result["win_wall_seconds"]),
                         (0.5,1,10,5))
        self.assertEqual((runs[0]["actual"],result["wall_seconds"]),(2,11))
        self.assertEqual(runs[0]["stages"],[dict(floor=1,active=300,combat=240,visits=1)])
        self.assertEqual(runs[0]["battles"],[dict(floor=1,layout="1.703",start=1,seconds=8)])
        page=run_audit.natural_report.render(runs,{"1.1.17":result},30)
        self.assertEqual(page.count("<details>"),2)
        self.assertIn("50.0%",page)
        self.assertIn("0:10.0",page)
        self.assertIn("0:05.0",page)
        with self.assertRaisesRegex(ValueError,"Duplicate"):
            run_audit.timed_runs([a,a])
        b.write_text(other.replace("=7","=6"),encoding="utf8")
        with self.assertRaisesRegex(ValueError,"same speed"):
            run_audit.timed_runs([a,b])
        for bad in ("[ITEST] start","[Arena] begin v=2","[Speedrun AI] OFF","[Training] rate=3 tick=20"):
            with self.assertRaises(ValueError):
                run_audit.timed_run(lines+bad+"\n")

    def sample(self,rate):
        return dict(rate=rate,events=[],fingerprint="fixture",
                    states=[dict(inv="0",entities="9.0/1/20,30/2,1/1/-12") for _ in range(4)])


if __name__ == "__main__":
    unittest.main()
