#!/usr/bin/env python3
"""P-12 guard: every Swift Testing suite in PrimaeNativeTests carries `.isolatedDefaults`.

Swift Testing runs suites in parallel, and the hosted test run has ONE
redirected `UserDefaults.standard` domain. `.isolatedDefaults`
(PrimaeNativeTests/IsolatedDefaults.swift) gives each test its own domain.
A new suite written without it races every other suite through participant
identity, arm overrides and persisted toggles, and the failure shows up in
somebody else's test (CLAUDE.md, Test Infrastructure).

This is a SOURCE scan, so it runs where the source is (CI, a Mac), not on the
iPad: the test bundle on the device carries no source, and Swift Testing has no
public API that lists every test at runtime (`Test.all` is SPI).

Rules, over every .swift file under PrimaeNativeTests/ (SourceFixtures excluded):
  1. Every `@Suite` attribute names `.isolatedDefaults` in its arguments.
  2. Every type that holds an `@Test` (directly, or through an extension of it)
     is covered: it, or a type it is nested in, carries `@Suite(... .isolatedDefaults ...)`.
     A type holding `@Test` with no `@Suite` anywhere is an implicit suite and fails.
  3. A free (top-level) `@Test` function names `.isolatedDefaults` itself.
Exempt by name: HostedTestIsolationTests (it tests the shared domain itself).

Exit 0 = clean; 1 = violations (printed as file:line: message); 2 = vacuous
(fewer suites found than MIN_SUITES, i.e. the scanner stopped seeing them).

Usage: python3 scripts/check_isolated_defaults.py [tests-dir]
Pinned by scripts/tests/test_isolated_defaults_guard.py.
"""

from __future__ import annotations

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

EXEMPT = {"HostedTestIsolationTests"}
TRAIT = ".isolatedDefaults"
MIN_SUITES = 50
TYPE_KW = re.compile(r"\b(struct|class|enum|actor|extension)\s+([A-Za-z_][A-Za-z0-9_.]*)")


def strip_comments_and_strings(src: str) -> str:
    """Blank out comments and string literals, keeping offsets and newlines."""
    out = list(src)
    i, n = 0, len(src)

    def blank(a: int, b: int) -> None:
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "

    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            blank(i, j)
            i = j
        elif src.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if src.startswith("/*", j):
                    depth, j = depth + 1, j + 2
                elif src.startswith("*/", j):
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            blank(i, j)
            i = j
        elif src.startswith('"""', i):
            j = src.find('"""', i + 3)
            j = n if j < 0 else j + 3
            blank(i + 1, j - 1)
            i = j
        elif c == '"':
            j = i + 1
            depth = 0  # interpolation parens
            while j < n:
                if src[j] == "\\" and j + 1 < n and src[j + 1] == "(":
                    depth += 1
                    j += 2
                    continue
                if src[j] == "\\":
                    j += 2
                    continue
                if depth and src[j] == ")":
                    depth -= 1
                elif src[j] == '"' and not depth:
                    break
                elif src[j] == "\n":
                    break
                j += 1
            blank(i + 1, j)
            i = j + 1
        else:
            i += 1
    return "".join(out)


def balanced_args(text: str, i: int) -> tuple[str, int]:
    """If text[i:] (after spaces) starts with '(', return its contents and the end index."""
    j = i
    while j < len(text) and text[j] in " \t\r\n":
        j += 1
    if j >= len(text) or text[j] != "(":
        return "", i
    depth, k = 0, j
    while k < len(text):
        if text[k] == "(":
            depth += 1
        elif text[k] == ")":
            depth -= 1
            if depth == 0:
                return text[j + 1 : k], k + 1
        k += 1
    return text[j + 1 :], len(text)


@dataclass
class Scan:
    suites: list = field(default_factory=list)       # (file, line, name, args)
    holders: dict = field(default_factory=dict)      # type name -> (file, line)
    covered: set = field(default_factory=set)        # type names covered by an isolating @Suite
    declared_with_suite: set = field(default_factory=set)
    free_tests: list = field(default_factory=list)   # (file, line, args)
    nested_in: dict = field(default_factory=dict)    # type name -> enclosing type names


def scan_file(path: Path, scan: Scan, rel: str) -> None:
    text = strip_comments_and_strings(path.read_text(encoding="utf-8"))
    line_of = lambda pos: text.count("\n", 0, pos) + 1
    stack: list = []  # entries: type name or None (anonymous scope)
    pending_suite = None  # (args, pos)
    pending_type = None   # (name, is_extension, suite)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "@" and text.startswith("@Suite", i) and not text[i + 6 : i + 7].isalnum():
            args, end = balanced_args(text, i + 6)
            pending_suite = (args, i)
            i = end
            continue
        if c == "@" and text.startswith("@Test", i) and not text[i + 5 : i + 6].isalnum():
            args, end = balanced_args(text, i + 5)
            types = [s for s in stack if s]
            if not stack or not types:
                scan.free_tests.append((rel, line_of(i), args))
            elif stack[-1]:
                name = stack[-1]
                scan.holders.setdefault(name, (rel, line_of(i)))
            i = end
            continue
        if c.isalpha() or c == "_":
            m = TYPE_KW.match(text, i)
            if m and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] in "_.")):
                kw, name = m.group(1), m.group(2).split(".")[-1]
                # `class func` / `class var` are members, not declarations
                if kw == "class" and name in {"func", "var", "let", "subscript", "override"}:
                    i = m.end()
                    continue
                pending_type = (name, kw == "extension", pending_suite)
                pending_suite = None
                i = m.end()
                continue
            j = i
            while j < n and (text[j].isalnum() or text[j] == "_"):
                j += 1
            i = j
            continue
        if c == "{":
            if pending_type:
                name, is_ext, suite = pending_type
                enclosing = [s for s in stack if s]
                scan.nested_in.setdefault(name, set()).update(enclosing)
                if suite is not None:
                    args, pos = suite
                    scan.suites.append((rel, line_of(pos), name, args))
                    scan.declared_with_suite.add(name)
                    if TRAIT in args:
                        scan.covered.add(name)
                stack.append(name)
                pending_type = None
            else:
                stack.append(None)
            i += 1
            continue
        if c == "}":
            if stack:
                stack.pop()
            i += 1
            continue
        if c in ";":
            pending_type = None
        i += 1


def is_covered(name: str, scan: Scan, seen=None) -> bool:
    if name in scan.covered:
        return True
    seen = seen or set()
    for outer in scan.nested_in.get(name, ()):
        if outer not in seen and is_covered(outer, scan, seen | {name}):
            return True
    return False


def check(tests_dir: Path) -> tuple[list, Scan]:
    scan = Scan()
    for path in sorted(tests_dir.rglob("*.swift")):
        if "SourceFixtures" in path.parts:
            continue
        scan_file(path, scan, str(path.relative_to(tests_dir.parent)))
    problems = []
    for rel, line, name, args in scan.suites:
        if name in EXEMPT:
            continue
        if TRAIT not in args:
            problems.append(f"{rel}:{line}: @Suite on {name} lacks {TRAIT}")
    for name, (rel, line) in sorted(scan.holders.items()):
        if name in EXEMPT or name in scan.declared_with_suite and TRAIT not in "".join(
            a for _, _, nm, a in scan.suites if nm == name
        ):
            continue  # already reported under rule 1 (or exempt)
        if not is_covered(name, scan):
            problems.append(f"{rel}:{line}: {name} holds @Test but no @Suite({TRAIT}) covers it")
    for rel, line, args in scan.free_tests:
        if TRAIT not in args:
            problems.append(f"{rel}:{line}: free @Test function lacks {TRAIT}")
    return problems, scan


def main(argv: list) -> int:
    repo = Path(__file__).resolve().parent.parent
    tests_dir = Path(argv[1]) if len(argv) > 1 else repo / "PrimaeNativeTests"
    problems, scan = check(tests_dir)
    for p in problems:
        print(p)
    if len(scan.suites) < MIN_SUITES:
        print(f"VACUOUS: only {len(scan.suites)} @Suite attributes found (< {MIN_SUITES})")
        return 2
    print(f"suites: {len(scan.suites)}, @Test holders: {len(scan.holders)}, "
          f"free @Test: {len(scan.free_tests)}, violations: {len(problems)}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
