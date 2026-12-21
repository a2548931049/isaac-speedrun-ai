"""Exercise the recording copy through the real input and damage callbacks."""
import gzip
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tests"), str(ROOT / "tools")]
import combat_replay as replay
import replay_eval
from benchmark import snapshot
from runtime import runtime
from motion_error import Check


def run_sample(mod, inject="", ticks=71):
    lua = runtime(replay.API, mod)
    lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
    lines = []
    lua.globals().collect = lines.append
    lua.globals().count = ticks
    lua.execute("""
        Isaac.DebugString=function(text) collect("[INFO] - Lua Debug: "..text) end
        include("main")
        world.time=1
        M=ModCallbacks
        callbacks[M.MC_POST_GAME_STARTED](nil,false)
        world.room.clear=false
        a=fakeEntity(EntityType.ENTITY_GAPER,240,240)
        b=fakeEntity(EntityType.ENTITY_HORF,350,350)
        a.InitSeed=4111222333
        local sp={GetFrame=function() return 7 end,GetAnimation=function() return "Walk" end}
        for _,e in ipairs({a,b}) do
            e.ToNPC=function(self) return self end
            e.GetSprite=function() return sp end
            e.State,e.StateFrame=8,9
            e.TargetPosition,e.V1=Vector(140,140),Vector(5,7)
        end
        world.entities={a,b}
        function report()
            callbacks[M.MC_ENTITY_TAKE_DMG](nil,world.p,1,0,{Type=a.Type,Variant=0,Entity=a})
        end
        function tick(i)
            world.time,world.room.frame=i,i
            a.Position=Vector(240+i,250)
            a.Velocity=Vector(1,0)
            callbacks[M.MC_POST_UPDATE]()
        end
    """)
    lua.execute(inject)
    lua.execute("""
        for t=1,count do tick(t) end
        world.time=count+1
        report()
    """)
    return lua, lines


class ReplayTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.root = Path(tmp.name)
        cls.recording = cls.root / "IsaacNaturalTest"
        cls.meta = replay.stage(replay.BASE, cls.recording)
        cls.plain = cls.root / "plain"
        cls.fingerprint = snapshot(replay.BASE, cls.plain)
        # Match the two test settings but leave both instrumentation sites out.
        cfg = Path("speedrun_ai/config.lua")
        (cls.plain / cfg).write_bytes((cls.recording / cfg).read_bytes())
        _, cls.lines = run_sample(cls.recording)
        cls.player = replay.Player(replay.API, cls.plain)

    def test_policy_and_no_side_effects(self):
        self.assertEqual(self.fingerprint, self.meta["policy"])
        self.assertEqual(set(self.meta["different"]), {"main.lua", "metadata.xml", "replay_capture.lua",
                                                        "speedrun_ai/config.lua", "speedrun_ai/pilot.lua"})
        with self.assertRaises(ValueError):
            replay.stage(replay.BASE, self.recording)
        _, plain = run_sample(self.plain)
        self.assertEqual([s for s in self.lines if "[IR2]" not in s], plain)
        self.assertFalse(any("ERROR" in s for s in self.lines))

    def test_frozen_history_and_aliases(self):
        event, = replay.packets(self.lines)
        self.assertEqual((event["policy"], event["hit"]["time"]), (self.fingerprint,72))
        self.assertEqual(len(event["rows"]), 60)
        first, last = event["rows"][1], event["rows"][60]
        self.assertEqual((first["s"]["time"],last["s"]["time"]),(12,71))
        self.assertEqual((first["s"]["foes"][1]["x"],last["s"]["foes"][1]["x"]),(252,311))
        self.assertIs(first["s"]["foes"][1],first["s"]["hazards"][1])
        self.assertIn(0,first["arena"]["cells"])
        self.assertIn(4111222333,first["mem"]["tracks"])
        self.assertEqual((first["actors"][1]["anim"],first["actors"][1]["collision"]),("Walk",4))
        self.assertTrue(self.player.lua.eval("function(r) return r.s.foes[1]==r.s.hazards[1] end")(
            self.player.inputs(first)))
        rows = replay.compare(self.player, event)
        self.assertEqual(sum(bool(r["differences"]) for r in rows),0)
        self.assertEqual(rows,replay.compare(self.player, event, carry=True))
        self.assertIsNone(self.player.inputs(first).expected)
        # Expected commands and the damage source are never pilot inputs.
        first["expected"]["mx"] += 0.1
        event["hit"]["x"] = -10000
        self.assertEqual(replay.compare(self.player,event)[0]["differences"],["move"])

    def test_gaps_and_room_boundary(self):
        lua, lines = run_sample(self.recording,ticks=5)
        lua.execute("tick(12); world.time=13; report(); callbacks[M.MC_POST_NEW_ROOM](); report()")
        events = list(replay.packets(lines))
        self.assertEqual([len(e["rows"]) for e in events],[5,1,0])
        self.assertEqual(events[1]["rows"][1]["s"]["time"],12)

    def test_dying_ring_fly_does_not_gain_a_forecast(self):
        _, lines = run_sample(self.recording, """
            a.Type=EntityType.ENTITY_RING_OF_FLIES
            a.HasMortalDamage=function() return true end
            world.entities={a}
        """, ticks=3)
        event, = replay.packets(lines)
        row = event["rows"][1]
        actor = row["actors"][1]
        self.assertTrue(actor["mortal"])
        self.assertFalse(actor["dead"])
        player = replay.Player(replay.API, ROOT / "isaac_speedrun_ai")
        fly = row["s"]["foes"][1]
        fly["targetable"] = False
        for flag,centre in ((True,False), (None,False), (False,True)):
            if flag is None:
                actor.pop("mortal")
            else:
                actor["mortal"] = flag
            data = player.inputs(row)
            player.run(data)
            self.assertEqual(data.s.foes[1].ringX is not None, centre)

    def test_visibility_queries(self):
        _, lines = run_sample(self.recording, """
            a.Type=EntityType.ENTITY_HOST
            a.IsVulnerableEnemy=function() return false end
            world.entities={a}
            function world.room:CheckLine(p,q) return q.Y<=250 end
        """, ticks=5)
        event, = replay.packets(lines)
        row = event["rows"][1]
        self.assertTrue(row["s"]["foes"][1]["sightQueries"])
        self.assertFalse(any(r["differences"] for r in replay.compare(self.player,event)))

    def test_recording_fault_isolated(self):
        _, observed = run_sample(self.recording, "a.GetSprite=function() error('sampling fault') end",5)
        _, plain = run_sample(self.plain,ticks=5)
        self.assertEqual([s for s in observed if "[IR2]" not in s], plain)
        self.assertEqual(sum("[IR2] ERROR" in s for s in observed),1)
        with self.assertRaises(ValueError):
            list(replay.packets(observed))

    def test_no_progress_is_separate_from_damage(self):
        _,lines = run_sample(self.recording, ticks=480)
        stalled, = replay.packets(lines,stalls=True)
        hit, = replay.packets(lines)
        self.assertTrue(stalled["stall"]["dry"]>=450 or stalled["stall"]["stuck"]>=90)
        self.assertEqual(len(stalled["rows"]),60)
        self.assertEqual(hit["hit"]["time"],481)
        self.assertEqual(hit["event"],1)
        self.assertNotIn("hit",stalled)
        self.assertFalse(any(r["differences"] for r in replay.compare(self.player,stalled,carry=True)))

    def test_reject_malformed_input(self):
        for payload in ([[1,[9]]], [["a",1,"a",2]], [["x"]],[[1,None]],[[1,[0]]]):
            with self.assertRaises(ValueError):
                replay.graph(json.dumps(payload))
        chunks = [s for s in self.lines if "[IR2]" in s]
        for seq in (chunks[:-1],chunks[1:],chunks[:2]+chunks[3:],chunks+chunks,
                    chunks[:2]+chunks[1:], [chunks[0]+" extra", *chunks[1:]]):
            with self.assertRaises(ValueError):
                list(replay.packets(seq))

    def test_verify_compressed_and_mixed(self):
        f = self.root / "test.log.gz"
        with gzip.open(f,"wt",encoding="utf8") as out:
            out.write("\n".join(self.lines))
        result = replay.verify([f],replay.BASE,replay.API)
        self.assertEqual((result["frames"],result["different"]),(60,0))
        with self.assertRaisesRegex(ValueError,"recorded policy"):
            replay.verify([f],self.plain,replay.API)
        with self.assertRaisesRegex(ValueError,"No IR2"):
            replay.verify([self.recording/"metadata.xml"],replay.BASE,replay.API)

    def test_no_escaping_staging_directory(self):
        dest = self.root / "other"
        src = self.root / "bad.zip"
        with ZipFile(src,"w") as z:
            z.writestr("isaac_speedrun_ai/../outside.lua",b"")
        with self.assertRaises(ValueError):
            replay.stage(src,dest)
        self.assertFalse(dest.exists())

    def test_clip_round_trip_and_duplicate_event(self):
        path = self.root / "original.log"
        path.write_text("\n".join(self.lines),encoding="utf8")
        clip = self.root / "case.ir2.gz"
        self.assertEqual(replay.extract(path,clip,[1],16),1)
        with self.assertRaises(ValueError):
            replay.extract(path,clip,[1])
        text = gzip.decompress(clip.read_bytes()).decode("ascii")
        self.assertNotIn("probeKey", text)
        self.assertNotIn("[Speedrun AI] Seed ",text)
        (seed,case), = replay_eval.cases(clip)
        self.assertEqual((seed,case["original"],len(case["rows"])),("TEST SEED",1,16))
        self.assertEqual(replay.verify([clip],replay.BASE,replay.API,carry=True)["different"],0)
        with self.assertRaisesRegex(ValueError,"Duplicate trial"):
            replay_eval.trials([path,clip],replay.BASE,replay.BASE,replay.API,12)

    def test_evaluation_boundaries(self):
        event, = replay.packets(self.lines)
        self.assertEqual(replay_eval.target_window(event,24)[1],"unmatched_radius")
        h = event["hit"]
        h["ex"],h["ey"]=h["x"],h["y"]
        rows, reason = replay_eval.target_window(event,24)
        self.assertIsNone(reason)
        a,b=[],[]
        first=replay_eval.evaluate(self.player,rows,h,a)
        changed=replay_eval.evaluate(self.player,rows,dict(h,ex=h["ex"]+100),b)
        self.assertEqual(a,b)
        self.assertNotEqual(first.gap,changed.gap)
        measured=[]
        replay_eval.evaluate(self.player,rows,h,measured,measured=True)
        self.assertNotEqual(measured,a)
        original=[]
        replay_eval.evaluate(self.player,rows,h,original)
        self.assertEqual(a,original)
        h["flags"]="8"
        self.assertEqual(replay_eval.target_window(event,24)[1],"unsupported_source")
        h["ray"]=[120,280,400,0,16]
        self.assertEqual(replay_eval.final_gap(h,320,280,10),-26)
        self.assertEqual(replay_eval.final_gap(h,551,280,10),5)
        rows[0]["s"]["p"]["inv"]=3
        self.assertEqual(replay_eval.target_window(event,24)[1],"invulnerable")

    def test_recorded_control_error_does_not_use_hit_or_call_pilot(self):
        event, = replay.packets(self.lines)
        check = Check()
        first = list(check.errors(event,[1,6,24]))
        self.assertEqual(len(first),59+54+36)
        event.pop("hit")
        self.assertEqual(first,list(check.errors(event,[1,6,24])))
        event["rows"][5]["s"]["time"] += 1
        with self.assertRaisesRegex(ValueError,"Nonconsecutive"):
            list(check.errors(event,[1]))

    def test_optional_motion_model_is_bounded_and_stays_on_the_wall(self):
        lua = self.player.lua
        step = lua.execute("""
            local motion=dofile(TEST_ROOT.."/bench/movement.lua")
            return function(x,y,speed,measured,legacy)
                local p={Position=Vector(x,y),Velocity=Vector(0,2),Size=10,MoveSpeed=speed}
                local r={w=15,h=9,blocks={},measured=measured}
                motion.step(p,{mx=0,my=1},r,legacy)
                return p.Position.X,p.Position.Y,p.Velocity.Y
            end
        """)
        self.assertEqual(step(320,280,1.7,True,False),step(320,280,1.7,False,False))
        self.assertEqual(step(320,280,1.3,True,True),step(320,280,1.3,False,True))
        self.assertEqual(step(69.9,280,1,False,False)[:2], (69.9,280))
        x,y,vy = step(69.9,280,1,True,False)
        self.assertEqual(x,70)
        self.assertGreater(y,280)
        self.assertGreater(vy,0)


if __name__=="__main__":
    unittest.main()
