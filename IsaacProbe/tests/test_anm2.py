"""Synthetic XML only. Run with python -m unittest discover -s tests."""

import csv
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "tools" / "anm2_index.py"
ACTOR = """<AnimatedActor>
  <Content><Events><Event Id="3" Name="测试,音效"/></Events></Content>
  <Animations>
    <Animation Name="Windup"><Triggers>
      <Trigger EventId="3" AtFrame="0"/><Trigger EventId="3" AtFrame="8"/>
    </Triggers></Animation>
    <Animation Name="Wait"/>
    <Animation Name="Other"><Triggers><Trigger EventId="9" AtFrame="x"/></Triggers></Animation>
  </Animations>
</AnimatedActor>"""


class AnimationIndexTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for subdir in ["main", "extra", "last"]:
            (self.root / subdir / "Gfx" / "actors").mkdir(parents=True)

    def write(self, relative, xml):
        (self.root / relative).write_text(xml, encoding="utf-8")

    def run_index(self, *args, success=True):
        output = subprocess.run(
            [sys.executable, str(SCRIPT), "main", *args],
            cwd=self.root, capture_output=True, text=True,
        )
        self.assertEqual(output.returncode == 0, success, output.stderr)
        return output.stderr

    def rows(self, filename="anm2_index.csv"):
        with (self.root / filename).open(encoding="utf-8-sig", newline="") as stream:
            return list(csv.DictReader(stream))

    def test_case_separators_fallback_and_repeated_events(self):
        self.write("main/Entities2.XML", r"""<entities anm2root="gfx\">
          <entity id="88" variant="2" subtype="5" anm2path="ACTORS\Demo.anm2"/>
          <entity id="89" anm2path="gfx/actors/Other.anm2"/>
        </entities>""")
        self.write("extra/entities2.xml", "<entities/>")
        self.write("extra/Gfx/actors/demo.ANM2", ACTOR)
        self.write("last/Gfx/actors/demo.ANM2", "<AnimatedActor/>")
        self.write("last/Gfx/actors/other.anm2", ACTOR)
        self.run_index("--fallback", "extra", "--fallback", "last", "-o", "out.csv")
        rows = self.rows("out.csv")
        self.assertEqual(len(rows), 8)
        self.assertEqual(rows[0], {
            "entity_id": "88", "variant": "2", "subtype": "5", "anm2": "gfx/ACTORS/Demo.anm2",
            "animation": "Windup", "event_id": "3", "event": "测试,音效", "at_frame": "0", "status": "ok",
        })
        self.assertEqual(rows[1]["at_frame"], "8")
        self.assertEqual(rows[2]["status"], "no_triggers")
        self.assertEqual(rows[3]["status"], "unknown_event+invalid_frame")
        self.assertEqual((rows[4]["entity_id"], rows[4]["variant"], rows[4]["subtype"]), ("89", "", ""))

    def test_missing_records_and_bad_files(self):
        self.write("extra/entities2.xml", """<entities>
          <entity id="1"/><entity id="2" anm2path="missing.anm2"/>
          <entity id="3" anm2path="broken.anm2"/><entity id="4" anm2path="empty.anm2"/>
          <entity id="5" anm2path="../outside.anm2"/><entity anm2path="empty.anm2"/>
        </entities>""")
        self.write("main/broken.anm2", "<not-closed>")
        self.write("extra/empty.anm2", "<AnimatedActor/>")
        self.write("outside.anm2", ACTOR)
        self.run_index("--fallback", "extra")
        self.assertEqual([row["status"] for row in self.rows()], [
            "missing_path", "file_not_found", "unreadable_anm2", "no_animations",
            "invalid_path", "missing_entity_id",
        ])

    def test_no_manifest_does_not_replace_csv(self):
        self.write("anm2_index.csv", "keep")
        self.assertIn("entities2.xml", self.run_index(success=False))
        self.assertEqual((self.root / "anm2_index.csv").read_text(), "keep")


if __name__ == "__main__":
    unittest.main()
