"""CLI regression tests. Run with python -m unittest discover -s tests."""

import codecs
import csv
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "tools" / "summarize.py"


def ep(laser=-1, projectile=-1, start="change", end="loop",
       sprite="gfx/怪物,1.anm2", animation="Fire", state=8, entity="9.2.0"):
    return (f"[INFO] Lua: IP1|EP|{entity}|{sprite}|{animation}|{state}|0|20|"
            f"{laser}|{projectile}|{start}|{end}")


class TestSummary(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.output = self.root / "summary.csv"

    def invoke(self, *logs, flags=()):
        files = []
        for index, lines in enumerate(logs):
            path = self.root / f"log {index}.txt"
            path.write_bytes(("\r\n".join(lines) + "\r\n").encode("utf-8-sig"))
            files.append(path)
        return subprocess.run(
            [sys.executable, str(SCRIPT), *files, "-o", self.output, *flags],
            capture_output=True, encoding="utf-8", errors="replace", cwd=self.root,
        )

    def rows(self):
        self.assertTrue(self.output.read_bytes().startswith(codecs.BOM_UTF8))
        with self.output.open(encoding="utf-8-sig", newline="") as stream:
            return list(csv.DictReader(stream))

    def test_truncation_and_multiple_logs(self):
        run = self.invoke(
            ["noise", ep(0, 19), ep(), ep(19, start="first"), ep(15, 0, end="lost"),
             "Lua: IP1|UNLINKED|laser|2"],
            [ep(5, start="loop", end="change"), ep(projectile=2, end="room"),
             "IP1|UNLINKED|laser|3", "IP1|UNLINKED|projectile|7"],
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("laser=5, projectile=7", run.stderr)
        row, = self.rows()
        self.assertEqual(row["sprite_filename"], "gfx/怪物,1.anm2")
        self.assertEqual(row["complete"], "3")
        for name, expected in (("laser", ["2", "0", "2.5", "5"]),
                               ("projectile", ["1", "19", "19", "19"])):
            self.assertEqual([row[name + suffix] for suffix in
                              ("_count", "_min_tick", "_median_tick", "_max_tick")], expected)
        self.assertEqual((row["truncated"], row["truncated_laser"],
                          row["truncated_projectile"]), ("3", "2", "2"))

    def test_grouping_order_and_filter(self):
        lines = [ep(), ep(0, sprite="other"), ep(0, entity="9.3.0"),
                 ep(2, state=9), ep(1, animation="A", start="first", end="room")]
        self.assertEqual(self.invoke(lines).returncode, 0)
        rows = self.rows()
        self.assertEqual(len(rows), 4)
        truncated, = [row for row in rows if row["animation"] == "A"]
        self.assertEqual(truncated["complete"], "0")
        self.assertEqual(truncated["truncated"], "1")
        self.assertEqual(truncated["laser_min_tick"], "")
        self.assertEqual(self.invoke(lines, flags=["--all"]).returncode, 0)
        rows = self.rows()
        self.assertEqual(len(rows), 5)
        self.assertEqual(rows[-1]["laser_count"], "0")
        self.assertEqual(rows[-1]["truncated"], "0")

    def test_empty_and_malformed(self):
        self.output.write_bytes(b"old")
        run = self.invoke(["IP1|EP|bad", ep(20), ep(projectile=-2), "IP1|UNLINKED|laser|4"])
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("No valid IP1|EP", run.stderr)
        self.assertIn("malformed records: 3", run.stderr)
        self.assertIn("laser=4", run.stderr)
        self.assertEqual(self.output.read_bytes(), b"old")
        run = self.invoke([ep()])
        self.assertEqual(run.returncode, 0)
        self.assertIn("--all", run.stderr)
        self.assertEqual(self.rows(), [])


if __name__ == "__main__":
    unittest.main()
