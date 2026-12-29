# CLAUDE.md — Primae (Letter Learning App)

> Brand: **Primae** (formerly "Buchstaben-Lernen-App"). Everything carries the new name: the GitHub repo (`TheDave94/Primae`), Xcode project, scheme, host app, host folder (`Primae/`), Swift Package target (`PrimaeNative`), test target (`PrimaeNativeTests`), and bundle identifier (`de.flamingistan.primae`). Pre-rebrand UserDefaults keys (`de.flamingistan.buchstaben.*`) moved to `de.flamingistan.primae.*` — the app is in alpha so existing test-device state is intentionally reset. The Swift package is the repo root, referenced from the Xcode project as `..` (relative to `<repo>/Primae/`, set by #58), so the working tree's directory name no longer matters.

## Project Overview
iPad app for teaching German children (ages 5-6) to trace letters. Built with SwiftUI, Swift 6.4, targeting iOS 27+ (the SPM manifest is `swift-tools-version: 6.4` with `.iOS(.v27)`; see "The toolchain pin has landed" below). Academic thesis project.

## Bounded autonomy

This is a thesis project: David is the primary author, Claude Code is reviewer + executor of agreed tasks. Two collaboration patterns coexist — be explicit about which one is active before acting.

**Five principles.**
1. **Default to action within scope.** Inside an agreed spec, execute — don't re-check at every step.
2. **Spec is the contract.** What was agreed in conversation is what ships. Drift back to conversation if the work outgrows the spec.
3. **Investigate before deciding.** Read the code / data before proposing a fix. Cheap to read, expensive to undo.
4. **Preserve the working setup.** Existing patterns are load-bearing until proven otherwise. Don't refactor on a side-quest.
5. **David picks direction, Claude picks implementation.** The "what" and "why" come from David; the "how" can be Claude's call within scope.

**Two patterns.**
- **Spec-then-execute (autonomous on engineering).** David scopes the spec in conversation; Claude implements + tests + commits + pushes + watches CI. Used for tactical engineering: bake changes, UI fixes, refactors, test additions. [[feedback_visual_approval_gate]] still gates any visual change inside this pattern.
- **Review-only (Claude proposes, David executes).** Used for thesis-substance docs — anything an examiner will read for narrative or methodology rationale (e.g. a future `docs/METHODOLOGY.md`, claims, decision-log prose). Claude drafts structure / redlines / suggests phrasing; the text that ships is David's voice. Don't merge prose into thesis-substance files without David's explicit sign-off on each section.

**Stop and surface (don't proceed autonomously) when:**
1. Scope grew past the agreed spec.
2. Two valid paths exist and the choice changes the artefact materially.
3. Evidence contradicts the spec (e.g. doc says X, code does Y).
4. A change touches a load-bearing doc (CLAUDE.md, BAKE_INVARIANTS.md, LESSONS.md Part B, claims in APP_DOCUMENTATION.md §11, docs/DECISIONS.md, research_data/spec_decision/framing.md, research_data/phase2b_gates/*.md).
5. A change touches **thesis-substance prose** (METHODOLOGY.md decision sections, examiner-facing claims, supervisor sign-off lines). Always switch to review-only.

## Two-repo working setup

This Primae code repo (`/Users/musicbox/repos/Primae`) has a sibling thesis repo at `/Users/musicbox/repos/master-thesis` (remote on Forgejo: https://git.flamingistan.com/David/master-thesis — NOT GitHub). Each repo has a different working mode — do not mix them.

**Primae (this repo): spec-then-execute mode.** Claude Code commits autonomously within agreed scope. Standard workflow as described in the Bounded autonomy section above.

**Thesis repo: scaffold-and-assist mode ONLY.** Claude Code may:
- Read files freely for cross-reference.
- Draft baseline prose for new chapter sections (David iterates after — never ship Claude's prose as-is).
- Find citations for claims David has written; format references in APA per the KUG Leitfaden.
- Proofread wording, spelling, terminology consistency (German/English mixing especially).

Claude Code may NOT:
- Commit to the thesis repo without per-commit David approval.
- Decide what the thesis argues — substance is David's.
- Auto-sync thesis prose to match METHODOLOGY.md (the thesis chapter is a deliberate argument, not a code description; drift toward "describe current code" is a failure mode to actively avoid).
- Push to the thesis remote without explicit instruction.

When METHODOLOGY.md in Primae gets a new or revised decision entry, Claude Code may draft a corresponding prose update for the thesis chapter and surface it for David's review. The thesis chapter updates are deliberate acts, not auto-syncs.

David's stated thesis-AI workflow: baseline drafting + reference legwork + final spelling/wording pass. Substance iteration is David's. The KUG affidavit at submission will disclose this.

## Session boundaries — code work vs thesis prose

This repo and `master-thesis` share working sessions today, and that's the primary context-pressure source — recent sessions have pegged the 1M-token ceiling and `/compact`ed 13–19 times. Split deliberately:

- **One axis per session.** A session is either Swift code work (feature impl, sweep cycles, baking, CI watching) **or** thesis prose work (drafting `content/*.typ`, citation hunting, bibliography curation). Not both in one session. The two-repo working setup is also a two-session setup.
- **Phase / milestone = session boundary.** When a sweep cycle, a feature, or a chapter section wraps, summarise the outcome into this project's memory directory (`~/.claude/projects/-Users-musicbox-repos-Primae/memory/`) and start a fresh session for the next phase.
- **For thesis-only sessions, start CC from `/Users/musicbox/repos/master-thesis`** rather than this tree. CC creates a separate project workspace and memory namespace there; you get a clean context budget per side.

User-level `~/.claude/CLAUDE.md` has the general output discipline (Bash caps, ranged Reads, test-output verbatim) — it applies here.

## Architecture
- **Main target**: Uses `.defaultIsolation(MainActor.self)` — all types are implicitly @MainActor
- **Test target**: Uses `.swiftLanguageMode(.v5)` — do NOT change this
- **CI**: GitHub Actions on the hosted **`xcode-27`** runner image (simulator matrix: iPad Pro 13-inch (M5) + iPad (A16)). Toolchain pinned by `bin/toolchain.pin` — see "The toolchain pin has landed" below.
- **Remotes**: `origin` is the Forgejo forge at `https://git.flamingistan.com/David/Primae.git` — that is where you push. The GitHub repo `TheDave94/Primae` is a **push mirror** of the forge, not the origin: branches and workflow files reach it automatically, with nobody pushing to GitHub directly. CI runs there, so `gh run list --repo TheDave94/Primae` is the right way to read results and the wrong way to imagine the data flows.
- **Learning phases**: observe → guided → freeWrite (`.direct` stays a Codable case but no session runs it, D5), managed by `LearningPhaseController`; from r27 a session adds a silent pause and a final test from memory. From r40 a session runs, in order: the letter-knowledge task (once per enrolled child, before the first letter; `LetterKnowledgeTask`), the training letters, each followed by a silent, touch-free hold of the finished letter (`letterHoldSeconds`, 2–5 s, default 2), the pause, the final test. No child is excluded for letter knowledge: the task is the recorded baseline (`docs/DECISIONS.md`, "r40" and "NOEXCL")
- **Stroke data**: JSON files in `Resources/Letters/{weight}/{letter}/strokes.json` (Regular/Light; the study build loads Regular) with normalized coordinates
- **Audio**: Pen-driven playback (proximity-gated in guided; ungated in free-writing since r6; silent in the r27 final test) driven by TouchDispatcher + StrokeTracker. From protocol r17 the sound is rendered by `LiveSonificationAudio` (TDPSOLA; from r31 the phoneme arm renders with TDPSOLA2, `Core/Sonification/`), hosted by AudioEngine

## Proctor batch enrolment (one gesture, no relaunch, ONE export)

Enrolling the next child is a **double-tap on the rail bar** → "Nächstes Kind" → confirm. No Settings, no force-quit, no per-child share sheet. The outgoing child is sealed to `ParticipantArchive/` by `resetForNewParticipant()`, and the arms re-derive **in place** (`reapplyParticipantIdentity()`), so the device is ready for the next child immediately — pinned by `NewParticipantResetTests.reappliesIdentityWithoutRelaunch`. **The export is taken ONCE after the last child**: `allParticipantExportSources` is `archived + [current]` — `current` only if that child did anything, by the same predicate that decides the seal (`participantDidAnything`; R-059, #47) — so `ParentDashboardExporter.combinedExportFileURL` writes every ARCHIVED child into one `primae_progress_ALL_<date>_<time>_all<N>` file. **That is not every enrolled child.** `resetForNewParticipant()` seals the outgoing child only if it has a phase row, a session duration or, from r40, activity in the letter-knowledge task (a tap, its end or its skip) (`participantDidAnything`, the #21 phantom guard), so a child who was only shown the task is not archived and is not in `all<N>`. **Evidence (`9c1499a4`, #22, read bare 2026-10-05):** the per-child export that PR removed wrote `participantId` and `enrolledAt` for every outgoing child, by construction before the wipe confirm could show (`ParentDashboardExporter.jsonData`/`SnapshotWithMetrics`) — but never that child's arm or trained subset; that schema has no `audioCondition`/`trainedSubset` field. So #22 cost a zero-row child its id and enrolment time, not its arm, which no earlier mechanism ever captured for one. Protocol revision 4 (#34) closes both at once: such a child now survives as an `EnrolmentRecord` (`EnrolmentLog.swift`) in the export's trailing enrolment block — id, enrolment time, AND (new) arm, subset, protocol revision; no session data. Revision 8 (#47) adds to the record the comparison stamp, the voice id (from r9 the recorded set, `rec:kiki:<12 hex>`), the device/audio environment stamp and the build stamp (`EnrolmentRecord`, R-017/R-018/R-020/R-021). Do **not** reintroduce a per-child export or a relaunch prompt — both were removed in PR #22 (see `docs/ROADMAP.md`, "Proctor batch enrolment").

Note the rail is a **64pt vertical bar on the LEFT**, not a top bar: `mainShell` is an `HStack` whose leading child is the rail. An accessibility snapshot once reported its frame as `{{0,0},{820,64}}` — width and height **transposed** — and a "fix the stale rail comment" reading of that frame would have been wrong. Measured on the physical iPad (2732×2048 px screenshot, 2× scale): a vertical edge at x=128 px = 64 pt runs the height of the screen, while a horizontal edge at y=128 px is exactly 0 contrast at every sampled width.

## Key Files
- `TracingViewModel.swift` — main VM, coordinates phases, strokes, audio, animation
- `TracingCanvasView.swift` — Canvas rendering (ghost lines, start dots, ink)
- `MainAppView.swift` — root host with WorldSwitcherRail + worlds
- `NextParticipantControl.swift` — the proctor's "next child" action: confirm dialog + a "new child ready" confirmation, shared by the Research Dashboard button and the rail's double-tap. The confirmation depends on the entry point (`NextParticipantControl(presentation:)`): on the rail (default `.toast`) it is a NON-blocking toast in the Schule world with accessibility identifier `newChildReadyToast`, no modal; on the Research Dashboard (`.alert`) it is a modal "Neues Kind bereit" alert (`readyTitle`/`readyMessage`/OK). Exactly one of the two fires. **Never unmount it to hide it** — the rail hides it by opacity/hit-testing, because unmounting also destroys the alert it presents.
- `SchuleWorldView.swift` — World 1: guided three-phase tracing; shows `LetterKnowledgeTaskView` instead of the canvas while `letterKnowledgePending` (r40)
- `LetterKnowledgeTask.swift` (`Core/`) — the r40 letter-knowledge task as plain values: per-child tile order, taps, the proctor's judgements, end/skip, export columns (`LetterKnowledgeRecord`, kept in the child's `DashboardSnapshot`)
- `LetterKnowledgeTaskView.swift` (`Features/Tracing/`) — the task screen: five letter tiles for the child, small grey judgement marks and a long-press end mark for the proctor; no sound, no verdict
- `WerkstattWorldView.swift`, `FortschritteWorldView.swift` (Worlds 2 and 3) — DELETED with the rest of the casual code (R-120, 2026-11-30); last present at `28748c51`, restorable from there (`docs/DECISIONS.md`, "R-120")
- `StrokeTracker.swift` — checkpoint proximity detection
- `AudioEngine.swift` — ⚠️ STABLE AND FRAGILE — changeable only under the careful-change procedure in "DO NOT" below (read `docs/LESSONS.md` first; `AudioEngineTests` on the iPad via `Primae-DeviceTests`). From r17 it hosts `LiveSonificationAudio` (session, route, interruptions, measurement tap); its only r17 change is the `attachLiveSonificationNode` graph wiring (David's L3 ruling, 2026-11-02); SDK27 (2026-11-24, ea8f47a3, DECISIONS.md "SDK27"). Since AUDIOPATH (2026-11-30, R-037/R-087/R-089/R-095) it is ONLY the live voice's host (`LiveSonificationHost`): the r16 player path (player node, time-pitch unit, `loadAudioFile`/`play`/`stop`) is deleted
- `SpeechSynthesizer.swift` — German system-voice TTS for child-facing verbal feedback outside the study's seven fixed phrases (five r9–r26; r27 adds final_intro, final_glimpse) (from protocol r9 those are RECORDED mp3s in `Resources/Prompts/`, played by `PromptPlayer.swift`, set checked by `RecordedPromptSet.swift` and `scripts/check_study_prompts.py`)
- `LetterRepository.swift` — loads letters from bundle
- `PrimaeLetterRenderer.swift` — renders letter glyphs using Primae font
- `ProgressStore.swift` — persists learning progress
- `OverlayQueueManager.swift` (post-freeWrite overlay scheduler) — DELETED with the last casual overlays (COVGAP17, 2026-12-14); last present at `b9e2399d`
- `StrokeCalibrationOverlay.swift` (debug stroke editing UI) — DELETED with the casual code (R-120, 2026-11-30; last at `28748c51`). `TracingViewModel.isCalibrating` survives as a constant `false`

For the full developer-grade reference + thesis foundation see
`docs/APP_DOCUMENTATION.md` (single comprehensive doc; includes
architecture quick reference, research export schema, and phoneme
audio guide as Appendices A/B/C).
Outstanding work, deferred items, post-thesis ideas, and the pilot-study
freeze items (H1–H6) + known issues live in `docs/ROADMAP.md`.
Pilot design decisions (D-series), their evidence, and the governing
constraints live in `docs/DECISIONS.md`; the sound-asset production
procedure is `docs/SOUND_PRODUCTION_SPEC.md`. (These three absorbed the
former `PILOT_READINESS.md`, removed in the 2026-06-20 doc reorg.)
Read `docs/LESSONS.md` before touching `AudioEngine.swift`,
`StrokeTracker.swift`, or the `load(letter:)` path.

## Build & Test
```bash
cd Primae
xcodebuild test -project Primae.xcodeproj -scheme Primae \
  -destination "platform=iOS Simulator,name=iPad (A16)" \
  -configuration Debug-Study CODE_SIGNING_ALLOWED=NO
```

## Test Infrastructure

### The test count is not a measure of evidence — MEASURED 2026-09-17

A defect shipped through a fully green `PrimaeNativeTests` run (901 tests,
90 suites) while the change under test was completely INERT: a block was
de-indented without moving its enclosing brace, so nothing about the
behaviour changed. `grep` over both test targets returned **zero** hits for
the feature's symbol, its settings key and its view-model property. The
suite was green because it never exercised the thing. Two consequences are
now standing practice here.

**1. Mutation-check every test written to pin a defect.** Break the thing
deliberately, confirm the test goes RED, restore. No tooling: muter's last
*release* is from 2023 and it only learned to detect Swift Testing kills on
unreleased `master` (2026-07-21), so a targeted manual mutation is both
cheaper and more honest. This is the only mechanism that mechanically
answers "is this test load-bearing?", and today it caught a test of our own
that failed for the WRONG reason (see below) — a test that cannot PASS is
the mirror of one that cannot fail, and just as worthless.

**2. Tests that cannot fail inflate the count.** Measured in this suite:
`AudioEngineTests`' 29 methods (37 before AUDIOPATH deleted the r16 player
path; re-measured 2026-12-06) skip unconditionally on the simulator
(`XCTSkip` in `setUp`, correct — AVAudioEngine crashes the sim) and **CI is
a simulator**, so 29 tests contribute to the count and nothing to CI's
evidence. `PerformanceBenchmarkTests`' 5 have no assertions, and
`StrokeTrackerRegressionGateTests`' 5 are `measure`-only with no committed
baseline — CI starts clean, so each run establishes fresh baselines and
compares against nothing. Do not read "N tests passed" as N pieces of
evidence without checking what those tests can observe.

**3. A `Canvas`'s draw closure cannot be tested directly, so extract the
decisions.** `GraphicsContext` is a `@frozen struct` with **no public
initialiser** — nothing can construct it, invoke the closure, or spy on it,
and no mocking technique in Swift reaches it. The answer is structural:
compute *what to draw* in plain Swift and hand it to the closure as a value
(`TracingViewModel.CanvasDrawPlan` is the pattern), so the closure replays
decisions it does not evaluate and there is no brace whose position can be
wrong. Property assertions cannot see nesting; a value can.

**4. `ImageRenderer` does NOT render a `Canvas` inside a `GeometryReader`.**
Measured: two renders of `TracingCanvasView` — different phases, one with
the ring and one without — came back **byte-identical** (51534 "red" pixels
each). No layout pass runs, so the `Canvas` draws nothing and a pixel test
measures the paper. A faithful snapshot needs a layout pass first
(`UIHostingController` in a window, or a fixed-size proposal that bypasses
the GeometryReader).

**5. A `-only-testing:` filter that matches nothing reports SUCCESS.**
MEASURED 2026-10-03, and it is the most dangerous instrument failure in this
list because it looks like a passed mutation check. Running
`-only-testing:PrimaeNativeTests/OncePerConditionTests/newParticipantStartsWithAnEmptyLedger`
against a deliberately mutated build printed **`✅ Test succeeded. (157.6s)`**
while having executed **zero tests**: the log read `Test run with 0 tests in 1
suite passed after 0.003 seconds`. The suite-level form
(`-only-testing:PrimaeNativeTests/OncePerConditionTests`) matched all 9 and
reported the real failure. So a function-level Swift Testing filter does not
round-trip to the XCTest-style identifier, and nothing errors on the miss.

**The consequence for mutation-checking is direct: the "confirm it goes RED"
step is unfalsifiable unless you confirm the tests RAN.** Read the test count
out of the log every time — `Test run with N tests in M suites` — before
believing either colour. A green mutation check that ran nothing is the exact
mirror of the green-suite-defect recorded above, and it is reached by the same
route: a filter, not the behaviour, deciding what was measured.

**Hard limits worth knowing before trusting any other signal.** Swift has
NO branch coverage (swiftlang/swift#81730, open since 2025-05-23) — and the
inert defect moved no line anyway, so line, function and diff-coverage were
all green. `.timeLimit` is minutes-only, so it cannot police a sub-second
hang. Swift Testing retries re-run the WHOLE target, not just the failures
(FB20922425). And `PrimaeUITests` (38 test methods at `aab86e9d`) never runs in CI — Layer 3
scopes the job to `PrimaeNativeTests`.

**AND `PrimaeUITests` CAN RUN ON THE PHYSICAL iPAD — MEASURED 2026-09-21, and
it found two defects the same hour.** The suite is not scheme-skipped (unlike
`AudioEngineTests`), so a bare `xcodebuild test … -only-testing:PrimaeUITests
-destination "platform=iOS,id=<UDID>"` drives it on real hardware; four of the
six passed, including BOTH per-arm audio probes
(`testPhonemeArmRequestsAudioDuringObserve`, `testSpatialArmRequestsAudioDuringObserve`).
So two standing claims in `docs/STUDY_DEVICE_DRYRUN.md` are false and should
not be repeated: "the suite runs on a simulator" (`:66`) and "it does not
switch arms" (`:59`).

**The device UI tests are RUNNABLE AGAIN as of 2026-10-02 — all 7 pass on the
physical iPad — and the cause recorded for their failure was WRONG.** Later
sessions recorded the blocker as an Apple Developer portal login failure
(`Unable to log in with account … error code -1001`) plus `No profiles for
'de.flamingistan.primae.uitests.xctrunner'`. Re-probed, the portal was never
the problem. There were **three** separate causes, each masking the next:

1. **`PrimaeUITests` had no `DEVELOPMENT_TEAM`** in either Study configuration,
   so it inherited the project default `XMX37BH48B` — a team this machine has
   no account for: `No Account for Team "XMX37BH48B" (in target
   'PrimaeUITests')`. Commit `b1ab17a` gave the **unit** test target the app's
   `J7JH8FJK2W` for this exact reason and the UI-test target was never given
   the same treatment; the fix was applied to one test target and not its
   sibling. Fixed 2026-10-02 by `51f29ac5` (PR #24) — two lines.
2. **A stale `PrimaeUITests-Runner` signed with the LEGACY team was still
   installed on the iPad**, so once the build signed correctly, iOS refused
   the *upgrade*:
   `Upgrade's application-identifier entitlement string
   (J7JH8FJK2W.de.flamingistan.primae.uitests.xctrunner) does not match
   installed application's … (XMX37BH48B…)`. Fix:
   `xcrun devicectl device uninstall app --device <UDID>
   de.flamingistan.primae.uitests.xctrunner`. Nothing in the repo records that
   this runner persists on the device across sessions.
3. **The on-device "enable automation" consent** timed out on first run
   (`Timed out while enabling automation mode`) until a human tapped the
   system dialog once. After that it is granted and runs unattended.

Measured, 2026-10-02, `Debug-Study` on `00008103-000E60311AE8801E`: **7/7
passed** — `testChevronAdvancesLetter`, `testChevronLandsOnUsableLetter`,
`testPhonemeArmRequestsAudioDuringObserve`,
`testSpatialArmRequestsAudioDuringObserve`,
`testRailDoubleTapEnrolsNextChildWithoutParentArea`,
`testSecondEnrolmentUsableWithoutRelaunch`,
`testEnrolmentProbeCompletionSecondEnrolmentExport`. So the physical device is
available as an instrument again, and it is the stronger one.

**TWO OPERATIONAL NOTES for anyone running them.** (a) A device UI-test run
installs its `Debug-Study` build over the pilot artefact — same bundle ID
`com.flamingistan.primae.study` — so it leaves `#if DEBUG` surfaces on the
iPad; **reinstall the `Release-Study` artefact afterwards** (verified this
session: uninstall + install, then `nm` on the fresh build and a container
sweep). (b) `xcodebuild test` overruns a 600s tool timeout on the full UI
target (~12 min for 7 tests); run it per-test or in two halves, or the tool
kills the run mid-suite and reports `** BUILD INTERRUPTED **` rather than a
failure.

**What it caught: the phase indicator's DENOMINATOR, stale since the
2026-09-18 cut.** Two tests pinned `"0 von 4 abgeschlossen"` / `"1 von 4
abgeschlossen"`; the app renders **"von 3"** because a session runs three
phases (D5). `StudyAdvanceProbeUITests.swift:142` had already been updated
once for the observe-passes change and the denominator was missed;
`StudyDryRunUITests.swift:98-103` was missed entirely. **Nothing else
exercises those strings, and `PrimaeUITests` never runs in CI — so the
denominator went unnoticed for three days.** Lesson, and it generalises:
a UI-test string that encodes a phase count, a star count or a row count is
a doc-currency site; grep `von 4`, `von 3`, row-count literals and
`allCases.count` when the phase model moves.

**UI tests draw the letter along its real strokes — MEASURED 2026-10-21 (#79).**
Every UI test that traces goes through `PrimaeUITests/LetterTracer.swift`: one
continuous synthesized touch per stroke, in order and direction, through every
checkpoint, at about child speed. The points come from the APP, not from the
test: launch with `LetterTracer.launchArgument` (`-tracingGeometryHook`) and a
`#if DEBUG`-only accessibility element publishes the loaded checkpoints in
window points (absent from Release-Study, checked with `nm`/`strings`).
Synthesized touches take NATIVE-PORTRAIT screen points, so the tracer maps
through XCUITest's own coordinate transform; a straight `press(thenDragTo:)`
swipe does NOT complete guided (the negative control in `RealTracingUITests`).
Do not add a test that "draws" with a single straight drag.

**6. A git worktree builds from any directory name (since #58).** The package
is referenced as `XCLocalSwiftPackageReference ".."` (`relativePath = ..`),
i.e. the checkout that contains the project, so a worktree resolves its OWN
source. The 2026-09-17 measurement that a worktree "CANNOT BUILD unless its
directory is named `Primae`" described the pre-#58 reference (a directory named
`Primae` two levels up) and is history only. What to check on any new worktree: that the build
resolves the worktree's own source, not the primary checkout's.

**7. Debug-Study compiles the PrimaeNative package and the unit tests at
`-O` (INTEG-R33, 2026-11-28).** At `-Onone` the nonisolated TDPSOLA2 render
suites filled every cooperative-pool thread, so the main actor, and every
`@MainActor` test queued on it, starved: on the iPad the Swift Testing half
took 2419.9 s (2087 tests) and CI's "iOS Build & Test" on main was cancelled
after 50+ min at `45dee907` and `d46e9e23`. SUITETIME measured the same build
with the package at `-O`: XCTest 72 tests in 173.5 s, Swift Testing 2087 tests
in 95.7 s, all green. Mechanism: `Package.swift` adds
`.unsafeFlags(["-O"], .when(configuration: .debug))` to both package targets
(Xcode's `SWIFT_OPTIMIZATION_LEVEL` does not reach a package target), and the
Xcode project's `PrimaeNativeTests` target sets `SWIFT_OPTIMIZATION_LEVEL =
-O` for Debug-Study. Xcode still passes `-Onone` to the package driver; the
later `-O` wins, and `swiftc -###` shows the frontend gets `-O -D DEBUG`, so
`#if DEBUG` surfaces still compile in. What `-O` takes away: `assert()` and
`assertionFailure()` compile out. Use `precondition` inside `#if DEBUG`
(never in code that reaches Release-Study) or a testable check instead. The
host app target's few sources stay at `-Onone`.

**5. A test must not mutate global state — Swift Testing runs suites in
PARALLEL, and the failure shows up in someone else's test.** Measured the
same day, by making the mistake: `LetterWeightFallbackTests` set
`de.flamingistan.primae.fontWeight` in `UserDefaults.standard` to drive the
Light→Regular fallback, and while it was set, `StrokeGeometryGoldenTests`
loaded Light geometry and failed its frozen baseline — a test in a
different file, with nothing in its own code wrong. If a behaviour depends
on a setting, give the production type a **seam** for it
(`LetterRepository.init(weight:)` was added for exactly this) and inject
the value; never flip a global and rely on a `defer` to put it back, because
the window between the two is where every other test runs.
Every PrimaeNativeTests suite carries `.isolatedDefaults`; inside it
`UserDefaults.standard` is a per-test domain (P-12). Exempt by name:
`HostedTestIsolationTests`. `scripts/check_isolated_defaults.py` (pinned by
`scripts/tests/test_isolated_defaults_guard.py`, CI "Script tests") fails on a
suite, an implicit suite or a free `@Test` without it; it is a source scan, so
it runs on CI/the Mac, not on the iPad.

**MEASURED 2026-09-17 — a thorough test file that never executes.**
`StrokeCalibrationOverlayHelpersTests.swift` was wholly `#if !STUDY_BUILD`,
so none of it ever ran. **Resolved 2026-11-30 (R-120):** it was deleted
together with `StrokeCalibrationOverlay.swift` and the two other never-
compiled test files (`LifecycleReminderTests`,
`LocalNotificationSchedulerTests`); last present at `28748c51`. No file in
either test target is `#if !STUDY_BUILD` any more. The calibrator produced
the corpus; the bake pipeline (`scripts/generate_strokes_auto.py`) does not
depend on it.

**And 14 of the app's 140 source files declare no type that either test
target names** (MEASURED 2026-12-23 at `7a1999a7`). Method: the names of the
types each `.swift` file in `PrimaeNative` + `Primae` declares, looked up as
whole words in `PrimaeNativeTests` + `PrimaeUITests`, `//` comments stripped:

```bash
python3 - <<'PY'
import re,subprocess,pathlib
ls=lambda *p:[x for x in subprocess.check_output(["git","ls-files","-z",*p],text=True).split("\0") if x.endswith(".swift")]
rd=lambda f:re.sub(r"//.*","",pathlib.Path(f).read_text())
D=re.compile(r"\b(?:class|struct|enum|actor|protocol|typealias)\s+([A-Z]\w*)")
tok=set(re.findall(r"\w+"," ".join(map(rd,ls("PrimaeNativeTests","PrimaeUITests")))))
app=ls("PrimaeNative","Primae");z=[f for f in app if not set(D.findall(rd(f)))&tok]
print(len(z),"of",len(app));print(*z,sep="\n")
PY
```

It is a name search, not coverage, and errs both ways. Five of the 14 declare
no type at all (extension-only), and tests name members of four of those
(`AudioEngine+Loudness`, `SonificationAtomics`, `ResearchExportPreparation`,
`TracingViewModel+ScenePhase`; `git grep -w`). `SchuleWorldView`,
`LetterKnowledgeTaskView` and `TurnDevicePromptView` are reached only by
`PrimaeUITests`, through accessibility identifiers, and never in CI. A named
type is not thereby tested. The earlier figures (32 on 2026-09-17, 27 of 100
on 2026-09-20) had no recorded method, so do not read 27 → 14 as a trend.
What still matters, by risk:
**`SchuleWorldView` and `WorldSwitcherRail` no longer show a star total
(COVGAP17, 2026-12-14).** The rail's and Schule's star displays and
`FreeWriteFeedback(score:)` were casual-only and are deleted;
`LetterStars.total(for:)` survives with no app caller, pinned only by
`StarTotalTests`/`LetterStarsTests` (queued for COVGAP18). The 2026-11-16
claim that both views call it is history only. `SettingsView` (the proctor's
arm configuration) is reached by two code hits (re-measured 2026-11-16):
`NewParticipantResetTests` reads `SettingsView.defaultsKey`, and
`ComparisonControlDomainsTests` pins the Vergleichsmodus panel's option
lists, ranges, steps and "(Vorgabe)" labels against the store through the
extracted `ComparisonControlDomains`. Its 32 `@State` properties themselves
(re-measured 2026-12-06, after audit P-14 removed three dead ones)
are still untested.
`StoreFileQuarantine` (data-loss prevention) and `LetterStars` /
`PhaseDotIndicator` **are now genuinely covered** (`CalibrationSessionLogger`
was too, and was then deleted as dead code with its tests, audit P-14,
2026-12-06: its only caller went with R-120) (`ce5a6dea`, `4c9ff51f`); the 2026-09-17 list must
not be read as current.

> **Note:** `xcodebuild` is NOT available on claudebox (Linux). Only Swift syntax
> checking works locally. Full build/test runs on the hosted xcode-27 GitHub Actions
> runners. Always verify CI passes after pushing.
> Physical-iPad testing is a deliberate LOCAL act on the Mac: it requires
> `-allowProvisioningUpdates` and an unlocked, connected iPad. It is NOT automated
> and never was.

> **LIFTED (2026-09-16, evening — sandboxed seat on this Mac). The 2026-09-03
> and 2026-09-16 blocks below are SUPERSEDED for this configuration;
> `xcodebuild` and `xcrun simctl` now work from a sandboxed seat.** Measured,
> not relayed. `~/.claude/settings.json`'s `sandbox.excludedCommands`
> (`:216-224`) now carries `xcrun simctl *`, `xcodebuild *`,
> `/Users/musicbox/.swiftpm/*`, and
> `/Users/musicbox/Library/Caches/org.swift.swiftpm/*`. What that bought,
> measured this session:
> - Bare `xcodebuild -version` → `Xcode 27.0` (`27A266a`); bare
>   `xcrun simctl list devices available` → the full device list.
> - A full clean `xcodebuild build` at a **fresh** `-derivedDataPath` (so
>   SwiftPM resolution ran from scratch, the exact thing that used to return
>   `permissionDenied`) → `** BUILD SUCCEEDED **`, 115 compile invocations,
>   zero `error:`, zero `permissionDenied`, zero `CoreSimulatorService`
>   failures.
> - `nm -jU …/Primae.app/Primae | grep primae_build_identity` →
>   `_primae_build_identity_study`, exactly one hit.
>
> Do **not** read the older blocks as current. They remain accurate about the
> configuration that produced them; re-measure before trusting either way.
>
> **The call-shape rule is NOT specific to `git` — it governs every entry in
> `excludedCommands`, and it bit this session.** The match is on the call's
> *leading top-level word*, so `rm -rf X; xcodebuild test …` runs **sandboxed**
> (`rm` leads), while `xcodebuild test …` alone runs unsandboxed. Measured
> consequence: the sandboxed variant wrote a result bundle with **no root
> `Info.plist`** — `Data/` and `Staging/` present, never finalised — which
> `xcrun xcresulttool` then refuses (`Failed to create a new result bundle
> reader`). Nothing else about that run was wrong, and the mistake is
> invisible in the command's own output. Keep `xcodebuild` / `xcrun` as the
> literal first word.
>
> **Extended 2026-09-16, same night — a variable-assignment or
> command-substitution PREFIX breaks the match too.** `C=$(xcrun simctl
> get_app_container …)` runs **sandboxed**: the call's leading word is `C=`,
> not `xcrun`. Measured symptom is the exact one the exclusions exist to
> prevent — `CoreSimulatorService connection became invalid. Simulator
> services will no longer be available` — while the identical command with
> `xcrun` bare at the front succeeds on the same device seconds later. This
> is the same class as the `cd … && git commit` and `sh -c "git …"` shapes
> above, and it is the THIRD distinct spelling of the trap to cost time:
> **anything in front of the excluded word — a wrapper, a `cd`, an
> assignment, a `$( )` capture — re-sandboxes the whole call.** Assign in one
> call, use it in the next; never capture an excluded command inside a
> substitution.
>
> **Extended again, 2026-09-21 — `time` is a fourth spelling of the same
> trap, and the `cd` case bites even when the target is the directory you're
> already in.** `time xcodebuild test …` ran sandboxed (`time` leads, not
> `xcodebuild`) and failed on the same `CoreSimulatorService`/permission
> shape as the traps above. Separately, three `git commit -S` attempts this
> same night were each issued as `cd /Users/musicbox/repos/Primae && git
> commit -S …` — redundant, since that was already the working directory —
> and each ran sandboxed anyway, masking a real signing question behind
> `KEY_UNUSABLE`/`Operation not permitted`-shaped errors for hours before the
> shape itself was checked. The rule from above already covers this (`cd` is
> already named), but "the cd target is already cwd" reads as harmless and
> isn't: the match is on the literal string, not on whether the prefix
> changes anything. Issue an excluded command as a bare call with nothing
> before it, full stop — never prepend `cd` even to the current directory,
> never time it, never wrap it.
>
> **Extended 2026-11-23 — a trailing output redirect breaks the match too.**
> `xcodebuild test … > file` ran sandboxed and failed the same way the
> prefixed shapes above do, although `xcodebuild` is the leading word. So
> nothing may come after the excluded command either: no `> file`, no
> `2>&1 | tail`, no pipe. Let the output stream to the tool, or have the
> tool write it (`-resultBundlePath`), and read the file in a separate call.
>
> **CORRECTION, same night — the cd-prefix trap explained SOME of that
> night's `KEY_UNUSABLE` failures, not all of them, and the remaining ones
> are a separate, permanent finding: a Claude Code seat cannot sign commits
> in this project, full stop.** After the three cd-prefixed attempts above
> were correctly diagnosed as call-shape, a fourth attempt — `git add
> CLAUDE.md && git commit -S -m …`, genuinely bare, leading word literally
> `git`, no `cd`, no wrapper, the identical shape a working commit from
> David's own terminal had just used successfully on the same repo/branch —
> failed identically (`Couldn't load public key … No such file or
> directory`, `KEY_UNUSABLE`). A direct `ssh-keygen -Y sign` test, also
> correctly bare-shaped, had already failed the same way earlier the same
> night. Three consistent, correctly-shaped failures from the same Claude
> Code session, none of them a call-shape artifact. The session that ran
> them has **no controlling TTY** — `tty` → not a tty; `[ -t 0 ]` / `[ -t 1 ]`
> both false — confirmed unconditionally and independent of call shape.
> `yubi-sign.sh`'s design depends on writing the physical-key touch prompt
> to a real terminal; a seat with no controlling TTY cannot deliver that
> prompt regardless of how the command is shaped. David's terminal working
> proves the key, the wrapper, and libfido2 are all fine — it does not
> and cannot prove a Claude Code seat can sign, because the seat's
> structural limitation (no TTY) is orthogonal to whether the signing
> chain itself works. **This was already this project's standing
> convention (signing is David's, on his terminal); tonight re-confirmed it
> the hard way, at the cost of hours chasing what looked like — and partly
> was — a call-shape bug.** A future session hitting `KEY_UNUSABLE` from a
> Claude Code seat should check `tty`/`[ -t 0 ]`/`[ -t 1 ]` FIRST, before
> re-deriving the call-shape investigation above: if there's no controlling
> TTY, that's the whole answer, and no amount of correcting the command
> shape will fix it.
>
> **SUPERSEDED 2026-10-03 — "cannot sign, full stop" is FALSE, and it cost a
> session real work to believe it. The TTY is real; the conclusion drawn from
> it was not.** Four commits were signed from a seat with `tty` → `not a tty`
> and `[ -t 0 ]`/`[ -t 1 ]` both false, on the same repo, the same branch and
> the same key: `f323b44d`, `c8f6f1f7`, `bd0ae26e`, `ae177e61`, every one
> verified genuine afterwards by `git log --format=%G? → G` with
> `SHA256:jfM/zcvEffP7O2jMHLw1ofUUaLIxM0GN2jkO/t43NI8` — the same key as the
> rest of history. **Three signed first try; one needed exactly one retry.**
>
> **The actual variable is whether a touch lands inside the wrapper's window,
> and nothing else.** `yubi-sign` reaches the FIDO authenticator over HID, not
> through the terminal, so the missing TTY costs it the *notification*, not the
> *signature* — and its own output says so, listing the bell/banner,
> notification and voice cues as unavailable on the failing runs. The key
> registers a TRANSITION, not contact: a finger resting on it through the whole
> window reads exactly like nobody touching it, which is why a run can fail and
> an identical rerun succeed seconds later. **So retry the commit.** A single
> `SIGN_REFUSED_NOTHING_WRITTEN` is evidence that no touch was registered in
> that window, not evidence that signing is impossible from here.
>
> What this file got right, and what it should keep: the wrapper's single
> error code covers several causes and cannot distinguish them, so read the
> `ssh-keygen` line it prints rather than the summary; and the call-shape rules
> above are real and independent of any of this. What it got wrong is the
> inference — an evening's failures were attributed to the seat rather than
> to an un-touched key, which is the more likely reading and the cheaper one to
> test. **Check the retry before you check anything else.**
>
> **NOTE 2026-10-14 — how work LANDS now, measured off `git log`, so the
> signing notes above are not read as the current landing path.** The audit
> fixes (PRs #44-#50, `f1d1d255` … `60e8b805`) were committed by worktree
> lanes UNSIGNED (`git -c commit.gpgsign=false`; signing is the human's) and
> landed as squash merges that the forge signed:
> `git log --format='%G? %GK %GS'` on `f3630289..60e8b805` → `G`,
> `SHA256:fMfpTI+7Q/2NYQTpPBUCoavr0WyCWq3L55CXt3AjlOQ`, signer
> `forgejo@flamingistan.com`, committer David. That is a different key from the
> SK key recorded above (`SHA256:jfM/zcvEffP…`): both verify `G`, they are not
> the same signature path. Landing (`scripts/land.sh`) runs `git commit -F` in the human's terminal, and `commit.gpgsign` is true in effect (global git config), so it signs with the SK key and DOES need the touch; a missed touch fails the commit step with nothing pushed, and the same command is simply rerun. The forge then squash-merges the PR and signs that merge commit with its own key.
>
> **SUPERSEDED 2026-10-01 — the claim below is FALSE, and the way it is
> false matters more than the fact.** Everything in this block was measured
> about ONE invocation path: `xcodebuild`/`swift build` invoked bare. The
> elimination sequence is sound *for that path* and I am not disputing any of
> it. What was never varied was the PATH. Using the `xcodebuildmcp` CLI (npm
> global; ROADMAP F12 adoption, `599436fb`) instead, from this same seat:
> package resolution, a full build, and the complete `PrimaeNativeTests`
> suite (1045 tests, 0 failed, 0 skipped) all succeeded on 2026-10-01. The
> Node wrapper reaches the same toolchain through a delegation chain that
> evidently is not the one hitting the denial.
>
> **So the "CI builds, David's terminal runs local tests" fallback this
> project has been operating under is no longer forced.** Prefer
> `xcodebuildmcp` from a seat; fall back to bare `xcodebuild` as before. Keep
> the lessons below — they explain why the bare path failed, which is still
> true and still worth not re-deriving.
>
> **THIRD AND FINAL, same night — `xcodebuild`/`swift build` package
> resolution from a Claude Code seat on this machine fails with
> `permissionDenied`, PERMANENTLY, and it is not fixable from the seat.**
> Every candidate tried this session was ruled out in turn: not a
> directory-ownership issue (`ls -ldO`/`ls -le` show normal bits, no ACL, no
> immutable flags); not Claude Code's own `allowWrite` list (reproduces
> identically through a fully unsandboxed, `git`-led call); not a Full
> Disk Access/TCC gap (the canonical `TCC.db` canary test, plus a full
> estate-repo search, turned up nothing); not a stale SwiftPM cache (David
> repopulated it fresh from his own terminal — confirmed clean resolve
> there — and the identical `xcodebuild -resolvePackageDependencies`, run
> immediately after from this seat with no flags, failed the same way);
> not a `-clonedSourcePackagesDirPath`/`-packageCachePath` redirect (tested
> directly against a directory already on the `allowWrite` list, failed
> identically); not a Claude Code config regression (`~/.claude/settings.json`
> carries every `excludedCommands` entry this file's own history says it
> should, nothing missing). **The actual cause was already documented
> before tonight started:** `homelab-ops/docs/maps/apple-build-capacity.md`,
> measured 2026-08-17, found the identical shape on this exact machine and
> named the mechanism — a single-process compiler invocation (`swiftc`)
> can have its cache path redirected around the sandbox successfully, but
> `xcodebuild`/`swift build` delegate the actual resolution/build work to
> child processes, and *"confinement is per-process and does not transfer
> across a delegation boundary."* Redirecting the target directory doesn't
> help because the write attempt is made by a delegated child process that
> the seat's unsandboxed status was never extended to, regardless of which
> directory it targets. **This is the same category of limitation as the
> no-TTY signing finding above — both are the same underlying fact,
> restated for two different Apple toolchain paths: a Claude Code seat on
> this machine cannot run `xcodebuild`/`xcrun devicectl test` locally, full
> stop, the same way it cannot complete a signing touch prompt.** The
> working pattern is and remains what CI and David's terminal already do:
> **CI builds** (hosted runners — `macos-26` when this was written, `xcode-27` since the 2026-10-01 pin), **David's terminal runs local
> device tests and signs.** A future session hitting `permissionDenied` on
> package resolution from a CC seat should stop at this paragraph rather
> than re-running tonight's whole elimination sequence — cache state,
> config content and flag redirects have all already been ruled out here,
> on this machine, the same night.
>
> **`xcrun xcresulttool` does NOT match `xcrun simctl *`.** It stays
> sandboxed, so both its `--path` and its `--output-path` must sit somewhere
> the sandbox can reach. Same for any command that is not literally
> `xcrun simctl …`.
>
> **`$TMPDIR` is NOT stable across Bash calls here, and `/tmp/claude-501` is
> a real directory, not a symlink.** Measured: `$TMPDIR` expanded to
> `/tmp/claude-501` in most foreground calls, but to
> `/var/folders/ws/544vqfxj1dbfy9vvs3mwxrr00000gn/T/` in the background shell
> and in at least one foreground call. The older claim that `$TMPDIR` is
> `/tmp/claude-501`, "a symlink to `/var/folders/ws/…/T`", is **wrong on both
> halves** — `ls -ld /tmp/claude-501` → `drwx------ … musicbox wheel`, a plain
> directory, and the two paths are different directories. A file written under
> one expansion is NOT visible under the other, which silently broke a backup
> lookup mid-session. **Do not hardcode `$TMPDIR` across the steps of a
> multi-step pass** — use an absolute path, or re-read it in each call.
>
> **Sandbox-level `/tmp` writes are still denied for NON-excluded commands**
> (re-measured): `touch /tmp/probe` → `Operation not permitted`;
> `touch $TMPDIR/probe` → OK; *reading* `/tmp` → OK. Cross-directory `mv`
> is denied for non-excluded calls too. Excluded commands are unaffected —
> they run unsandboxed and may write `/tmp` freely.
>
> **First thing a fresh seat will hit on a build: the provenance gate.** With
> ANY uncommitted change present, the `Primae` scheme's Pre-action
> (`scripts/check_project_invariants.py`, `gate_provenance()`, `:472-517`)
> fails the build outright and prints the offending `git status --porcelain`
> lines. That is by design — it is the one place `--autofix` is allowed to
> fail — so **resolve the tree, never bypass the gate.** Untracked files count;
> a fresh clone carrying two of them will not build. (2026-09-16: two untracked
> files — `.mcp.json` and `PrimaeUITests/StudyAdvanceProbeUITests.swift` —
> stopped a build dead after package resolution had already succeeded.)
>
> **`.mcp.json` state (2026-09-16).** A repo-root `.mcp.json` registering
> `xcodebuildmcp` was present and being activated via
> `.claude/settings.local.json` (`enableAllProjectMcpServers: true`) — i.e.
> F12's *declined* bridge, live, while the study configuration is frozen.
> It was moved aside (NOT deleted) to
> `/tmp/claude-501/primae-mcp.json.aside`, sha256 `d3c212f8…`, to clear the
> gate while keeping F12 declined. Note that path is a temp directory and may
> be reaped — the file is four lines and its content is recoverable from this
> entry's session transcript; if a future post-pilot session revisits F12,
> regenerate it from F12's own conditions (`docs/ROADMAP.md:411`, which
> requires it be **tracked** if ever adopted), not from the temp copy.
>
> **The 2026-09-16 simulator question is ANSWERED — the Debug-Study hang is
> `#if DEBUG`-specific and does NOT reach the pilot artefact.** (Header
> corrected same evening from "INCONCLUSIVE", once the fork was actually run
> rather than reasoned — see "RESOLVED" below.) Running the
> three-check probe (`PrimaeUITests/StudyAdvanceProbeUITests`, committed
> `62ae8bc`) end to end on the iPad Pro 11-inch (M5) / iOS 27.0 simulator:
> all three checks failed, and **none failed for the reason it was written to
> test.** The app launches without crashing and stays alive (`launchctl list`
> shows the process), but its UI freezes on a blank screen — black with a
> spinner at 8 s, white with the same spinner at 20 s, and **byte-identical**
> (`sha256 23eb09e5…`) ~6 min later, so the frame never changes. No
> `Aktueller Buchstabe …` pill ever appears, so checks 1 and 2 could not
> exercise the chevron at all; check 3's gear long-press reached the parent
> area in one run and not the next. Check 2 (per-arm audio) is void: the
> override was set and the unified log captured for each of
> `phoneme`/`spatial`/`silent`, but no arm shows any app-level playback
> request, because the app never reaches a phase in which audio is requested.
>
> **Do not read this as evidence about the three device reports.** The
> simulator is iOS 27.0 under Xcode 27.0; the pilot artefact is Release-Study
> on iOS 26.4 under Xcode 26.4, and `StudyAdvanceProbeUITests`' own header
> disclaims parity. The device is separately reported working (RELAYED, not
> measured here).
>
> **RESOLVED 2026-09-16, same evening — the fork, RUN rather than reasoned.**
> Built **Release-Study for that same simulator** (same tooling, bare
> `xcodebuild`, fresh `-derivedDataPath`) and launched it: it **renders
> correctly** — the German *"Studie kann nicht starten — Kein Teilnehmer
> eingeschrieben…"* screen, parent-area gear and rail all present
> (`/tmp/claude-501/primae-shots/10-RELEASE-sim-20s.png`). Debug-Study freezes
> on the same machine; Release-Study does not. **So the hang is Debug-only, it
> does not affect the pilot artefact, and it is not a device-relevance
> question for the study.** The DEBUG-compiled-in surfaces remain the cause
> class to investigate IF anyone later wants a working Debug build — that is a
> tooling fix, not a pilot blocker, and was deliberately not chased further.
> (Ruled out en route, so nobody re-walks it: onboarding state is NOT the
> cause. Onboarding is file-backed, not `UserDefaults`-backed —
> `OnboardingCoordinator.swift:150-158`, `Application Support/PrimaeNative/
> onboarding.json` — and that file is ABSENT on a fresh install, so
> `isOnboardingComplete` is correctly `false` and `OnboardingView()` is the
> branch that should render. `OnboardingView`'s gradient/progress-bar/footer
> never appear either, so the app is not reaching a first frame at all.)
>
> **Re-measured 2026-10-21: the Debug-Study simulator freeze still
> reproduces on Xcode 27.2 / iOS 27.2** ("App event loop idle notification
> not received", then a UI-query timeout looking for the rail), while a
> Release-Study simulator build renders (after a ~60 s idle wait at
> launch). `xctrace list devices` sees no device from a sandboxed seat, so
> Instruments traces on the iPad are a terminal act. Receipt:
> `wt-primae-audit-notes/lanes-2026-10-21/C/RECEIPT.md`.
>
> **THE PILOT CONFIGURATION IS NOW TEST-COVERED (2026-09-17). This entry
> replaces a "NAMED GAP" that said the opposite; every clause of it was true
> when written and is now false.** It read that `PrimaeNativeTests`
> structurally cannot compile against `Release-Study` because it referenced
> `#if DEBUG`-only members, that `-skip-testing:` does not prevent the
> BUILD, and that `xcodebuild test` could therefore **never** run under the
> configuration the pilot ships.
>
> **What fixed it (`6473b17e`).** Four read-only members on
> `TracingViewModel` — `debugActivePathCount`, `awaitPlaybackDebounce()`,
> `debugLetterLoadTime`, `debugLetterActiveTimeAccumulated` — are now
> compiled in BOTH configurations (none mutates state, so compiling them in
> changes no behaviour), and `AudioEngineTests`' uses of the still-gated
> `AudioEngine.debug*` accessors are wrapped in per-method `#if DEBUG`, so
> they simply do not compile under Release-Study.
>
> **MEASURED end to end on the physical iPad, 2026-09-17:**
>
> ```
> xcodebuild build-for-testing -project Primae/Primae.xcodeproj \
>   -scheme Primae -configuration Release-Study \
>   -destination "generic/platform=iOS" \
>   -derivedDataPath /tmp/dd-reltest ENABLE_TESTABILITY=YES \
>   CODE_SIGNING_ALLOWED=NO
> → ** TEST BUILD SUCCEEDED **, zero `error:` lines
>
> xcodebuild test -project Primae/Primae.xcodeproj -scheme Primae \
>   -configuration Release-Study -destination "platform=iOS,id=<UDID>" \
>   -derivedDataPath /tmp/dd-relrun ENABLE_TESTABILITY=YES \
>   -allowProvisioningUpdates -only-testing:PrimaeNativeTests
> → Test run with 960 tests in 98 suites passed after 182.768 seconds
>   with 1 known issue.   ** TEST SUCCEEDED **
> ```
>
> **The shipping configuration is covered**, at the same count as
> Debug-Study. The known issue is
> `CalibrationSessionLoggerTests.twoSavesInTheSameSecondCollide`, which is
> deliberately marked. **(Annotated 2026-10-05: that known issue NO LONGER
> EXISTS. The same-second filename collision was fixed in #42 (`009ebf42`) —
> `CalibrationSessionLogger.uniqueCaptureURL` suffixes a taken name — and
> the test is now the plain `twoSavesInTheSameSecondAreTwoCaptures`. The
> suite has no known issues; David's standing rule is that known issues are
> fixed, not accepted, so do not mark a new one with `withKnownIssue`.)**
> `ENABLE_TESTABILITY=YES` on the command line is
> still REQUIRED — what this validates is the `-O` build with DEBUG
> surfaces compiled out, not the signed artefact bit-for-bit. **ROADMAP
> F11's blast radius is now bounded**: `swiftlang/swift#88173` is an
> inliner crash in `-O` + `-default-isolation MainActor`, exactly this
> configuration, and the whole suite runs clean there.
>
> **HAZARD — `xcodebuild test` overwrites the artefact you just verified.** A
> test run rebuilds into the same `-derivedDataPath`, replacing the signed app
> with an unsigned/testability variant. Measured: `devicectl device install`
> then failed with `0xe800801c (No code signature found)` and `nm -jU`
> returned no identity symbol at all. **Verify first, then build elsewhere** —
> give `test` a different `-derivedDataPath` than the artefact you intend to
> install.
>
> **HAZARD — a device test run REPLACES the pilot artefact ON THE iPAD, and
> the identity guard does not catch it.** MEASURED 2026-09-17, from the
> project's own `Primae/Primae.xcodeproj/project.pbxproj`:
> `Debug-Study` and `Release-Study` both carry
> `PRODUCT_BUNDLE_IDENTIFIER = com.flamingistan.primae.study`. One install
> slot. So `xcodebuild test -destination "platform=iOS,id=<UDID>"` installs
> its Debug-Study build **over** the pilot artefact and kills any running
> instance — which is what a reinstall/open/close loop on the home screen
> actually is. Observed by David as "the app gets installed, opened for 2
> seconds then closed and repeat", and it is what a seat will mistake for a
> product crash: an artefact seen alive at t+6 s and t+12 s and gone by
> t+18 s, with NO crash log, is this, not a defect. `nm` cannot tell you
> either, because both configurations link the same
> `_primae_build_identity_study` — the guard separates study from casual,
> not study-debug from study-release.
>
> **Consequence, and it is a pre-session gate: after ANY device test run,
> the iPad's "Primae Studie" icon is a Debug-Study build with `#if DEBUG`
> surfaces compiled IN — the thing the section above forbids on a child's
> iPad. Reinstall the Release-Study artefact before every participant
> session; treat a device test run as invalidating the installed artefact.**
>
> Considered and NOT done: giving Debug-Study its own bundle ID so the test
> build installs sideways. It would change the configuration the device-test
> instrument depends on — the instrument the Team-ID fix (`b1ab17a`) had just
> made work — and a procedural gate costs nothing by comparison. Triaged and
> dropped deliberately, not overlooked.
>
> **HAZARD — `scripts/run_device_uitests.sh` cannot be invoked from a
> sandboxed seat.** Its documented usage passes the target UDID as the
> script's first argument, so the call's leading word is the script PATH — not an entry in
> `excludedCommands` — so the whole call runs sandboxed and dies on
> CoreDeviceService. Issue the underlying bare `xcodebuild test …` instead;
> the exact command is the script's own `exec` line.
>
> **FOUR findings from the 2026-09-16 late session. The third is the one
> most likely to cost a future seat a wrong conclusion rather than just
> time.**
>
> **1. `PrimaeNativeTests` COULD NOT build under `Release-Study` — Fixed
> 2026-09-17 (`6473b17e`); superseded by the entry above, kept here only so
> this "FOUR findings" list is not read as current.** For the record of
> what it was: the target referenced `#if DEBUG`-only members
> (`TracingViewModel.awaitPlaybackDebounce`,
> `AudioEngine.debugShouldResumePlayback`), `ENABLE_TESTABILITY=NO` made
> the module refuse to resolve entirely, forcing `ENABLE_TESTABILITY=YES`
> merely moved the failure to those members, and `-skip-testing:` does not
> prevent the BUILD — so `xcodebuild test` could never run under
> Release-Study. **All of that is now false**; the suite runs there, full
> count, and `scripts/run_device_uitests.sh` defaulting to Debug-Study is
> now a default rather than a necessity.
>
> **2. Unit tests on the physical iPad — FIXED 2026-09-17, and the
> recorded cause was wrong.** This entry used to read "cannot be RUN on the
> physical iPad from this seat … a device-verified unit test is not
> available as an instrument". The symptom was real and is quoted below,
> but it was never a seat limitation and never a platform one: it was two
> `DEVELOPMENT_TEAM` values disagreeing inside this project.
>
> Symptom, for recognition: the injected bundle failed to load with
> `code signature … not valid for use in process: mapping process and
> mapped file (non-platform) have different Team IDs`, producing
> `Failed to load the test bundle`, after which xcodebuild ran only
> `PrimaeUITests` and reported nothing about the unit bundle — which is
> why it read as "unit tests just don't work on device". UI tests were
> unaffected because they run in a separate runner process.
>
> Cause, measured: the app target sets `DEVELOPMENT_TEAM = J7JH8FJK2W` in
> both Study configurations, while the unit-test target set NO team, so it
> inherited the PROJECT-level default `XMX37BH48B`. Two teams. Building
> and reading the signatures back showed it plainly —
> `Primae.app TeamIdentifier=J7JH8FJK2W` against
> `PrimaeNativeTests.xctest TeamIdentifier=XMX37BH48B`.
>
> Fix (`b1ab17a`): set the unit-test target's `DEVELOPMENT_TEAM` to the
> app's in Debug-Study and Release-Study. Both bundles now sign
> `J7JH8FJK2W`, and the full suite runs on the device:
> `✔ Test run with 901 tests in 90 suites passed after 186.966 seconds.`
> **A device-verified unit test IS available as an instrument now** — it is
> the strongest check this project has, and it costs one `xcodebuild test`
> with `-destination "platform=iOS,id=<UDID>"`. Reach for it before the
> simulator when the question is about real hardware.
>
> Still true: `xcrun devicectl device copy from` has no `bundleContainer`
> domain, so the INSTALLED binary still cannot be pulled for `nm`.
>
> **BUT `xcrun devicectl` reaches further than this file recorded — MEASURED
> 2026-09-21, and the omission cost real work.** All of these work from a
> sandboxed seat:
> - **`xcrun devicectl device capture screenshot --device
>   00008103-000E60311AE8801E --destination /tmp/primae-live.png`** — a
>   2732×2048 PNG of the LIVE iPad. This is how the child-facing screen gets
>   checked without a human holding the device; it is the answer to "is the
>   tracing UI correct right now". Also `device capture screen-record`.
>   **Substitute the current UDID from `xcrun devicectl list devices`, and
>   write to an absolute path: `$TMPDIR` is not stable across calls, so a
>   path that expanded in one call does not exist in the next.**
> - `xcrun devicectl device process launch --device
>   00008103-000E60311AE8801E --terminate-existing
>   com.flamingistan.primae.study` — relaunch cleanly between runs.
> - `device info lockState` (is it unlocked?), `device info voiceover`,
>   `device settings voiceover`, `device info mountpoint`,
>   `device orientation`, `device pasteboard`, `device sysdiagnose`.
> - `device copy from` with **container-relative** sources:
>   `--source tmp/primae_progress_ALL_2026-09-18_161622_all38.csv` and
>   `--source "Library/Preferences/com.flamingistan.primae.study.plist"`.
>   A bare filename gives `CoreDeviceError error 7000`. The app's live
>   preferences and its `Library/Application Support/PrimaeNative/` files
>   (progress, dashboard, archive) are readable this way.
>
> Two corrections that follow: an "open forge PR" question IS answerable here
> (`git ls-remote origin 'refs/pull/*'` — the REST API 403s and the web UI
> redirects to login, which is what misled an earlier pass), and
> `xcrun xcresulttool` IS usable via `get object --legacy` (only the newer
> `get --path …` form and `get test-results summary` are sandbox-blocked).
>
> **3. Anything measured under a UI test measures the HARNESS, not the
> app.** This one produced a wrong number tonight, and the error was 2×.
> The UI-test build injects `PrimaeNativeTests.xctest`, which carries **its
> own copies of the letter resources**: measured in a Debug-Study device
> build, `strokes.json` appears **348 times across FOUR trees** (the app's
> `PrimaeNative_PrimaeNative.bundle`, a `Frameworks/` copy, and two inside
> `PlugIns/PrimaeNativeTests.xctest`) against **87 in the shipped app**.
> `Bundle.main.resourceURL` enumeration descends into `PlugIns/` and
> `Frameworks/`, so it collects all four. A count taken under test is
> therefore inflated by the harness itself. **Measure the shipped
> configuration or you are measuring the test rig.** The way that worked:
> build `Release-Study` for the device, have the app write the numbers into
> its own container, launch it with `devicectl`, and read them back with
> `xcrun devicectl device copy from --domain-type appDataContainer
> --domain-identifier com.flamingistan.primae.study`.
>
> **4. The resource over-collection: cause, fix, and the numbers.**
> `BundleLetterResourceProvider.searchBundles` lists the module bundle AND
> the app bundle, and the app bundle *contains* the module bundle, so
> `allResourceURLs()` returned every letter file twice. Fixed at the source
> by de-duplicating on `resolvingSymlinksInPath().path` — **not**
> `standardizedFileURL`, because iOS containers appear as both `/var/…`
> and `/private/var/…` and the latter does not resolve symlinks (measured;
> the first attempt at this fix therefore removed only half the
> duplication). Measured on the physical iPad in Release-Study, before →
> after: **assets 118 → 59**, **repoLoad 14236 ms → 7069 ms**, **footprint
> 136.6 MB → 82.7 MB**. 118 is exactly 2×59; 59 is exactly the Regular
> weight's letter count, i.e. one asset per letter. Load halves and
> footprint falls 39% on every launch. Commit `84f6704`.
>
> **The chevron fix (`17178c0`) — the duplicate navigation pool.**
> `visibleLetterNames` returned FIFTEEN entries for a three-letter
> trained subset (five copies of each) because `allResourceURLs()`
> collected every letter file repeatedly. `nextLetter()` navigates that
> pool BY INDEX — `visible[(idx + 1) % count]` — so from the first `"I"`
> the successor was the second `"I"`, `load(letter:)` reloaded the same
> letter, and the chevron looked dead on every tap. That was the whole of
> report 1. Fixed at the navigation layer by de-duplicating the ordered
> pool, and at the source by `84f6704` above.
>
> **THE SPATIAL GLISSANDO IS OUT — RULED 2026-09-18. This block replaces
> one that said the opposite; that instruction is superseded, not
> softened.** It used to read "DON'T FIX THE SPATIAL GLISSANDO — IT IS
> THE SPECIFICATION", on the grounds that `04-implementation.typ:17`
> specifies the scripted sweep verbatim and that removing it is a protocol
> change requiring the thesis to move with it. That reasoning was sound on
> its own terms and the ruling rejects its premise.
>
> **David's ruling, in his words:** the glissando "was just distracting not
> helping", and **the study contrasts SILENCE vs LETTER-UNRELATED SOUND vs
> PHONEME.**
>
> Under that contrast the sweep was not serving the symmetry it was
> written for — it was breaking it. The phoneme arm's demonstration is a
> pure EXPOSURE (here is the sound); the sweep made the spatial arm's
> demonstration a MAPPING LESSON, a different KIND of event rather than
> the same event with different audio. **A steady carrier for the same
> two-second window is the correct matched demonstration:** each arm
> presents its own sound, for the same length, and teaches nothing beyond
> it. So `6fb7233`'s removal STANDS.
>
> **SUPERSEDED 2026-10-05 (protocol revision 5) — the steady carrier is
> REVERSED too.** In a study session the observe sound now TRACKS the
> animated dot in both sound arms, through the same `ArmCoupling` mapping
> the pen uses (pitch from y in both sound arms from r26; spatial only r5–r25). The scripted
> full-range sweep stays out. `docs/DECISIONS.md`, "Reversal 2026-10-05",
> is the governing text; the paragraph above is the 2026-09-18 record.
>
> `PreTaskDemonstration.axisSweep` survives only behind
> `StudyComparisonSettings.spatialAxisDemonstration` (OFF by default,
> matching the ruling) as a researcher affordance for hearing the old
> behaviour — NOT as an open protocol question.
>
> **THE THESIS IS NOW THE OUTSTANDING WORK.** Measured 2026-09-20:
> **6** locations still describe the sweep as present (strict), **12** if
> locations presupposing a mapping-teaching demonstration are counted too
> — `content/04-implementation.typ:17`, `docs/DECISIONS.md:118`,
> `docs/DECISIONS.md:127-130`, `docs/THESIS_FRAMING.md:485-487`,
> `docs/design-facts.json:40`, `docs/design-facts.json:56`, plus (loose)
> `02-background.typ:107`, `06-evaluation.typ:62`, `07-conclusion.typ:9`
> and three more. (`glissando` appears ZERO times in the thesis; the
> earlier "~28 locations" figure was relayed with no derivation and
> overcounts by 2.3×–4.7×.) **And the reword is mechanically blocked
> until both move together:** MEASURED in
> `/Users/musicbox/repos/master-thesis`, `docs/design-facts.json` requires
> the literal string `"axis demonstration"` for
> `content/04-implementation.typ` and `docs/THESIS_FRAMING.md` — **NOT
> for the background chapter, which is not in `thesis_must_contain` at
> all** — and `scripts/check_design_currency.py` enforces it as a
> whitespace-normalised, case-insensitive substring test. Update the prose
> and the fact in the same pass, or the check fails for a reason that is
> correct.
>
> **The spatial demonstration now fails loudly instead of skipping in
> silence (`5a59c36`).** `armPreTaskDemonstration`'s `.spatial` branch
> opened with `guard !samples.isEmpty else { return }` — unlike
> `.phoneme`, which cannot reach its demonstration without a file because
> the preconditions refuse the session first. That guard was the only
> thing between the arm and a demonstration that never plays, and it
> returned silently: no sound, no on-screen signal, nothing in the
> record, so a session could run and be analysed as though the arm had
> been delivered. Now logs a fault, matching "a fault, not a quiet skip
> (C1-6)" — the standard this codebase already states for the phoneme
> branch's equivalent case. Chosen under the 2026-09-16 standing rule
> (prefer the option with no new audible artifact, no confound, no risk
> to data validity, even at extra cost); it changes nothing audible,
> because the path is currently unreachable.
>
> **Report 2's audio finding, and its limit.** Both sound arms were
> driven on the physical device and both were shown to RESOLVE the right
> asset and REQUEST playback: `arm=phoneme` → the letter's
> `I_phoneme1.wav`; `arm=spatial` → the shared letter-independent
> `spatial_carrier.wav`, `autoplay=true`, 2.0 s window, 40 axis samples.
> **That establishes the engine was ASKED to play. It does not establish
> that sound left the speaker** — no XCUITest can, on simulator or
> device, and this is the caveat that must travel with the result. It was
> later confirmed by ear that the spatial arm is audible.

> **Correction (2026-09-03, measured from a sandboxed Claude Code seat on this
> Mac — a different environment than claudebox above).** Neither `swift build`
> nor `xcodebuild` works from here; there is no local fallback because only
> `test` is blocked — **build is blocked too.** A claim otherwise, relayed
> from another seat or a prior session, did not reproduce; re-measure before
> trusting it again:
> - `swift build` fails at manifest compilation: `couldn't create cache file
>   '.../xcrun_db-*' (errno=Operation not permitted)`, and
>   `~/Library/org.swift.swiftpm/*` reports not accessible/writable.
> - `xcodebuild build` and even a bare `xcodebuild -resolvePackageDependencies`
>   (default derived-data path, no override) fail identically: `CoreSimulatorService
>   connection became invalid` (the XPC connection itself is refused) followed by
>   `error: permissionDenied` on package resolution. Not a `-derivedDataPath`
>   artifact — reproduces with Xcode's own default path.
> - Only CI (hosted `macos-26` runner when this was written; `xcode-27` since the 2026-10-01 pin) can build or test this project from a
>   sandboxed seat. Prepare the change, then hand off to a build-capable seat
>   or David's terminal — don't spend a round trip re-discovering this.
> - `gh run list` (and `gh api .../actions/runs`) also fails locally with a
>   Go-TLS certificate error specific to that endpoint; `curl` with the token
>   from `gh auth token` against the same URL works. Use curl for reading CI
>   results from a sandboxed seat.

> **Follow-up (2026-09-16, sandboxed seat) — the block above, located
> precisely, plus one call shape that silently loses the simulator.**
> Measured while trying to run a simulator UI-test pass. It refines the
> 2026-09-03 note; it does not contradict it (`xcodebuild` is still
> blocked), but the block is narrower than "Simulator services will no
> longer be available" reads — see D.
>
> **A. The `permissionDenied` on package resolution is the SwiftPM
> home-directory state, probed directly.** `touch
> ~/Library/Caches/org.swift.swiftpm/primae-probe` and `touch
> ~/.swiftpm/probe` both return `Operation not permitted`. SwiftPM names
> the same targets itself in the lock files it drops in `$TMPDIR`:
> `_Users_musicbox_Library_Caches_org.swift.swiftpm_manifests_manifest.db.lock`
> and `_Users_musicbox_.swiftpm.lock`. It is not fetching: `Package.swift`
> declares zero remote dependencies, and the project references only
> `XCLocalSwiftPackageReference ".."` (a different relative path when
> this was measured; #58 changed it). Five build attempts,
> four distinct levers — fresh `-derivedDataPath`, a clone of an
> already-resolved derived data (286 MB, `SourcePackages` present),
> `-packageCachePath "$TMPDIR/…"`, `HOME` relocation, and
> `-disableAutomaticPackageResolution
> -onlyUsePackageVersionsFromResolvedFile` — all returned `BUILD_RC=74`
> with the identical `xcodebuild: error: Could not resolve package
> dependencies: error: permissionDenied` (twice). None of them redirects
> the denied writes. Those lock files also show an earlier seat
> resolving successfully against `/tmp/dd-sim-drive`, so this is
> seat/sandbox state, not a property of the project.
>
> **B. Simulator access is scoped by CALL SHAPE, exactly as the signing
> section below documents for `git commit` — same failure mode, a
> different rule underneath.** A bare `xcrun simctl list devices
> available` works, foreground *and* background, and returns the full
> device list including a booted device. The same command inside a
> nested shell does not: `sh -c 'xcrun simctl list devices available'` →
> `CoreSimulatorService connection became invalid … Connection refused`.
> Reproduced across two runs. This alone kills `/tmp/primae-sim-pass.sh`
> as written, since its own usage line is `sh /tmp/primae-sim-pass.sh …`
> — making its first `simctl` call a grandchild of the Bash tool call.
>
> **C. `/tmp` is not writable from this seat; `$TMPDIR` is — and they
> are the same directory.** `touch /tmp/primae-probe-write` →
> `Operation not permitted`; `touch "$TMPDIR/primae-probe"` succeeds.
> `$TMPDIR` is `/tmp/claude-501`, a symlink to `/var/folders/ws/…/T`, so
> `simctl io … screenshot "$TMPDIR/x.png"` reports its own output path as
> `/var/folders/…/x.png` — one file, not a redirect. The sim pass
> hardcodes `/tmp` for every log and for `-derivedDataPath`, so it cannot
> run here as written; substituting `$TMPDIR` throughout is the fix.
>
> **D. Measured as NOT blocked, so don't over-read B:** `xcrun simctl
> install`, `launch`, `io … screenshot`, and `spawn … log show` all
> succeed (rc=0, with real app log lines returned). The unified-log
> channel is reachable, so an audio-arm check's *instrument* is sound —
> what a sandboxed seat cannot do is build the test bundle that would
> drive the flow. "CoreSimulatorService connection became invalid"
> printed by an `xcodebuild` run is not a statement about `simctl`.

> **Commit signing runs IN a Claude Code session — invoking `git commit`
> directly is not a handover. The physical touch reaching David is a
> separate, less reliable step, and a failure there is not the same claim
> as "signing is impossible from here."** Both halves are measured, not
> assumed — read them as two distinct findings, not one:
>
> 1. `ls`/`cat` on `~/.ssh` return `Operation not permitted` from a
>    sandboxed Bash tool call, which looks like a hard block on reading the
>    signing key — it is not one for `git commit` itself. Six commits
>    signed and pushed directly from this session on 2026-09-03
>    (`b2d5397` through `a4f4c9b`, later squash-merged as `881116b`), each
>    confirmed genuine with `git log --show-signature` (`Good "git"
>    signature ... ED25519-SK key`), completed synchronously with no hang
>    and no visible prompt delay. The earlier same-day claim that this was
>    structurally impossible was never re-tested before being written down,
>    and did not hold up.
> 2. The SAME evening, a seventh attempt (via `land.sh`, same repo, same
>    key) failed differently: `yubi-sign` — the wrapper that signs and cues
>    David — threw an AppleScript error trying to raise the notification
>    ("NOTE notification channel unavailable... syntax error"), then
>    reported the public key as unreadable, and `git commit` never wrote
>    the object. Nothing was committed or pushed; land.sh's own failure
>    discipline caught it cleanly. This is real, and it is not the same
>    finding as (1) reversed — six clean signs and one failed notification
>    cue are consistent with "direct invocation works, the cue-to-David
>    path is not yet fully reliable," which is narrower than either "always
>    works" or "structurally blocked."
>
> Run the commit directly from the session; that part holds. If a commit
> fails or stalls, that is new information about the notification/signing
> path specifically to record and investigate on its own terms — not proof
> the retracted claim was right, and not something to silently retry past
> without noting it happened.
>
> **2026-09-04 — WHY the direct route works, mechanically, and why a
> diagnostic probe of "signing capability" using `ssh-keygen`/`ssh-add`
> directly is not a valid test of it.** MEASURED off this machine's own
> `~/.claude/settings.json` (global, one file, governs every project —
> confirmed by reading it directly, not relayed):
> `sandbox.excludedCommands: ["git", "git *"]`. Claude Code's sandbox
> exclusion is evaluated **per Bash call, over that call's leading
> top-level statement** — a call whose command STARTS WITH `git` runs
> **entirely unsandboxed** (full filesystem read, including `~/.ssh`;
> real agent-socket access), and any other call — including a bare
> `ssh-keygen -Y sign -f ~/.ssh/id_ed25519_sk_homelab.pub ...` or
> `ssh-add -l` run directly to "test whether signing works" — does **not** match, stays
> fully sandboxed, and fails on the exact same `~/.ssh` denyRead this
> section's finding 1 already named. **That failure is not a capability
> regression — it is proof the probe wasn't a git-led call, nothing
> more.** (Cross-referenced against `~/repos/homelab-ops/docs/
> NOTE-proviant-signing-mechanism-2026-09-02.md` and
> `~/repos/homelab-ops/docs/systems/git-security.md`, which independently
> derived and named the identical mechanism against the identical
> settings file from a sibling project on this machine — corroborating,
> not the source of this finding.)
>
> **Practical corollary: to sign a commit in a DIFFERENT repo than the
> current working directory without breaking the exclusion, use `git -C
> /path/to/other-repo commit -S ...`, never `cd /path/to/other-repo &&
> git commit -S ...`.** `cd` as the leading statement makes the WHOLE
> compound not git-led, and the commit inside it runs sandboxed and
> fails — indistinguishable, from the outside, from "signing doesn't
> work here," when the actual cause is call shape. `git -C
> /path/to/other-repo ...` keeps `git` as the literal leading word of
> the call, preserving the exclusion, while still targeting the other
> repo. If a signing attempt ever needs to be handed to David
> instead of run directly, that handover is itself a finding worth
> recording (which specific call shape failed, and why) — not a default
> to fall back on when the first shape tried happens not to be git-led.
>
> **The rule generalises past `cd`, and stating it only for `cd` invites
> the same mistake in a different wrapper.** The exclusion keys on
> `sandbox.excludedCommands` matching the Bash tool call's LEADING
> TOP-LEVEL WORD — literally whatever the Bash tool call's command
> string starts with. `cd /path && git commit -S ...` fails because
> `cd` is that leading word. **`bash -lc "git commit -S ..."` fails for
> the identical reason**: the leading word of THAT call is `bash`, not
> `git`, even though a `git` command sits right there inside the
> string — the match is on the call shape, not on whether `git` appears
> anywhere in it. Any other wrapper has the same failure mode: `sh -c
> "..."`, a shell function that internally runs `git`, a script invoked
> as `sh some-script.sh` whose body calls `git`. **The one shape that
> keeps the exclusion is the Bash tool's command string beginning with
> the literal word `git` — nothing between the start of the string and
> that word, no shell invoked to interpret it first.** This is why a
> signing capability can look like it vanished between one attempt and
> the next when nothing about the sandbox or the key changed: the call
> SHAPE changed, and that alone flips the outcome. Before concluding
> signing doesn't work, check the exact command string that was sent,
> not just that it "used git somewhere."

1. **Swift compilation check** (claudebox Linux — basic syntax check only, SwiftUI/QuartzCore won't link):
   ```bash
   swift build 2>&1 | head -20
   ```

2. **Full build** (CI runner or local Mac):
   ```bash
   xcodebuild build -project Primae/Primae.xcodeproj -scheme Primae \
     -destination "platform=iOS Simulator,name=iPad (A16)" \
     -configuration Debug-Study CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO \
     -derivedDataPath /tmp/DerivedData-Primae 2>&1 | tail -20
   ```

3. **Full test suite** (CI runner or local Mac):
   ```bash
   xcodebuild test -project Primae/Primae.xcodeproj -scheme Primae \
     -destination "platform=iOS Simulator,name=iPad (A16)" \
     -configuration Debug-Study CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO \
     -derivedDataPath /tmp/DerivedData-Primae 2>&1 | tail -30
   ```

4. **strokes.json validation** (works anywhere with python3):
   ```bash
   python3 -c "import json, pathlib; [json.loads(f.read_text()) for f in pathlib.Path('PrimaeNative/Resources/Letters').rglob('strokes.json')]; print('All strokes.json valid')"
   ```

5. **CI status**:
   ```bash
   gh run list --repo TheDave94/Primae --limit 3
   ```
   **For the reviewer of every PR** (rule of 2026-12-28): nothing carries GitHub's
   result to the forge. The CTRL sitter reads it on the Mac for the exact head and
   files it for you. Write it, with that head, into the review comment. If GitHub's
   result for the head could not be read, the comment says "not seen".

## Study builds

A **study build** compiles the non-study surfaces out and defaults `studyMode`
ON (B2).

**`STUDY_BUILD` is unconditional as of 2026-09-14** — defined directly in
`Package.swift`'s `swiftSettings` for both the `PrimaeNative` and
`PrimaeNativeTests` targets, not gated on any build setting or command-line
flag. Every build of the package IS a study build now, full stop; see "STUDY_BUILD
made unconditional" below "The casual path is paused" for the reasoning, what
this took with it, and why the OLDER mechanism (an xcodebuild command-line
override, because a project-level `SWIFT_ACTIVE_COMPILATION_CONDITIONS` never
reached this SwiftPM package target — measured, spike `ed055db`) is now
historical, not current. `scripts/build_study.sh` remains the blessed way to
produce a device/CI build non-interactively (it still picks the right scheme,
configuration, derived-data path, and prints the toolchain version) — it is
no longer the *only* way a build can carry STUDY_BUILD, which is the whole
point: Xcode's own ⌘R now works too.

**Two configurations, and they are not interchangeable:**

| | `Debug-Study` | `Release-Study` |
|---|---|---|
| Purpose | simulator + CI | **the pilot artefact** |
| Optimisation | `-O` for the package and unit tests (host app shell `-Onone`; Test Infrastructure item 7) | `-O` |
| `#if DEBUG` surfaces | compiled IN | compiled out |
| `ENABLE_TESTABILITY` | YES | NO |

`Debug-Study` is a DEBUG build. Do **not** put it on a child's iPad: `DEBUG` is
defined, so every `#if DEBUG` surface ships. (One of those was a live numeric
accuracy readout on the child-facing tracing canvas — now additionally gated on
`!STUDY_BUILD`, but the general hazard stands.)

**Producing the pilot artefact on a physical iPad** — a deliberate LOCAL act,
never automated. Requires an unlocked, connected iPad:

```bash
PRIMAE_CONFIGURATION=Release-Study \
PRIMAE_CODE_SIGNING=YES \
PRIMAE_DESTINATION='platform=iOS,name=<iPad name>' \
PRIMAE_DERIVED_DATA=/tmp/dd-pilot \
  scripts/build_study.sh build -allowProvisioningUpdates
```

Then verify the artefact rather than trusting the label — the identity is a
link-enforced symbol, so this is a fact the linker had to agree with:

```bash
nm -jU /tmp/dd-pilot/Build/Products/Release-Study-iphoneos/Primae.app/Primae \
  | grep primae_build_identity
# must print _primae_build_identity_study, and nothing else
```

**Pressing ⌘R on the `Primae` scheme (Debug-Study configuration) now
produces a study build (2026-09-14).** This was NOT true before that date —
it used to fail at link time on the missing `_primae_build_identity_study`
symbol, because the package needed the flag and Xcode's UI had no channel to
supply it. There is exactly one scheme that builds the study configurations, named `Primae` (a second shared scheme, `Primae-DeviceTests`, uses `Debug-Study`/`Release-Study` and has a `PrimaeNativeTests` testable since r16 (L5): it is the way to run `AudioEngineTests` on the iPad, which the `Primae` scheme skips — `-only-testing:PrimaeNativeTests/AudioEngineTests` against a `Primae` build runs 0 tests and reports success. Since 2026-11-24 it is also the only home of the minutes-long device instruments the `Primae` scheme lists in its SkippedTests — the five R20 classes (`R20CaptureDeviceTests`, `R20CaptureSVFDeviceTests`, `R20OfflineListeningDeviceTests`, `R20OnsetDeviceTests`, `R20StageMeasurementTests`) and `LoopXDiagnosisTests/testAppScenarios` — which run there every time: the old `TEST_RUNNER_R20_INSTRUMENTS=1` gate and the Debug-build skip are gone, and a simulator run of an R20 device instrument fails instead of skipping. It is not a pilot-build path.) — the OLD `Primae`
scheme (which built the casual Debug/Release configuration) was deleted, and
`Primae-Study` was renamed to `Primae` to take its place; a leftover second
scheme naming a distinction that no longer exists failed at link on a symbol
that no longer exists, which reads as a broken project rather than a retired
scheme, and cost a real debugging round trip the same day it was found. If
anything still says `Primae-Study`, that scheme doesn't exist anymore — fix
the reference, don't recreate the scheme. See "STUDY_BUILD made unconditional"
below for what changed and why. The identity symbols themselves are
unaffected: every configuration still names its own
`_primae_build_identity_{study,normal}` via `-u`, so `nm`
still attests which binary you're holding — what changed is only how
STUDY_BUILD reaches the package, not what the identity guard verifies once
it's there.

**Installing it.** `build_study.sh` only builds — it does not push the result
onto a device. Locate the iPad and install the *verified* `.app` (verify
before install, not after — the `nm` check above is the only way to know
which binary you're holding, and it's useless once it's already on the
home screen):

```bash
xcrun devicectl list devices   # note the target iPad's UDID from the listing
UDID=REPLACE_WITH_UDID_FROM_PREVIOUS_COMMAND
xcrun devicectl device install app --device "$UDID" \
  /tmp/dd-pilot/Build/Products/Release-Study-iphoneos/Primae.app
```

**If `devicectl`/Device Hub sit stuck establishing the tunnel, or the
device never reaches `available (paired)` — root cause found and closed
2026-09-16, recorded here so the next seat doesn't lose an afternoon to
it. An earlier version of this note named `pkill remoted` as the fix;
that masked the symptom rather than fixing it and has been replaced
below, not left alongside it.**

**Root cause: `CoreDeviceService` caches a stale tunnel address in the
device's own published record.** The CoreDevice tunnel to a USB-connected
device is a real, working link-local-IPv6 interface (`utun5`, MTU 16000,
in the confirming session) — but the address CoreDeviceService hands out
in the device record it publishes to every consumer (`devicectl`'s State
column, Device Hub, Xcode's run-destination picker) can drift out of sync
with the tunnel's actual live address. Every one of those consumers reads
the stale record, tries to dial an address with no route in the table at
all, and reports the device unreachable — `devicectl device info details`
hangs for exactly this reason, dialling nowhere. The device is fine, the
cable is fine; the daemon is holding a wrong address for its own tunnel.

**Diagnostic that identifies it** — compare the daemon's own
`tunnelIPAddressString` (visible via `devicectl device info details
--json-output -` or `devicectl list devices --json-output -`, per-device,
under the connection properties) against what the interface is actually
using:
```bash
ifconfig | grep -A3 "^utun"        # find the CoreDevice tunnel (large MTU, e.g. 16000) and its live address
netstat -rn -f inet6 | grep utun   # confirm whether a route exists for the CACHED address's /64 at all
```
If the cached `tunnelIPAddressString` has no matching route and doesn't
match the live `ifconfig` address on the large-MTU `utun*` interface,
that mismatch — not the cable, not the device — is the fault.

**Fix, run on the Mac** (not from a sandboxed Claude Code seat — killing
a system daemon needs a real, unsandboxed terminal):
```bash
sudo pkill -f CoreDeviceService
```
This resolved it for David's iPad on 2026-09-16 — device went from
unreachable in every consumer to `connected` immediately after, and
simulators for an unrelated project that were also mis-registering
recovered at the same moment — same cache, same daemon, same fault.

**Environment worth knowing, since it's plausibly relevant to how the
address gets confused in the first place, not just decoration:** this
estate has nine other `utun` interfaces up at once from Tailscale and
Proton VPN — confirmed independently the same day (`ifconfig` on this
machine: ten `utun` interfaces total, of which the CoreDevice tunnel is
one; a Tailscale-shaped `100.64.0.0/10` address on another). The
CoreDevice tunnel itself installs a **default route** (also confirmed
independently: `netstat -rn` shows `default ... utun5`), into a routing
table already carrying several other VPN-installed default routes. A
crowded, competing default-route environment is a plausible contributor
to an allocator handing out or caching the wrong address; it is not
proven to be the mechanism, only named as present and worth ruling in or
out if this recurs.

**Standing hazard, kept for the separate, still-real reason it names:**
per Apple TN3158, Xcode reaches a USB-connected device over link-local
IPv6 in the first place. A VPN doing packet filtering, or configured with
`includeAllNetworks`, can block that traffic outright — a different
failure shape than the stale-cache one above (no address to be stale;
the tunnel never comes up at all), but indistinguishable from it by
symptom alone unless you check both. If the `pkill` above doesn't clear
a stuck session, try again with the VPN fully disconnected, not just
split-tunneled, before assuming a hardware or cable fault.

**On-device distinctness (2026-09-07).** The study build ships under its own
bundle identifier, display name, and icon — `com.flamingistan.primae.study` /
"Primae Studie" / `AppIcon-Study` (amber, role-swapped accent dot, a navy
"STUDIE" ribbon; same design for the light and dark appearances on purpose,
so the signal doesn't depend on the device's appearance setting) — set on the
app target's `Debug-Study`/`Release-Study` configurations only, distinct from
`com.flamingistan.primae` / "Primae" / `AppIcon` on `Debug`/`Release`. This
was NOT true before that date: all four configurations shared one bundle ID,
so a study build silently replaced whatever Primae build was already on the
device, same icon, same name, nothing on the home screen to tell them apart —
found when David asked how to install the study build and it became clear
`nm` (a pre-install, terminal-only check) was the only way to know which one
a device was running. Coexistence, not just detectability, was the point: a
distinct bundle ID means the two can be installed side by side and never
overwrite each other, and — as a side effect — the entire `UserDefaults`
store is separately sandboxed per bundle ID by iOS regardless of the
`de.flamingistan.primae.*` key-prefix strings used internally, so a study
install can never inherit or contaminate a casual install's state.
`ios-build.yml`'s identity-scan step now asserts `CFBundleIdentifier` and
`CFBundleDisplayName` differ between the two built bundles' OWN generated
`Info.plist` (not the pbxproj source — a build setting that never reached the
plist protects nobody) and fails the build if they don't; `CFBundleIconName`
is checked the same way when present, best-effort.

**The App Group question this split raised — CLOSED, measured, 2026-09-11.**
Splitting the bundle identifier means Study and Casual now get separate iOS
sandboxes (separate `UserDefaults`, separate Application Support) with no
implicit sharing between them. The question was whether anything in Primae
depended on that implicit sharing and would silently break once it was gone —
answer: no. Measured directly, not assumed: no `.entitlements` file exists
anywhere in the repo (`find . -iname "*.entitlements"`), no
`CODE_SIGN_ENTITLEMENTS` or `com.apple.security.application-groups` capability
in `project.pbxproj`, no `UserDefaults(suiteName:)` call anywhere in
`PrimaeNative`/`Primae`, and no
`containerURL(forSecurityApplicationGroupIdentifier:)` call either — there was
never a shared container for the split to cut off. No App Group is needed now
or after the split. Full isolation between Study and Casual is also the
correct end state on its own terms, independent of whether anything would
have broken: a study instrument should not read or write the casual app's
data.

**Same question, asked of every other identity-scoped resource — also CLOSED,
same pass.** App Groups are one of several iOS mechanisms scoped to a bundle
identifier (or a keychain-access-group derived from it); a split that's safe
for one isn't automatically safe for the others. Checked directly: no
Keychain usage anywhere (`Keychain`/`kSecClass`/`SecItem`, zero hits) —
nothing to have a keychain-access-group collide or split on. No remote push
(`registerForRemoteNotifications`, `aps-environment`, zero hits) — the one
notification hit in the repo (`LocalNotificationScheduler.swift`, since
deleted with the casual code, R-120, 2026-11-30) was
`UNUserNotificationCenter` for **local**, not remote, notifications, which are
sandboxed per bundle ID with no entitlement and nothing to reconfigure. No
CloudKit, no Sign in with Apple, no `UIBackgroundModes` or
`com.apple.developer.*` capability of any kind in `project.pbxproj`. The
bundle-ID split has no other identity-scoped surface to have broken.

### The casual path is paused, on this same line, not on a branch (2026-09-13)

> **SUPERSEDED 2026-11-30 (R-120/R-122): paused became REMOVED.** Every
> `#if !STUDY_BUILD` branch and every `#else` arm of `#if STUDY_BUILD` is
> deleted from `PrimaeNative`, `PrimaeNativeTests` and `Primae/` (18 files,
> about 6.5k lines), on David's instruction of 2026-11-30. The only
> `#if STUDY_BUILD` left is `Core/StudyBuild.swift` (`isActive`, `marker`,
> `resolveStudyMode`, and the `_primae_build_identity_{study,normal}`
> pair, which `-u` and `nm` still check). Restoring the casual path is
> `git show`/revert from `28748c51`, the last commit that contains it
> (`docs/DECISIONS.md`, "R-120"). The 2026-09-13 and 2026-09-14 sections
> below are the record of how it got here.

**Decision (made during device testing; corrected 2026-10-21: no pilot
session with a child has been run yet; every run so far was a test run
that turned up bugs, per David):** the casual `Debug`/`Release` configuration stops being built,
tested, or reasoned about — not deleted, paused. `STUDY_BUILD` is the only
configuration this repo actively maintains from here until a deliberate,
post-thesis restoration. No separate branch was created for this.

**Why not a branch, judged rather than assumed.** A branch only reduces
dual-build reasoning if it *also* drops the casual configs to get any
simplification — at which point it's the identical subtraction made here,
plus a cost this line doesn't have: two diverging histories to reconcile at
cherry-pick time instead of one paused line to additively restore. If it
*keeps* both configs to stay mergeable, it hasn't removed any reasoning at
all, just relocated it. A branch also makes CI branch-aware (a real fork —
one more place to get the branch wrong) and adds a second thing a future
session can confuse for the first — a demonstrated failure mode on this
project already (the 2026-09-08/11 credential and pbxproj-editing incidents),
not a hypothetical one.

**What actually changed, in `ios-build.yml`'s `study_build` job:**
- **Removed:** "CONTROL B — Debug WITH the flag must FAIL to link" (existed
  to prove the casual configuration's own identity-symbol integrity — no
  longer a thing being maintained) and "Build the normal build for
  comparison" (built `Debug` solely so the identity/surfaces scan had
  something to diff against).
- **Kept:** CONTROL A (proves `STUDY_BUILD` reaching the package requires
  `build_study.sh`'s command-line override, not a property of the casual
  build at all — orthogonal to this decision) and the pilot-artefact build.
- **Rewritten:** the identity-scan step now asserts everything about the
  STUDY bundle alone — its own identity symbol present and the `normal` one
  absent, the compiled-out `SURFACES` list absent (since R-120, 2026-11-30:
  `REMOVED_SURFACES`, checked in source as declared nowhere, because a
  deleted name's absence from a binary is vacuous), `CFBundleIdentifier` /
  `CFBundleDisplayName` equal to the expected literal constants — instead of
  diffing against a normal bundle that no longer gets built. The
  vacuity-guard the old SURFACES check had ("missing from normal too" catches
  a renamed symbol silently passing) is gone with it — an accepted,
  documented reduction in coverage, not a silent one.
- **Untouched, deliberately, as of 2026-09-13 — superseded 2026-09-14, see
  below:** the main `xcode_test` job kept building and testing under plain
  `Debug` at the time this decision was made. That is no longer current; see
  the next section for what changed and why the "may not even compile"
  concern below did not hold up once it was actually checked.

### STUDY_BUILD made unconditional (2026-09-14) — the deliberate next step above, taken

David wanted to build and install from the Xcode UI rather than the
terminal; the `-u` identity guard correctly refused every Xcode-driven build,
because `STUDY_BUILD` only ever reached the package via `build_study.sh`'s
command-line override, which the Xcode UI has no way to supply (spike
`ed055db`). The reframe that unblocked this: with the casual path paused,
there is exactly one configuration worth building, so the question was not
"how does Xcode supply the flag" but "should this still be a flag at all."

**Measured before changing anything, not assumed:**
- Every symbol `STUDY_BUILD` compiles out of the package (the
  `ios-build.yml` `SURFACES` list, plus the `AppWorld.werkstatt`/`.fortschritte`
  cases and several other view types found by a full sweep of the package's
  25 `#if STUDY_BUILD` files) — checked against every file in
  `PrimaeNativeTests`. Exactly one hit: `StrokeCalibrationOverlay`, referenced
  only inside `StrokeCalibrationOverlayHelpersTests.swift`, which is ALREADY
  wrapped in `#if !STUDY_BUILD` at the file level (compiles to nothing under
  the flag; its own header says so). The other three test files that already
  reference `STUDY_BUILD` (`IsCalibratingStudyBuildTests`, `StudyBuildTests`,
  `TogglePersistenceTests`) are already written per-branch (`#if STUDY_BUILD
  ... #else ... #endif`) asserting the correct behaviour either way.
- No test file constructs a bare, unpinned `TracingDependencies()` or
  `TracingViewModel()` that would pick up `StudyBuild.resolveStudyMode()`'s
  compile-time-driven default — every VM-building test goes through `.stub`
  (which pins `studyMode: false` explicitly) or an explicit
  `.with(studyMode:)` override. The "12 of 72 test files... may not even
  compile" concern recorded in the superseded bullet above did not hold up:
  it was a reasonable precaution at the time, not something that had been
  checked, and a full measurement now says otherwise.
- The REAL, structural cost was a different one, found by checking the
  linker requirement, not the test contents: `Debug`/`Release` (the casual
  configuration) names `-u _primae_build_identity_normal`, and the package
  can no longer produce that symbol once `STUDY_BUILD` is unconditional (it
  only ever compiles the `study` half of that identity pair now). This
  means the casual configuration **cannot link at all anymore** — a step
  further than "paused" (CI stopped exercising it) to "structurally
  unbuildable" (nothing can link it, on purpose, matching "the casual path
  is paused" taken to its conclusion now that there is genuinely one
  configuration). This is why `xcode_test` could not stay on plain `Debug`.

**What changed:**
- `Package.swift`: `.define("STUDY_BUILD")` added to both the
  `PrimaeNative` and `PrimaeNativeTests` targets' `swiftSettings`,
  unconditional — this is the actual mechanism now, not an xcodebuild flag.
- `scripts/build_study.sh`: the `SWIFT_ACTIVE_COMPILATION_CONDITIONS`
  command-line override removed (redundant now, and misleading to leave —
  a future reader would reasonably conclude it's still the mechanism).
  Header rewritten to explain the current state; the script itself is
  otherwise unchanged and still the non-interactive path for device/CI
  builds.
- `ios-build.yml`: the main `xcode_test` job moved from `-configuration
  Debug` to `-configuration Debug-Study` — the one configuration that
  still links. `CONTROL A` ("Debug-Study without the flag must FAIL to
  link") removed from the `study_build` job: its entire premise — that a
  flagless Debug-Study build was constructible and had to be shown
  failing — stopped being true, so keeping it would have asserted nothing
  (a "guard" against a state that can no longer be reached is not a
  weaker guard, it's an inert one). The identity/SURFACES scan in that
  same job is untouched and still does real work: it verifies the
  SHIPPED artefact's actual composition, which is independent of how the
  flag reached the package.
- Verified by a real CI round-trip (not assumed): all five `ios-build.yml`
  jobs green on the changed workflow, including the full `Debug-Study`
  test run under the new scheme/configuration.

**Same-day follow-up: the scheme itself, not just the configuration, had
the same problem.** The fix above still passed `-scheme Primae-Study` (the
scheme that already pointed at Debug-Study/Release-Study) everywhere — it
did NOT touch the separate, older `Primae` scheme, whose Launch/Test/
Profile/Archive actions still pointed at the now-unlinkable Debug/Release.
That scheme is the one David actually had selected, and pressing Run on it
failed at link on `_primae_build_identity_normal` — a symbol that no
longer exists, so it read as a broken project rather than a retired
configuration. A stale scheme name left in a doc, or a habit of picking
the "wrong" one, would have kept recreating this. Fixed by collapsing to
one scheme rather than by telling David to remember which of two to pick:
the old `Primae` scheme was deleted, and `Primae-Study` was renamed to
`Primae`. Every reference to `-scheme Primae-Study` in this repo
(`build_study.sh`, `ios-build.yml`, this file, `ROADMAP.md`,
`StudyBuild.swift`'s header comment) was updated to `Primae`. Verified by
the thing that actually failed, not by a script build: `ios-build.yml`
now has a dedicated CI step ("Scheme-driven build, no -configuration
override") that builds `-scheme Primae` with NO `-configuration` flag —
exactly what Xcode's Run button does — and confirms via `nm` that it
resolves to the study identity.

**What this does NOT change:** the identity-symbol guard itself
(`_primae_build_identity_{study,normal}`, `-u`-required per app
configuration, `nm`-verifiable) is untouched — it still exists, still
enforces that Debug-Study/Release-Study can only link against the study
half. What changed is purely how `STUDY_BUILD` reaches the *package*; the
guard survives exactly as designed, and now has nothing left to catch
Xcode's UI doing wrong, because there is no longer a wrong way to reach it
from there.

### ✅ The toolchain pin has landed (2026-10-01) — and the gap is closed

**The pilot artefact and CI now build with the SAME toolchain.** `bin/toolchain.pin`
is the single place the pin lives: **Xcode major 27**, CI runner label
`xcode-27`, deployment target 27.0. This supersedes the "built by a toolchain
CI does not exercise" warning that stood here before.

What changed, and why each part is load-bearing on the others:

- **`Package.swift` `swift-tools-version: 6.3` → `6.4`.** Not incidental:
  `.iOS(.v27)` **does not exist** in PackageDescription 6.3. The compiler
  rejects the manifest outright — `error: 'v27' is unavailable … introduced in
  PackageDescription 6.4`. A 6.3 manifest cannot express an iOS 27 target.
- **`platforms: .iOS(.v26)` → `.v27`**, and all 12 `IPHONEOS_DEPLOYMENT_TARGET`
  entries `26.0` → `27.0`.
- **CI `runs-on: macos-26` → `xcode-27`**, and the per-job
  `sudo xcode-select /Applications/Xcode_26.4.app` replaced by a version print.
  The image LABEL is the pin; naming a path on a specific runner OS gave the
  toolchain two names that could disagree (the image moved macOS 26 → 27 on
  2026-09-10).

**⚠️ This DROPS SUPPORT FOR EVERY iOS 26 DEVICE.** A school iPad still on
iOS 26.x cannot install this build. The study iPad runs **iOS 27.2**
(measured 2026-10-01) so the pilot itself is unaffected — but this is a
device-support decision, not a free toolchain bump, and it was taken on
explicit instruction rather than derived. Reverting it is a separate
decision, not a cleanup.

**The `-O` gate is cleared.** F11 gated adoption on verifying a **Release**
build — not just Debug CI — because swiftlang/swift#88173 is an inliner crash
in exactly this project's configuration (`-O` + `-default-isolation
MainActor`). A `Release-Study` `-O` build on **Xcode 27.2** SUCCEEDED
(2026-10-01), and the full suite is green under the pinned config. One clean
`-O` run is meaningful precisely *because* that bug is `-O`-only, but it is
one compiler run, not a cleared gate.

**Still record the EXACT build with the artefact.** The pin is by MAJOR
version (27.x) per the estate decision, so it cannot distinguish 27.0 from
27.2 — and this machine has both (`Xcode.app` 27.0 release `27A266a`,
`Xcode-beta.app` 27.2 beta — `27B5028f` as of 2026-10-14; the pilot artefacts built through 2026-10-05 carry `27B5019j`, read it from the built `Info.plist` `DTXcodeBuild`, not from this line). Pin = what we accept; build stamp =
what actually ran. `build_study.sh` prints `xcodebuild -version` on every run;
capture it. A pilot binary whose exact compiler is unknown is not a
reproducible artefact, and the thesis will be asked which one built it.

## Credentials and the ELEVENLABS_API_KEY pattern

*Originally adapted from `/opt/autocoder/CREDENTIAL_CONVENTIONS_TEMPLATE.md` on claudebox. That file does not exist on this Mac (checked 2026-10-20: `/opt` has no `autocoder`, and no copy exists under `~/repos`), so this section stands on its own.*

This repo has exactly one credential surface: the `ELEVENLABS_API_KEY` used by `scripts/generate_letter_audio.py` and `scripts/generate_prompts.py`. **No `.env.local`** — the key is entered manually each session, not persisted. The rationale is workflow-shaped: audio generation is a deliberate, paid, low-frequency act ("I am consciously about to spend money") and removing the manual gate would dull that signal.

**Preferred entry pattern** (avoids a shell-history leak). zsh, the macOS default shell:

```zsh
read -s "ELEVENLABS_API_KEY?ELEVENLABS_API_KEY: " && export ELEVENLABS_API_KEY
python3 scripts/generate_letter_audio.py …
```

In bash the same line is `read -s -p "ELEVENLABS_API_KEY: " ELEVENLABS_API_KEY && export ELEVENLABS_API_KEY`. Do not use that form in zsh: there `-p` reads from a coprocess and fails with `read: -p: no coprocess` (David's run, 2026-11-23).

`read -s` suppresses terminal echo; the value enters the shell as an env var without ever landing in the shell history (`~/.zsh_history` / `~/.bash_history`). Do **not** use the older `export ELEVENLABS_API_KEY=…<value>…` pattern — that writes the literal value into history, where it persists until rotation.

**Rotation.** The ElevenLabs key is manual, not on disk: rotate it in the ElevenLabs dashboard. (The runbook that used to cover it, `/opt/autocoder/ROTATION_RUNBOOK.md`, lived on claudebox and is not on this Mac.) If a session inadvertently used the `export FOO=…` antipattern, rotate the key.

**`.gitignore`** already covers `.env` and `.env.*` (excluding `.env.example`) — no change needed here.

## DO NOT

**Nothing in this repo is off limits (David, 2026-11-24): "Nothing is off limits, don't wait for any hypothetical point to fix and improve things. Just make sure if you touch a core component that you test it extra thoroughly."** So this section holds two kinds of rule. The first list is the procedure a change to a fragile area must follow; none of it is a ban, and "it is on the DO NOT list" or "after the pilot" is no reason to skip work. The second list holds the few genuine technical traps that stay hard rules, each with the reason it stays.

### Careful-change areas: allowed, under this procedure

Every change in this list needs, before it lands: (1) **read `docs/LESSONS.md` first** (the sections on the file you touch); (2) a **full `PrimaeNativeTests` run on the physical iPad**, and read the `Test run with N tests in M suites` count out of the log; (3) **the relevant UI/audio check on the physical iPad**: `AudioEngineTests` through the `Primae-DeviceTests` scheme (the `Primae` scheme skips them and reports success on 0 tests), the `LetterTracer` UI tests and a by-ear check in every arm for audio or tracking changes, before/after device numbers where there is a number to take; (4) a **mutation check of every new test** (break it, see RED with a non-zero test count, restore). Afterwards, reinstall the verified Release-Study artefact (see the MCP bridge item below). A child-facing behaviour change is still a protocol revision with evidence.
- **`AudioEngine.swift`** — stable and fragile: AVAudioSession/AVAudioEngine setup is intricate, and plausible-looking "fixes" turn out to be no-ops or subtle runtime breaks (`docs/LESSONS.md`, "`AudioEngine.swift` is stable and fragile"). Keep changes minimal and surgical; do not restructure init/deinit or the `nonisolated deinit` observer pattern; if CI fails on it, revert rather than pile on fixes. Changes David ruled so far: r16 C1-C3, r17 graph wiring, and SDK27 (2026-11-24, ea8f47a3, DECISIONS.md "SDK27").
- **`StrokeTracker.swift`** — checkpoint proximity detection, the scoring path every arm shares, with known traps (`docs/LESSONS.md`, e.g. never replace `hypot()` with `distSq` in `update()`). Also run `ScorerExactGoldenTests`, `StrokeGeometryGoldenTests` and `StrokeTrackerRegressionGateTests` (measure-only, so take before/after numbers by hand), and the `LetterTracer` device runs in all arms.
- **New dependencies or frameworks** — every dependency is code the study artefact ships and the thesis must account for, and `Package.swift` has zero remote dependencies today. Add one only when it is the best fix, name it in `docs/DECISIONS.md`, and run the procedure above.
- **The strokes.json coordinate format** — normalized coordinates read by the app, the bake pipeline (`scripts/generate_strokes_auto.py`, `docs/BAKE_INVARIANTS.md`) and the frozen geometry baselines. A format change moves all three together, with the golden tests re-frozen on purpose, not as a side effect.

### Hard rules: genuine technical traps
- Do NOT change `.swiftLanguageMode(.v5)` in the test target. It stays because the tests are written against v5 checking; moving them to Swift 6 mode is a rewrite of the test target, not a setting change.
- Do NOT change `.defaultIsolation(MainActor.self)` in the main target. It stays because every type is written on the assumption that it is implicitly `@MainActor`; removing it changes the isolation of the whole app at once.
- Do NOT use `UIColor(dynamicProvider:)` for design tokens — under Swift 6 default isolation the closure inherits MainActor and traps when SwiftUI samples it from `com.apple.SwiftUI.AsyncRenderer`. Design tokens go through Asset-Catalog colorsets (see `Primae/Primae/Assets.xcassets/Colors/` + `scripts/gen_colorsets.py`), which iOS resolves per trait collection without invoking any Swift code. It stays because it is a crash, not a style choice.
- The Xcode MCP bridge IS registered (`.mcp.json`, server `xcode` = `xcrun mcpbridge`, enabled in `.claude/settings.local.json`; ROADMAP F12 holds the original reasoning). MEASURED 2026-10-05: it cannot build Release-Study (`BuildProject` has no configuration input), and it cannot drive the physical iPad (`DeviceInteractionStartSession` offers simulators only; `DeviceInteractionInstallAndRun` and `RunProject` build and install the scheme's Debug-Study over the pilot artefact). Installs, launches, uninstalls and file pulls on the iPad go through BARE `xcrun devicectl …` calls (sandbox-excluded; no pipe, redirect or prefix). Do NOT install a Debug build over the pilot artefact without the clean-slate reinstall afterwards (uninstall, re-verify sha256 + `nm`, reinstall the verified Release-Study artefact). It stays because a Debug-Study build on the iPad ships every `#if DEBUG` surface to a child.

## Conventions
- All new views go in `Features/Tracing/` unless they're core infrastructure
- Use existing protocols (AudioControlling, ProgressStoring) — don't create parallel interfaces
- Animations use SwiftUI `.transition()` and `withAnimation {}`
- Debug features gated on `vm.showDebug`
- German UI text (the app is for German-speaking children)
- Child-facing screens (Schule and the overlays during practice; Werkstatt, Fortschritte and Onboarding were deleted with the casual code, R-120) must work via icons + animation + TTS, not text — the target audience is 5–6 yr-old Volksschule 1. Klasse children who can't or barely read. Text is fine for parent-area screens (Settings, ResearchDashboard, Datenexport; the ParentDashboard "Übersicht" was deleted with the casual code, R-120).
- Design tokens: read from `PrimaeNative/Theme/{Colors, Radii, Fonts}.swift`. Color values are auto-flipping light/dark via `Color("name")` (Asset-Catalog colorsets); fonts via `Font.display(_:weight:)` / `Font.body(_:weight:)` / `Font.cursive(_:)`. A study build pins the light appearance (`PrimaeApp.swift:72`, `.preferredColorScheme(vm.studyMode ? .light : …)`); the "Erscheinungsbild" picker that set the override is gone from `SettingsView` (R-120; its leftover `@AppStorage` deleted by audit P-14, 2026-12-06).
- Run `git config core.quotePath false` in every fresh clone. 35 of the ~500 tracked paths carry umlauts (`PrimaeNative/Resources/Letters/F/Föhn.mp3`, `.../Regular/Ä/strokes.json`, …); under git's default `quotePath=true` those come back octal-escaped and double-quoted (`"…/F\303\266hn.mp3"`), so any instrument that greps or diffs tracked paths silently drops exactly the letter assets that matter. This setting lives in `.git/config`, which is untracked — a fresh clone does NOT inherit it, which is why it is written down here.

## Visual sweep workflow

For any geometric or visual question with finite candidate options or a single tunable parameter, default to **render-and-compare BEFORE proposing or committing a specific construction**.

Workflow:
1. Identify candidate constructions or parameter values (4-6 typically; include current `main` as the baseline column).
2. Implement each, bake the target letters.
3. Compute sweep-renderer gauges (overshoot, reversal, max-turn — see `docs/BAKE_INVARIANTS.md` §3) per candidate. Gauges are diagnostic, not ship gates; the bake itself writes output regardless. A candidate that fails a gauge gets a labelled `SKIPPED` cell in the sweep grid for visual comparison; it does NOT auto-reject from being shippable.
4. Render PNGs of all candidates through the bake pipeline at iPad-equivalent style (dark ink ~#2D3748, red polyline ~#E53E3E).
5. Build a contact-sheet grid (rows = letters, columns = candidates) at `/tmp/sweep/grid.png`.
6. Present to David. Wait for selection.
7. Set chosen value, bake, commit, push as a **single** commit.

Numeric gates filter; visual judgment decides. Don't write prose arguments about which candidate is "correct" — let the grid speak.

This applies to: joint construction parameters, arm strategy choice, anchor placement values, curve-fit primitive selection, and any other geometric question where multiple constructions are plausible.

Primitives are registered in `scripts/generate_strokes_auto.py`:
- `ARM_STRATEGIES`: `chord`, `bfs_raw`, `lsq_line`, `smoothed_medial_axis`, `straight_line`, `analytical_line_stem`
- `JOINT_STRATEGIES`: `sharp`, `family_a_fillet`, `quadratic_bezier_at_V`, `cubic_bezier_clamped`, `sharp_meeting`, `sharp_meeting_at_intersection`, `fillet_at_intersection`
- `DEFAULT_ARM_STRATEGY` / `DEFAULT_JOINT_STRATEGY` (`smoothed_medial_axis` / `cubic_bezier_clamped`) control the line-kind default; sweep via per-spec `"arms"` / `"joints"` overrides, not by mutating the defaults.
