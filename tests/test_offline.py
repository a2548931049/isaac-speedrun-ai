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
import item_lab
from benchmark import ROOT, cases, run, snapshot
from compare import compare, parse_args, selection
from results import breakdown, counts, fails, pair, show_changes, summary
from samples import FIXTURES, load_samples, read_clock, read_exit
from runtime import runtime

sys.path.insert(0, str(ROOT / "tools"))
from capture_run import Capture, Tail
from run_summary import context, landing_windows, present, summarize
from run_audit import aggregate, audit_run
from train_lead import samples as lead_samples, fit, validated, export

GAME = ROOT / ".offline/api"
BASE = ROOT / "dist/IsaacSpeedrunAI-1.1.0.zip"
OLD = ROOT / "dist/IsaacSpeedrunAI-1.0.0.zip"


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
            hit(nil,fakePlayer(),1,0,nil)
            hit(nil,p,1,0,nil)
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
