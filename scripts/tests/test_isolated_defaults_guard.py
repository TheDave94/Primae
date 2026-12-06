"""P-12 guard: every PrimaeNativeTests suite carries `.isolatedDefaults`.

Runs scripts/check_isolated_defaults.py against the real test tree (must be
clean) and against planted fixtures (each must be named). A source scan cannot
run on the iPad (the device test bundle carries no source; Swift Testing's
`Test.all` is SPI), so this guard lives with the script tests, which CI runs
blocking (ios-build.yml, "Script tests").

Run: python3 -m pytest scripts/tests/test_isolated_defaults_guard.py -q
"""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent
SCRIPT = REPO / "scripts" / "check_isolated_defaults.py"
TESTS = REPO / "PrimaeNativeTests"


def run(tests_dir: Path) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(SCRIPT), str(tests_dir)],
                          capture_output=True, text=True)


GOOD = """
import Testing
@Suite(.isolatedDefaults) struct Good{i}Tests {{
    @Test func a() {{ }}
}}
"""


class IsolatedDefaultsGuard(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="p12-")
        self.dir = Path(self._tmp.name) / "PrimaeNativeTests"
        self.dir.mkdir()
        # Enough clean suites that the vacuity floor is not what decides.
        for i in range(60):
            (self.dir / f"Good{i}.swift").write_text(GOOD.format(i=i))

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def plant(self, src: str) -> subprocess.CompletedProcess:
        (self.dir / "Planted.swift").write_text(src)
        return run(self.dir)

    def test_real_tree_is_clean(self) -> None:
        r = run(TESTS)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("violations: 0", r.stdout)

    def test_fixture_without_plant_is_clean(self) -> None:
        r = run(self.dir)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_suite_without_trait_fails(self) -> None:
        r = self.plant("@Suite(.serialized) @MainActor struct BadTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("@Suite on BadTests lacks .isolatedDefaults", r.stdout)

    def test_bare_suite_fails(self) -> None:
        r = self.plant("@Suite struct BareTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("BareTests", r.stdout)

    def test_multiline_suite_with_trait_passes(self) -> None:
        r = self.plant('@Suite(\n  "name, with (parens)",\n  .serialized,\n  .isolatedDefaults\n)\n'
                       "struct MultiTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_implicit_suite_fails(self) -> None:
        r = self.plant("struct ImplicitTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("ImplicitTests holds @Test", r.stdout)

    def test_extension_of_isolated_suite_passes(self) -> None:
        (self.dir / "Base.swift").write_text("@Suite(.isolatedDefaults) struct BaseTests {}\n")
        r = self.plant("extension BaseTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_extension_of_implicit_suite_fails(self) -> None:
        r = self.plant("struct LooseTests {}\nextension LooseTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("LooseTests holds @Test", r.stdout)

    def test_nested_type_inherits_outer_trait(self) -> None:
        r = self.plant("@Suite(.isolatedDefaults) struct OuterTests {\n"
                       " struct Inner {\n  @Test func a() {}\n }\n}\n")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_free_test_without_trait_fails(self) -> None:
        r = self.plant("import Testing\n@Test func loose() {}\n")
        self.assertEqual(r.returncode, 1, r.stdout)
        self.assertIn("free @Test function lacks", r.stdout)

    def test_trait_in_a_comment_does_not_count(self) -> None:
        r = self.plant("@Suite(/* .isolatedDefaults */ .serialized) struct CommentTests {\n"
                       " @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 1, r.stdout)

    def test_exempt_suite_passes(self) -> None:
        r = self.plant("@Suite @MainActor struct HostedTestIsolationTests {\n @Test func a() {}\n}\n")
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_too_few_suites_is_vacuous(self) -> None:
        for p in self.dir.glob("Good*.swift"):
            p.unlink()
        r = run(self.dir)
        self.assertEqual(r.returncode, 2, r.stdout)


if __name__ == "__main__":
    unittest.main()
