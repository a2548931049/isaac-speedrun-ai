"""A bounded, anonymized recording from the development partition, not a holdout."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/"tests"),str(ROOT/"tools")]
from benchmark import snapshot
from combat_replay import API, BASE, Player, compare
import replay_eval
import windows

FIXTURE=ROOT/"tests/fixtures/decisions-mkyn.ir2.gz"


class RecordedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp=TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        mod=Path(tmp.name)/"frozen"
        cls.digest=snapshot(BASE,mod)
        cls.old=Player(API,mod)
        cls.new=Player(API,ROOT/"isaac_speedrun_ai")
        cls.events=list(replay_eval.cases(FIXTURE))

    def test_whole_observation_and_controller_history(self):
        self.assertEqual(len(self.events),7)
        for seed,event in self.events:
            self.assertEqual((seed,event["policy"],len(event["rows"])),("MKYN S1SZ",self.digest,36))
            self.assertEqual(event["rows"][36]["s"]["time"],event["hit"]["time"]-1)
            for carry in (False,True):
                rows=compare(self.old,event,carry=carry)
                self.assertEqual([r for r in rows if r["differences"]],[])

    def test_recorded_attack_responses(self):
        # One unmodified trajectory and attacks with measured telegraphs.
        # Judge on the recorded actor paths, never on controller forecasts.
        for seed,event in self.events:
            n=event["original"]
            row=replay_eval.paired(seed,event,self.old,self.new,36)
            self.assertIsNone(row["skip"])
            self.assertTrue(row["old_source"],row)
            if n in (2,6,7,9,16,19):
                self.assertTrue(row["resolved"],row)
            self.assertFalse(row["regression"])

    def test_first_contacts_and_crowded_exit(self):
        # Compare fixed starts on the same recorded enemy paths. The fourth
        # floor slide is still too late to avoid from some shorter starts.
        with TemporaryDirectory() as directory:
            mod=Path(directory)/"previous"
            snapshot(ROOT/"dist/IsaacSpeedrunAI-1.1.28.zip",mod)
            previous=Player(API,mod)
            for name,events in (("mkyn",self.events),("kdd4",None),("bg11",None)):
                if events is None:
                    events=list(replay_eval.cases(FIXTURE.with_name(f"decisions-{name}.ir2.gz")))
                first=dict((e["original"],e) for _,e in events)
                seed=events[0][0]
                with self.subTest(seed=seed):
                    self.assertEqual(first[1]["policy"],self.digest)
                    trial=replay_eval.paired(seed,first[1],previous,self.new,24)
                    self.assertTrue(trial.get("resolved"),trial)
                    if name=="kdd4":
                        crowded=replay_eval.paired(seed,first[6],previous,self.new,36)
                        self.assertIsNone(crowded["skip"])
                        self.assertFalse(crowded["old_contact"] or crowded["new_contact"],crowded)

    def test_post_clear_floor_spikes(self):
        # Follow-mode inputs have a stationary grid cell and real shots,
        # not a combat source with a radius. Keep them out of combat totals.
        (seed,event),=replay_eval.cases(FIXTURE.with_name("decisions-09vy.ir2.gz"))
        self.assertEqual((seed,len(event["rows"])),("09VY X9LC",17))
        self.assertEqual(replay_eval.target_window(event,17)[1],"unsupported_source")
        for ticks in (4,8,12,17):
            state=self.new.lua.table(simulate=True)
            for i in range(18-ticks,18):
                row=event["rows"][i]
                self.assertEqual(row["mode"],"follow")
                c=self.new.decide(row,state)
                spike=row["arena"]["spikes"][1]
                distance=max(abs(c["nextX"]-spike["x"]),abs(c["nextY"]-spike["y"]))
                self.assertGreater(distance,20, (ticks,i))
                for h in row["s"]["hazards"].values():
                    if h["hazard"]=="shot":
                        gap=replay_eval.distance(c["x"],c["y"],h["x"],h["y"],
                            h["vx"]-c["nextX"]+c["x"],h["vy"]-c["nextY"]+c["y"])
                        self.assertGreater(gap,row["s"]["p"]["r"]+h["r"],(ticks,i))

    def test_telegraphs_and_crowd_escape(self):
        with TemporaryDirectory() as directory:
            mod=Path(directory)/"previous"
            snapshot(ROOT/"dist/IsaacSpeedrunAI-1.1.31.zip",mod)
            previous=Player(API,mod)
            for name,kind,horizons in (("pmm2","body",(12,24,36)),
                                       ("hdaa","pool",(12,24,36)),
                                       ("2v36","body",(36,42,60))):
                clip=FIXTURE.with_name(f"decisions-{name}.ir2.gz")
                (seed,event),=replay_eval.cases(clip)
                for ticks in horizons:
                    with self.subTest(seed=seed,ticks=ticks):
                        r=replay_eval.paired(seed,event,previous,self.new,ticks)
                        self.assertEqual(r["kind"],kind)
                        self.assertIsNone(r["skip"])
                        self.assertTrue(r["resolved"],r)
                        self.assertGreater(r["new_gap"],3)
                        self.assertTrue(r["new_other"] is None or r["new_other"]>3)

    def test_prelaunch_alignment_without_a_ray(self):
        (seed,event),=replay_eval.cases(FIXTURE.with_name("decisions-1yky.ir2.gz"))
        self.assertEqual(seed,"1YKY VXL6")
        self.assertEqual(replay_eval.target_window(event,17)[1],"unsupported_source")
        # The original laser was not recorded. Measure position only.
        for n in (12,17,24):
            state=self.new.lua.table(simulate=True)
            for i in range(len(event["rows"])-n+1,len(event["rows"])+1):
                cmd=self.new.decide(event["rows"][i],state)
            self.assertGreater(abs(cmd["nextX"]-event["hit"]["ex"]),40)

    def test_column_start_and_interruption(self):
        rows,_=windows.clip("1yky",17)
        full=windows.simulate(self.new,rows)
        self.assertTrue(all(m["warning"] for m in full))
        turn=next(i for i,m in enumerate(full) if m["mx"]>0.025)
        reverse=next(i for i,m in enumerate(full) if m["nextX"]>m["x"])
        self.assertLessEqual(turn,4)
        self.assertLessEqual(reverse,6)
        cut=windows.simulate(self.new,rows,range(5871,5876))
        self.assertEqual([m["warning"] for m in cut],[True]*5+[False]*12)
        self.assertGreater(full[-1]["nextX"]-cut[-1]["nextX"],40)

    def test_corner_probes(self):
        with TemporaryDirectory() as directory:
            for name,version in (("qxsl","1.1.32"),("l197","1.1.31")):
                mod=Path(directory)/version
                digest=snapshot(ROOT/f"dist/IsaacSpeedrunAI-{version}.zip",mod)
                player=Player(API,mod)
                (_,event),=replay_eval.cases(FIXTURE.with_name(f"decisions-{name}.ir2.gz"))
                self.assertEqual((event["policy"],len(event["rows"])),(digest,36))
                for carry in (False,True):
                    self.assertFalse(any(r["differences"] for r in compare(player,event,carry)))
                actual,late,*alternatives=windows.exits(player,name,24)
                if name=="qxsl":
                    self.assertLess(actual["body"],0)
                    self.assertGreater(late["options"],0)
                    self.assertGreater(min(late[k] for k in ("body","pool","warning")),0)
                else:
                    self.assertIsNone(replay_eval.kind(event["hit"]))
                    self.assertEqual(late["options"],0)
                    self.assertTrue(any(r["options"] for r in alternatives))
                    self.assertFalse(any(r["sustained"] for r in alternatives))

    def test_twin_cover_replay_and_live_hazards(self):
        for n in (8,12,16,22,24,29,32,36):
            rows,hit=windows.clip("qxsl",n)
            moves=windows.simulate(self.new,rows)
            path=windows.paths(self.new,rows[0])(self.new.lua.table_from(moves,recursive=True))
            self.assertGreater(min(windows.margins(rows,hit,path)[:3]),0,n)

        # A warning renewed by the ghost is different from an actual beam.
        # A real beam or a missing warning must return to joint planning.
        rows,_=windows.clip("qxsl",24)
        for mode in ("warning","laser","missing","disabled","stalled"):
            inp=self.new.inputs(rows[0])
            beam=next(h for h in inp.s.hazards.values() if h.hazard=="beam")
            if mode=="laser":
                beam.id=9999
            elif mode=="missing":
                beam.sourceId=None
            elif mode=="disabled":
                inp.s.attackWindows=False
            elif mode=="stalled":
                inp.mem.dry=100
            self.new.run(inp,None)
            self.assertEqual(inp.s.ghost is not None,mode=="warning",mode)
            self.assertEqual(inp.mem.twinSlide is not None,mode=="warning",mode)

    def test_keep_clear_of_a_moving_burst_before_the_corner(self):
        rows,hit=windows.clip("l197",36)
        moves=windows.simulate(self.new,rows)
        path=windows.paths(self.new,rows[0])(self.new.lua.table_from(moves,recursive=True))
        body,_,reserve,_,nearest=windows.margins(rows,hit,path)
        self.assertGreater(body,0)
        self.assertGreater(reserve,0)
        self.assertGreater(nearest,93)
        self.assertIsNone(replay_eval.kind(hit))

    def test_post_clear_pushed_bomb(self):
        from math import hypot
        with TemporaryDirectory() as directory:
            mod=Path(directory)/"demo"
            digest=snapshot(ROOT/"dist/IsaacSpeedrunAI-1.1.35.zip",mod)
            previous=Player(API,mod)
            (seed,event),=replay_eval.cases(FIXTURE.with_name("decisions-yaen.ir2.gz"))
            self.assertEqual((seed,event["policy"],event["hit"]["time"]),("YAEN XV27",digest,10699))
            self.assertFalse(any(r["differences"] for r in compare(previous,event,True)))
            self.assertIsNone(replay_eval.kind(event["hit"]))
            for n in (12,19,24,36):
                rows,hit=windows.clip("yaen",n)
                def final_distance(player):
                    last=windows.simulate(player,rows)[-1]
                    return hypot(last["nextX"]-hit["ex"],last["nextY"]-hit["ey"])
                self.assertLess(final_distance(previous),75)
                self.assertGreater(final_distance(self.new),90)

    def test_explosive_dash_and_other_observed_enemies(self):
        from math import hypot
        for n in (12,15,17,18,24,43):
            rows,hit=windows.clip("yaen-end",n)
            self.assertEqual((hit["type"],hit["variant"],int(hit["flags"])),(55,1,4))
            self.assertIsNone(replay_eval.kind(hit))
            moves=windows.simulate(self.new,rows)
            # Diagnostic distances to a fixed recording, not damage radii.
            limit={12:80,15:90}.get(n,95)
            self.assertGreater(hypot(moves[-1]["nextX"]-hit["ex"],moves[-1]["nextY"]-hit["ey"]),limit)
            for row,m in zip(rows,moves):
                for h in row["s"]["hazards"].values():
                    if h["hazard"] in ("shot","pool","body","fire") and h.get("id")!=hit["id"]:
                        self.assertGreater(hypot(m["x"]-h["x"],m["y"]-h["y"])-h["r"]-row["s"]["p"]["r"],0)

    def test_column_mirrors(self):
        trial=self.new.lua.execute((ROOT/"tests/bench/column.lua").read_bytes())
        for seed in (1,17,155,223,305,431):
            left,right=(trial(k,False) for k in (seed,seed+1))
            self.assertAlmostEqual(left["gap"],right["gap"],places=4)
            self.assertGreater(min(left["gap"],right["gap"]),15)


if __name__=="__main__":
    unittest.main()
