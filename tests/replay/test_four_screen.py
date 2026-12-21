from pathlib import Path
import gzip
import json
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/"tools"))
import four_screen as screen


def sample(seed="QQQQ 1234", version="1.1.58"):
    lines = ["Setting PersistentGameData ReadOnly to True",
             "SteamCloud is either not available or disabled in Options.ini.",
             f"[Speedrun AI] {version} loaded", f"[Speedrun AI] Seed {seed} continued=false",
             "[Training] begin speed=7 continued=false", "[Training] rate=7 tick=0"]
    for t, floor in ((1, 1), (5, 2), (9, 3), (13, 4)):
        lines.append(f"[Speedrun AI] Visit t{t} room={floor}/1 grid={floor} layout=1.2 frame=1 "
                     "hp=6,0,0 build=tears speed=1 dmg=3.5 delay=11 fly=0")
        totals = "active=1 uncleared=0 combat=0 peakDry=0 peakStuck=0 replans=0"
        lines.append(f"[Speedrun AI] Trace t{t} {totals} clear=1 count=0 dry=0 stuck=0 inv=0 pos=320,280 "
                     "move=0,0 fire=0,0 action=finish target=- near=- via=0,0 goal=-")
        reason = "level" if floor < 4 else "exit"
        lines.append(f"[Speedrun AI] Leave t{t} reason={reason} {totals}")
    lines += ["[Training] rate=1 tick=13", "[Training] total frames=15 ms=100 extra=10 x=5",
              "[Speedrun AI] Exit"]
    state = dict(checked=True, seconds=8.5, reason="floor4", lastTick=13)
    return "\n".join(lines), state


class ScreenTests(unittest.TestCase):
    def test_trace_and_exit_clock_are_separate(self):
        text, status = sample()
        row = screen.attempt(text, status)
        self.assertEqual((row["tick"], row["frames"], row["reviewed"], row["clean_four"]), (13, 15, 1, 1))
        for old, new in (("continued=false", "continued=true"), ("rate=1 tick=13", "rate=1 tick=10"),
                         ("extra=10", "extra=0"), ("x=5", "x=4.9"), ("Trace t9", "Lost t9"),
                         ("ReadOnly to True", "ReadOnly to False"), ("frame=1 ", "frame=2 ")):
            with self.subTest(old=old), self.assertRaises(ValueError):
                screen.attempt(text.replace(old, new), status)

    def test_callbacks_precede_success_and_shields_do_not_erase_them(self):
        text, status = sample()
        text = text.replace("[Speedrun AI] Leave t9", "[Speedrun AI] Damage t9 amount 1 source 222.0 flags 0\n"
                            "[Speedrun AI] Leave t9")
        with self.assertRaises(ValueError):
            screen.attempt(text, status)
        row = screen.attempt(text, dict(status, reason="first_hit", lastTick=9))
        self.assertEqual((row["reviewed"],row["callbacks"],row["losses"]), (0,1,0))

    def test_strength_needs_positive_identity_and_both_caps(self):
        text, status = sample()
        text = text.replace("[Speedrun AI] Leave t9",
                            "[Review] health t9 grid=3 hp=6,0,0 max=6 card=12\n"
                            "[Review] card t10 id=12 grid=3 hp=6,0,0 max=6\n"
                            "[Speedrun AI] Health t10 before=6,0,0 after=8,0,0 at=320,280\n"
                            "[Review] health t10 grid=3 hp=8,0,0 max=8 card=0\n"
                            "[Review] health t13 grid=4 hp=6,0,0 max=6 card=0\n"
                            "[Speedrun AI] Leave t12")
        row = screen.attempt(text, status)
        self.assertEqual((row["clean_four"],row["reviewed"],row["health"]), (0,1,"strength_expired"))
        for changed in (text.replace("id=12", "id=1"), text.replace("max=8", "max=6"),
                        text.replace("t13 grid=4", "t13 grid=3"), text.replace("max=6 card=0", "max=4 card=0")):
            self.assertEqual(screen.attempt(changed, status)["reviewed"], 0)

    def test_cap_is_an_observed_failure_even_when_the_target_heals(self):
        run = dict(segments=[dict(room="2/10", trace=[dict(tick=t,active=t-2000,dry=0)
                   for t in (10998,11000,11002,11005)])],damage=[],losses=[])
        self.assertEqual(screen.endpoint(run), (11002,"room_limit"))
        run["segments"][0]["trace"] = run["segments"][0]["trace"][:2]
        with self.assertRaises(ValueError):
            screen.endpoint(run)
        run["losses"].append(dict(tick=10999))
        self.assertEqual(screen.endpoint(run), (10999,"health_loss"))

    def test_duplicate_or_missing_attempts_are_rejected(self):
        with TemporaryDirectory() as tmp:
            paths = [Path(tmp)/name for name in ("old_01", "new_01")]
            for d, version in zip(paths, ("1.1.58","1.1.59")):
                d.mkdir()
                text, status = sample(version=version)
                (d/"status.json").write_text(json.dumps(dict(status,label=d.name)))
                (d/"game.log.gz").write_bytes(gzip.compress(text.encode()))
            with self.assertRaisesRegex(ValueError,"Repeated seed"):
                screen.compare([[d] for d in paths],1)
            with self.assertRaisesRegex(ValueError,"Wrong number"):
                screen.compare([[d] for d in paths],2)
            (paths[1]/"game.log.gz").write_bytes(gzip.compress(text.replace("QQQQ 1234","ABCD 2345").encode()))
            rows, stats = screen.compare([[d] for d in paths],1)
            self.assertEqual(len(rows),2)
            self.assertEqual(stats["reviewed"]["difference"],0)
            self.assertEqual(screen.folders(Path(tmp),"old",1), [paths[0]])
            (Path(tmp)/"old_02").mkdir()
            with self.assertRaisesRegex(ValueError,"extra attempts"):
                screen.folders(Path(tmp),"old",1)

    def test_fisher_and_interval_reversal(self):
        for a, b in ((0,0), (2,7), (15,14), (14,15), (0,15)):
            up, down = screen.comparison(a,15,b,15), screen.comparison(b,15,a,15)
            self.assertAlmostEqual(up["lower"], -down["upper"])
            self.assertAlmostEqual(up["upper"], -down["lower"])
            self.assertEqual(up["fisher_two_sided"],down["fisher_two_sided"])
        self.assertAlmostEqual(screen.comparison(2,15,7,15)["fisher_two_sided"], .10864567716141929)


if __name__ == "__main__":
    unittest.main()
