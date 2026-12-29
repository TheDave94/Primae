"""The branches and paths that start CI on the GitHub mirror.

A landing branch whose name matches no `push` pattern gets no run, and the
board stays green until main breaks. That happened five times, once per rename
(feat, fix, test, worktree, cc; see the note in ios-build.yml).

Pure standard library. Run: python3 scripts/tests/test_ci_triggers.py
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[2] / ".github" / "workflows"


def event_block(name: str, event: str) -> list[str]:
    """The lines under `  <event>:` in the workflow's `on:` map, comments dropped."""
    lines = (WORKFLOWS / name).read_text().splitlines()
    start = lines.index("on:")
    begin = lines.index(f"  {event}:", start) + 1
    out = []
    for line in lines[begin:]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith("    "):
            break
        out.append(line)
    return out


def branches(name: str, event: str = "push") -> list[str]:
    line = next(x for x in event_block(name, event) if x.startswith("    branches:"))
    return re.findall(r'"([^"]+)"', line)


def starts_a_run(branch: str, pattern: str) -> bool:
    """GitHub's rule: `*` stops at a slash, `**` does not (fnmatch would not tell them apart)."""
    regex = re.escape(pattern).replace(r"\*\*", ".*").replace(r"\*", "[^/]*")
    return re.fullmatch(regex, branch) is not None


def paths(name: str, event: str) -> list[str]:
    return [m.group(1) for x in event_block(name, event)
            if (m := re.match(r'\s+- "([^"]+)"', x))]


class CITriggerTests(unittest.TestCase):

    def test_landing_branches_start_both_workflows(self):
        # Branches that were really pushed, one or more per naming period.
        for name in ("ios-build.yml", "bake-gates.yml"):
            for branch in ("main", "cc/seat-sup-dryrun-render",
                           "worktree-cifix-sign", "test/r088-cadence",
                           "fix/recognizer-cache-offpool", "feat/r27-protocol"):
                with self.subTest(workflow=name, branch=branch):
                    self.assertTrue(
                        any(starts_a_run(branch, p) for p in branches(name)),
                        f"a push of {branch} starts no run of {name}")

    def test_both_workflows_take_the_same_branches(self):
        self.assertEqual(branches("ios-build.yml"), branches("bake-gates.yml"))

    def test_bake_gates_path_lists_are_identical(self):
        push = paths("bake-gates.yml", "push")
        self.assertGreater(len(push), 10)
        self.assertEqual(push, paths("bake-gates.yml", "pull_request"))


if __name__ == "__main__":
    unittest.main()
