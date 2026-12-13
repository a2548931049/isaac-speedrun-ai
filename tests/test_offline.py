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
from benchmark import ROOT, cases, run, snapshot
from compare import compare, parse_args, selection
from results import fails, pair, summary
from samples import FIXTURES, load_samples, read_clock, read_exit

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

    def test_suite_ids(self):
        for name, size in (("smoke",17),("routes",200),("cycle",960),("full",1208),("holdout",216)):
            self.assertEqual(len(set(cases(name))),size)
        self.assertFalse(set(cases("full")) & set(cases("holdout")))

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
