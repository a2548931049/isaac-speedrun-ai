"""Guard the working tree, independently of the two frozen release ZIPs."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import check_shells


class ShellInputTests(unittest.TestCase):
    def test_controller_and_console(self):
        with TemporaryDirectory() as tmp, redirect_stdout(StringIO()):
            for case in check_shells.CASES:
                with self.subTest(room=case[2]):
                    result = check_shells.check_case(case, None, 1, Path(tmp), check_shells.ROOT / ".offline/api")
                    self.assertTrue(result["consoleReady"])
                    self.assertIsInstance(result["fixedAfterConsole"], bool)
                    if case[0].startswith("worm-"):
                        self.assertIsInstance(result["firstFire"], int)
                        self.assertLessEqual(result["firstFire"], 120)
                    if case[0].startswith("host-"):
                        self.assertEqual(result["firstFire"], "none")


if __name__ == "__main__":
    unittest.main()
