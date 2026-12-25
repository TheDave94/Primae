"""Fixture for scripts/ipad_lock.sh (s2625 ruling, 2026-12-23): the study iPad's
device lock stays the bare-UDID directory (s921), writes the four-line owner
file, refuses while the bare-UDID OR the `ipad-<udid>.lock` name exists, never
takes a lock over by age, and never removes a lock it does not own.

Every case runs the real script against a temporary lock directory
(IPAD_LOCK_DIR), never the shared /Users/musicbox/repos/device-locks.

Pure standard library. Run: python3 scripts/tests/test_ipad_lock.py
"""

from __future__ import annotations

import os
import re
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "ipad_lock.sh"
UDID = "00008103-000E60311AE8801E"


class IpadLockTests(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)
        self.lock = self.dir / UDID
        self.alt = self.dir / f"ipad-{UDID}.lock"

    def tearDown(self):
        self._tmp.cleanup()

    def run_lock(self, *args):
        env = dict(os.environ, IPAD_LOCK_DIR=str(self.dir), IPAD_UDID=UDID)
        return subprocess.run(["sh", str(SCRIPT), *args], env=env,
                              capture_output=True, text=True)

    def hold(self, path: Path, text: str):
        path.mkdir()
        (path / "owner").write_text(text)

    def test_name_is_the_bare_udid(self):
        r = self.run_lock("name")
        self.assertEqual(r.returncode, 0)
        self.assertEqual(r.stdout.strip(), str(self.lock))

    def test_take_writes_exactly_the_four_line_owner_file(self):
        r = self.run_lock("take", "LANE1", "test-without-building result=/x/y.xcresult")
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = (self.lock / "owner").read_text().splitlines()
        self.assertEqual(len(lines), 4)
        self.assertEqual(lines[0], "owner=primae:LANE1")
        self.assertEqual(lines[1], "purpose=test-without-building result=/x/y.xcresult")
        self.assertRegex(lines[2], r"^claimed=\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertEqual(lines[3], "pid=none")
        self.assertFalse(self.alt.exists())
        self.assertEqual(self.run_lock("owner").stdout.strip(), "primae:LANE1")
        self.assertEqual(self.run_lock("purpose").stdout.strip(),
                         "test-without-building result=/x/y.xcresult")

    def test_refuses_while_the_other_name_exists(self):
        self.hold(self.alt, "owner=proviant:x\npurpose=p\nclaimed=2026-12-23T10:00:00Z\npid=none\n")
        r = self.run_lock("take", "LANE1", "p")
        self.assertEqual(r.returncode, 75)
        self.assertIn("other name", r.stderr)
        self.assertFalse(self.lock.exists())
        self.assertTrue((self.alt / "owner").exists())

    def test_refuses_while_the_bare_name_is_held(self):
        self.hold(self.lock, "owner=proviant:x\npurpose=p\nclaimed=2026-12-23T10:00:00Z\npid=none\n")
        r = self.run_lock("take", "LANE1", "p")
        self.assertEqual(r.returncode, 75)
        self.assertIn("owner=proviant:x", (self.lock / "owner").read_text())

    def test_refuses_a_bare_name_lock_in_the_previous_primae_format(self):
        self.hold(self.lock, "lane=OLD 2026-12-23T10:00:00Z (fifo) result=/a.xcresult\n")
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 75)
        self.assertEqual(self.run_lock("release", "OLD").returncode, 75)
        self.assertIn("lane=OLD", (self.lock / "owner").read_text())

    def test_never_takes_over_by_age(self):
        self.hold(self.lock, "owner=primae:OLD\npurpose=p\nclaimed=2020-01-01T00:00:00Z\npid=none\n")
        old = time.time() - 400 * 86400
        os.utime(self.lock / "owner", (old, old))
        os.utime(self.lock, (old, old))
        r = self.run_lock("take", "LANE1", "p")
        self.assertEqual(r.returncode, 75)
        self.assertIn("owner=primae:OLD", (self.lock / "owner").read_text())
        self.hold(self.alt, "")
        os.utime(self.alt, (old, old))
        self.assertEqual(self.run_lock("take", "LANE2", "p").returncode, 75)
        self.assertTrue(self.alt.exists())

    def test_refuses_an_other_name_lock_without_owner_file(self):
        self.alt.mkdir()
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 75)
        self.assertFalse(self.lock.exists())

    def test_release_only_by_the_owner(self):
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 0)
        r = self.run_lock("release", "LANE2")
        self.assertEqual(r.returncode, 75)
        self.assertTrue(self.lock.exists())
        r = self.run_lock("release", "LANE1")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(self.lock.exists())

    def test_release_never_touches_the_other_name(self):
        self.hold(self.alt, "owner=primae:LANE1\npurpose=p\nclaimed=2026-12-23T10:00:00Z\npid=none\n")
        self.assertEqual(self.run_lock("release", "LANE1").returncode, 75)
        self.assertTrue((self.alt / "owner").exists())

    def test_second_take_by_the_same_lane_is_refused(self):
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 0)
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 75)

    def test_newlines_cannot_add_owner_lines(self):
        r = self.run_lock("take", "LANE1", "a\nowner=evil")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len((self.lock / "owner").read_text().splitlines()), 4)

    def test_unwritable_lock_directory_holds_nothing(self):
        self.dir.chmod(0o500)
        try:
            r = self.run_lock("take", "LANE1", "p")
        finally:
            self.dir.chmod(0o700)
        self.assertEqual(r.returncode, 73)
        self.assertFalse(self.lock.exists())

    def test_other_name_made_during_the_take_is_refused(self):
        bin_ = self.dir / "bin"
        bin_.mkdir()
        shim = bin_ / "mkdir"
        shim.write_text(f'#!/bin/sh\n/bin/mkdir "$@" && /bin/mkdir "{self.alt}"\n')
        shim.chmod(0o755)
        env = dict(os.environ, IPAD_LOCK_DIR=str(self.dir), IPAD_UDID=UDID,
                   PATH=f"{bin_}:{os.environ['PATH']}")
        r = subprocess.run(["sh", str(SCRIPT), "take", "LANE1", "p"], env=env,
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 75)
        self.assertFalse(self.lock.exists())
        self.assertTrue(self.alt.exists())

    def test_unwritable_owner_file_is_not_a_take(self):
        r = subprocess.run(["sh", "-c", 'umask 777; exec sh "$0" take LANE1 p', str(SCRIPT)],
                           env=dict(os.environ, IPAD_LOCK_DIR=str(self.dir), IPAD_UDID=UDID),
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 73)
        self.assertFalse(self.lock.exists())

    def test_release_with_a_stray_file_keeps_the_owner(self):
        self.assertEqual(self.run_lock("take", "LANE1", "p").returncode, 0)
        (self.lock / ".DS_Store").write_text("")
        self.assertEqual(self.run_lock("release", "LANE1").returncode, 73)
        self.assertEqual(self.run_lock("owner").stdout.strip(), "primae:LANE1")

    def test_status(self):
        self.assertTrue(self.run_lock("status").stdout.startswith("FREE "))
        self.hold(self.alt, "owner=proviant:x\npurpose=p\nclaimed=2026-12-23T10:00:00Z\npid=none\n")
        self.assertIn("other name", self.run_lock("status").stdout)

    def test_usage(self):
        self.assertEqual(self.run_lock().returncode, 2)
        self.assertEqual(self.run_lock("take", "LANE1").returncode, 2)
        self.assertEqual(self.run_lock("release").returncode, 2)
        # The usage text is cut from the header, so it must keep naming all six commands.
        self.assertEqual(self.run_lock().stderr.count("usage: "), 6)


if __name__ == "__main__":
    unittest.main()
