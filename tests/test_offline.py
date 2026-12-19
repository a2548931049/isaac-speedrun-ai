"""Check the tools against frozen release inputs. Never require a bug in the working code."""
import contextlib
import io
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import benchmark
import attack_lab
from attack_cases import compile_scene, sweep, variants
from attack_log import import_logs
import item_lab
from benchmark import ROOT, cases, run, snapshot
from compare import compare, parse_args, selection
from results import breakdown, counts, fails, pair, show_changes, summary
from samples import FIXTURES, load_samples, read_clock, read_exit
from runtime import runtime

sys.path.insert(0, str(ROOT / "tools"))
from capture_run import Capture, Tail
from run_summary import context, landing_windows, present, summarize
from run_audit import aggregate, audit_run, no_hit
from no_hit_report import render as render_no_hit
from train_lead import samples as lead_samples, fit, validated, export

GAME = ROOT / ".offline/api"
BASE = ROOT / "dist/IsaacSpeedrunAI-1.1.0.zip"
OLD = ROOT / "dist/IsaacSpeedrunAI-1.0.0.zip"


class AttackLabTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.folder = Path(tmp.name)
        cls.mod = cls.folder / "pilot"
        snapshot(attack_lab.BASE, cls.mod)
        cls.pack = {s["id"]: s for s in attack_lab.read(attack_lab.LAB / "cases.json")}

    def simulate(self, inputs, jobs=1):
        trials = [dict(next(variants(s)), scene=i) for i, s in enumerate(inputs)]
        return attack_lab.simulate(GAME, [self.mod, self.mod], [compile_scene(s) for s in inputs], trials, jobs)

    def test_orbit_tracks(self):
        pack = attack_lab.read(attack_lab.LAB / "orbit.json")
        self.assertEqual(sum(len(list(variants(s))) for s in pack),144)
        for s in pack:
            compiled = compile_scene(s, True)
            self.assertEqual(len(compiled["frames"]),16)
            self.assertTrue(any(a.get("parent") for a in s["actors"]))
        self.assertEqual(len(self.simulate(pack)),6)
        fly=next(a for a in pack[0]["actors"] if a.get("parent"))
        for invalid in (fly["id"], -1):
            fly["parent"]=invalid
            with self.assertRaisesRegex(ValueError,"Invalid NPC parent"):
                compile_scene(pack[0])

    def test_no_hit_tracks(self):
        for name, count in (("windows", 168), ("crossfire", 264), ("retreat", 48),
                            ("opening", 150), ("waves", 72), ("approach", 144), ("pursuit", 96),
                            ("fire", 168)):
            pack = attack_lab.read(attack_lab.LAB / (name + ".json"))
            self.assertEqual(sum(len(list(variants(scene))) for scene in pack), count)
            for scene in pack:
                self.assertEqual(len(compile_scene(scene, True)["frames"]), scene["ticks"])
            self.assertEqual(len(self.simulate(pack)), len(pack))
        pack = attack_lab.read(attack_lab.LAB / "waves.json")
        shot = next(a for a in pack[0]["actors"] if a.get("flags", 0) & (1 << 21))
        self.assertGreater(shot["age"], 0)
        shot["age"] = -1
        with self.assertRaisesRegex(ValueError, "Invalid projectile"):
            compile_scene(pack[0])
        burst = attack_lab.read(attack_lab.LAB / "pursuit.json")[2]
        self.assertFalse(compile_scene(burst)["frames"][0][0]["active"])
        burst["actors"][0]["passive"] = "false"
        with self.assertRaisesRegex(ValueError, "Invalid body flags"):
            compile_scene(burst)

    def test_rush_tracks(self):
        pack=attack_lab.read(attack_lab.LAB / "rush.json")
        self.assertEqual(sum(len(list(variants(s))) for s in pack),78)
        self.assertEqual(len(self.simulate(pack)),3)
        final=compile_scene(pack[-1])
        self.assertEqual([final["frames"][i][0]["hp"] for i in (0,6,12)],[18.5,12.1,5.6])
        self.assertEqual(len(final["frames"][-2]),0)
        self.assertEqual(final["frames"][-1][0]["radius"],80)
        pack[-1]["actors"][0]["health"]=[[17,1]]
        with self.assertRaisesRegex(ValueError,"Invalid health change"):
            compile_scene(pack[-1])

    def test_attack_tracks(self):
        pack = list(self.pack.values())
        self.assertEqual(sum(len(list(variants(s))) for s in pack), 342)
        for s in pack:
            original, mirror = compile_scene(s), compile_scene(s, True)
            self.assertEqual(mirror["grid"], [row[::-1] for row in original["grid"]])
            self.assertEqual(len(original["frames"]), s["ticks"])
        a = compile_scene(self.pack["kw073ky3-22010"])
        fly = a["frames"][13][0]
        self.assertEqual((fly["x"], fly["y"], fly["u"], fly["v"]), (337, 270.5, 0, 0))
        beam = compile_scene(self.pack["r1gh1p28-8424"], True)["frames"][12][0]
        self.assertEqual((beam["x"]+beam["u"], beam["y"]+beam["v"], beam["active"]), (0,0,False))
        with self.assertRaises(ValueError):
            list(sweep(self.pack["sky-edge"], [30]))
        with self.assertRaises(ValueError):
            compile_scene(dict(a, player=[1,2,float("nan"),0]))

    def test_controller_sees_no_future_contact_windows(self):
        shifted = list(sweep(self.pack["sky-edge"], [-3, 0, 4]))
        rows = self.simulate(shifted)
        self.assertEqual(rows, self.simulate(shifted, jobs=3))
        def movement(row):
            return [f[:7]+f[9:] for f in row["new"]["trace"]]
        self.assertEqual(movement(rows[0]), movement(rows[2]))
        self.assertNotEqual(rows[0]["new"]["contact"], rows[2]["new"]["contact"])
        self.assertTrue(all(r["change"] is None for r in rows))

    def test_geometry_and_before_input_contact(self):
        def scene(**actor):
            return dict(id="test", ticks=2, speed=1, player=[320,280,0,0], actors=[actor])
        rows = self.simulate([
            scene(kind="beam", r=6, path=[[1,200,280,80,0,2]]),
            scene(kind="beam", r=6, path=[[1,200,280,80,0,2]], axis=[150,0]),
            scene(kind="ring", ring=85, r=7, path=[[1,320,280,0,0]]),
            self.pack["ring-sweep"],
        ])
        self.assertEqual([row["new"]["trace"][0][7] for row in rows[:3]], [24,-16,68])
        self.assertEqual(rows[1]["new"]["contact"], 1)
        self.assertNotIn("escape", rows[1]["new"])
        self.assertEqual(rows[0]["new"]["trace"][0][:7], rows[1]["new"]["trace"][0][:7])
        self.assertIsNone(rows[3]["new"]["contact"])

    def test_witness_reaches_the_end_without_contact(self):
        row, = self.simulate([self.pack["r1gh1p28-8424"]])
        result = row["new"]
        self.assertEqual((row["firstSeen"], result["contact"]), (13, 14))
        alt = result["escape"]
        self.assertEqual(alt["start"], 7)
        self.assertEqual(len(alt["path"]), 14-alt["start"])
        # Check the final point against the measured axis independently.
        x, y = alt["path"][-1]
        distance = abs((x-434)*313+(y-197)*4)/(313**2+4**2)**.5
        self.assertGreater(distance, 26)
        self.assertAlmostEqual(distance-26, alt["margin"], places=4)

    def test_import_needs_loss_and_continuous_entity_identity(self):
        from attack_cases import DEFAULT_GRID
        events = ["1.1.14 loaded", "Seed TEST SEED continued=false",
                  "Visit t1 room=1/1 grid=84 layout=1.2 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0",
                  "Grid t1 width=15 origin=40,120 cells="+"".join(DEFAULT_GRID)]
        for tick, x in [(1,380),(4,350),(6,330)]:
            events.append(f"Trace t{tick} active={tick} uncleared=1 combat=1 peakDry=0 peakStuck=0 replans=0 "
                          "clear=0 pos=320,280 vel=0,0 move=0,0 fire=0,0 action=fight goal=- via=0,0 "
                          f"count=1 dry=0 stuck=0 target=- near=body:96.0,{x},280,0,0 inv=0 nearId=123")
        events.append("Damage t7 amount 1.0 source 96.0 flags 0 at 320,280")
        log = self.folder / "attack.log"
        def archive(lines):
            log.write_text("".join("[Speedrun AI] "+s+"\n" for s in lines), encoding="utf-8")
            return import_logs([log, log])
        self.assertEqual(archive(events), ([], []))
        events.append("Health t7 before=6,0,0 after=5,0,0 at=320,280")
        (case,), rejected = archive(events)
        self.assertEqual(rejected, [])
        self.assertEqual(case["actors"][0]["path"][-1], [7,320,280,0,0])
        events[6] = events[6].replace("nearId=123", "nearId=234")
        accepted, rejected = archive(events)
        self.assertFalse(accepted)
        self.assertEqual(rejected[0]["tick"], 7)

    def test_attack_gate_and_frozen_rerun(self):
        out = self.folder / "report"
        params = [str(GAME), str(ROOT/"dist/IsaacSpeedrunAI-1.1.8.zip"), str(attack_lab.BASE),
                  "--case", "sky-edge", "--variant", "1", "--out", str(out)]
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(attack_lab.main(params), 1)
        report = attack_lab.read(out/"report.json")
        self.assertEqual(report["summary"]["lost"], 1)
        self.assertFalse(attack_lab.blocked("off", report["summary"]))
        self.assertTrue(attack_lab.blocked("strict", report["summary"]))
        self.assertNotIn("/*RESULTS*/", (out/"index.html").read_text(encoding="utf-8"))
        args = attack_lab.parse_args([str(GAME), "--rerun", str(out/"report.json")])
        pack, trials, _ = attack_lab.select(args)
        self.assertEqual(pack, report["pack"])
        self.assertEqual([(r["id"],r["variant"]) for r in trials], [("sky-edge",1)])
        report["cases"][0]["speed"] += .5
        benchmark.save_json(out/"report.json", report)
        with self.assertRaises(ValueError):
            attack_lab.select(args)


class OfflineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.folder = Path(tmp.name)
        cls.mod = cls.folder / "mod"
        snapshot(BASE, cls.mod)
        cls.samples = load_samples()

    def test_samples(self):
        c, e = self.samples["clock"], self.samples["exit"]
        self.assertEqual((c["samples"], c["raised"], c["safe"], c["period"]), (13,60,60,120))
        self.assertEqual([c["phases"][i] for i in (51,53,55,78,80,82)], [11,35,59,59,35,11])
        self.assertEqual((e["x"],e["y"],e["grid"],e["last"]-e["first"]), (320,160,37,90))
        lines = (FIXTURES / "60SN-M19Z-spikes.txt").read_text().splitlines()
        with self.assertRaises(ValueError):
            read_clock(lines[:2])
        with self.assertRaises(ValueError):
            read_clock(lines[:-1]+[lines[-1].replace("51:0,53","51:0,52")])
        with self.assertRaises(ValueError):
            read_exit(["[another mod] Seed 60SN M19Z continued=false"])

    def test_lead_training(self):
        # A constant observed speed of two, with actual motion of one.
        # The target disappears, then a different one starts far away.
        log = self.folder / "lead-test.log"
        lines = ["Seed TEST SEED continued=false",
                 "Visit t1 room=1/1 grid=84 layout=1.1 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"]
        for i in range(120):
            tick = 1+3*i
            x = 10+i*3 if i<60 else 600-i*3
            vx = 2 if i<60 else -2
            lines.append(f"Trace t{tick} active={tick} uncleared={tick} combat={tick} peakDry=0 "
                         "peakStuck=0 replans=0 clear=0 pos=320,280 vel=0,0 move=0,0 fire=0,0 "
                         f"action=fight goal=- via=0,0 count=1 dry=0 stuck=0 target=32.0,8,{x},200,{vx},0,1,1 "
                         f"near=- inv=0 targetId={1+i//60} nearId=0")
        log.write_text("".join("[Speedrun AI] "+x+"\n" for x in lines),encoding="utf8")
        data = lead_samples([log])
        self.assertEqual(len(data["32.0",18]),108)
        model = fit(data)
        self.assertTrue(all(.5<x<.6 for x in model["32.0"]))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(validated(data,model),model)
            self.assertFalse(validated(data,{"32.0":[.95]*3}))
        lua = runtime(GAME,self.mod)
        self.assertEqual(lua.execute(export(model))[32][0][1],model["32.0"][0])

    def test_recording_through_public_callbacks(self):
        lua = runtime(GAME, ROOT / "isaac_speedrun_ai")
        lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
        lines = []
        lua.globals().Isaac.DebugString = lines.append
        lua.execute("""
            local original=include
            function include(name)
                local value=original(name)
                if name=="speedrun_ai.config" then value.logDecisions=true end
                return value
            end
            dofile(MOD_ROOT.."/main.lua")
            local m,p=ModCallbacks,world.p
            local function tick(n)
                for i=1,n do
                    world.time=world.time+1
                    callbacks[m.MC_POST_UPDATE]()
                end
            end
            local function toggle()
                world.tap=Keyboard.KEY_F7
                callbacks[m.MC_POST_RENDER]()
                world.tap=nil
                callbacks[m.MC_POST_RENDER]()
            end
            callbacks[m.MC_POST_GAME_STARTED](nil,false)
            tick(2)
            toggle()
            world.room.clear=false
            world.entities={fakeEntity(EntityType.ENTITY_GAPER,500,280)}
            tick(100)
            local hit=callbacks[m.MC_ENTITY_TAKE_DMG]
            assert(hit(nil,fakePlayer(),1,0,nil)==nil)
            assert(hit(nil,p,1,0,nil)==nil)
            tick(4)
            hit(nil,p,1,4,{Type=9, Variant=2})
            p.red=p.red-1
            tick(1)
            world.entities={}
            world.room.clear=true
            tick(1)
            world.paused=true
            tick(120)
            world.paused=false
            tick(95)
            toggle()
            p.red=3
            tick(60)
            toggle()
            tick(2)
            callbacks[m.MC_POST_NEW_ROOM]()
            tick(3)
            callbacks[m.MC_PRE_GAME_EXIT]()
        """)
        run, = summarize(lines)
        self.assertNotIn("recording_error", run)
        self.assertEqual([s["active"] for s in run["segments"]], [201, 2, 3])
        self.assertEqual([s["reason"] for s in run["segments"]], ["off", "room", "exit"])
        self.assertEqual(run["result"], "exit")
        first = run["segments"][0]
        self.assertEqual((first["uncleared"], first["combat"], first["peakDry"]), (105, 105, 104))
        self.assertEqual((len(run["damage"]), len(run["losses"])), (2, 1))
        self.assertEqual((run["losses"][0]["lost"], run["losses"][0]["nearby_source"]), (1, "9.2"))
        self.assertEqual([row["tick"] for row in first["before_loss"]], list(range(147,207)))
        self.assertTrue(all(row["aim"].endswith("/500280") for row in first["before_loss"]))
        self.assertNotIn("before_loss", run["segments"][1])
        # The fake player does not move, even with active movement commands.
        self.assertEqual({event["kind"] for event in run["issues"]}, {"dry", "idle", "blocked"})
        with contextlib.redirect_stdout(io.StringIO()) as output:
            present(run)
            context(run, run["damage"][1]["tick"])
        self.assertIn("9.2", output.getvalue())
        self.assertIn("10.0,7.0,500,280", output.getvalue())
        self.assertTrue(first["dry_window"]["samples"] > 0)

        # The same two rooms can alternate with almost no movement obstruction.
        # Count the whole episode once, and never join visits across F7.
        seed = next(line for line in lines if "] Seed " in line)
        visit = next(line for line in lines if "] Visit " in line)
        trace = next(line for line in lines if "] Trace " in line)
        leave = next(line for line in lines if "reason=room" in line)
        loop = [seed, "[Speedrun AI] ON"]
        for n in range(7):
            loop.extend([visit.replace("room=1/0", f"room=5/{20+n%2}"), trace, leave])
        record, = summarize(loop)
        self.assertEqual([(i["kind"], i["transitions"]) for i in record["issues"]], [("loop", 6)])
        loop[11:11] = ["[Speedrun AI] OFF", "[Speedrun AI] ON"]
        record, = summarize(loop)
        self.assertEqual(record["issues"], [])

    def test_probe_archive_and_room_identity(self):
        visit = (" room=1/1 grid=84 layout=1.2 frame=1 hp=6,0,0 build=tears "
                 "speed=1 dmg=3.5 delay=11 fly=0")
        leave = " reason=room active=3 uncleared=3 combat=3 peakDry=0 peakStuck=0 replans=0"
        lines = [
            "[Speedrun AI] Seed TEST SEED continued=false",
            "IP1|TEAR|1|1/1|never archive this",
            "[Speedrun AI] ON",
            "[INFO] - Lua Debug: IP1|SPAWN|10|10/11|61.0.0|310,350|2,1|8/12|43|0",
            "[Speedrun AI] Visit t10" + visit,
            "[INFO] - Lua Debug: IP1|SPAWN|10|9/11|61.0.0|305,398|0,0|8/12|43|0",
            "IP1|SHOT|11|43.0.0|Attack|3|laser|2|8/12",
            "IP1|EP|43.0.0|file|Attack|4|1|5|2|-1|change|loop",
            "IP1|HP|12|10/11|61.0.0|7|3.5",
            "[another mod] IP1|TEAR|12|never archive this",
            "[Speedrun AI] Leave t12" + leave,
            "IP1|NPC|18|9/11|61.0.0|Fly|1|3|4|400,280|0,1|-|-|-",
            "[Speedrun AI] Visit t20" + visit,
            "IP1|ITEM|wait_over|21|9/11|33|0|1|0",
            "[Speedrun AI] IP1|DECISION|21|9/11|33|SELECT|goal=p:11:100:33",
            "IP1|TEAR|22|70/80|310,300|0,10|3/4|1.0.0",
            "IP1|SHOT|bad",
            "[Speedrun AI] Leave t22" + leave,
            "[Speedrun AI] OFF",
            "IP1|TEAR|25|70/80|never archive this",
            "[Speedrun AI] Exit",
        ]
        cap = Capture(self.folder / "probe")
        self.assertTrue(cap.append(lines))
        data = cap.path.read_text(encoding="utf-8")
        self.assertNotIn("never archive", data)
        self.assertIn("IP1|EP|43.0.0", data)
        run, = summarize(data.splitlines())
        self.assertEqual(run["invalid_probe"], 1)
        events = run["probe"]
        self.assertEqual([e.get("visit") for e in events], [1,1,1,1,None,2,2,2])
        self.assertEqual([e["key"] for e in events], ["10/11","9/11","8/12","10/11","9/11","9/11","9/11","70/80"])
        with contextlib.redirect_stdout(io.StringIO()) as output:
            context(run, 21)
        self.assertIn("wait_over", output.getvalue())
        self.assertIn("SELECT", output.getvalue())
        self.assertNotIn("SPAWN", output.getvalue())

    def test_landing_events(self):
        def event(tag, t, key, *fields):
            return dict(tick=t, event=tag, key=key, fields=fields)
        def npc(t, collision, frame):
            return event("NPC", t, "x", "43.0.1", "JumpDown", str(frame), "7", str(collision), "240,320")
        rows = [
            npc(100,0,1), npc(101,0,3),
            event("TEAR",116,"t","-","-","p","1.0.0"),
            event("TEAR",117,"f","-","-","q","3.0.0"),
            event("TEAR",122,"u","-","-","p","1.0.0"),
            npc(122,4,34), npc(124,4,37),
            event("SPAWN",123,"a","61.0.0","320,220","-","x"),
            event("SPAWN",123,"b","61.0.0","320,210","-","y"),
            event("HP",124,"y","43.0.1","500","495"),
            event("HP",126,"x","43.0.1","500","496"),
            npc(150,0,1), npc(172,4,34),
            event("HP",213,"x","43.0.1","496","490"),
        ]
        a,b=landing_windows(rows)
        self.assertEqual((a["air"],a["tear_before"],a["hp_after"]), (22,6,4))
        self.assertEqual(a["adds"], [dict(tick=123,key="a",position="320,220")])
        self.assertEqual((b["tear_before"],b["hp_after"],b["adds"]), (None,None,[]))
        self.assertEqual(landing_windows([npc(1,0,1),event("SPAWN",2,"x","43.0.1","-","-","-"),npc(3,4,34)]), [])

    def test_pickup_decision_log(self):
        lua = runtime(GAME, ROOT / "isaac_speedrun_ai")
        lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
        lines = []
        lua.globals().Isaac.DebugString = lines.append
        lua.execute("""
            local original=include
            function include(name)
                local v=original(name)
                if name=="speedrun_ai.config" then v.startEnabled,v.logDecisions=true,true end
                return v
            end
            dofile(MOD_ROOT.."/main.lua")
            local m=ModCallbacks
            callbacks[m.MC_POST_GAME_STARTED](nil,false)
            local item=fakeEntity(EntityType.ENTITY_PICKUP,400,280)
            item.Variant,item.SubType=PickupVariant.PICKUP_COLLECTIBLE,CollectibleType.COLLECTIBLE_20_20
            item.ptr,item.InitSeed,item.Wait=1234,99,88
            world.entities={item}
            for t=1,27 do
                world.time=t
                if t==10 then item.Wait=0 end
                if t==14 then
                    world.room.clear=false
                    world.entities[2]=fakeEntity(EntityType.ENTITY_GAPER,500,280)
                end
                if t==17 then world.room.clear=true world.entities[2]=nil end
                callbacks[m.MC_POST_UPDATE]()
            end
            callbacks[m.MC_PRE_GAME_EXIT]()
        """)
        run, = summarize(lines)
        self.assertNotIn("recording_error",run)
        rows = [e for e in run["probe"] if e["key"]=="1234/99"]
        self.assertEqual([r["fields"][1] for r in rows], ["WAIT","SELECT","COMBAT","SELECT"])
        self.assertIn("wait=88", rows[0]["fields"][2])
        self.assertEqual(run["acquired"], [])

    def test_item_replay_via_public_callbacks(self):
        # Change a resource while a pedestal remains in view. Each Offer1
        # must be independently replayable; unrelated log lines are ignored.
        lua = runtime(GAME, ROOT / "isaac_speedrun_ai")
        lua.execute((ROOT / "tests/00_environment.lua").read_bytes())
        lines = []
        lua.globals().Isaac.DebugString = lines.append
        lua.execute("""
            local original=include
            function include(name)
                local v=original(name)
                if name=="speedrun_ai.config" then v.startEnabled,v.logDecisions=true,true end
                return v
            end
            dofile(MOD_ROOT.."/main.lua")
            local m,p=ModCallbacks,world.p
            callbacks[m.MC_POST_GAME_STARTED](nil,false)
            local e=fakeEntity(EntityType.ENTITY_PICKUP,400,280)
            e.Variant,e.SubType,e.Price=PickupVariant.PICKUP_COLLECTIBLE,397,15
            world.entities,world.room.kind,world.level.stage={e},RoomType.ROOM_SHOP,6
            p.items[245],p.Damage,p.red,p.maxRed,p.soul,p.coins=true,2.8,4,8,5,14
            p.TearFlags=TearFlags.TEAR_PIERCING | TearFlags.TEAR_SPECTRAL
            for i=1,20 do
                world.time=i
                if i==10 then p.coins=15 end
                callbacks[m.MC_POST_UPDATE]()
            end
            callbacks[m.MC_PRE_GAME_EXIT]()
        """)
        self.assertFalse(any("Recording stopped" in l or "Disabled after" in l for l in lines))
        cap=Capture(self.folder/"itemlogs")
        cap.append(lines)
        replay, stats=item_lab.read_logs([cap.path, cap.path.parent])
        self.assertTrue(stats)
        self.assertEqual([r[4][0] for r in replay],[False,True])
        x=replay[0][2]
        self.assertEqual((x["held"],x["flags"],x["treasure"],x["maxRed"]),([245],6,0,8))
        fresh=item_lab.Policy(GAME,ROOT/"isaac_speedrun_ai",self.folder/"item-replay")
        rows=item_lab.compare([fresh,fresh],replay)
        self.assertEqual(item_lab.summary(rows)["new_mismatch"],0)
        broken=next(l for l in lines if "Offer1 " in l).split("Offer1 ",1)[1]
        with self.assertRaises(ValueError):
            item_lab.parse_offer("Offer1 "+broken.rsplit(" ",1)[0])
        only_log={"profiles":{"basic":{}},"offers":{},"checks":[]}
        imported=list(item_lab.cases(only_log,[cap.path]))
        self.assertEqual(sum(r[0]=="实录道具试算" for r in imported),1)

    def test_item_lab_gates_and_output(self):
        out=self.folder/"item-report"
        base=str(ROOT/"isaac_speedrun_ai")
        args=[str(GAME),base,base,"--out",str(out)]
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(item_lab.main(args),0)
            report=json.loads((out/"report.json").read_text(encoding="utf-8"))
            stats=report["summary"]
            self.assertEqual(stats["before"],stats["checks"])
            self.assertGreater(stats["checks"],30)
            self.assertEqual(stats["status"],{"不变":stats["rows"]})
            self.assertEqual(stats["groups"]["组合扫描"],stats["items"]*18*3)
            self.assertNotIn("/*RESULTS*/",(out/"index.html").read_text(encoding="utf-8"))
            self.assertTrue((out/"decisions.csv").exists())
            small=self.folder/"custom.json"
            small.write_text(json.dumps(dict(profiles={},offers={"313":[1,4]},
                checks=[["intentionally wrong",313,{"coins":0,"price":15},"take"]])))
            self.assertEqual(item_lab.main(args+["--pack",str(small)]),1)
            self.assertEqual(item_lab.main(args+["--pack",str(small),"--gate","regressions"]),0)
            self.assertEqual(item_lab.main(args+["--pack",str(small),"--gate","off","--verify-log"]),1)

    def test_offer_audit_keeps_visits_separate(self):
        visit = " room=1/3 grid=82 layout=4.41 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"
        leave = " active=8 uncleared=0 combat=0 peakDry=0 peakStuck=0 replans=0"
        lines = ["Seed TEST SEED continued=false", "Visit t1"+visit,
                 "Item 644 price 0 score 33 eligible q at=320,360", "1 / 3  reroll    item",
                 "Item 456 price 0 score 43 eligible q at=320,360", "Acquired 456",
                 "Item 508 price 0 score 50 blocked rocks at=200,280",
                 "Item 327 price 0 score 90 eligible q at=280,360 group=1 key=3/1",
                 "Item 328 price 0 score 100 eligible q at=360,360 group=1 key=4/2", "Acquired 328",
                 "Leave t8 reason=room"+leave, "Visit t10"+visit,
                 "Item 328 price 0 score 100 eligible q at=360,360 group=1 key=4/2",
                 "Item 328 price 0 score 100 eligible q at=360,360 group=1 key=4/2",
                 "Item 644 price 0 score 50 eligible q at=200,280",
                 "IP1|DECISION|12|2/3|644|COOLDOWN|goal=- group=0 price=0",
                 "Item 262 price 0 score 24 skip 补充护心 at=320,360",
                 "Item 81 price -2 score 19 skip 不宜交易 at=280,320 key=3/4 group=0",
                 "IP1|DECISION|13|3/4|81|REJECT|goal=p:42:100:79 group=0 price=-2", "Acquired 81",
                 "Leave t17 reason=end"+leave, "Win at tick 18"]
        run, = summarize("[Speedrun AI] "+s for s in lines)
        self.assertEqual([o["outcome"] for o in run["item_review"]],
                         ["rerolled","acquired","blocked","alternative","acquired","review","cooldown","threshold","acquired"])
        self.assertEqual(audit_run(run)["review"], [262,328])
        self.assertEqual(audit_run(run)["rejected_acquisitions"], [81])

    def test_whole_run_metrics(self):
        def attempt(outcome, continued=False, off=False):
            lines = ["1.1.5 loaded", "Seed TEST SEED continued="+str(continued).lower(),
                     "Visit t1 room=1/1 grid=84 layout=1.2 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0",
                     "Damage t2 amount 1 source 68.1 flags 8", "Health t2 before=6,0,0 after=5,0,0 at=200,200",
                     "Damage t3 amount 1 source 68.1 flags 8",  # no observed loss
                     "Damage t7 amount 1 source 0.0 flags 1024", "Health t7 before=5,0,0 after=4,0,0 at=200,200",
                     "Health t9 before=4,0,0 after=3,0,0 at=200,200",
                     "Leave t95 reason=end active=95 uncleared=93 combat=93 peakDry=92 peakExposed=20 peakStuck=0 replans=0"]
            if off:
                lines.append("OFF")
            lines.append(outcome)
            run, = summarize("[Speedrun AI] "+s for s in lines)
            return audit_run(run)
        good = attempt("Win at tick 120")
        self.assertEqual((good["hits"],good["payments"],good["unknown"],good["losses"]),(1,1,1,3))
        self.assertEqual((good["hit_half_hearts"],good["half_hearts"]),(1,3))
        self.assertEqual((good["dry_rooms"],good["peak_exposed"]),(1,20))
        others = [attempt("Exit"), attempt("Win at tick 500",True), attempt("Win at tick 120",off=True)]
        self.assertIsNone(aggregate(others)["1.1.5"]["win_rate"])
        results = aggregate([good,attempt("Game over at tick 180"),*others])["1.1.5"]
        self.assertEqual((results["win_rate"],results["mean_seconds"],results["win_seconds"]),(0.5,5,4))
        self.assertEqual((results["excluded"],results["no_loss_wins"]),(3,0))
        self.assertEqual((results["combat_visits"],results["no_loss_visits"],results["late_visits"]),(2,0,0))

    def test_combat_visits_include_post_clear_losses(self):
        visit=" grid=84 layout=1.2 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"
        leave=" reason=room active=15 uncleared=10 combat=8 peakDry=0 peakStuck=0 replans=0"
        lines=["Seed TEST SEED continued=false", "Visit t1 room=1/1"+visit,"Leave t15"+leave,
               "Visit t16 room=7/1"+visit,"Health t30 before=6,0,0 after=5,0,0 at=200,200","Leave t30"+leave,
               "Visit t31 room=7/1"+visit,"Leave t45"+leave,
               "Visit t46 room=7/2"+visit,"Leave t60"+leave.replace("combat=8","combat=0")]
        run,=summarize("[Speedrun AI] "+s for s in lines)
        row=audit_run(run)
        self.assertEqual((row["combat_visits"],row["no_loss_visits"]),(3,2))
        self.assertEqual((row["late_visits"],row["late_no_loss_visits"]),(2,1))

    def test_no_hit_requires_a_complete_clean_route(self):
        lines = ["1.1.21 loaded", "Seed TEST SEED continued=false"]
        totals = " active=1 uncleared=0 combat=1 peakDry=0 peakStuck=0 replans=0"
        for t, floor in enumerate((1, 2, 3, 4, 5, 6, 7, 8, 10), 1):
            layout = "5.1" if floor in (6, 8, 10) else "1.2"
            lines.extend([
                f"Visit t{t} room={floor}/0 grid=84 layout={layout} frame=1 hp=6,0,0 "
                "build=tears speed=1 dmg=3.5 delay=11 fly=0",
                f"Trace t{t}{totals} clear=1 count=0 dry=0 stuck=0 inv=0 pos=200,200 "
                "move=0,0 fire=0,0 action=finish target=- near=- via=0,0 goal=-",
                f"Leave t{t} reason={'end' if floor==10 else 'room'}{totals}"])
        lines.append("Win at tick 10")
        data = "\n".join("[Speedrun AI] " + s for s in lines)
        result = no_hit(data)
        self.assertTrue(result["verified"])
        run, = summarize(data.splitlines())
        html = render_no_hit(data, result, run)
        payload = json.loads(html.split('type="application/json">', 1)[1].split('</script>', 1)[0])
        self.assertEqual(len(payload["rooms"]), 9)
        self.assertEqual(payload["rooms"][-1]["frames"][0][:4], [9, 200, 200, "finish"])
        self.assertEqual(payload["rooms"][-1]["delay"], "11")
        with self.assertRaises(ValueError):
            render_no_hit(data, dict(result, verified=False), run)
        for altered in (
            data.replace("continued=false", "continued=true"),
            data.replace("Win", "Game over"),
            data.replace("room=10/", "room=9/"),
            data.replace("Trace t4", "Missing t4"),
            data.replace("Trace t4", "1.1.22 loaded\n[Speedrun AI] Trace t4"),
            data.replace("hp=6", "hp=5", 2).replace("hp=6", "hp=4", 1),
            data + "\n[Speedrun AI] Damage t2 amount 1 source 9.0 flags 0",
            data + "\n[Speedrun AI] OFF", data + "\n[Training] rate=7 tick=0",
            data + "\n[Arena] begin", data + "\nError in callback"):
            self.assertFalse(no_hit(altered)["verified"])
        with self.assertRaises(ValueError):
            no_hit(data + "\n" + data)

    def test_cost_of_acquired_item(self):
        visit=" grid=84 layout=1.2 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"
        lines=["Seed TEST SEED continued=false", "Visit t1 room=1/1"+visit,
               "Damage t2 amount 1 source 802.0 flags 0","Health t2 before=6,0,0 after=5,0,0 at=200,200",
               "Acquired 565", "Visit t5 room=1/2"+visit,
               "Damage t7 amount 1 source 802.1 flags 0","Health t7 before=5,0,0 after=4,0,0 at=200,200"]
        run,=summarize("[Speedrun AI] "+s for s in lines)
        self.assertEqual(audit_run(run)["item_loss_ticks"],{"565":[7]})
        self.assertEqual(audit_run(run)["sources"],{"802.0":1,"802.1":1})
        run["acquired"].clear()
        self.assertEqual(audit_run(run)["item_loss_ticks"],{})

    def test_stalled_attempt_does_not_disappear_on_exit(self):
        lines = ["1.1.6 loaded", "Seed TEST SEED continued=false",
                 "Visit t1 room=1/9 grid=85 layout=1.347 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"]
        totals = " active={0} uncleared={0} combat={0} peakDry={0} peakStuck=0 replans=0"
        for tick in range(1,2702,3):
            lines.append(f"Trace t{tick}"+totals.format(tick)+
                         " clear=0 pos=258,403 vel=0,0 move=0.00,0.00 fire=1,0 action=flank goal=- via=0,0"
                         f" count=2 dry={tick} stuck=0 target=12.0,10,320,360,0,0,1,0 near=- inv=0")
        lines += ["Leave t2701 reason=exit"+totals.format(2701), "Exit"]
        run, = summarize("[Speedrun AI] "+s for s in lines)
        timeout = audit_run(run)
        self.assertEqual((timeout["result"],timeout["excluded"],timeout["ticks"]),("timeout",None,None))
        stats = aggregate([timeout])["1.1.6"]
        self.assertEqual((stats["win_rate"],stats["timeouts"],stats["mean_seconds"]),(0,1,None))
        run["segments"][0]["trace"][20]["pos"][0] += 50
        self.assertEqual(audit_run(run)["excluded"],"unfinished")

    def test_clear_room_door_loop_requires_repeated_evidence(self):
        lines = ["1.1.10 loaded", "Seed TEST SEED continued=false",
                 "Visit t1 room=1/9 grid=85 layout=1.240 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"]
        totals = " active={} uncleared=0 combat=0 peakDry=0 peakStuck=0 replans={}"
        for t in range(1,2702,3):
            east = (t//210)%2
            x = 560 if east else 80
            lines.append(f"Trace t{t}"+totals.format(t,t//210)+
                         f" clear=1 pos={x},278 vel=0,0 move=0.00,0.00 fire=0,0 action=boss goal=d:9:{east*2}"
                         f" via={x},280 count=0 dry=0 stuck=0 target=- near=- inv=0")
        lines += ["Leave t2701 reason=exit"+totals.format(2701,12), "Exit"]
        run, = summarize("[Speedrun AI] "+s for s in lines)
        self.assertEqual(audit_run(run)["result"],"timeout")
        trace = run["segments"][0]["trace"]
        for row,key,value in [(trace[-1],"replans",5),(trace[30],"count",1),
                              (trace[44],"clear",0),(trace[600],"goal","p:12:100:45")]:
            old=row[key]
            row[key]=value
            self.assertEqual(audit_run(run)["excluded"],"unfinished")
            row[key]=old
        for row in trace:
            row["goal"]="d:9:2"
        self.assertEqual(audit_run(run)["excluded"],"unfinished")

    def test_stalled_uncleared_room_without_foes(self):
        lines=["1.1.15 loaded","Seed TEST SEED continued=false",
               "Visit t1 room=1/1 grid=21 layout=1.703 frame=1 hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0"]
        totals=" active={0} uncleared={0} combat=0 peakDry=0 peakStuck=0 replans=0"
        for t in range(1,5402,3):
            lines.append(f"Trace t{t}"+totals.format(t)+
                         " clear=0 pos=80,280 vel=0,0 move=0.00,0.00 fire=0.00,0.00 action=wait goal=-"
                         " via=0,0 count=0 dry=0 stuck=0 target=- near=- inv=0")
        lines+=["Leave t5401 reason=exit"+totals.format(5401),"Exit"]
        run,=summarize("[Speedrun AI] "+line for line in lines)
        self.assertEqual(audit_run(run)["result"],"timeout")
        trace=run["segments"][0]["trace"]
        for key,value in (("count",1),("action","waitSpikes"),("goal","plate:42"),("move","0,1"),("fire","1,0")):
            old=trace[15][key]
            trace[15][key]=value
            self.assertEqual(audit_run(run)["excluded"],"unfinished")
            trace[15][key]=old
        trace.pop(100)
        self.assertEqual(audit_run(run)["excluded"],"unfinished")

    def test_single_run_capture_and_old_logs(self):
        log = self.folder / "game.log"
        log.write_bytes(b"old lines\n" * 20)
        tail = Tail(log)
        capture = Capture(self.folder / "runs")
        self.assertFalse(tail.read())
        log.write_bytes(b"[Speedrun AI] Seed TEST SEED continued=false\r\n[Speedrun AI] O")
        self.assertFalse(capture.append(tail.read()))
        self.assertIsNone(capture.path)
        with log.open("ab") as out:
            out.write(b"N\r\n[another mod] private\n[INFO] - Lua Debug: [Speedrun AI] 1 / 2  wait\n"
                      b"[INFO] - Adding collectible 141 (Pageant Boy) to player 0 (private)\n"
                      b"[INFO] - Adding collectible 99 (other) to player 1 (private)\n"
                      b"[Speedrun AI] Disabled after error: private path\n[Speedrun AI] Exit\n"
                      b"[Speedrun AI] Seed NEXT SEED continued=false\n")
        self.assertTrue(capture.append(tail.read()))
        data = capture.path.read_text(encoding="utf-8")
        self.assertNotIn("private", data)
        self.assertNotIn("NEXT", data)
        old, = summarize(data.splitlines())
        self.assertEqual([item["id"] for item in old["acquired"]], [141])
        self.assertEqual((old["result"], old["visits"], old["toggles"]["ON"]), ("error", ["1/2"], 1))
        old, = summarize((FIXTURES / "60SN-M19Z-exit.txt").read_text(encoding="utf-8").splitlines())
        self.assertEqual(old["rooms"]["2/0"]["samples"], 3)

    def test_suite_ids(self):
        for name, size in (("smoke",17),("routes",200),("cycle",960),("full",1208),
                             ("holdout",216),("explore",472),("bosses",312),("windows",252),("mechanics",370),
                             ("loadouts",480),("escape",456),("lab",4006)):
            self.assertEqual(len(set(cases(name))),size)
        lab = parse_args([str(GAME),"--audit","--suite","lab"])
        self.assertEqual(lab.versions[0],benchmark.LAB_BASE)
        self.assertEqual(len(selection(lab)),4006)
        self.assertTrue(set(cases("escape")).issubset(selection(lab)))
        self.assertIn(("volley",157),selection(lab))
        self.assertIn(("sky",48),selection(lab))
        self.assertFalse(set(cases("full")) & set(cases("holdout")))
        self.assertFalse(set(cases("full")) & set(cases("bosses")))

    def test_exploration_and_key_control(self):
        batch = [("spike-lab", n) for n in (1,136,145,153,169,177,235,296)]
        batch += [("key-lab",1), ("lanes",13)] + [("gear",n) for n in (1,2,3)]
        rows = run(GAME,self.mod,batch,self.samples,4)
        self.assertEqual([r["speed"] for r in rows[:2]], [0.65,2])
        self.assertEqual([r["mutation"] for r in rows[2:4]], ["flip-x","flip-y"])
        self.assertTrue(rows[4]["mutation"].startswith("add-"))
        self.assertEqual(rows[5]["mutation"],"remove-71")
        self.assertEqual((rows[6]["period"],rows[7]["radius"]),(96,14))
        self.assertTrue(rows[8]["referenceClear"] and rows[8]["keyViolation"])
        self.assertEqual(len({r["loadout"] for r in rows[-3:]}),3)
        self.assertEqual(len({r["room"] for r in rows[-3:]}),1)
        for row, case in zip(rows, batch):
            other, = run(GAME,self.mod,[case],self.samples)
            row.pop("ms")
            other.pop("ms")
            self.assertEqual(row,other)

    def test_lab_battle_uses_purchased_items(self):
        with TemporaryDirectory(dir=self.folder) as root:
            mod = Path(root)/"current"
            snapshot(ROOT/"isaac_speedrun_ai",mod)
            trials = [("bundle",n) for n in (1,49,97)]
            rows = run(GAME,mod,trials,self.samples,1)
            for row in rows:
                self.assertTrue(row["clear"] and not row["timeout"])
                self.assertEqual(row["buyTicks"]+row["fightTicks"],row["ticks"])
                self.assertGreater(row["hits"],0)
            self.assertEqual(set(rows[1]["taken"].split("/")),{"245","397"})
            self.assertEqual(set(rows[2]["taken"].split("/")),{"245","50"})
            self.assertNotEqual(rows[1]["hits"],rows[2]["hits"])
            paired=pair(rows,rows,parse_args([str(GAME),"--audit","--suite","lab"]))
            self.assertEqual(paired[1]["oldFightTicks"],rows[1]["fightTicks"])
            with contextlib.redirect_stdout(io.StringIO()):
                trial, = run(GAME,mod,[trials[1]],self.samples,trace=True)
            trace = trial["trace"]
            self.assertEqual(trace[-1]["tick"],trial["ticks"])
            self.assertEqual(trace[trial["buyTicks"]]["part"],"battle")
            self.assertIn("397,",trace[0]["offers"])
            self.assertEqual(trace[-1]["offers"],"")

    def test_rank_and_classification(self):
        args = parse_args([str(GAME),str(OLD),str(BASE),"--slow","50"])
        good = dict(scene="pursuit",seed=1,speed=1,clear=True,ticks=10,damage=0,shots=3,hits=1,
                    room="open",loadout="standard")
        a = [dict(good,seed=i) for i in range(1,6)]
        a[1].update(damage=1)
        b = [dict(row,ticks=t) for row,t in zip(a,[600,12,9,10,42])]
        b[0].update(clear=False,timeout=True)
        b[1].update(damage=2)
        b[2].update(damage=1)
        diffs = pair(a,b[::-1],args)
        self.assertEqual(counts(diffs),dict(newFailure=1,newDamage=1,lost=2,gained=0,
                                           faster=1,increased=2,tied=1,slower=0))
        self.assertEqual({r["dimension"] for r in breakdown(a,b,diffs)},{None,"room","loadout","speed"})
        with contextlib.redirect_stdout(io.StringIO()) as output:
            show_changes(diffs)
        ranking = output.getvalue().split("Largest slowdowns")[1]
        self.assertLess(ranking.index("#5 "),ranking.index("#2 "))
        self.assertNotIn("#1 ",ranking)
        self.assertIn("--slow 50",diffs[0]["replay"])
        with self.assertRaises(ValueError):
            pair([good],[dict(good,loadout="changed")],args)

    def test_release_slowdown(self):
        old = self.folder / "old"
        snapshot(OLD,old)
        left,right = [run(GAME,mod,[("pursuit",1017)],self.samples) for mod in (old,self.mod)]
        row, = pair(left,right,parse_args([str(GAME),str(OLD),str(BASE)]))
        self.assertEqual((row["before"],row["after"],row["delta"]),(115,156,41))
        self.assertTrue(row["slower"])

    def test_closed_loop_and_parallel_order(self):
        cases_to_run = [("budget",i) for i in (1,2,3)] + [("spikes",13),("spikes-back",13)]
        serial, parallel = [run(GAME, self.mod, cases_to_run, self.samples, jobs) for jobs in (1,4)]
        for row in serial+parallel:
            row.pop("ms")
        self.assertEqual(serial,parallel)
        self.assertEqual([r["clear"] for r in serial[:3]], [True,False,True])
        self.assertEqual((serial[0]["bombsSpent"],serial[1]["wait"],serial[2]["keysSpent"]), (1,600,2))
        self.assertEqual((serial[3]["damage"],serial[4]["contact"]), (0,209))

    def test_pairing_gates_and_timeouts(self):
        args = parse_args([str(GAME),"--audit"])
        good = dict(scene="waves",seed=1,speed=1,clear=True,ticks=40,damage=0,shots=3,hits=1)
        bad = dict(good,clear=False,timeout=True,ticks=600)
        hit = dict(good,seed=2,damage=1)
        rows = pair([good,hit],[dict(hit,damage=0),bad],args)
        self.assertTrue(rows[0]["lost"] and rows[1]["gained"])
        self.assertTrue(fails("regressions",rows))
        self.assertFalse(fails("off",rows))
        self.assertFalse(fails("regressions",pair([bad],[bad],args)))
        self.assertTrue(fails("strict",pair([bad],[bad],args)))
        self.assertTrue(fails("performance",pair([good],[dict(good,ticks=55)],args)))
        self.assertFalse(fails("performance",pair([good],[dict(good,ticks=54)],args)))
        self.assertEqual(summary([good,bad])["mean"],320)
        self.assertEqual(summary([good,bad])["p95"],600)
        with self.assertRaises(ValueError):
            pair([good],[hit],args)
        with self.assertRaises(ValueError):
            pair([good,good],[good],args)

    def test_reports_cache_and_rerun(self):
        out = self.folder / "paired results"
        args = parse_args([str(GAME),str(OLD),str(BASE),"--audit","--scenes","waves",
                           "--start","1002","--count","1","--csv",str(out)])
        def checked():
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(compare(args),1)
            return json.loads((out / "report.json").read_text(encoding="utf-8"))
        with patch.object(benchmark,"CACHE",self.folder / "testcache"):
            result = checked()
            self.assertFalse(result["versions"][0]["cached"])
            self.assertTrue(checked()["versions"][0]["cached"])
            self.assertFalse(checked()["versions"][1]["cached"])
            args.fresh = True
            self.assertFalse(checked()["versions"][0]["cached"])
            args.fresh, args.trace = False, True
            result = checked()
            self.assertFalse(result["versions"][0]["cached"])
        self.assertEqual(result["cases"][0]["firstChange"],1)
        self.assertIn("--start 1002 --count 1 --trace",result["cases"][0]["replay"])
        self.assertIn("IsaacSpeedrunAI-1.1.0.zip",result["cases"][0]["replay"])
        self.assertEqual(len(result["traces"][0]["old"]),74)
        self.assertNotIn("__REPORT__",(out/"index.html").read_text(encoding="utf-8"))
        self.assertTrue((out/"2-waves-1002-trace.csv").is_file())
        rerun = parse_args([str(GAME),"--rerun",str(out/"report.json")])
        self.assertEqual(selection(rerun),[("waves",1002)])


if __name__ == "__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        GAME = Path(sys.argv.pop(1))
    unittest.main(verbosity=2)
