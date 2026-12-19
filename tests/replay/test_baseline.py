from pathlib import Path
import sys
import csv
import gzip
from tempfile import TemporaryDirectory
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools"))
import baseline
from run_audit import stalled_exit


def data(seed="TEST SEED", end="Win", hit=None):
    lines=["1.1.27 loaded",f"Seed {seed} continued=false"]
    totals=" active=1 uncleared=0 combat=1 peakDry=0 peakStuck=0 replans=0"
    for t,stage in enumerate((1,2,3,4,5,6,7,8,10),1):
        layout="5.2" if stage in (6,8,10) else "1.2"
        lines.append(f"Visit t{t} room={stage}/0 grid=84 layout={layout} frame=1 hp=6,0,0 "
                     "build=tears speed=1 dmg=3.5 delay=11 fly=0")
        if hit==stage:
            lines.append(f"Damage t{t} amount 1 source 11.1 flags 0")
        lines.append(f"Trace t{t}{totals} clear=1 count=0 dry=0 stuck=0 inv=0 pos=270,280 "
                     "move=0,0 fire=0,0 action=finish target=- near=- via=0,0 goal=-")
        reason="room" if stage!=10 else "exit" if end=="Exit" else "end"
        lines.append(f"Leave t{t} reason={reason}{totals}")
    lines.append(end if end=="Exit" else end+" at tick 10")
    return "\n".join("[Speedrun AI] "+s for s in lines)


class NormalRunTests(unittest.TestCase):
    def test_clean_and_absorbed_damage(self):
        clean=baseline.attempt(data())
        self.assertEqual((clean["result"],clean["clean_to_four"],clean["verified_no_hit"]),("Win",True,True))
        self.assertEqual(len(clean["stages"]),9)
        for stage in (1,3,4,6,10):
            r=baseline.attempt(data(hit=stage))
            self.assertEqual(r["first_source"],"11.1")
            self.assertEqual(r["first_floor"],stage)
            self.assertEqual(r["losses"],0)
            self.assertEqual(r["clean_to_four"],stage>=4)
            self.assertFalse(r["verified_no_hit"])
        loss=baseline.attempt(data().replace("hp=6,0,0","hp=5,0,0",2)
                              .replace("hp=5,0,0","hp=6,0,0",1))
        self.assertFalse(loss["clean_to_four"])

    def test_starts_and_failure_denominator(self):
        self.assertEqual(baseline.attempt(data(end="Exit"))["result"],"interrupted")
        self.assertEqual(baseline.attempt(data(end="Exit"),"room_limit")["result"],"limit")
        self.assertEqual(baseline.attempt(data(end="Game over"))["result"],"Game over")
        self.assertIsNone(baseline.attempt(data()+"\n[Speedrun AI] OFF")["ticks"])
        for invalid in (data().replace("false","true"),data()+"\n[Training] begin",data()+"\n[Arena] init",
                        data()*2,data().replace("Visit t1 ","Visit t31 "),data().replace("1.1.27 loaded","")):
            with self.assertRaises(ValueError):
                baseline.attempt(invalid)

    def test_timeout_needs_continuous_evidence(self):
        trace=[dict(clear=0,count=2,active=i,dry=i,tick=i,stuck=i,pos=[190,370],move="0.00,1.00",
                    targetId="2969309067",target="309.0,20,320,360,0,0,1,0",action="flank")
               for i in range(1,6040,3)]
        room=dict(reason="exit",last=6040,trace=trace)
        self.assertTrue(stalled_exit(room))
        for key,value in (("targetId","9"),("move","-0.38,0.92"),("pos",[189,370]),
                          ("target","309.0,20,320,360,0,0,1,1"),("dry",0),("stuck",0)):
            old=trace[-16][key]
            trace[-16][key]=value
            self.assertFalse(stalled_exit(room))
            trace[-16][key]=old
        del trace[-16]
        self.assertFalse(stalled_exit(room))

    def test_exports_and_seed_split(self):
        with TemporaryDirectory() as tmp:
            base=Path(tmp)
            a,b,c=base/"a.log",base/"b.log.gz",base/"c.log"
            a.write_text(data(),encoding="utf8")
            with gzip.open(b,"wt",encoding="utf8") as stream:
                stream.write(data("BBBB 1234","Game over",2))
            c.write_text(data("CCCC 5678","Exit",4),encoding="utf8")
            model=baseline.report([a,b,c],development=2)
            self.assertEqual(model["summary"]["win_rate"],1/3)
            self.assertEqual(model["summary"]["median_win_seconds"],10/30)
            self.assertEqual(model["records"][-1]["split"],"holdout")
            baseline.write(model,base/"report")
            with (base/"report/runs.csv").open(encoding="utf-8-sig") as src:
                rows=list(csv.DictReader(src))
                self.assertEqual([r["result"] for r in rows],["Win","Game over","interrupted"])
            html=(base/"report/index.html").read_text(encoding="utf8")
            self.assertEqual(html.count("<details "),3)
            self.assertNotIn("{{",html)
            with self.assertRaisesRegex(ValueError,"Duplicate"):
                baseline.report([a,a])
            c.write_text(data("CCCC 5678").replace("1.1.27","1.1.26"),encoding="utf8")
            with self.assertRaisesRegex(ValueError,"single version"):
                baseline.report([a,c])

    def test_wait_for_invulnerable_target_is_not_a_death(self):
        trace=[dict(clear=0,count=1,active=i,dry=i,tick=i,stuck=0,pos=[192,280],move="0.00,0.00",
                    targetId="482250330",target="221.0,20,320,280,0,0,0,1",action="fight",fire="0.00,0.00")
               for i in range(1,6001,3)]
        visit=dict(reason="exit",last=6000,trace=trace)
        self.assertTrue(stalled_exit(visit))
        trace[-50]["fire"]="1.00,0.00"
        self.assertFalse(stalled_exit(visit))
        trace[-50]["fire"]="0.00,0.00"
        trace[-20]["targetId"]="27"
        self.assertFalse(stalled_exit(visit))


if __name__=="__main__":
    unittest.main()
