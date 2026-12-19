from collections import defaultdict
from pathlib import Path
import sys
import unittest
from tempfile import TemporaryDirectory

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools"))
import train_chase as model


def group(seeds, count, scale=0.7, heading=2):
    data=defaultdict(list)
    for seed in range(seeds):
        for i in range(count):
            v=complex(3 if i%2 else -2,1)
            direction=complex(1 if i%3 else -1,0)
            for t in model.TIMES:
                actual=t*(v*scale+direction*heading)
                data[t].append(model.Sample(str(seed),v,direction,actual))
    return {"10.0":data}


class ChaseTests(unittest.TestCase):
    def test_fit_is_rotation_equivariant_and_seeds_are_balanced(self):
        points=group(6,25)["10.0"][4]
        rotated=[model.Sample(p.seed,p.velocity*1j,p.bearing*1j,p.actual*1j) for p in points]
        coeff=model.fit(points,4)
        self.assertEqual(coeff,model.fit(rotated,4))
        self.assertEqual(coeff,model.fit(points+[p for p in points if p.seed=="0"]*3,4))
        result=model.evaluate(points,4,coeff)
        self.assertEqual(result["improved"],6)
        self.assertLess(result["after"],result["before"]*.25)

    def test_no_export_from_one_seed_or_a_worse_group(self):
        one=group(1,200)
        full=group(5,40)
        self.assertFalse(model.train(full,one)["10.0"]["qualified"])
        self.assertFalse(model.train(one,full)["10.0"]["qualified"])
        self.assertFalse(model.train(full,group(3,50,1,0))["10.0"]["qualified"])
        eligible=model.train(full,group(3,25))
        self.assertTrue(eligible["10.0"]["qualified"])
        self.assertIn('["10.0"]',model.render(eligible))

    def test_overlapping_events_and_teleports(self):
        rows={}
        for t in range(1,9):
            x=t+(100 if t>=5 else 0)
            a=dict(id=42,type=10,variant=0,sub=0,x=x,y=10,age=t,collision=4,dead=False)
            f=dict(a,hazard="body",chaser=True,vx=1,vy=0)
            rows[t]=dict(actors={1:a},s=dict(time=t,p=dict(x=25,y=50),hazards={1:f}))
        seen=set()
        pts=list(model.observations(dict(rows=rows),"ABCD 1234",seen))
        self.assertEqual(len(pts),4)
        self.assertTrue(all(h==2 and p.actual==2 for _,h,p in pts))
        self.assertFalse(list(model.observations(dict(rows=rows),"ABCD 1234",seen)))
        rows[2]["actors"][1]["dead"]=True
        self.assertEqual(len(list(model.observations(dict(rows=rows),"ABCD 1234",set()))),2)

    def test_seed_partition(self):
        with TemporaryDirectory() as tmp:
            log=Path(tmp)/"first.log"
            log.write_text("[Speedrun AI] Seed TEST SEED continued=false\n",encoding="utf8")
            with self.assertRaisesRegex(ValueError,"Repeated seed"):
                model.calibrate([log],[log])


if __name__=="__main__":
    unittest.main()
