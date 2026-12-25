# Primae — Technical Foundation

_A digital handwriting learning app for Austrian first-graders. Master's
thesis technical documentation. All claims here are verifiable against
the source tree at the commit this file was last updated against. The
app's UI is German; this document is in English to match the thesis._

---

## 1. App overview

### 1.1 Purpose

The app teaches a German-speaking child how to write the Latin alphabet
on an iPad. It implements a three-step pedagogical flow per letter
(observe → guided → freeWrite; a fourth step, `direct`, was cut
2026-09-18, D5) and accompanies the child's
practice with real-time audio, haptic feedback, on-device CoreML letter
recognition, and per-session writing-quality assessment along four
Schreibmotorik motor dimensions (form, tempo, pressure, rhythm).

The problem being addressed: the Austrian Volksschule curriculum frames
handwriting acquisition as a motor-skill task that benefits from
massed-then-spaced practice with explicit directionality teaching.
Existing tablet handwriting apps either gate every interaction behind a
"correct" tracing path (no transfer to paper) or score nothing at all
(no feedback loop for parents and teachers). This app combines:

* **Pedagogical structure** (gradual release of responsibility) so the
  scaffolding fades as the child progresses, rather than the child
  learning to follow on-screen rails forever.
* **Multidimensional motor assessment** so research can analyse
  handwriting development across four independent dimensions instead of
  collapsing everything into a single accuracy number.
* **A/B-testable thesis infrastructure** so adaptive vs. non-adaptive
  conditions can be compared with stable cohort assignment.

### 1.2 Target audience

5–6 year-old children in **Volksschule 1. Klasse**. The child is the
primary user. A parent / teacher accesses settings and the research
dashboard via a 2-second long-press on the gear icon — children can't
reach those screens accidentally.

### 1.3 Platform

* **iPad** in landscape, iOS 27+. Built against Swift 6.4 / Xcode 27 (pinned by major version in `bin/toolchain.pin`; the exact Xcode build that made an artefact is recorded with it, not here).
* Both **finger** and **Apple Pencil** input. Pencil pressure +
  azimuth feed the pressure-control dimension; finger input is treated
  as zero-force.
* The package targets `iOS 27.0` and `macOS 15.0`
  (`Package.swift:24-27`, `swift-tools-version: 6.4`); the Primae Xcode wrapper hosts it on iOS.

### 1.4 Language

The UI is **German throughout**, including all child-facing strings,
parent dashboard labels, settings, accessibility labels, and spoken
utterances (TTS, and from protocol r9 recorded study phrases: five through r26, seven from r27, `Resources/Prompts/MANIFEST.json`). The only English strings in the entire codebase are inside
`#if DEBUG` blocks of the calibration tooling (and even those were
translated in the latest pass; that tooling, `StrokeCalibrationOverlay.swift`, was deleted with the casual code, R-120, 2026-11-30, last at `28748c51`).

### 1.5 Thesis context

The app ships with built-in A/B test infrastructure
(`Core/ThesisCondition.swift`). When a participant install opts into
the study via `Forschung → Studienteilnahme`, a stable UUID is
deterministically mapped to one of three conditions:

* `.threePhase` — full three-phase flow (observe → guided → freeWrite)
* `.guidedOnly` — guided phase only (skips scaffolding + free writing)
* `.control` — guided phase with **fixed** difficulty (no adaptive radius)

Every persisted phase-session record is tagged with the active
condition (`PhaseSessionRecord.condition`), so the post-hoc CSV / TSV /
JSON export distinguishes data from each arm without any extra
bookkeeping. Non-enrolled installs are pinned to `.threePhase` so a
casual user is never silently dropped into a degraded condition.

---

## 2. Architecture

### 2.1 File tree

#### App entry point

The shipping `@main` is `Primae/Primae/PrimaeApp.swift` (in the Xcode
wrapper), which delegates to either `PrimaeApp.main()` for the
production app or an empty `TestApp.main()` when running under XCTest.
The library target has no `App` struct of its own — Previews and
`swift run` invocations are not currently relied on.

#### `Theme/`
SwiftUI port of the Primae design tokens (see [`design-system/`](../design-system/) at the repo root for the source-of-truth CSS).
| File | Role |
|------|------|
| `Colors.swift` | `Color` extension where every named token resolves through the host app's Asset Catalog (`Primae/Primae/Assets.xcassets/Colors/<name>.colorset/`). Each colorset has explicit light + dark variants, so iOS / SwiftUI flip per trait collection without invoking any Swift closure. Replaces an earlier `UIColor(dynamicProvider:)` design that crashed under Swift 6 strict concurrency on the SwiftUI AsyncRenderer thread (see `docs/LESSONS.md`). Re-run `scripts/gen_colorsets.py` to regenerate the colorsets after a design-system update. |
| `Radii.swift` | `Radii.sm..xxl` + `pill` mirroring `--r-*`. |
| `Fonts.swift` | `Font.display(_:weight:) / .body(_:weight:) / .cursive(_:)` helpers + `FontSize.xs..glyph` (13–220 pt). PostScript-name resolver picks the bundled Primae / PrimaeText face for a given SwiftUI weight. |
| `FontRegistration.swift` | `await PrimaeFonts.registerAll()` — registers every bundled OTF/TTF with CoreText at app launch via `CTFontManagerRegisterFontURLs` and returns only when CoreText reports done (R-099); `PrimaeApp` mounts the root view after it returns. The load-bearing path because the fonts ship in `Bundle.module`, not the main bundle (where `INFOPLIST_KEY_UIAppFonts` would search). |
| `Appearance.swift` | Resolver mapping the `@AppStorage("primaeAppearance")` string ("system" / "light" / "dark") to SwiftUI's `ColorScheme?` so the host app applies it via `.preferredColorScheme(...)` at the WindowGroup root. The parent-area "Erscheinungsbild" picker writes to this key; flipping it re-renders against the asset-catalog colorsets. |

#### `Core/` (data + algorithms; no SwiftUI)
| File | Role |
|------|------|
| `Models.swift` | `LetterAsset`, `LetterStrokes`, `StrokeDefinition`, `Checkpoint`. |
| `AppWorld.swift` | World enum; one case, `schule` (`AppWorld.swift:13`). `werkstatt` and `fortschritte` were deleted with the casual code (R-120, 2026-11-30). |
| `LearningPhase.swift` | Four cases, three run: `observe`, `direct` (kept for Codable, never active), `guided`, `freeWrite`. German display names. |
| `LearningPhaseController.swift` | Pure-value-type FSM. Star thresholds per phase; ThesisCondition-aware `activePhases`. |
| `LetterOrderingStrategy.swift` | `motorSimilarity`, `wordBuilding`, `alphabetical` — explicit ordering tables. |
| `SchriftArt.swift` | Five script enum cases. Currently bundled: Druckschrift (Primae) + Schreibschrift (Playwrite AT). |
| `ThesisCondition.swift` | A/B condition + ParticipantStore with stable UUID assignment. |
| `AudioControlling.swift` | Protocol seam for the audio engine. |
| `PlaybackStateMachine.swift` | Pure FSM idle ↔ active. |
| `AudioEngine.swift` | ⚠️ **STABLE & FRAGILE** — change only under the careful-change procedure in `CLAUDE.md` ("DO NOT"). From r17 the host of the live sonification voice (§7.1a): audio session, the one `AVAudioEngine` and its main mixer, route/interruption observers, lifecycle engine pause, media-reset rebuild, measurement tap. Lifecycle observers in a `Mutex`-guarded static store for the `nonisolated deinit`. Its r16 player path (`AVAudioPlayerNode` → `AVAudioUnitTimePitch`) is deleted (AUDIOPATH, r36); the child hears `Core/Sonification/`. |
| `SpeechSynthesizer.swift` | German `AVSpeechSynthesizer` wrapper. `ChildSpeechLibrary` centralises every TTS phrase. |
| `StrokeTracker.swift` | Checkpoint proximity tracker. Owns `progress[]` + `radiusMultiplier`. |
| `HapticEngine.swift` | Protocol + `CoreHapticsEngine` + `UIKitHapticEngine` fallback + `NullHapticEngine` for tests. |
| `DifficultyAdaptation.swift` | `MovingAverageAdaptationPolicy` with hysteresis + `FixedAdaptationPolicy` for control arm. |
| `ProgressStore.swift` | Per-letter progress JSON store. Carries phaseScores, speedTrend (cap 50, D-4), recognitionAccuracy + recognitionSamples (cap 10), lastVariantUsed, freeformCompletionCount. Schema-versioned (W-17). |
| `ParentDashboardStore.swift` | Session + phase-record JSON store. `PhaseSessionRecord` carries Schreibmotorik dimensions, session-aligned recognition (D-2), `recordedAt` timestamp (D-3), `inputDevice` (D-6). `SessionDurationRecord` also carries `recordedAt` (D-9). accuracySamples cap 200. Schema-versioned (W-17). |
| `ParentDashboardExporter.swift` | CSV / TSV / JSON exporter. 81-column per-phase rows since audit R-041 (79 at r27; §6.4; 30 base columns at `ParentDashboardExporter.swift:427` + `phaseRowAppendedColumns`, `:104-110`); per-letter aggregates with `speedTrend` + `freeformCompletionCount`; per-arm aggregates (`averageFreeWriteScore_<arm>`, `schedulerEffectivenessProxy_<arm>`, `averageFreeWriteScore_audio_<arm>`); `letterByArm` / `letterByAudioArm` blocks (D-5). Filters legacy rows when `enrolledAt` is set (D-7/D-8). |
| `LetterScheduler.swift` | Spaced-repetition prioritiser. Ebbinghaus-style decay. |
| `LetterStars.swift` | phaseScores → 0…4 star count. No app caller since COVGAP17 deleted the casual star badge; `StarTotalTests`/`LetterStarsTests` pin it. |
| `LetterRecognizer.swift` | `CoreMLLetterRecognizer` + `StubLetterRecognizer`. nonisolated, runs on `Task.detached`. D3 added a closure-injected classifier seam and the `LetterClassification` framework-agnostic intermediate type so tests can swap a deterministic stub without bundling a `.mlpackage`. |
| `ConfidenceCalibrator.swift` | Confusable-pair penalty + history boost shim. |
| `FreeWriteScorer.swift` | Discrete Fréchet, four-dimension `WritingAssessment`, Hausdorff form-accuracy. |
| `PrimaeLetterRenderer.swift` | OTF-based glyph render → UIImage. SchriftArt-aware. |
| `LetterAnimationGuide.swift` | Per-stroke animation timing model. |
| `CalibrationStore.swift` | Per-letter user-calibrated stroke persistence. |
| `FinalTest.swift` | Protocol r27: the session's closing pause + final test as plain values (`FinalTestStage`: inactive / pause / intro / glimpse / writing; `FinalTestRules`). §3.5. |
| `LetterKnowledgeTask.swift` | Protocol r40: the letter-knowledge task as plain values (`LetterKnowledgeRecord`, `LetterKnowledgeEntry`, `LetterKnowledgeJudgement`; per-child tile order, export columns, proctor script). §3.0. |
| `PitchCoupling.swift` | Pen height → pitch: `PitchScope` (off / spatialOnly / both) and the span in cents. The study's defaults come from `StudyComparisonSettings` (r26: `.both`, 1200 cents). §7.2. |

#### `Features/Tracing/`
| File | Role |
|------|------|
| `TracingViewModel.swift` | `@MainActor @Observable` central coordinator. Recognition orchestration + per-letter loading. Forwards `beginTouch`/`updateTouch`/`endTouch` to `TouchDispatcher` (D1b) and `advanceLearningPhase()` to `PhaseTransitionCoordinator` (D1c). External readers go through `allProgress` / `progress(for:)` (W-5); collaborators have internal access. `playback`, `touchDispatcher`, and `phaseTransitions` are non-optional `let`s wired through the W-16 two-phase init pattern. Tracks active practice time across background/foreground (D-1). Owns toggles for backward chaining (P5), phoneme mode (P6). (The onboarding variant (U4) and the freeform writing mode went with their dead code, audit P-14, 2026-12-06.) |
| `TouchDispatcher.swift` | `@MainActor` reference type that owns the touch-session state (`isSingleTouchInteractionActive`, last point/timestamp, smoothed velocity, the three tunable knobs) and the `beginTouch`/`updateTouch`/`endTouch` flow plus 5 helpers (resyncCanvasSizeIfNeeded, updateGuidedAndFreeWriteSpeed, fireMovementHaptics, updateAdaptivePlayback, handleStrokeCompletionIfReached) and the static `mapVelocityToSpeed`. Communicates back to the VM via `weak var vm`. D1b — second VM-decomposition slice. |
| `PhaseTransitionCoordinator.swift` | `@MainActor` reference type that owns the post-phase pipeline: `advance()` (score the active phase, advance the phase controller, route to toast+speech or the completion pipeline), `recordSessionCompletion()` (private celebration + per-phase dashboard rows), and `commitCompletion(...)` (durable progress + dashboard row, completion HUD; the streak and difficulty-tier adaptation went in INTEG-COVGAP14-16 and COVGAP17). Communicates back to the VM via `weak var vm`. D1c — third VM-decomposition slice. |
| `RecognitionTokenTracker.swift` | Tiny `@MainActor` reference type that owns the UUID token marking the currently-authoritative recognition request. Replaces the duplicated issueToken/stillActive guards previously hand-rolled at three async dispatch sites (D1a, first VM-decomposition slice). |
| `TracingDependencies.swift` | DI bundle. `.live` defaults; `.stub` swaps for tests. |
| `TracingCanvasView.swift` | SwiftUI Canvas: glyph + ghost + ink. Pencil + finger UIKit overlays. |
| `FreeWritePhaseRecorder.swift` | Owns the four freeWrite buffers + session timing + Schreibmotorik scoring. Two `assess` overloads: single-cell (with optional `cellFrame` for pencil layouts, C-5) and multi-cell `assess(cellReferences:)` that partitions points by frame and averages per-letter scores for word mode (W-26). |
| `PhaseDotIndicator.swift` | Phase progress visuals. |
| `LetterKnowledgeTaskView.swift` | The r40 letter-knowledge task screen, shown by `SchuleWorldView` instead of the canvas while the task is due. §3.0. |
| `PlaybackController.swift` / `AnimationGuideController.swift` / `TransientMessagePresenter.swift` | Per-VM controllers built via factories. |
| `InputModeDetector.swift` / `InputPreset.swift` | Finger / pencil hysteresis. |
| `LetterCell.swift` / `SequenceGridController.swift` / `GridLayoutCalculator.swift` / `TracingSequence.swift` | Word-mode grid. |

#### `Features/Library/`
| File | Role |
|------|------|
| `LetterRepository.swift` | Bundle scan + cache fallback + variant loader. |
| `LetterCache.swift` | JSONLetterCache disk cache. |

#### `Features/Navigation/`
| File | Role |
|------|------|
| `MainAppView.swift` | Root host. `@AppStorage` persists active world. |
| `WorldSwitcherRail.swift` | 64 pt rail with world buttons + 2 s long-press gear. |
| `WorldPalette.swift` | Per-world palette. |

#### `Features/Worlds/`
| File | Role |
|------|------|
| `SchuleWorldView.swift` | World 1. Hosts `TracingCanvasView` + queue-driven overlays. |

#### `Features/Parent/`
| File | Role |
|------|------|
| `ParentAreaView.swift` | Parental-gate host. NavigationSplitView with research / settings / export (`ParentAreaView.swift:16`; the overview went with `ParentDashboardView`, R-120). |
| `ResearchDashboardView.swift` | Research-only metrics view. Schreibmotorik, KI predictions vs expected, condition arms, scheduler r, raw phase records. |

#### `Features/Dashboard/`
| File | Role |
|------|------|
| `SettingsView.swift` | Proctor settings: Forschung (study enrolment), Vergleichsmodus (the comparison switches), Abschlusstest (`Section("…")` in `SettingsView.swift`). The Schriftart / ordering rows and the onboarding controls are gone (R-120; dead helpers deleted by audit P-14, 2026-12-06). |

#### `Resources/`
* `Letters/<X>/strokes.json` — 26 uppercase + 26 lowercase + Ä Ö Ü ß = 59 letter folders. Every letter has a real baked `strokes.json` produced by `scripts/generate_strokes_auto.py` (see §13). Audio is still demo-scoped (see below).
* `Letters/<X>/strokes_variant.json` — alternate stroke order (uppercase F, H, lowercase r).
* `Letters/<X>/strokes_schulschrift.json` — Schreibschrift script strokes for the demo letters.
* `Letters/<X>/<X><n>.mp3` — recorded letter-name + phoneme audio variants.
* `Fonts/Primae-*.otf` + `Fonts/PrimaeText-*.otf` (20 OTF: five weights × upright/cursive × two families) + `PlaywriteAT-Regular.ttf` + `PlaywriteAT-OFL.txt` (license).
* `GermanLetterRecognizer.mlpackage/` — CoreML model + manifest. It lives in `PrimaeNative/MLResources/`, beside `Resources/`, not inside it (corrected 2026-11-10; this line said `ML/`).
* `letter_set.json` — `active_letters: ["A","F","I","K","L","M","O"]`. Referenced by no Swift, script, workflow or test (grep at `60e8b805`); the study letter set is `TrainedLetterSubset.studyLetters` (A F I L M), not this file (audit F2-09).

#### `PrimaeNativeTests/`
40+ test files using **Swift Testing** (`@Test`, `@Suite`, `#expect`).
Notable: `WritingAssessmentTests`, `LetterSchedulerTests`,
`ParentDashboardStoreTests`, `ParentDashboardExporterTests`,
`ProgressStoreTests`, `LearningPhaseControllerTests`,
`StrokeTrackerTests`, `ConfidenceCalibratorTests`,
`TracingViewModelTests`, `EndToEndTracingSessionTests`. Stubs in
`TestFixtures.swift`.

#### `.github/workflows/`
* `bake-gates.yml` — the stroke-bake drift-from-reference gates (G1/G3/G4/G6) as PR merge-blockers when `strokes.json` or gate code changes.
* `ios-build.yml` — GitHub Actions on the hosted `xcode-27` runner image (the label is the toolchain pin, `bin/toolchain.pin`). Runs `xcodebuild test` on the iPad simulator matrix (iPad Pro 13-inch (M5) and iPad (A16)).
* `ipad-device-test.yml` — removed 2026-07-13 (`c6731761`); it was a self-hosted MacBook physical-device test job. See §10.4.

### 2.2 Dependency graph

```
PrimaeApp                                  (Primae/Primae/PrimaeApp.swift:24)
  └── @State vm = TracingViewModel()       ← single shared instance (:26)
       └── TracingDependencies.live (injected)
            ├── LiveSonificationAudio (AudioControlling; SoundEnvelope.makeAudioEngine,
            │     SoundEnvelope.swift:48-49), hosted by AudioEngine (LiveSonificationHost,
            │     AudioEngine.swift:27; no longer AudioControlling since AUDIOPATH)
            ├── JSONProgressStore    (ProgressStoring)
            ├── CoreHapticsEngine    (HapticEngineProviding; replaced by NullHapticEngine
            │     in a study session, TracingViewModel.swift:1318)
            ├── MovingAverageAdaptationPolicy / FixedAdaptationPolicy
            ├── LetterRepository → JSONLetterCache
            ├── JSONParentDashboardStore
            ├── ThesisCondition.defaultForInstall
            ├── SchriftArt        (UserDefaults-persisted)
            ├── LetterOrderingStrategy   (UserDefaults-persisted)
            ├── CoreMLLetterRecognizer  (LetterRecognizerProtocol)
            └── AVSpeechSpeechSynthesizer (SpeechSynthesizing)

TracingViewModel
  ├── private freeWriteRecorder = FreeWritePhaseRecorder()
  ├── private grid = SequenceGridController(...)
  ├── private detector = InputModeDetector()
  ├── private phaseController: LearningPhaseController(condition:)
  ├── private adaptationPolicy: any AdaptationPolicy
  ├── private letterScheduler: LetterScheduler
  └── private calibrationStore: CalibrationStore
```

`TracingViewModel` is `@MainActor @Observable`. SwiftUI views read its
properties via `@Environment(TracingViewModel.self)`. The VM forwards
~65 observable properties (some via direct storage, some via computed
forwarders to the FreeWritePhaseRecorder /
phaseController / animation / messages collaborators).

There are **no circular dependencies**. The Core layer never imports
from Features. The dependency graph is acyclic (verified by
`Package.swift` being a single target with no internal sub-modules).

### 2.3 Design patterns

* **MVVM**: SwiftUI views are passive observers; `TracingViewModel` is
  the single source of truth. Views never read from stores directly —
  they always go through the VM.
* **Protocol-oriented + dependency injection**: every external
  collaborator (audio, progress store, haptic engine, letter
  recognizer, speech synth, dashboard store, sync service, adaptation
  policy) is
  protocol-typed in `TracingDependencies`. Production uses live
  implementations; tests inject `Stub*` types from
  `TestFixtures.swift`.
* **Pure-value-type FSMs** for the deterministic logic: `LearningPhase`,
  `LearningPhaseController`, `PlaybackStateMachine`. They have no I/O
  and are exhaustively unit-tested without mocks.
* **Composition over inheritance**: the W8 God-object refactor pulled
  `FreeWritePhaseRecorder` and `FreeformController` out of the VM and
  composed them in (`FreeformController` was deleted as dead code, audit
  P-14, 2026-12-06). The VM forwards observable properties so views
  notice nothing.
* **Factories for per-VM controllers**: `TracingDependencies` holds
  factory closures (`makePlaybackController`,
  `makeMessagePresenter`, `makeAnimationGuide`, `makeCalibrationStore`,
  `makeLetterScheduler`) so tests can swap in instant-sleeper variants
  without subclassing.

### 2.4 Data flow

A single touch on the canvas:

```
User finger / pencil
  ↓ (UIKit gesture recognizer in TracingCanvasView)
TracingViewModel.beginTouch / updateTouch / endTouch
  ↓
StrokeTracker.update(normalizedPoint:)        ← checkpoint hit detection
  ↓ (on a completed stroke)
HapticEngine.fire(.strokeCompleted)
  ↓
PlaybackController.request(.active)            ← gated on velocity, feedbackIntensity
  ↓
LiveSonificationAudio.setAdaptivePlayback(speed:, hBias:)   ← the arm sound (AudioControlling)

(simultaneously, during freeWrite)
  ↓
FreeWritePhaseRecorder.record(point:, t:, force:, canvasSize:)
  ↓ (later, on phase advance)
FreeWriteScorer.score(...) → WritingAssessment
  ↓
ParentDashboardStore.recordPhaseSession(... , assessment:)
  ↓ (background Task)
JSON write to Application Support (atomic, debounced)
```

A phase advance:

```
TracingViewModel.advanceLearningPhase
  ↓
phaseController.advance(score:)              ← mutates currentPhase
  ↓
recordPhaseSessionCompletion()
  └── ParentDashboardStore.recordPhaseSession (per phase)
  └── ProgressStore.recordCompletion (per letter in word)
  └── adaptationPolicy.record(AdaptationSample)
  └── strokeTracker.radiusMultiplier = currentDifficultyTier.radiusMultiplier

(in parallel, async)
runRecognizerForFreeWrite → CoreMLLetterRecognizer.recognize (Task.detached)
  ↓
ProgressStore.recordRecognitionSample
```

---

## 3. Learning pipeline — detailed

### 3.0 Letter-knowledge task and letter hold (protocol r40)

**Letter-knowledge task (before anything else, once per enrolled child).** `SchuleWorldView` shows `LetterKnowledgeTaskView` while `TracingViewModel.letterKnowledgePending` is true. The five study letters are shown as large tiles drawn by `PrimaeLetterRenderer`, in an order fixed per child by participant-UUID bytes 12 and 13 (`LetterKnowledgeTask.tileOrder`). The app plays no sound and shows no text for the child. The proctor reads the script aloud: **„Welche Buchstaben kennst du schon? Tippe sie an und sag, wie sie heißen."** (`LetterKnowledgeTask.proctorScript`). A tap lifts the tile and rings it, with no verdict. Small grey proctor marks at the bottom right (✓ correct, ✗ incorrect, – no name; a tile can be re-marked) judge the last-tapped tile. Once every tapped tile is marked, a grey end control at the top right finishes the task on a long press; untapped tiles become `notTapped`. Until the task ends, `studyNavigationHeld` holds the parked first letter, the chevrons and the probes. The proctor can skip it from the research dashboard ("Buchstabenkenntnis" → "Aufgabe überspringen"), and the skip is recorded. A child who already has phase rows or a sealed block (restored, or enrolled before r40) is exempt. The record (`LetterKnowledgeRecord`) lives in the child's `DashboardSnapshot` and is exported as Appendix B, Section 6.

**Letter hold.** When a training letter completes, the finished letter stays on screen with the child's ink for `letterHoldSeconds` (Vergleichsmodus "Pause nach einem Buchstaben"; 2.0 s by default, 2.0–5.0 s in 0.5 s steps, stamped in `comparisonConfiguration` when not at the default). Then the advance runs: the next letter loads, or the final test's pause begins after the last letter. The hold is silent in every arm (no arm sound, prompt or TTS), takes no touch, and holds the chevrons. An interruption pauses it and keeps the remaining time, so the advance runs once. Cold probes are unchanged. The timing is `TracingViewModel.beginLetterHold(then:)`, through the `letterHoldSleep` seam.

### 3.1 Phase: Observe (Anschauen)

**What the child sees and does**
- The letter glyph rendered in the active script (Druckschrift or Schreibschrift).
- An animated guide dot tracing each stroke in canonical order.
- Numbered start dots indicating where each stroke begins.
- "Schau genau hin." is played on phase entry: from protocol r9 a recorded take (voice Kiki, `Resources/Prompts/phase_observe.mp3`), not synthesised speech. [Before r9, and in the text of r2-r8, the system voice spoke it.]
- The phase auto-advances after the animation's single pass. In the
  casual app the child can also tap anywhere on the overlay to advance;
  in a study session a tap does not advance it (it only starts a parked
  launch letter, `startParkedLetter`), so model exposure does not vary
  with a child's impatience. The pass plays at 0.4x, so one pass is about
  25% LONGER than the two it replaced (~6-14 s for the five study
  letters, not ~5-11 s). The pass count is a researcher comparison
  switch (`observePasses`, default 1).
- In the two sound arms the arm's sound plays for the whole pass and
  TRACKS the animated dot through the same `ArmCoupling` mapping the pen
  uses (protocol r5): rate from the dot's velocity, pan from x, pitch
  from y — in both sound arms from r26 (r5-r25: the spatial arm only;
  §7.2). The silent arm hears nothing.

**What the code does**
- `LearningPhaseController.currentPhase = .observe` (initial state).
- `phaseController.isTouchEnabled` returns `false` — the canvas does
  not record touches.
- `TracingViewModel.startGuideAnimation()` calls
  `AnimationGuideController.start(strokes:)`. The controller publishes
  `guidePoint` which `TracingCanvasView` renders as an orange dot.
- Auto-advance is armed by `TracingViewModel.armObserveAutoAdvance()`,
  called from `startGuideAnimation()`:

  ```swift
  animation.onCycleComplete = { [weak self] in
      guard let self else { return }
      self.observeCycleCount += 1
      if self.observeCycleCount >= self.observePasses,
         self.phaseController.currentPhase == .observe {
          self.completeObservePhase()
      }
  }
  ```

**Recorded data**
- `phaseScores[.observe] = 1.0` on completion (pass/fail).
- A `PhaseSessionRecord` row with `phase: "observe"`, `completed: true`,
  `score: 1.0`.

**Trigger to next phase**
- `completeObservePhase()` → `advanceLearningPhase()` → phase becomes
  `.guided` (since the 2026-09-18 `direct` cut, DECISIONS.md D5 — see
  the banner in §3.2). The verbal prompt for `.guided` is played on
  phase entry: in a study session the recorded "Jetzt du."
  (`Resources/Prompts/phase_guided.mp3`, from r9).

### 3.2 Phase: Direct (Richtung lernen) — CUT 2026-09-18 (D5); no session runs it

> **This phase no longer runs.** David's 2026-09-18 ruling cut `direct`
> from the session (DECISIONS.md D5): a session is
> `observe → guided → freeWrite`, and the export writes no `direct` row
> (three rows per letter, one per scored phase). The section below is
> history: it describes how the phase worked when it ran. The dot
> overlay that drew the dots (`DirectPhaseDotsOverlay`, `PulsingDot`)
> was deleted as unreachable (COVGAP11, 2026-12-14), and the view
> model's tap handler and direct-phase state (`tapDirectDot`, the tapped
> and pulsing dot state, the arrow) with it (COVGAP12, 2026-12-14); both
> last present at `cabe0937`. What remains is the `.direct` case and the
> `.direct` branches of the phase switches (Codable, exhaustiveness).

**What the child sees and does**
- The same letter glyph is shown.
- A single numbered dot pulses at the next stroke's start position.
- The child taps the dot. On a correct tap: confirmation haptic, brief
  directional arrow along the stroke path, and (on the very first tap)
  a replay of the letter-name audio. On a wrong tap: gentle haptic,
  the correct dot pulses.
- After all strokes' start dots have been tapped in order, the phase
  auto-advances.

**What the code does**
- `LearningPhase.direct.rawValue == 1` — placed between `observe` (0)
  and `guided` (2).
- `DirectPhaseDotsOverlay` rendered only the **next-expected** dot so
  visually overlapping starts (A's two diagonals share the apex) don't
  stack. (Deleted COVGAP11, 2026-12-14; last present at `cabe0937`.)
- `TracingViewModel.tapDirectDot(index:)` (deleted COVGAP12,
  2026-12-14; last present at `cabe0937`):

  ```swift
  if index == directNextExpectedDotIndex {
      directTappedDots.insert(index)
      haptics.fire(.checkpointHit)   // case deleted COVGAP13
      // play letter audio on first tap; show directional arrow
      directArrowStrokeIndex = index
      // defer phase advance until arrow finishes (1.2 s)
  } else {
      haptics.fire(.offPath)   // case deleted COVGAP14
      directPulsingDot = true   // resets after 700 ms
  }
  ```

- Empty-stroke letters skip direct: `load(letter:)` calls
  `phaseController.advance(score: 1.0)` twice in succession to land in
  `.guided`.

**Recorded data**
- `phaseScores[.direct] = 1.0` (pass/fail).
- A `PhaseSessionRecord` row with `phase: "direct"`.

**Trigger to next phase**
- Last correct tap → 1.2-second arrow window → `advanceLearningPhase()`.

### 3.3 Phase: Guided (Nachspuren)

**What the child sees and does**
- The letter glyph plus a faint blue ghost line over each stroke.
- Real-time green ink follows the finger / pencil.
- A phase-entry prompt is played: in a study session the recorded
  "Jetzt du." (`phase_guided.mp3`, from r9).
- In the two sound arms the arm's sound plays in real time when the touch
  is on-path: rate from writing velocity (map M3, r17: 0.8 slow → 1.25
  fast; F's phoneme unstretched), pan from x, pitch from the pen's
  height in both sound arms from r26 (§7.2).
- No haptics in a study session: `TracingViewModel.init` swaps in
  `NullHapticEngine` when `studyMode` (`TracingViewModel.swift:1318`).
  (Outside a study session: a haptic tick on every checkpoint hit.)

**What the code does**
- `phaseController.useCheckpointGating == true`: `StrokeTracker`
  enforces stroke order. Each stroke must be traced left-to-right (or
  the canonical direction encoded in `strokes.json`); jumping to the
  next stroke before completing the current one yields no progress.
- `TracingViewModel.updateTouch` forwards to `TouchDispatcher.updateTouch`,
  which feeds normalized touch points into
  `strokeTracker.update(normalizedPoint:)`.
- Audio is NOT gated by `feedbackIntensity` (removed 2026-09-06, §7.3);
  it is gated by proximity (`isNearStroke`) and
  `smoothedVelocity >= playbackActivationVelocityThreshold`. That floor's
  default is 0 pt/s since 2026-10-04 (it was 22 pt/s — see "The velocity
  floor's default is 0 pt/s" below), so a child tracing slowly in this
  phase IS audible; the floor stays switchable in the parent area.
- The freeWriteRecorder also tracks `checkpointsPerSecond` during this
  phase via `freeWriteRecorder.updateSpeed(completedCheckpoints:)`.

**Recorded data**
- `phaseScores[.guided] = strokeTracker.overallProgress` (0–1) at the
  moment the phase advances.
- (`lastGuidedScore`, captured for the casual "Nachspuren fertig" card,
  was deleted in COVGAP17 with no reader left; last present at `b9e2399d`.)
- A `PhaseSessionRecord` row.

**Trigger to next phase**
- `strokeTracker.isComplete && hasStrokes` → `advanceLearningPhase()`.

### 3.4 Phase: FreeWrite (Selbst schreiben)

**What the child sees and does**
- No ghost lines and no checkpoints are shown. In a STUDY session the
  letter glyph is hidden too — the child writes from memory
  (`TracingViewModel.showsReferenceGlyph`:
  `!(studyMode && learningPhase == .freeWrite)`, read by
  `TracingCanvasView` before drawing the glyph). Outside the study the
  glyph stays visible.
- The child writes the letter from memory.
- "Und jetzt ganz allein." is played on entry: from protocol r9 the recorded take
  `Resources/Prompts/phase_freewrite.mp3` through `PromptPlayer`; before r9 it was
  spoken by `SpeechSynthesizer` (`ChildSpeechLibrary.phaseEntry(.freeWrite)`).
- No haptics (`feedbackIntensity == 0.0`). Real-time audio is a
  separate gate (§7.3/§7.4): in a STUDY session the sound arms couple
  in the session's freeWrite exactly as in guided (the sound-off gate
  was lifted 2026-10-02), the silent arm stays silent, and from
  protocol r12 (David, 2026-10-21) every COLD PROBE is sound-off in
  every arm — from r27 that is the final test (§3.5); the proctor's
  pretest / post-test / delayed probe buttons left the study build in
  r27. In the casual app the phoneme keeps sounding as the glyph's
  auditory anchor.
- The production ends when the pen stays up for the 2.0 s quiet window
  (`TouchDispatcher.freeWriteQuietSeconds`) after the last lift. From
  r25 a study TRAINING production the attempt check
  (`FreeWriteAttemptCheck`) rejects as a non-attempt is not accepted:
  the canvas clears and "Probier's nochmal" plays, at most 2 times per
  letter and pass, the third attempt accepted whatever it is.

**What the code does**
- `feedbackIntensity == 0.0` so `TouchDispatcher` skips the haptics
  (audio is not gated by it, §4.2).
- Every touch is appended to four parallel buffers in
  `FreeWritePhaseRecorder`: `points`, `timestamps`, `forces`, `path`
  (the canvas-normalised KP path).
- On `advanceLearningPhase`:
  ```swift
  case .freeWrite:
      guard let def = strokeTracker.definition else { ... }
      score = freeWriteRecorder.assess(
          reference: def, canvasSize: canvasSize
      ).overallScore
  ```
- `FreeWriteScorer.score` returns a `WritingAssessment` — see §4.6.
- Recognition runs on a background `Task.detached`; results land
  asynchronously and are recorded (passive data). No badge is shown
  (`.recognitionBadge` was deleted, COVGAP16).

**Recorded data**
- `phaseScores[.freeWrite] = assessment.overallScore`.
- `WritingAssessment` is stored on `PhaseSessionRecord`'s four
  optional dimension fields.
- `progressStore.recordCompletion(... recognitionResult:)` if recognition
  finished by then; otherwise `recordRecognitionSample` populates
  history when the result lands.

**Trigger to session completion**
- `phaseController.advance(...)` returns false — last phase. In the
  casual app the celebration overlay shows; "Weiter" loads the next
  recommended letter via the LetterScheduler. In a study session the
  finished letter is first held on screen (r40, §3.0); then the next
  trained letter follows, or, after the third, the pause and the final
  test (§3.5).

### 3.5 Study session close: silent pause and final test (protocol r27)

From r27 one study session is: training (the three trained letters in
the study's order, observe → guided → freeWrite, each with its arm's
sound), a silent pause, then a final test from memory
(`Core/FinalTest.swift`, `FinalTestStage`; docs/DECISIONS.md r27).
From r40 the letter-knowledge task comes before the training, and every
training letter is followed by the letter hold (§3.0).

- **Pause.** After the third training letter (from r40, after its hold) a silent full-screen bubble
  field (`FinalTestPauseView`; a touched bubble pops; no sound, text,
  letters or score) for `pauseSeconds`: 30-60 s, 5 s steps, default 45 s
  (`StudyComparisonSettings.pauseSecondsDefault`). "Super gemacht!" no
  longer plays at the end of the last training letter.
- **Intro.** The recorded "Jetzt schreibst du sie alle noch einmal."
  (`final_intro`) once.
- **Per trained letter, in the training order:** the plain glyph alone
  (no animation, start dots, arrows, guide line or sound) for
  `glimpseSeconds`: 1-3 s, 0.5 s steps, default 3 s
  (`glimpseSecondsDefault`), while "Merk ihn dir gut." (`final_glimpse`)
  plays and the canvas takes no touch; then the glyph hides, "Und jetzt
  ganz allein." plays and the child writes on an empty canvas.
- **No sound in any arm**, no feedback, no stars, no retry, no attempt
  check. The letter ends when the child taps the check button (it appears
  after the first stroke); the 2 s quiet window does NOT end it.
- After the last test letter "Super gemacht!" plays, then the
  end-of-session screen and the hold for the next child.
- Each test letter writes one freeWrite row with `probe = finalTest`
  and the final-test columns (§6.4). Both durations are researcher
  settings in the parent area's "Abschlusstest" section, stamped in
  `comparisonConfiguration` when not at their defaults.
- Interruptions (scene inactive/background, parent area, headphones)
  freeze the pause, intro and glimpse; the pause resumes with its
  remaining time, the intro from the start of its prompt, a cut glimpse
  in full. Training is marked complete durably at its end, so a relaunch
  during the pause or test does not reopen training; a test cut short is
  not resumed.

---

## 4. Scientific methods — with citations

Each method is backed by named papers and the implementation site is
explicitly identified. Where the code differs from the paper, the
delta is documented.

### 4.1 Gradual Release of Responsibility (GRR)

**Description.** A pedagogical model where teacher control fades and
learner responsibility rises across stages: "I do" → "We do" → "You
do." The original framing has three phases; the modern reading
(Fisher & Frey, 2013) inserts a guided-practice phase between modelled
demonstration and independent application.

**Papers.**
* Pearson, P. D., & Gallagher, M. C. (1983). The instruction of reading
  comprehension. *Contemporary Educational Psychology*, 8(3), 317–344.
* Fisher, D., & Frey, N. (2013). *Better learning through structured
  teaching: A framework for the gradual release of responsibility* (2nd
  ed.). ASCD.

**Implementation.**
* `Core/LearningPhase.swift` — four `case`s in raw-value order
  `observe / direct / guided / freeWrite`. Each carries a German
  display name, an icon, a stable `rawName` for serialisation.
* `Core/LearningPhaseController.swift` — pure value-type FSM;
  `activePhases` drops `.direct` under `.threePhase`. The GRR mapping is
  named in `LearningPhase.swift`'s header: observe = "I do", guided =
  "We do", freeWrite = "You do."

**How the implementation differs.** The classic GRR has three phases;
this app runs three as well — observe → guided → freeWrite (a fourth,
`direct`, sat between observe and guided until the 2026-09-18 cut,
D5). All three phases participate in gradual release: scaffolding
visible (observe) → scaffolding interactive (guided) → scaffolding
withdrawn (freeWrite).

### 4.2 Guidance Hypothesis — Fading Feedback

**Description.** Schmidt & Lee's guidance hypothesis predicts that
augmented feedback during practice is helpful for performance but can
become a crutch — long-term retention improves when feedback fades as
the learner internalises the task. The app implements an explicit
phase-dependent feedback intensity gate.

**Paper.** Schmidt, R. A., & Lee, T. D. (2005). *Motor control and
learning: A behavioral emphasis* (4th ed.). Human Kinetics.

**Implementation.**
* `Features/Tracing/TracingViewModel.swift` — `feedbackIntensity`
  computed property:

  ```swift
  var feedbackIntensity: CGFloat {
      switch phaseController.currentPhase {
      case .observe:   return 1.0
      case .direct:    return 1.0
      case .guided:    return 0.6
      case .freeWrite: return 0.0
      }
  }
  ```

* The gate is read at the haptic call sites in `TouchDispatcher`
  (`.strokeBegan`, checkpoint/stroke-completion ticks, `.letterCompleted`):
  `guard feedbackIntensity > 0 else { return }`.
* Real-time audio is NOT gated by `feedbackIntensity` (removed
  2026-09-06, ruling AE-2b — see §7.3/§7.4): the letter sound is the
  glyph's phonemic anchor, not Schmidt & Lee guidance feedback, so it
  no longer fades with the haptics. `updateAdaptivePlayback` instead
  short-circuits on the silent arm and, from protocol r12, on a cold
  probe (`vm.currentProbe != nil`) — otherwise, in a STUDY session, the
  session's `.freeWrite` coupling runs exactly like guided (the pilot's
  sound-off gate was lifted 2026-10-02; see §7.4).

**How the implementation differs.** The paper describes a continuous
fade; this implementation uses discrete phase-pinned haptic intensity
levels (three in a session since the `direct` cut; the gate is `> 0`, so
in effect haptics are on in observe/guided and off in freeWrite outside a study session; a study session has no
haptics at all, `NullHapticEngine`, `TracingViewModel.swift:1318`) so the gating thresholds are auditable and can be
tested. Audio no longer shares that fade (see above) — it fades with
proximity/velocity (§7.3) instead.

### 4.3 Knowledge of Performance (KP) Visual Overlay

**Description.** Danna & Velay distinguish Knowledge of Results (KR —
"your score was X") from Knowledge of Performance (KP — "you deviated
here"). Children under 8 benefit more from KP than KR because the
process feedback is directly actionable.

**Paper.** Danna, J., & Velay, J.-L. (2015). Basic and supplementary
sensory feedback in handwriting. *Frontiers in Psychology*, 6, 169.

**Implementation.**
* `Features/Tracing/TracingCanvasView.swift` — `freeWriteKPOverlay()`.
  Casual app only: the overlay and its enqueue are compiled out of the
  study build (`#if !STUDY_BUILD`; enqueue `!studyMode`-gated in
  `PhaseTransitionCoordinator`), so a study child never sees it. After
  freeWrite completes, the overlay
  superimposes:
  - the reference strokes in **blue** (line width 8, opacity 0.4)
  - the child's path in **green** (line width 4)
  on a darkened background. The child sees exactly where their trace
  diverged from the reference.

* The overlay was last driven by the OverlayQueueManager (rendered when
  the queue's current overlay was `.kpOverlay`, auto-dismissed after 3 s).
* COVGAP16 (2026-12-14) deleted what R-120 left of it: the `.kpOverlay`
  case and its `!studyMode`-gated enqueue (last present at `8e14d425`);
  COVGAP17 deleted the queue itself and the empty KP overlay slot in
  `TracingCanvasView` (last present at `b9e2399d`).

**How the implementation differs.** Paper compares KP vs KR
empirically; this app provides KP as the default visualisation after
freeWrite. KR (the numeric score) is reserved for the parent-gated
research dashboard and never shown to the child.

### 4.4 Directionality Teaching

**Description.** Thibon, Gerber & Kandel show that children under 8
store motor programs for individual stroke segments rather than the
letter as a whole. Explicitly teaching where each stroke starts (and
in what order) supports the formation of these per-segment motor
programs.

**Paper.** Thibon, L. S., Gerber, S., & Kandel, S. (2018). The
elaboration of motor programs for the automation of letter production.
*Acta Psychologica*, 182, 200–211.

> **Cut 2026-09-18 (D5):** the `direct` phase no longer runs in any
> session (§3.2); this section describes code that is kept but dead.

**Implementation.**
* `Core/LearningPhase.swift` — explicit `.direct` case between
  `.observe` and `.guided`.
* `Core/LearningPhaseController.swift` — `useCheckpointGating: false`
  and `showCheckpoints: false` for direct (the dot overlay handles its
  own rendering).
* `DirectPhaseDotsOverlay` (deleted COVGAP11, 2026-12-14; last present at
  `cabe0937`) rendered the next-expected stroke's start dot only.
* `Features/Tracing/TracingViewModel.swift` — `tapDirectDot(index:)`
  drove the correct/wrong tap logic + 1.2-second arrow window before
  phase advance (deleted COVGAP12, 2026-12-14; last present at
  `cabe0937`).

**How the implementation differs.** Paper observes the phenomenon;
this app builds an explicit pedagogical phase around it. The 1.2-
second arrow timing was chosen empirically so a 5-year-old can perceive
the direction cue before the next dot pulses.

### 4.5 Motor Similarity Letter Ordering

**Description.** Berninger et al. argue that grouping letters by
shared stroke patterns ("motor similarity") during early instruction
promotes faster acquisition than alphabetical or random ordering, by
letting the child re-use motor programs across letters that share
stroke shapes.

**Paper.** Berninger, V. W., Abbott, R. D., Jones, J., Wolf, B. J.,
Gould, L., Anderson-Youngstrom, M., Shimada, S., & Apel, K. (2006).
Early development of language by hand: Composing, reading, listening,
and speaking connections; three letter-writing modes; and fast mapping
in spelling. *Developmental Neuropsychology*, 29(1), 61–92.

**Implementation.**
* `Core/LetterOrderingStrategy.swift` — three strategies as an enum:

  ```swift
  enum LetterOrderingStrategy: String, Codable, CaseIterable {
      case motorSimilarity, wordBuilding, alphabetical

      func orderedLetters() -> [String] {
          switch self {
          case .motorSimilarity:
              return ["I","L","T","F","E","H","A","K","M","N","V","W","X","Y","Z",
                      "C","O","G","Q","S","U","J","B","D","P","R"]
          case .wordBuilding:
              return ["M","A","L","E","I","O","S","R","N","T","D","U","H","G","K",
                      "W","B","P","F","J","V","C","Q","X","Y","Z"]
          case .alphabetical:
              return (Unicode.Scalar("A").value...Unicode.Scalar("Z").value)
                  .compactMap { Unicode.Scalar($0) }.map { String($0) }
          }
      }
  }
  ```

* `TracingViewModel.visibleLetterNames` sorts the loaded
  letters by the active ordering's rank map.
* `SettingsView.swift` exposes the picker.

**How the implementation differs.** Paper proposes the principle but
not a specific 26-letter sequence; the motorSimilarity ordering above
is the app's own choice (vertical → horizontal → diagonal → curved).
The `wordBuilding` strategy is an alternative inspired by Austrian
practice that lets a child form recognisable words (M, A, L → MAL)
within the first dozen letters.

### 4.6 Schreibmotorik 4-Dimension Assessment

**Description.** Marquardt & Söhl (Schreibmotorik Institut)
characterise handwriting motor competency along four dimensions: form
accuracy, tempo (speed consistency), Druck (pressure control), and
rhythm (fluency). Each is independently measurable; an aggregate score
should weight them rather than collapse to one number.

**Paper.** Marquardt, C., & Söhl, K. (2016). *Schreibmotorik:
Schreiben lernen leicht gemacht — Eine Praxishilfe der STEP–
Schreibmotorik-Initiative*. Cornelsen.

**Implementation.**
* `Core/FreeWriteScorer.swift` — `WritingAssessment` struct:

  ```swift
  struct WritingAssessment: Codable, Equatable {
      let formAccuracy: CGFloat       // from spatialDeviation (stroke correspondence)
      let tempoConsistency: CGFloat   // 1 − CV² of within-stroke speed (r16)
      let pressureControl: CGFloat    // 1 − variance of pencil force
      let rhythmScore: CGFloat        // active-time / total-time

      var overallScore: CGFloat {
          formAccuracy * 0.40 + tempoConsistency * 0.25
          + pressureControl * 0.15 + rhythmScore * 0.20
      }
  }
  ```

  Weights sum to **1.0 exactly** (verified by
  `WritingAssessmentTests.overall_one` and `overall_weights`).

* Each dimension's algorithm:
  - `formAccuracy` (`FreeWriteScorer.formAccuracy(measures:reference:)`):
    `clamp₀₁(1 − spatialDeviation / (3 × checkpointRadius))`, read off the
    same stroke-correspondence `StrokeProcessMeasures.spatialDeviation`
    as the exported primary outcome (since 2026-09-04; before that, a
    whole-letter discrete Fréchet vs the concatenated reference polyline).
  - `tempoConsistency` (`FreeWriteScorer.tempoConsistency`): from
    protocol r16 (audit B-8 / B-9), `1 − CV²` of the WITHIN-STROKE speed
    over 0.1 s windows (path length / elapsed time), clamped to 0–1;
    windows never cross a stroke boundary, so a pen lift does not count
    at any length. Through r15 it was the CV² of inter-sample timestamp
    intervals with gaps ≥ 0.5 s dropped; those rows are not comparable
    (see the column table, Appendix B).
  - `pressureControl`: 1 − normalised variance over non-zero
    pencil forces; finger touches (force 0) score 1.0 (no pressure
    data to fault).
  - `rhythmScore`: ratio of active drawing time to total
    session time.

* `Core/ParentDashboardStore.swift` — `PhaseSessionRecord` carries all
  four dimensions as optionals (nil for non-freeWrite phases).
* `ResearchDashboardView.swift` displays the rolling averages with the
  weight (× 0.40, × 0.25, × 0.15, × 0.20) shown.
* CSV / TSV export: four dimensions as separate columns.

**How the implementation differs.** Paper describes the dimensions
qualitatively; the formulas above are the app's choice of operational
definitions. The 0.40 / 0.25 / 0.15 / 0.20 weights also represent a
pedagogical priority (form first, consistency second) rather than a
peer-reviewed weighting.

### 4.7 Writing Speed / Automatization Tracking

**Description.** The KMK Vereinbarung (German Conference of
Cultural Ministers, 2024 update) explicitly names *Automatisierung der
Bewegungsabläufe* (automatisation of writing movement) as a Grundschule
goal. Speed-trend over sessions is the standard proxy for this.

**Paper.** Kultusministerkonferenz (2024). *Vereinbarung zur Arbeit
in der Grundschule*. Beschluss der Kultusministerkonferenz (revised).

**Implementation.**
* `Features/Tracing/FreeWritePhaseRecorder.swift` — owns
  `checkpointsPerSecond`, recomputed on each touch:

  ```swift
  func updateSpeed(completedCheckpoints: Int,
                   now: CFTimeInterval = CACurrentMediaTime()) {
      guard activePhaseStart > 0 else { return }
      let elapsed = now - activePhaseStart
      guard elapsed > 0.1 else { return }
      checkpointsPerSecond = CGFloat(completedCheckpoints) / CGFloat(elapsed)
  }
  ```

* `Core/ProgressStore.swift` — `LetterProgress.speedTrend: [Double]?`
  capped at **50 entries** (D-4 raised the cap from 5 so the thesis
  export carries the full automatisation trajectory; the scheduler's
  `automatizationBonus` reads halves so longer histories don't
  distort the bonus):

  ```swift
  if trend.count > 50 { trend.removeFirst(trend.count - 50) }
  ```

* `Core/LetterScheduler.swift` — `automatizationBonus(trend:)` reads the speed trend and returns a priority adjustment:
  improving speed → negative bonus (deprioritise letters being
  automatised), stagnant or declining → small positive boost.

**How the implementation differs.** KMK names the goal but not the
metric. `strokesPerSecond` (checkpoints completed per second) is the
app's choice; it normalises across letters of different stroke-count
because it's a rate.

### 4.8 Paper Transfer Self-Assessment

> **`PaperTransferView` deleted** with the casual code (R-120, 2026-11-30); last present at `28748c51`. What follows describes that last version, not the current app.

**Description.** Alamargot & Morin show that tablet writing has lower
friction than paper, which can disrupt motor-control strategies. A
parental-research mode lets the child write on real paper after each
freeWrite trial and self-assess the result.

**Paper.** Alamargot, D., & Morin, M.-F. (2015). Does handwriting on a
tablet screen affect students' graphomotor execution? A comparison
between Grades Two and Nine. *Human Movement Science*, 44, 32–41.

**Implementation.**
* `Features/Tracing/PaperTransferView.swift` — full implementation.
  Three phases driven by a `Phase` enum: `.showLetter` (3 s reference
  letter shown) → `.writePaper` (10 s prompt to write on paper) →
  `.assess` (three emoji buttons 😟 / 😐 / 😊 with scores 0.0 / 0.5 /
  1.0).
* Each phase speaks its prompt via TTS:
  `paperTransferShow / paperTransferWrite / paperTransferAssess` from
  `ChildSpeechLibrary`.
* `TracingViewModel.submitPaperTransfer(score:)` records the score on
  `LetterProgress.paperTransferScore` and dismisses the queue.
* Gated behind the `enablePaperTransfer` Settings toggle (off by
  default — research-only).
* COVGAP15 (2026-12-14) deleted what R-120 left of it: the
  `.paperTransfer` overlay case, its enqueue, the `enablePaperTransfer`
  toggle, `submitPaperTransfer` and the three phrases (last present at
  `ab35d20c`). COVGAP16 (2026-12-14) deleted the rest:
  `LetterProgress.paperTransferScore` and
  `ProgressStoring.recordPaperTransferScore` (never written in a study
  build; a progress file carrying the key still loads; last present at
  `8e14d425`).

**How the implementation differs.** Paper compares grade 2 vs grade 9;
this app implements the self-assessment as an opt-in research feature.
Children's self-assessment is a known noisy signal but useful for
transfer-awareness analysis post-hoc.

### 4.9 Letter Variant Exploration

**Description.** The Grundschulverband recommends exposing children to
multiple legitimate variants of the same letter (e.g. two stroke
orderings for F, H) early, so motor programs stay flexible rather than
locking to one canonical form.

**Paper.** Grundschulverband. (2024). *Grundschrift — Förderkartei zur
Schreibmotorik*. Frankfurt am Main: Grundschulverband.

**Implementation.**
* `Core/Models.swift` — `LetterAsset.variants: [String]?` lists
  alternate stroke-order IDs (e.g. `["variant"]`).
* `Features/Library/LetterRepository.swift` — bundle scan looks for
  `Letters/<X>/strokes_variant.json` and registers it as a variant.
* `Features/Library/LetterRepository.swift` —
  `loadVariantStrokes(for:variantID:)` loads the variant on demand.
* `TracingViewModel.toggleVariant()` swaps the active
  stroke set between standard and variant; the canvas re-maps
  checkpoints accordingly.
* Variants currently shipped: uppercase **F**, uppercase **H**,
  lowercase **r**.

**How the implementation differs.** The Förderkartei lists many
letters; the app ships variants for three (F, H, r) as a demo. The
infrastructure scales to any letter that ships a `strokes_variant.json`.

### 4.10 Spaced Repetition

**Description.** Ebbinghaus's forgetting curve R(t) = e^(−t/S)
predicts exponential memory decay. Cepeda et al.'s meta-analysis
confirms that spaced practice outperforms massed practice when
inter-session interval is calibrated to the desired retention.

**Papers.**
* Ebbinghaus, H. (1885). *Über das Gedächtnis: Untersuchungen zur
  experimentellen Psychologie*. Duncker & Humblot.
* Cepeda, N. J., Pashler, H., Vul, E., Wixted, J. T., & Rohrer, D.
  (2006). Distributed practice in verbal recall tasks: A review and
  quantitative synthesis. *Psychological Bulletin*, 132(3), 354–380.

**Implementation.**
* `Core/LetterScheduler.swift` — weighted prioritiser. Three
  components in [0, 1]:

  ```swift
  let recencyUrgency = 1.0 - exp(-daysSince / memoryStabilityDays)  // Ebbinghaus
  let accuracyDeficit = 1.0 - p.bestAccuracy
  let novelty = 1.0 / (1.0 + Double(p.completionCount))

  let priority = recencyUrgency  * 100 * recencyWeight   // 0.40
               + accuracyDeficit * 100 * accuracyWeight  // 0.35
               + novelty         * 100 * noveltyWeight   // 0.25
               + speedBonus                              // automatisation pull-down
  ```

  `memoryStabilityDays = 7.0` is the baseline (matches typical word-list
  half-decay). `effectiveStabilityDays(for:)` stretches this per-letter
  with a logarithmic practice factor and a [0.5, 1.5] accuracy factor,
  capped at 60 days (W-24). Less-practised or struggling letters keep
  the 7-day baseline; well-practised, accurate letters fade slower —
  matching the SuperMemo SM-2 / Cepeda 2006 expanding-interval rule.

* `TracingViewModel.loadRecommendedLetter()` calls
  `letterScheduler.prioritized(available:, progress:)`, takes the
  highest-priority letter, and stores its priority on
  `lastScheduledLetterPriority` so the dashboard's
  `schedulerEffectivenessProxy` can correlate it with the eventual
  session score.

* `LetterScheduler.fixedOrder()` is the `.control` thesis arm
  scheduler. It scores by `priority = -completionCount` and ignores
  Ebbinghaus / accuracy / novelty entirely, giving round-robin
  delivery so the scheduling effect doesn't confound the phase-
  progression manipulation. (Earlier the constant `priority: 0`
  stalled control children on the first letter forever — review
  item W-23.)

**How the implementation differs.** Ebbinghaus's curve has a single
parameter (memory stability); this app combines that with accuracy and
novelty terms because empirical handwriting practice involves more
than memory decay (children also benefit from low-completion
exposure). The combination is multi-objective rather than purely
predictive.

### 4.11 Adaptive Difficulty (Zone of Proximal Development)

**Description.** Vygotsky's ZPD: tasks just outside what a learner can
accomplish independently maximise learning. Operationally: difficulty
should rise when accuracy is consistently high and fall when it drops.

**Conceptual root.** Vygotsky, L. S. (1978). *Mind in society: The
development of higher psychological processes*. Harvard University
Press. (Original work compiled posthumously from 1930s manuscripts.)

**Implementation.**
* `Core/DifficultyAdaptation.swift` — `MovingAverageAdaptationPolicy`:

  ```swift
  init(windowSize: Int = 10,
       hysteresisCount: Int = 3,
       promotionAccuracyThreshold: CGFloat = 0.85,
       demotionAccuracyThreshold: CGFloat = 0.55,
       initialTier: DifficultyTier = .standard)
  ```

  - 10-sample moving accuracy window
  - Promote when avg ≥ 0.85 for 3 consecutive evaluations
  - Demote when avg ≤ 0.55 for 3 consecutive evaluations
  - Three tiers: `.easy` (radius × 1.5), `.standard` (× 1.0),
    `.strict` (× 0.65)

* The radius multiplier is applied to `StrokeTracker.radiusMultiplier`
  whenever a letter session completes
  (`PhaseTransitionCoordinator.commitCompletion`).
* `FixedAdaptationPolicy(currentTier: .standard)` is used for the
  `.control` thesis condition so adaptation is disabled and a clean
  comparison is possible.

**How the implementation differs.** ZPD is a qualitative concept; the
operationalisation as a moving-average + hysteresis ladder is the app's
choice. The thresholds (0.85 / 0.55) and the 3-evaluation hysteresis
were chosen to prevent ping-ponging.

### 4.12 Fréchet Distance Scoring

**Description.** The discrete Fréchet distance is the maximum of the
minimum point-to-point distances along two parameterised polylines —
intuitively, "how tightly can a leash bound a person walking along
curve A and a dog walking along curve B?" Formally it is the metric
distance on the space of curves.

**Papers.**
* Fréchet, M. (1906). Sur quelques points du calcul fonctionnel.
  *Rendiconti del Circolo Matematico di Palermo*, 22(1), 1–72.
* Eiter, T., & Mannila, H. (1994). Computing discrete Fréchet
  distance. Technical Report CD-TR 94/64, Christian Doppler Lab for
  Expert Systems, TU Vienna.
* Alt, H., & Godau, M. (1995). Computing the Fréchet distance between
  two polygonal curves. *International Journal of Computational
  Geometry & Applications*, 5(1n02), 75–91.

**Implementation.**
* `Core/FreeWriteScorer.swift` — `discreteFrechetDistance`, discrete Fréchet via O(nm)
  dynamic programming on a flat array (cache-line efficient,
  iterative bottom-up to avoid stack overflow):

  ```swift
  static func discreteFrechetDistance(_ p: [CGPoint], _ q: [CGPoint]) -> CGFloat {
      let n = p.count, m = q.count
      var dp = [CGFloat](repeating: 0, count: n * m)
      for i in 0..<n {
          for j in 0..<m {
              let d = dist(p[i], q[j])
              let idx = i * m + j
              if i == 0 && j == 0 {
                  dp[idx] = d
              } else if i == 0 {
                  dp[idx] = max(d, dp[j - 1])
              } else if j == 0 {
                  dp[idx] = max(d, dp[(i - 1) * m])
              } else {
                  let prev = min(dp[(i - 1) * m + j],
                                 min(dp[i * m + (j - 1)],
                                     dp[(i - 1) * m + (j - 1)]))
                  dp[idx] = max(d, prev)
              }
          }
      }
      return dp[n * m - 1]
  }
  ```

* Since 2026-09-04 the Fréchet distance is computed WITHIN each matched
  drawn/reference stroke pair (direction-minimised) inside
  `StrokeProcessMeasures.spatialDeviation`, the primary outcome;
  `formAccuracy(measures:reference:)` rescales that value by
  `reference.checkpointRadius * 3.0`. The whole-letter
  `formAccuracy(tracedPoints:reference:)` described in §4.12.1 is gone.
* `formAccuracyShape(tracedPoints:reference:)` is an
  order-independent variant for freeform mode: it densifies each
  reference stroke independently (no phantom edge across pen-lifts),
  normalises both sets to the unit box, and uses **symmetric
  Hausdorff** instead of Fréchet so the score is invariant to stroke
  order — appropriate for blank-canvas writing where the child can
  draw the strokes in any sequence.

**How the implementation differs.** Alt & Godau describe the
continuous variant; this implementation uses Eiter & Mannila's
discrete variant which is sufficient for digitised polylines. The
flat-array vs 2D array choice is a cache-locality optimisation that
doesn't change the algorithm's behaviour.

#### 4.12.1 `frechetDistance` — raw discrete-Fréchet distance (historical primary outcome; exported column retired)

> **Current state:** the exported `frechetDistance` column is retired and
> always empty; the live primary accuracy outcome is `spatialDeviation`
> (see the column table, `StrokeProcessMeasures.swift` header). What
> follows is the definition as it stood before the 2026-09-04
> stroke-correspondence redefinition, kept as the record of how the raw
> distance was computed.

The exported `frechetDistance` column was the **raw** discrete-Fréchet
distance for one freeWrite trial. It is the same number
`formAccuracy` is derived from, recorded before that derivation
throws information away. State it in the thesis exactly as follows.

**What is compared.**

| | Source | Coordinate frame |
|---|---|---|
| Trace | Every freeWrite touch sample accepted by `TouchDispatcher.updateTouch` (canvas-space, in temporal order) | Mapped to the reference's frame by `(p − frame.origin) / frame.size`, where `frame` is the active cell's frame, or the whole canvas when there is a single cell |
| Reference | `LetterStrokes.strokes[*].checkpoints`, concatenated across strokes in definition order into **one** polyline (`referencePolyline`) | Already normalised 0–1 as stored in `strokes.json` |

Both therefore live in the same normalised **0–1 letter box**, and the
distance is reported in those units — not points, not pixels, and not
device-dependent.

**Resampling.** Both polylines are resampled by `FreeWriteScorer.resample`
to the *same* count of arc-length-equidistant points,
`targetCount = max(total reference checkpoint count, 20)`. This is what
makes a 400-sample trace comparable to a 40-checkpoint reference: the
discrete Fréchet distance is sensitive to point density, so an
unresampled comparison would confound writing speed with shape error.
The first and last points of each polyline are preserved exactly; the
interior points are linearly interpolated along the original segments.

**Granularity: whole letter, not per stroke.** One distance per
freeWrite trial. The reference is concatenated across pen-lifts, so
each lift gap is bridged by a phantom segment; this was investigated
and found Fréchet-safe (≤1.4 % effect on real letters, always toward
*higher* scores) because the coupling matches the trace's own gap
bridge to the reference's at the same arc-length fraction — see the
cross-pen-lift note on `FreeWriteScorer.formAccuracy`. Word / multi-cell
sessions record the **mean** of the per-cell whole-letter distances,
which is legitimate because each cell's trace is normalised into its
own cell-local box; the pilot practises single letters and never
reaches that path.

**What the measure is and is not invariant to.**
* **Not** translation- or scale-invariant beyond the cell-frame
  mapping. A correctly-shaped letter written in the wrong part of the
  box scores worse. (The unit-bbox-normalised, order-independent
  Hausdorff variant `formAccuracyShape` *is* — but that is the
  Werkstatt/freeform measure, not this one.)
* **Not** stroke-order invariant. Fréchet is a parameterised-curve
  metric, so writing the strokes in the wrong order raises the
  distance. This is intended: stroke order is part of what the app
  teaches.
* Lower is better; `0` is a perfect overlay. Unbounded above in
  principle, bounded in practice by the box diagonal (≈ 1.41) for
  traces that stay on the canvas.

**Why raw rather than `formAccuracy`.** `formAccuracy` is
`clamp₀₁(1 − d / (3 · checkpointRadius))`. With the shipped Druckschrift
`checkpointRadius = 0.1` that clamp bites at `d ≥ 0.3`: every trial
worse than that reports exactly `0` and the differences between them
are destroyed. The raw distance has no floor and no ceiling, which is
what a continuous outcome variable for a between-arms comparison
requires. `formAccuracy` is retained unchanged as the child-facing and
weighted-Schreibmotorik input.

#### 4.12.2 `checkpointCoverage` — the secondary accuracy outcome

`StrokeTracker.overallProgress`: reached checkpoints ÷ total
checkpoints, in `[0, 1]`, captured at freeWrite exit.
`resetForPhaseTransition` resets the tracker on entry to freeWrite, so
the recorded value describes the freeWrite pass alone and not the
guided pass before it.

A checkpoint counts as reached only when the live touch point comes
within `checkpointRadius × radiusMultiplier` of it **and** every earlier
checkpoint in that stroke has already been reached — it is a strictly
sequential gate, and strokes advance in definition order.

It is kept as a secondary column for continuity with earlier pilot
rounds, but it **saturates**: any trace that passes within tolerance of
every checkpoint reports `1.0` no matter how badly it wanders between
them. `MeasurementLayerTests.coverageSaturatesWhereSpatialDeviationDiscriminates`
pins exactly that case — two traces, identical coverage, clearly
different deviations. Report `spatialDeviation` as the accuracy outcome
and coverage as a descriptive companion.

#### 4.12.3 Per-letter analysis is mandatory — M is a structural outlier

The five study letters are **not** structurally comparable, so time and
accuracy must be analysed **per letter and never pooled**:

| Letter | Strokes | Checkpoints (Regular) |
|--------|---------|-----------------------|
| A | 3 | 40 + 40 + 40 = 120 |
| F | 3 | 40 + 40 + 40 = 120 |
| I | 1 | 40 |
| L | 2 | 40 + 40 = 80 |
| **M** | **1** | **200** |

M is the outlier on both axes at once: it is the only letter that packs
200 sequential checkpoint gates into a **single** stroke, with no
pen-lift at which the tracker re-syncs to a fresh stroke. Coverage
therefore climbs differently for M than for any other letter, and its
trial time is not on the same scale as a 40-checkpoint I. Pooling M with
the rest — or comparing raw seconds across letters — is invalid. Fit
per-letter, or include letter as a factor.

### 4.13 CoreML Letter Recognition

**Description.** A 40 × 40 grayscale CNN trained to classify a stroke
image into one of 53 classes (A–Z, a–z, ß; no umlaut class: Ä/Ö/Ü are
matched to their base letter by `LetterMatch`, and the model's embedded description,
which claimed "incl. Ä/Ö/Ü/ß" until 2026-11-29, was wrong). It runs on the CPU
(`CoreMLLetterRecognizer.computeUnits`, audit R-041). Used after each freeWrite
trial and inside the freeform writing mode.

**Papers.** (Underlying dataset and model design choices.)
* Cohen, G., Afshar, S., Tapson, J., & van Schaik, A. (2017).
  EMNIST: an extension of MNIST to handwritten letters. *International
  Joint Conference on Neural Networks (IJCNN)*, 2921–2926.
* For Apple's on-device CNN execution: Apple Inc. (2023). *Core ML
  Performance Best Practices*. WWDC session materials.

**Implementation.**
* `Core/LetterRecognizer.swift` — `CoreMLLetterRecognizer`. Marked
  `nonisolated` and runs every call inside `Task.detached(priority:
  .userInitiated)` so the inference path never executes on the main
  thread:

  ```swift
  return await Task.detached(priority: .userInitiated) {
      guard let model = Self.loadModelIfNeeded() else { return nil }
      guard let image = Self.renderToImage(points: points, canvasSize: canvasSize) else {
          return nil
      }
      let request = VNCoreMLRequest(model: model)
      request.imageCropAndScaleOption = .centerCrop
      let handler = VNImageRequestHandler(cgImage: image, options: [:])
      do {
          try handler.perform([request])
          let classifications = request.results as? [VNClassificationObservation] ?? []
          return Self.makeResult(...)
      } catch {
          recognizerLogger.warning("Vision request failed: ...")
          return nil
      }
  }.value
  ```

* `renderToImage(points:canvasSize:)` rasterises the stroke into a
  40 × 40 grayscale `CGContext`: black background, white stroke,
  centered with 4 px padding, line width 2.5 at model resolution. Y-
  axis is flipped so the top-left-origin touch points draw upright.
* `loadModelIfNeeded()` is guarded by `NSLock` so concurrent first
  calls don't double-load. Model is cached as a `nonisolated(unsafe)`
  static.
* If the `.mlpackage` cannot be found in any candidate bundle, the
  recognizer logs a warning and returns nil for every subsequent call
  — the UI shows a "KI-Modell nicht verfügbar" banner rather than
  silently failing.
* `ConfidenceCalibrator.calibrate(...)` post-processes the raw softmax
  probability with two adjustments:
  - Confusable-pair penalty (15 % subtract for letters in
    `{C, c, O, o, S, s, V, v, W, w, X, x, Z, z, P, p, U, u, K, k}`).
  - Optional history boost (10 % multiplicative bump if the child has
    ≥ 5 historical samples averaging ≥ 0.80 form score for the
    expected letter).

**How the implementation differs.** EMNIST is the conceptual model
ancestor; the bundled `.mlpackage` is a custom-trained model on a
German-handwriting-skewed dataset (the precise training corpus is the
thesis author's). The confusable-pair list and history boost are the
app's own calibration layer on top of the raw softmax.

### 4.14 A/B Testing Infrastructure

**Description.** Not a method per se; the app ships with the
infrastructure to support thesis-grade A/B comparison between
adaptive and non-adaptive conditions.

**Implementation.**
* `Core/ThesisCondition.swift`:

  ```swift
  enum ThesisCondition: String, Codable, CaseIterable {
      case threePhase      // observe → guided → freeWrite (Codable rawValue kept)
      case guidedOnly      // guided phase only
      case control         // guided phase, FixedAdaptationPolicy

      static func assign(participantId: UUID) -> ThesisCondition {
          let byte = participantId.uuid.0
          switch Int(byte) % ThesisCondition.allCases.count {
          case 0:  return .threePhase
          case 1:  return .guidedOnly
          default: return .control
          }
      }
  }
  ```

* `ParticipantStore.participantId` — UUID generated on first call,
  persisted in UserDefaults so cohort assignment is stable across
  launches.
* `ParticipantStore.isEnrolled` — Settings toggle "Studienteilnahme".
  When false (default), `ThesisCondition.defaultForInstall` returns
  `.threePhase` so casual users never get a degraded condition.
* `LearningPhaseController.activePhases` returns
  `LearningPhase.allCases` minus `.direct` for `.threePhase` (since
  2026-09-18, D5) and `[.guided]` for `.guidedOnly` / `.control`.
* `TracingDependencies.live` injects `FixedAdaptationPolicy(.standard)`
  for `.control` and `MovingAverageAdaptationPolicy()` for the others.
* Every dashboard write tags the active condition:
  `dashboardStore.recordPhaseSession(... condition: thesisCondition, ...)`.
* CSV / TSV / JSON export carries the condition as a column.

---

## 5. Font system

### 5.1 Primae font family

**What it is.** A custom-designed display font family bundled with the
app. The repo ships **20 OTF files** under `Resources/Fonts/`:
Primae-Regular, -Light, -Semilight, -Semibold, -Bold + cursive
versions of each + a PrimaeText subfamily.

**Why chosen.** The Druckschrift (print) reference glyphs need to
match a typography that's immediately readable to a German first-
grader. Primae was chosen as a clean, sans-serif print face with
balanced stroke widths and clearly distinguishable lowercase forms
(unambiguous a vs g vs q).

**How used.** `Core/PrimaeLetterRenderer.swift` calls CoreText with
`Primae-Regular` to rasterise a letter into a `UIImage` matching the
canvas size. The bounding rect (`normalizedGlyphRect`) tells the
checkpoint mapper where to place stroke checkpoints relative to the
rendered glyph.

### 5.2 Playwrite AT (Schreibschrift)

**What it is.** Playwrite Österreich, an Austrian-school cursive font
released by TypeTogether in 2023 under the **SIL Open Font License
1.1** (`Resources/Fonts/PlaywriteAT-OFL.txt`). Variable TTF.

**Why chosen.** The thesis originally targeted *Österreichische
Schulschrift 1995* (Pesendorfer's official font, mandated by the
Austrian school authority RS 35/2022). That font's OTF was not
available under a license compatible with bundling in a research app,
and we could not source a single-letter version. Playwrite AT is a
practising-Austrian-cursive that approximates Schulschrift 1995 well
enough for the thesis claim of "supports a cursive script" while
remaining legally redistributable.

**How used.** `Core/SchriftArt.swift` returns the font filename per
case:

```swift
public var fontFileName: String {
    switch self {
    case .druckschrift:   return "Primae-Regular"
    case .schreibschrift: return "PlaywriteAT-Regular"
    case .grundschrift:   return "Grundschrift-Regular"            // not bundled
    case .vereinfachteAusgangsschrift: return "VereinfachteAusgangschrift-Regular"  // not bundled — case spelling fixed, font filename kept
    case .schulausgangsschrift:       return "Schulausgangsschrift-Regular"        // not bundled
    }
}
```

The user-facing label for the cursive case is the generic
"**Schreibschrift**", deliberately not "Schulschrift 1995", because
the bundled font is not the official one.

### 5.3 SchriftArt switching

* `TracingDependencies` reads the persisted choice from
  `UserDefaults.standard.string(forKey: "de.flamingistan.primae.selectedSchriftArt")`
  on init. Migration logic maps a legacy `"schulschrift1995"` value to
  `.schreibschrift`.
* `TracingViewModel.schriftArt` setter clears the script
  stroke cache, the per-script font cache, re-renders the current
  letter image, and reloads stroke checkpoints in the new script's
  geometry.
* `SettingsView` shows only the two cases that are actually bundled
  (`druckschrift`, `schreibschrift`); the other three enum cases are
  scaffolded for future fonts.

### 5.4 PrimaeLetterRenderer

* `render(letter:size:schriftArt:)` returns a `UIImage` of the glyph
  drawn at the requested size using the SchriftArt's font.
* `normalizedGlyphRect(for:canvasSize:schriftArt:)` returns the
  bounding rectangle (in 0–1 normalized canvas space) of the glyph,
  used to map stroke checkpoints onto the rendered letter.
* `clearCache()` is called from `TracingViewModel.schriftArt.didSet`
  so a font switch doesn't serve stale rasterisations.

---

## 6. Data collection & export

### 6.1 ProgressStore (per letter)

**File.** `Core/ProgressStore.swift`. Stored at
`Application Support/PrimaeNative/progress.json` (atomic, debounced
writes).

**Schema.**
```swift
struct LetterProgress: Codable, Equatable {
    var completionCount: Int = 0
    var bestAccuracy: Double = 0.0
    var lastCompletedAt: Date?
    var phaseScores: [String: Double]?              // "observe" / "direct" / "guided" / "freeWrite"
    var speedTrend: [Double]?                        // last 50 sessions (D-4)
    var lastVariantUsed: String?                     // "variant" or nil
    var recognitionAccuracy: [Double]?               // legacy: last 10 confidences
    var recognitionSamples: [RecognitionSample]?     // last 10 full readings (predictedLetter + confidence + isCorrect)
    var freeformCompletionCount: Int?
    var formAccuracyHistory: [Double]?               // last 10 freeWrite formAccuracy readings
}
```

`Store` wrapper additionally holds `completionDates: [Date]`. Its reader,
`completionsToday` (the casual daily-goal pill), was deleted in COVGAP17
(last present at `b9e2399d`); the field stays, so the file shape is
unchanged.

### 6.2 ParentDashboardStore (sessions + phases)

**File.** `Core/ParentDashboardStore.swift`. Stored at
`Application Support/PrimaeNative/dashboard.json`.

**Schema.**
* `LetterAccuracyStat(letter, accuracySamples)` — per letter, capped at
  200 samples (rolling window). Word-mode multi-character keys are
  excluded so `letterStats` stays per-letter (D-11).
* `SessionDurationRecord(dateString, durationSeconds, condition,
  recordedAt?)` — `recordedAt` is the full ISO-8601 timestamp added in
  D-9 so time-of-day analysis is recoverable from the export.
* `PhaseSessionRecord(letter, phase, completed, score,
  schedulerPriority, condition, recordedAt?, formAccuracy?,
  tempoConsistency?, pressureControl?, rhythmScore?,
  recognitionPredicted?, recognitionConfidence?, recognitionCorrect?,
  inputDevice?)` — the dimension fields are populated only on freeWrite
  rows; `recognition*` carry the session-aligned recognition outcome
  (D-2); `recordedAt` is the wall-clock timestamp (D-3); `inputDevice`
  ("finger" / "pencil") disambiguates `pressureControl == 1.0` between
  finger sessions (no force data) and low-variance pencil sessions
  (D-6). This list is the original core only; every field the record
  carries now is the per-phase column list in §6.4 / Appendix B.

Custom decoders default `condition` to `.threePhase` for pre-migration
records; D-8 then filters those rows from the export when an
`enrolledAt` is set so the legacy fallback can't silently inflate the
threePhase arm.

`recordSession`, `recordPhaseSession`, and `phaseScores(for:)` route
their letter argument through `LetterProgress.canonicalKey(_:)` — the
same shared normaliser `JSONProgressStore` uses —
so every store agrees that `ß` stays `ß` instead of collapsing to
`"SS"` (review item W-3).

### 6.3 StreakStore (deleted)

`Core/StreakStore.swift` (daily streak, `RewardEvent` achievements,
`streak.json`) was deleted in COVGAP17 (last present at `b9e2399d`): its
only writer, the casual `!studyMode` streak block of `commitCompletion`,
went in INTEG-COVGAP14-16, and nothing in a study build read it. A
`streak.json` left on a device from an older build is no longer read or
wiped; no study build ever wrote data into it.

### 6.4 Research export

`Core/ParentDashboardExporter.swift` emits three formats. The CSV / TSV
share a row builder so they stay in lock-step.

**CSV / TSV header row (per-phase section):**
```
letter,phase,completed,score,schedulerPriority,condition,recordedAt,
recognition_predicted,recognition_confidence,recognition_confidence_raw,
recognition_correct,formAccuracy,tempoConsistency,pressureControl,
rhythmScore,inputDevice,audioCondition,trainedSubset,
phaseDurationSeconds,frechetDistance_RETIRED_alwaysEmpty,checkpointCoverage,
spatialDeviation,strokeCount,strokeOrder,reversedStrokeCount,studyMode,probe,
comparisonConfiguration,protocolRevision,spatialDeviationRaw,
participantId,rowId,finalizedBy,probeAttempt,observeRestarts,strokesCancelled,
routeChanges,interruptions,outputRouteAtStart,outputRouteAtEnd,outputVolume,
outputLatency,otherAudioPlaying,secondaryAudioHint,voiceId,recognizerAvailable,
guidedAccess,idleTimerDisabled,lowPowerMode,thermalState,batteryLevel,
launchId,previousRunAbnormal,appVersion,buildConfiguration,buildUUID,
osVersion,deviceModel,observeLossesDuringSound,observeLossesWithoutSound,
observeSoundSeconds,observeSoundDeliveredSeconds,soundEngine,liftHoldSeconds,
stallSeconds,strokeGaps,strokeGapMedianSeconds,freeWriteAttempt,
attemptCheckPassed,attemptCheckScore,attemptCheckLengthRatio,
attemptCheckExtraReversals,spatialFitShearDegrees,armSoundDelivered,
glimpseSecondsPlanned,glimpseSecondsShown,pauseSecondsPlanned,
glimpseHiddenToFirstTouchSeconds,glimpseRestarts,recognizerModel,
recognizerComputeUnits
```

(r17 appends `soundEngine`: the sound engine that rendered the row, `TDPSOLA` — a constant since the researcher
A/B ended (2026-11-03); candidate builds from that A/B wrote `A` or `B`. Empty on rows written before r17. From r31
phoneme-arm rows read `TDPSOLA2` (§7.1); r33 changes the renderer's options, not this value.)

(r17, RULINGS 2026-11-05, appends the child's own envelope timing after `soundEngine`: `liftHoldSeconds` and `stallSeconds`,
the hold that keeps the sound going across a pen lift and the stall cutoff in force at the end of the phase
(`StrokeTempo`: hold = clamp(2.0 x median of the child's last 5 lift-to-next-touch gaps, 0.5 s, 2.5 s), seeded 0.8 s; stall = 0.3 s x
hold/0.8 s between 0.3 s and 0.6 s), and `strokeGaps` / `strokeGapMedianSeconds`, the gaps measured in that phase (guided and
free-writing only; cold probes feed nothing). Written in every arm. Empty on rows written before this change.)

(r25 appends the free-writing attempt check (`FreeWriteAttemptCheck`, docs/DECISIONS.md r25) after the envelope
columns: `freeWriteAttempt`, the 1-based attempt at the letter's free writing in this pass, and what the check found for
the row's ink: `attemptCheckPassed`, `attemptCheckScore` (min of coverage and precision after the alignment, 0-1),
`attemptCheckLengthRatio` (aligned ink length / the letter's) and `attemptCheckExtraReversals`. Free-writing rows only;
on cold-probe and proctor-closed rows the check is passive. A training attempt the check rejected is its own row,
`completed` false and `finalizedBy` `attemptRejected`, with its own raw trace; `phaseCompletionRate_freeWrite` does not
count it (`phaseCompletionRate_*` itself was removed from the export by audit R-031). Empty on every other row and on rows written before r25.)

(r27 appends two columns after the attempt columns (`ParentDashboardExporter.r27Columns`):
`spatialFitShearDegrees`, the horizontal shear in DEGREES (3 dp, within -15..+15, found to 0.1 degree) that the
bounding-box fit applied to the drawn strokes before `spatialDeviation` was measured, `0.000` when no shear lowered the
deviation (§"`spatialDeviation` across revisions" below; free-writing rows with a measured deviation only, empty on every
other row and before r27); and `armSoundDelivered`, `true` / `false` / empty: whether the phase this row records delivered
its arm's sound. `audioCondition` stays the ASSIGNED arm and is not changed by it. `false` in the silent arm, and on a
cold-probe row recorded sound-off (protocol r1, and r12 onward: every probe is sound-off in every arm; from r27 this
includes every final-test row, `probe = finalTest`); `true` on a probe
row recorded under r2-r11, which had the arm's sound in a sound arm (docs/DECISIONS.md r12, "Data"); empty on a probe row
with no `protocolRevision` (r1-r3 cannot say); `true` on every other row of a sound arm. It is derived at export from the
row's own `audioCondition`, `probe` and `protocolRevision` (`ParentDashboardExporter.armSoundDelivered`), after the
export-time `posttest` tagging of r1-r11 final training free-writing, which it therefore reports as `true`; the JSON has
the three inputs, not the column. A comma-bearing field, `strokeOrder` (`0,1`), is quoted in TSV as in CSV from r27, so a
German-locale spreadsheet does not read it as a decimal; a spreadsheet that infers types regardless of quotes (Excel does)
can still do so, and a leading `-` or `=` is not neutralised, because the file never did that and a negative angle is data.)

(r27 appends five final-test columns last (`ParentDashboardExporter.finalTestColumns`), filled on final-test rows
(`probe = finalTest`, one free-writing row per trained letter, §3.5) only and empty on every other row and before r27:
`glimpseSecondsPlanned` (the `glimpseSeconds` setting), `glimpseSecondsShown` (measured, glyph on screen to glyph
hidden), `pauseSecondsPlanned` (the `pauseSeconds` setting), `glimpseHiddenToFirstTouchSeconds` and `glimpseRestarts`
(how often an interruption cut the glimpse and it restarted in full). A final-test row's writing time stays the
first-to-last-sample `phaseDurationSeconds`.)

(Audit R-041, 2026-11-29, protocol r34, appends two columns last, after the final-test columns: `recognizerModel`, the letter
recognizer that produced the row's recognition columns, as `sha256:` + 16 hex digits over the compiled model's program,
weights and ordered class labels (`CoreMLLetterRecognizer.modelDigest`; the shipped model reads `sha256:7426727563d4448e`;
NOT over `coremldata.bin`, whose metadata map has no fixed byte order, and NOT over `model.mil`'s `[buildInfo = …]`
line, which names the Core ML compiler version: with it, the same model read `sha256:2e745cb70b8752f7` under Xcode 27.2
and `sha256:5ac53d049c2fae37` under 27.1, so the digest named the compiler. → **2026-11-30**, lane MLDIGEST, protocol r35), and `recognizerComputeUnits`, the Core ML
compute units it was loaded with: `cpuOnly`. Before this change the app ran the model on `.cpuAndNeuralEngine`, and the
Neural Engine computes in fp16: on the study iPad it changed the exported confidence or raw score on 1474 of 1662 test
drawings (largest class-score difference 0.125; the predicted letter never), so a recognition value was not
reproducible off the device it was recorded on (docs/DECISIONS.md, "R-041"). Both are stamped on every row written
while the recognizer was available (`recognizerAvailable` = `true`), also rows without a recognition; empty when it was
not, and on every row written before this change, whose recognition values came from the Neural Engine path.)

(As of protocol r14, checked 2026-11-01 against `StudyProtocol.revision` = 14:
62 columns, identical to the header array in `ParentDashboardExporter.swift`.
r12-r14 added no columns — r12 only stopped deriving the `probe = "posttest"`
tag for the final training free-writing, r13 and r14 change what the child
hears and when a session runs, not what is exported. The last column change
was r11's four observe-sound columns until r17, which appended five (`soundEngine`
and the four envelope columns above), 67 in all; r25 appended five attempt-check columns (72) and r27 seven
(`spatialFitShearDegrees`, `armSoundDelivered` and the five final-test columns), **79 at r27** (counted against the
header array 2026-11-23); audit R-041 appended `recognizerModel` and `recognizerComputeUnits`, **81**. The authoritative order is the header
array in `ParentDashboardExporter.swift` — `phaseRowAppendedColumns` is the
tail after `spatialDeviationRaw`.)

New columns are always appended **last**, so existing consumers keep
their column offsets. Legacy rows decode absent fields as nil and emit
empty strings — never a defaulted `0`, which for `frechetDistance`
would read as a perfect overlay and for `checkpointCoverage` as a blank
page.

**Column → thesis-analysis purpose:**
| Column | Purpose |
|--------|---------|
| `letter` | Per-letter slicing (alphabet effect, frequency analysis). |
| `phase` | Which phase (observe / guided / freeWrite; `direct` only on rows written before its 2026-09-18 cut) the session belonged to; needed for any GRR efficacy claim. |
| `completed` | Selection criterion for "successful sessions". |
| `score` | **NOT one instrument across phase rows** (found 2026-09-04, DECISIONS.md D12): `observe`/`direct` are always exactly `1.0` (completion markers, not measurements); `guided` is checkpoint-proximity coverage, which on a completed row is always `1.0` (a guided phase completes only when every checkpoint is reached; B-16, confirmed on the iPad 2026-11-02), so it varies only on abandoned rows; `freeWrite` is `WritingAssessment.overallScore`, a weighted 4-dimension composite. Comparing `score` across phase types compares different quantities under one name — analyse per phase, never pooled. `PhaseSessionRecord.score`'s own doc comment carries the full breakdown. |
| `schedulerPriority` | Spaced-repetition scheduler's prediction at the time the letter was recommended; used as the IV in the scheduler-effectiveness Pearson r (per-arm proxy below — cross-arm proxy is invalid because `.control` uses `-completionCount` priorities, not Ebbinghaus). |
| `condition` | Thesis A/B arm — required for between-arm comparisons. |
| `recordedAt` | ISO-8601 wall-clock timestamp (D-3). Required for time-of-day and dated learning-curve analyses. Empty on legacy pre-D-3 rows. |
| `recognition_predicted` | Letter the CoreML model predicted for the freeWrite session. Populated on freeWrite rows since D-2 (was blank under the W-2 workaround); empty on observe / direct / guided rows. |
| `recognition_confidence` | CoreML softmax confidence after `ConfidenceCalibrator` adjustments. Same population rule. |
| `recognition_confidence_raw` | Pre-calibration softmax probability, so the calibrator's effect can be quantified. Same population rule. |
| `recognition_correct` | Whether the prediction matched the expected letter. Same population rule. |
| `formAccuracy` | Schreibmotorik Form dimension (weight 0.40) — the *clamped, rescaled* transform of `spatialDeviation` (of the whole-letter Fréchet distance before 2026-09-04, §4.12.1). Child-facing / weighted-score input, **not** the analysis outcome. |
| `tempoConsistency` | Schreibmotorik Tempo dimension (CV², weight 0.25). |
| `pressureControl` | Schreibmotorik Druck dimension (force variance, weight 0.15). |
| `rhythmScore` | Schreibmotorik Rhythmus dimension (active-time ratio, weight 0.20). |
| `inputDevice` | "finger" or "pencil" — disambiguates `pressureControl == 1.0` between a real finger session (no force data) and a low-variance pencil session (D-6). |
| `audioCondition` | Pilot audio arm (phoneme / spatial / silent) in effect for the row — the pilot's primary between-subjects IV. |
| `trainedSubset` | The participant's trained 3-of-5 study letters (e.g. `"AFI"`), so trained vs untrained can be partitioned per row without a join. |
| `phaseDurationSeconds` | **Time outcome.** freeWrite measured-phase span, first sample → last sample, end-inclusive (§6.4.1). freeWrite rows only. |
| `frechetDistance` | **RETIRED: this column is always empty and exports as `frechetDistance_RETIRED_alwaysEmpty`** (`ParentDashboardExporter.retiredFrechetColumnName`). The live primary accuracy outcome exports as `spatialDeviation` (`StrokeProcessMeasures.swift`, header). §4.12.1 records the Fréchet distance as it was defined before the 2026-09-04 stroke-correspondence redefinition. |
| `checkpointCoverage` | **Secondary accuracy outcome.** Fraction of reference checkpoints reached during the freeWrite pass (0–1). Saturates at ceiling — see §4.12.2. freeWrite rows only. |

> **Analyse per letter.** The five study letters differ structurally
> (M alone is one stroke of 200 checkpoints). Pooling `spatialDeviation`,
> `checkpointCoverage`, or `phaseDurationSeconds` across letters is
> invalid — see §4.12.3.

#### 6.4.1 `phaseDurationSeconds` is end-inclusive

The freeWrite span runs from the **first** touch sample to the **last**
touch sample of the measured phase (`FreeWritePhaseRecorder.measuredSpanSeconds`),
using `CACurrentMediaTime()` deltas.

It deliberately does *not* end at the final stroke's start. Every
accepted touch sample appends a timestamp, so `timestamps.last` is the
last instant the child was writing; ending the span at the last stroke's
*onset* would discard that whole stroke — and for the single-stroke
study letters I and M, that is the entire trial. `MeasurementLayerTests`
pins both the multi-stroke and the single-stroke case.

The trailing 2.0 s quiet window that auto-advances the phase
(`TouchDispatcher.freeWriteQuietSeconds`) is excluded by construction,
because that window only opens after the last sample. Nil when fewer
than two distinct sample instants exist — a span needs two endpoints.

#### 6.4.2 Raw traces make every measure re-derivable

`RawTraceStore` persists each freeWrite trial's full trace — canvas-space
`points`, per-point `timestamps` and `forces`, `strokeStartIndices`, and
the `canvasSize` needed to re-normalise them — and the JSON export
carries them alongside the derived rows, linked by
`PhaseSessionRecord.rawTraceID`. The CSV stays derived-scalars only.

This is the load-bearing property of the whole measurement layer: **any
measure not yet thought of can be computed offline from the archive,
without re-running a single participant.** Every scalar in the per-phase
section — including `spatialDeviation` and `phaseDurationSeconds` — is
reproducible from the trace it links to, so a scoring bug found after
data collection is a re-analysis, not a lost cohort.

Capture order is trace-first, then the linking record, so a crash can
leave an orphan trace but never a record pointing at a missing trace.
The store caps at 500 traces and the new-participant reset wipes it
between children; a child's session (from r27: 3 training free-writings,
up to 2 rejected attempts each, and 3 final-test productions) sits far
inside that bound.

Additional sections in the export:
* Per-letter aggregates (`letter,sessionCount,trend,
  recognitionSamples,recognitionAvg,speedTrend,freeformCompletionCount`;
  `retrievalAccuracy` was the last column until COVGAP15, 2026-12-14)
  — `speedTrend` is a semicolon-joined trajectory; `freeformCompletionCount`
  is legacy, always blank in study builds: only the casual Werkstatt freeform
  mode wrote it (`WerkstattWorldView`, compiled out of every study build), and
  since the 2026-12-06 hygiene pass (P-14) nothing writes it at all. The
  column is kept so the export schema does not change.
  **`averageAccuracy` REMOVED 2026-09-16 (supervisor ruling).** It mixed
  thesis arms (`LetterAccuracyStat.accuracySamples` carries no condition
  tag) and mixed phase types (fed by `LearningPhaseController
  .overallScore`, the unweighted mean of every active phase's score,
  which under the three-phase flow has a mathematical floor of 1/3
  regardless of how poorly a child traced — see D12 in
  `docs/DECISIONS.md`), and it was none of the outcomes Ch.6 of the
  thesis defines (primary: `spatialDeviation`; secondaries:
  `strokeCount`, `strokeOrder`, `reversedStrokeCount` — all computed
  independently by stroke correspondence, D8). A column that could only
  mislead an exploratory read of the export did not belong in the file
  the thesis's export appendix documents. Guarded by
  `ParentDashboardExporterTests.csvDoesNotContainRemovedAverageAccuracyColumn`.
* Per-day session durations (`date,recordedAt,durationSeconds,
  wallClockSeconds,condition,inputDevice,letter,audioCondition,studyMode,
  probe,participantId,rowId,trainedSubset,comparisonConfiguration,
  protocolRevision`) — `recordedAt` is the
  full ISO-8601 timestamp (D-9); `letter` names the practised letter (or
  word label) so per-letter time-to-complete needs no `recordedAt` join;
  the last eight columns are the phase row's stamps, so a duration
  attributes to an arm, a timepoint, a participant and a protocol
  revision without a join (`rowId`, `participantId`, `trainedSubset`,
  `comparisonConfiguration`, `protocolRevision`: R-123, protocol r8).
* Per-arm `averageFreeWriteScore_<arm>` rows (D-7) and per-arm
  `schedulerEffectivenessProxy_<arm>` rows (D-10); per-audio-arm
  `averageFreeWriteScore_audio_<arm>`. The pooled `phaseCompletionRate_*`,
  `averageFreeWriteScore` and `schedulerEffectivenessProxy` rows were
  removed (audit R-031). From r27 these means read training free-writing
  only (probe and final-test rows excluded).
* `letterByArm,letter,arm,sampleCount,averageScore` — derived from
  `phaseSessionRecords`, gives a clean per-arm letter-level aggregate
  that the flat `letterStats` (which mixes arms) can't (D-5); its
  audio-axis twin `letterByAudioArm` follows.
* The four average-Schreibmotorik-dimension rows when ≥ 1 freeWrite
  sample exists.
* From r40 the letter-knowledge task, last in the block, one row per study
  letter, when the child has a task record (Appendix B, Section 6).

The first line of every file (in the combined export: of every
participant block) is `# participantId=<UUID>` so a
researcher can align data across installs. When `enrolledAt` is set,
a second `# enrolledAt=<ISO-8601>` header line documents the cutoff
the exporter applies to discard pre-enrolment rows (D-7) and legacy
rows missing `recordedAt` (D-8). From r16 that cutoff applies only to
rows without an `enrolmentId` stamp; stamped rows are selected by
membership (Appendix B, "Which rows a block holds").

**The export the parent area offers is the combined one**
(`primae_progress_ALL_<date>_<time>_all<N>.<csv|tsv|json>`;
`ParentAreaView.export(format:)`): one block per archived participant
plus the live one, the live one only if it has a phase row, a session
duration or (r40) activity in the letter-knowledge task: a tap, its end
or its skip (`TracingViewModel.allParticipantExportSources`,
`participantDidAnything`, R-059). `<N>` is the number of distinct
participant ids with a block. CSV/TSV blocks are separated by a
`# ==================== next participant ====================` line and
the file ends with an enrolment block after a
`# ==================== enrolments (not participants) ====================`
line: one row per enrolment on the device (`enrolment_participantId,
enrolledAt,audioCondition,trainedSubset,protocolRevision,
comparisonConfiguration,voiceId`, then the device-state and build
columns), so a child who was enrolled and stopped before any phase row (from r40:
and before doing anything in the letter-knowledge task) is visible there
and is not counted in `<N>`. The combined JSON is an array
of participant objects; from r27 it carries the same information as ONE
extra LAST element of that array (so a consumer that reads participants by
`participantId` is unchanged: the extra element has none), written only when
there is an enrolment, a set-aside file or a withdrawal: `{"enrolments": [...], "setAside":
[...], "withdrawals": N, "withdrawalsByArm": {...}}`, each enrolment with `participantId`, `enrolledAt`, `audioCondition`,
`trainedSubset`, `protocolRevision`, `comparisonConfiguration`, `voiceId` and
`environment` / `build` objects keyed by the CSV block's own column names,
`setAside` (omitted when empty) with `fileName` and `participantId`,
`withdrawals` (omitted when zero; R-060, §6.5) the total count and
`withdrawalsByArm` (omitted when the total is zero; R-133, r38) the count
per arm: `phoneme`, `spatial`, `silent`, plus `unattributed` only when
non-zero. Counts only. The
JSON is the only format with raw traces, so a zero-row child's arm and subset
were lost from the one file an analyst re-derives from.

### 6.5 GDPR / DSGVO considerations

* All stores live in **Application Support** inside the app sandbox.
  Nothing is uploaded — the app has no network sync code at all
  (the CloudKit scaffolding was removed pre-thesis; see ROADMAP F3).
* The participant UUID is **not derived from any device identifier**;
  it is randomly generated on first call (`UUID()` in
  `ParticipantStore.participantId`).
* Cohort enrolment is **opt-in** via a Settings toggle —
  non-enrolled installs are pinned to `.threePhase` and never
  contribute to A/B analysis.
* The CSV / TSV / JSON export is share-sheet driven: the parent /
  researcher exports manually; the app does no automatic transmission.
  The temporary export file is deleted once a share activity completes (a
  leftover is swept at the next launch); a copy of the newest five exports is kept in
  `Application Support/PrimaeNative/Exports/` (excluded from backup) for
  retrieval with `devicectl`. The sheet offers no Mail, Messages or Copy
  (R-062, #49: `ExportFileRetention`, `ActivitySheet.excludedActivityTypes`).
* No personal identifiers are stored: no name, no birthday, no email.
* CoreML inference is **on-device only** — stroke images never leave
  the iPad.
* For a full DSGVO Art. 13 disclosure note, the export's first line
  exposes the UUID so a participant can request deletion by reference.
* **Withdrawal (R-060, 2026-11-29).** The Research Dashboard's
  "Teilnahme widerrufen / Daten löschen" erases one child, picked by
  participant id, after a confirm: every sealed archive file of that id
  (a set-aside copy included), its enrolment record, its set-completion
  entry, every export copy in `Exports/` and tmp/ that names it (a
  combined export goes whole; the next export writes the other children
  again), and, for the child on the device, the live stores, after which
  nobody is enrolled. Only counts stay, one per arm
  (`UserDefaultsWithdrawalTally`; per arm from r38, R-133), written into
  the export as `# withdrawals=<N>` and `# withdrawals.<arm>=<n>` (§6.4):
  no id, no time, no subset. Copies that have
  left the device are out of the app's reach
  (`ParticipantErasure.swift`; `docs/DECISIONS.md`, "Withdrawal and
  erasure (R-060)").

---

## 7. Audio system

### 7.1 AudioEngine architecture (stable and fragile)

`Core/AudioEngine.swift` (387 lines at r36). Conforms to `LiveSonificationHost`, not `AudioControlling`: it is
the live voice's host (§7.1a), and the voice is the only thing that drives it.

* Owns the audio session, the one `AVAudioEngine` and its main mixer (the voice's source node attaches there
  through `attachLiveSonificationNode(_:format:)`), the start gate (`EngineStartGate`), the init error toast and
  the measurement tap (`AudioSignalProbe`).
* Lifecycle observers (route change, interruption) live in a `Mutex`-guarded `nonisolated static` store keyed
  by `ObjectIdentifier`, so the `nonisolated deinit` can clean up without entering the MainActor.
* Host surface (`LiveSonificationHost`): `settleStartup()`, `suspendForLifecycle()`, `resumeAfterLifecycle()`,
  `cancelPendingLifecycleWork()`, `rebuildAfterMediaReset()`, the audio-signal summary/ticker members and
  `initializationError`.
* The r16 player path (`AVAudioPlayerNode` → `AVAudioUnitTimePitch` → mixer, `loadAudioFile`, `play`,
  `stop`, `restart`, `setAdaptivePlayback`) is DELETED (AUDIOPATH, protocol r36, 2026-11-30; R-037, R-087,
  R-089, R-095). No study session reached it since r17. The loudness gain (`AudioEngine.loudnessGain`,
  `AudioEngine+Loudness.swift`) stays and is applied by the voice.

This file is annotated `STABLE & FRAGILE` in `CLAUDE.md`. Any change must be minimal and surgical (catch
blocks, init/deinit structure are particularly load-bearing).

### 7.1a Live sonification voice (protocol r17)

From r17 the sound a child hears while tracing is NOT the r16 `AVAudioUnitTimePitch` player (deleted at r36). The app's
`AudioControlling` is `LiveSonificationAudio` (`Core/Sonification/`), built by `SoundEnvelope.makeAudioEngine()`;
`AudioEngine` stays the host: it owns the audio session, the route and interruption observers it already had,
the measurement tap and the lifecycle engine pause. Its only r17 change is graph wiring:
`attachLiveSonificationNode(_:format:)` attaches the voice's `AVAudioSourceNode` to its main mixer.

* The source node renders `LiveSonificationKernel`, which plays pre-built TDPSOLA renderers, two per file (the
  second is the voice a restart crosses over to). Commands from the main actor are lock-free atomics read at the
  next I/O buffer; the render path allocates nothing (tested).
* Renderers run at 44.1 kHz mono (the assets' rate); the main mixer converts to the hardware rate. Pan is the
  node's `pan`; the loudness gain (`AudioEngine.loudnessGain`) is applied in the kernel.
* Every gate-open restarts the file at its attack. From silence the voice starts at once; while something still
  sounds (a stop fade, a held sound) the new voice crosses over from the old one with an equal-power curve over
  `LiveSonificationKernel.crossfadeSeconds` (20 ms) instead of cutting it (lane LOOPX: the old 3 ms duck +
  restart cut every stroke begun inside the 0.4 s fade). Switching to another file while one sounds fades it
  with a quarter-cosine over `duckSeconds` (20 ms; was 3 ms linear). `stop()` fades over
  `SoundEnvelope.fadeOutSeconds` (0.4 s), as r16. The mixer slews a `pan` change itself (~25 ms for a full swing,
  measured on the iPad), so the pan needs no smoothing of its own.
* Preferred I/O buffer: 5 ms (`SoundEnvelope.preferredIOBufferSeconds`).
* One engine, TDPSOLA (ruled 2026-11-03 after an in-app A/B; the second engine, its switch and its tests are
  removed). Every phase row stamps it in the export column `soundEngine`. On the PHONEMES that A/B (and the
  35-trial blind bench before it) could compare only TIME-stretch (rate): under r17 the phoneme's pitch was held
  at 0 cents (L1); pitch shifting was in the material on the spatial carrier only. David reports (2026-11-23)
  that he A/B-tested time-shift, never pitch-shift. The phoneme arm's pitch shift that r26 made the default
  (§7.2) was chosen by listening to TDPSOLA renders (DECISIONS r26), not validated by an engine A/B; David
  reports the pitched phoneme sounds bad, the spatial arm's pitch fine (noted only, no behaviour change).
* From protocol r31 the PHONEMES render with TDPSOLA2 (`TDPSOLA2Options.production`; DECISIONS "Phoneme pitch shift:
  TDPSOLA2") and the spatial carrier with the same class at every option off (`.r27`, the r28 output bit for bit); the
  `soundEngine` column reads `TDPSOLA2` on phoneme-arm rows and `TDPSOLA` on the others. From r33 `.production` adds
  items 11 (marks on the waveform extremum), 15 (repeated-period donor) and 17 (upshift power normalisation, coherence
  0.25, ramped in over +400 .. +500 c) to the r31/r32 set (`.r32`); DECISIONS "Phoneme renderer R33 (C3d-C5-M17)".
  The column is unchanged at r33: a row tells r32 from r33 by `protocolRevision`.

### 7.2 Audio triggering

* On letter load: `audio.loadAudioFile(named: firstAudio,
  autoplay: false)` queues the recorded letter pronunciation.
* On phase advance into observe: after the spoken cue, in the two sound
  arms the arm's sound plays for the whole pass and tracks the animated
  dot through the same mapping as the pen (r5; §3.1). The silent arm stays
  idle.
* On `beginTouch`: `audio.loadAudioFile(named: ..., autoplay: false)`
  re-loads since `stop()` drops the loaded file (`LiveSonificationAudio.finishStop`).
* On `updateTouch`: every frame computes
  `audio.setAdaptivePlayback(speed:, horizontalBias:)` where
  `speed = mapVelocityToSpeed(smoothedVelocity)` (map M3 from r17: 0.8 at
  ≤ 50 pt/s, 1.0 at 150 pt/s, 1.25 at ≥ 400 pt/s, linear between; r5–r16
  mapped 0.5–2.0; F's phoneme plays unstretched, rate 1, at every speed)
  and `hBias = canvasNormalized.x * 2 - 1` for stereo panning
  (`ArmCoupling.parameters`).
* Pitch from the pen's height (`ArmCoupling` → `PitchCoupling` →
  `audio.setSpatialPitch(cents:)`): top of the canvas = +span/2, bottom =
  −span/2, relative to the sound's own pitch. Study defaults
  (`StudyComparisonSettings.pitchScopeDefault` / `pitchRangeCentsDefault`)
  from protocol r26: scope `.both` (BOTH sound arms, so the phoneme IS
  pitch-shifted, through TD-PSOLA) and span 1200 cents (±600; the spatial
  carrier spans 311-622 Hz). r17-r25: `.spatialOnly` and 2400 cents (±1200,
  220-880 Hz), the phoneme unshifted. F's unvoiced noise grains are
  resampled by the pitch ratio from r26. The phoneme arm's pre-task
  demonstration resets the pitch to 0 (r26). Both are researcher switches
  ("Höhe steuert Tonhöhe", "Tonumfang der Höhe"), stamped in
  `comparisonConfiguration` when not at their defaults.
* On `endTouch`: the sound is held for the lift hold (r5: 0.8 s; from r17
  adaptive per child, 0.5-2.5 s, see `liftHoldSeconds`) so a re-touch
  inside it continues the sound; otherwise it fades out over 0.4 s.
* When the letter's last stroke reaches its end in free-writing, there is
  no hold: the sound fades over `SoundEnvelope.letterEndFadeSeconds`
  (raised cosine; 100 ms from r40, 50 ms before) and stays off until the
  next touch.

### 7.3 Proximity-based playback (guided phase)```swift
let shouldPlayForStroke = strokeTracker.isNearStroke
let shouldBeActive = shouldPlayForStroke
                     && smoothedVelocity >= playbackActivationVelocityThreshold
playback.request(shouldBeActive ? .active : .idle, immediate: shouldBeActive)
```

`isNearStroke` is true when the touch is within `checkpointRadius * 3` of the next checkpoint. There is no `feedbackIntensity` gate on
the sound (the letter sound is the glyph's phonemic anchor, not guidance
feedback; an earlier `> 0.3` gate was removed and this section lagged
until 2026-09-06). Movement-contingency (ruling AE-2b, 2026-09-06): an
active request is immediate; an idle request is debounced by
`idleDebounceSeconds` (the stall time below) and a repeated idle request keeps the
running timer rather than restarting it; and every active sample arms
a stall timeout of the same length, so a pen that STOPS — which sends
no further samples — falls silent after the stall time and resumes at
the next movement. (The 0.12 s of 2026-09-06 became 0.3 s in r5; from
r17 the stall scales with the child's tempo, 0.3-0.6 s,
`StrokeTempo.stallSeconds`, exported as `stallSeconds`.) It resumes at the pitch and pan of wherever it now is. Both sound arms
follow this identically; the silent arm never reaches it.

**The velocity floor's default is 0 pt/s (2026-10-04).** It was 22 pt/s,
and because the radius gate is saturated along the stroke it was the term
that BIND — a 5-6 year-old tracing deliberately in the guided phase heard
nothing at all, which is the phase the trace coupling exists for. The
proctor's ruling ("guided should be audible too") removed the default, not
the term: `soundGateVelocityFloor` stays in the parent area (22/44/66 pt/s)
as the re-introduction knob for a comparison run. Movement-contingency is
unaffected, because the stall timeout above — not the floor — is what makes
a stopped pen go quiet.

### 7.4 Phase-dependent audio gating

There is no `feedbackIntensity` audio gate (removed 2026-09-06, ruling
AE-2b — §4.2, §7.3). Per phase:
* `.observe`: no live touch, so no proximity coupling to gate; in the
  sound arms the arm's sound tracks the animated dot (§3.1, §7.2).
* `.direct`: letter-name audio on first correct dot tap (cut 2026-09-18;
  no session runs it).
* `.guided`: real-time proximity audio, §7.3's `isNearStroke` +
  velocity gate.
* `.freeWrite`: the coupling runs in the session's own free-writing.
  The sound-off gate that once silenced it in a STUDY session was LIFTED
  2026-10-02 on the proctor's instruction, and the guided floor followed
  on 2026-10-04 — so a practice letter is not traced in silence in either
  production phase. From protocol r12 (David, 2026-10-21, "probes
  silent") a COLD PROBE — pretest, post-test, delayed, all landing in
  `.freeWrite` — is sound-off in every arm: `updateAdaptivePlayback`
  returns idle before the coupling when `vm.currentProbe != nil`, so every
  arm is tested under the same sound-off condition. From r27 the
  proctor's probe buttons (pretest, post-test, delayed) are gone from the
  study build and the probe a session reaches is the final test
  (`StudyProbe.finalTest`, §3.5), sound-off in every arm by the same
  predicate. Under r12-r26, r12 ("Cold probe for all", David
  2026-10-21) had also opened the POST-TEST to all five study letters
  (`StudyProbe.posttest.permits`): trained letters got a cold, sound-off
  post-test like the untrained ones, and a trained
  letter's final training free-writing is practice, not its post-test.
  From r12 the export no longer derives a `probe = "posttest"` tag for
  that final training free-writing; rows recorded under r1-r11 keep it
  (`ParentDashboardExporter.derivedTrainedPostTestIndices`, gated on the
  row's `protocolRevision` <= 11 or absent).

---

## 8. Haptic system

### 8.1 Triggers

`HapticEngine.fire(_ event: HapticEvent)` is called from
`TouchDispatcher` (the touch path) and from `TracingViewModel`
(a few completion sites). Three events:

| Event | Trigger |
|-------|---------|
| `.strokeBegan` | First touch frame after `beginTouch`. |
| `.strokeCompleted` | A stroke's last checkpoint was just hit. |
| `.letterCompleted` | All strokes done. |

`.offPath` (a wrong retrieval-prompt answer; until COVGAP12 also the direct
phase's wrong-dot tap) was deleted with the retrieval chain (COVGAP14,
2026-12-14; last present at `85988e6e`). `.checkpointHit`, the direct phase's correct-dot tap, had no call site
after COVGAP12 and was deleted (COVGAP13, 2026-12-14; last present at
`cabe0937`).

### 8.2 Phase-dependent intensity scaling

The touch-path haptic calls in `TouchDispatcher` are gated on
`feedbackIntensity > 0`. Result:
* `.observe` / `.direct`: full haptics (1.0) (`direct` no longer runs).
* `.guided`: full haptics (0.6 > 0; gate uses `> 0` not `> 0.6`, so
  haptics fire as long as feedback isn't fully off).
* `.freeWrite`: zero haptics (0.0).

### 8.3 CoreHaptics patterns

`Core/HapticEngine.swift` — `CoreHapticsEngine.hapticPattern(for:)`:

| Event | Pattern (intensity / sharpness / time) |
|-------|----------------------------------------|
| `.strokeBegan` | one transient: 0.4 / 0.3 / 0 s |
| `.strokeCompleted` | two transients: 0.8/0.5/0 s + 0.5/0.3/+0.1 s |
| `.letterCompleted` | three transients: 1.0/0.8/0 s + 0.8/0.5/+0.12 s + 0.6/0.3/+0.24 s (decay tail) |

Falls back to `UIKitHapticEngine` (`UIImpactFeedbackGenerator` style
mappings) when CoreHaptics isn't available, and `NullHapticEngine` for
tests.

---

## 9. User interface

### 9.1 Navigation

```
MainAppView (root; no onboarding branch in a study build)
  ├── WorldSwitcherRail (64 pt left rail; @AppStorage active world)
  │     ├── World 1: Schule                    (book.fill icon; the only AppWorld case)
  │     └── Gear (2 s long-press → Parent area)
  └── World content
        └── SchuleWorldView (guided 3-phase tracing; in a study session
                             also the r40 letter-knowledge task, §3.0,
                             and the r27 pause + final test, §3.5)
  (Werkstatt, Fortschritte and the parent Übersicht were deleted with the
   casual code, R-120, 2026-11-30; last at 28748c51.)

Parent gate (fullScreenCover, 2 s long-press on gear):
ParentAreaView (NavigationSplitView; ParentAreaView.swift:16)
  ├── Forschungs-Daten    → ResearchDashboardView
  ├── Einstellungen       → SettingsView
  └── Datenexport         → ExportCenterView (CSV / TSV / JSON share)
```

Study build: a double-tap on the rail is the proctor's "Nächstes Kind"
(`NextParticipantControl`), without entering the parent area.

### 9.2 TracingCanvasView

* `Canvas` block draws (per cell):
  - Whole-word image (word mode only) at full canvas size — so cursive
    ligatures connect across cells.
  - Per-cell letter glyph via `PrimaeLetterRenderer.render`.
  - Ghost lines from each stroke's checkpoints (gated on
    `showGhostForPhase || (showGhost && learningPhase != .freeWrite)`).
  - Numbered start dots (gated on `phaseController.showCheckpoints`).
  - Animation guide dot during observe.
  - Active-stroke ink path (green, line width 8).
  - Direction arrow during direct phase (1.2 s window).
* Two UIKit overlays:
  - `PencilAwareCanvasOverlay` — captures pencil touches with pressure
    + azimuth.
  - `TouchOverlay` — captures finger touches and a two-finger
    vertical swipe gesture (cycles audio variants).

### 9.3 Overlay queue (deleted)

`Core/OverlayQueueManager.swift` and its `CanvasOverlay` cases
(`.celebration(stars:)`, `.rewardCelebration(RewardEvent)`) were deleted in
COVGAP17 (last present at `b9e2399d`). Nothing in the app had enqueued
since INTEG-COVGAP14-16 deleted the `!studyMode` enqueue sites; earlier
cases went in COVGAP14-16. A study session shows no per-letter overlay
(audit C1/C2).

### 9.4 Settings

`Features/Dashboard/SettingsView.swift`. In the study build (every
build since 2026-09-14) only **Forschung** (enrolment), **Vergleichsmodus
(Studienleitung)** (the researcher comparison switches, e.g. "Höhe
steuert Tonhöhe" / "Tonumfang der Höhe") and, from r27,
**Abschlusstest** (pause 30-60 s, default 45; glimpse 1-3 s, default 3)
are present. The casual sections listed below were `#if !STUDY_BUILD` and
were deleted with the casual code (R-120, 2026-11-30; last at `28748c51`); the
list is that last version.
* **Schriftart**: Druckschrift / Schreibschrift (only the two
  bundled cases shown).
* **Buchstabenreihenfolge**: motorSimilarity / wordBuilding /
  alphabetical.
* **Freies Schreiben**: toggle for the freeform writing mode (default
  on).
* **Anzeige**: "Geisterbuchstabe anzeigen" — half-transparent letter
  while tracing. Was previously toggleable only via the undocumented
  debug long-press; now parent-accessible.
* **Forschung**:
  - "Schreiben auf Papier" — paper transfer toggle (default off).
  - "Studienteilnahme (A/B-Arm)" — opt-in cohort assignment toggle
    (default off).
* **Hilfe**: "Einführung wiederholen" — resets onboarding state.

### 9.5 Parent dashboard

> **Deleted** with the casual code (R-120, 2026-11-30); last present at `28748c51`. What follows describes that last version, not the current app.

`Features/Dashboard/ParentDashboardView.swift`:
* Übersicht: letters practised, current streak, longest streak,
  practice time (7 days), Schreibqualität (composite %).
* Schreibqualität – Details: per-dimension breakdown (Form, Tempo,
  Druck, Rhythmus) as labelled `ProgressView` bars. Only renders when
  ≥ 1 completed freeWrite session has produced dimension data.
  Surfaces the four Schreibmotorik dimensions individually instead of
  only the composite — closes HIDDEN_FEATURES_AUDIT C.1.
* Phasen: per-phase completion rates.
* Übungsverlauf: 30-day practice trend chart.
* Stärkste Buchstaben: top-5 by accuracy.
* Noch zu üben: letters below 0.70 accuracy.
* Schreiben auf Papier: per-letter paperTransferScore values.
* Erkennungsgenauigkeit: per-letter rolling recognition averages.
* DEBUG-only Forschungsmetriken section.

### 9.6 Research dashboard

`Features/Parent/ResearchDashboardView.swift`. Its sections include:
* **Buchstabenkenntnis** (r40) — the letter-knowledge task's state for the
  live child, the proctor's script, and "Aufgabe überspringen" (§3.0).
* **Participant header** — UUID + last-session condition.
* **Schreibmotorik** — four metric tiles (Form / Tempo / Druck /
  Rhythmus) with weight annotations + last-session breakdown.
* **KI-Erkennung** — per-letter latest prediction vs expected, with
  green/orange row tinting for correct/incorrect.
* **Studienarm** — count of phase sessions per `ThesisCondition` arm.
* **Spaced-Repetition-Effizienz** — Pearson r between scheduler
  priority and subsequent accuracy improvement.
* **Phasen-Sessions (letzte 20)** — raw table of recent phase records.
* **Buchstaben-Aggregate** — per-letter stats with trend slope.

### 9.7 Onboarding

> **Deleted** with the casual code (R-120, 2026-11-30); last present at `28748c51`. What follows describes that last version, not the current app. The onboarding state left in `TracingViewModel` and `OnboardingCoordinator.swift` was deleted as dead code too (audit P-14, 2026-12-06).

`Features/Onboarding/OnboardingView.swift` (569 lines). Seven steps:
welcome → traceDemo (observe phase animation of letter A) → directDemo
(direct phase pulse + tap + arrow simulation) → guidedDemo (finger
emoji follows ink trail) → freeWriteDemo (green A) → rewardIntro (4
phase icons + star explanation) → complete.

Each step has a German-only Welcome / Anschauen / Richtung lernen /
Nachspuren / Selbst schreiben / Sterne sammeln title and one or two
sentences of body text. CTAs ("Los geht's!", "Weiter", "Fertig!")
have explicit `.accessibilityLabel`. Adults can long-press the bottom
"Für Eltern: gedrückt halten zum Überspringen" hint to skip.

---

## 10. Testing infrastructure

### 10.1 Test architecture

* **Swift Testing** (`@Test`, `@Suite`, `#expect`) for new tests; a
  small core of XCTest files retained from before the framework
  switch (per `LESSONS.md` instruction not to migrate existing XCTest).
* Tests live in `PrimaeNativeTests/`. The package targets
  `.swiftLanguageMode(.v5)` for the test target only — the main
  target uses Swift 6 with `.defaultIsolation(MainActor.self)`. The
  v5 carve-out exists because `XCTestCase`'s inherited nonisolated
  initialiser conflicts with implicit MainActor isolation under Swift
  6 strict checking.

### 10.2 Stubs (`TestFixtures.swift`)

* `StubAudio` — `AudioControlling` no-op.
* `StubHaptics` — `HapticEngineProviding` no-op.
* `StubProgressStore` — `ProgressStoring` returns empty data, ignores
  writes.
* `StubDashboardStore`, `StubOnboardingStore`,
  `StubNotificationCenter`, `NullLetterCache`,
  `StubResourceProvider` (with a synthetic A letter that has 50
  checkpoints along y = 0.5).
* `NullSpeechSynthesizer` records every spoken phrase.
* `StubLetterRecognizer.alwaysReturn(predicted:confidence:)` for
  deterministic recognition.
* `MockAudio` (in `TracingViewModelTests.swift`) records every method
  call so tests can assert exact playback / lifecycle behaviour.

### 10.3 What's tested

(As of protocol r21 (2026-11-08) the full device suite measured
1694 tests in 214 suites in Release-Study
(`wt-primae-audit-notes/r21/logs/full-rel.log`). CI is the source of truth for the CI count; the earlier
2026-11-01 count (1388 tests in 153 suites at `a3260ca4`) and the
"46 test files, 647 `@Test`" figure are both stale.)

* All four Schreibmotorik dimensions (`WritingAssessmentTests`).
* Letter scheduler weights, recency saturation, novelty tie-breaking
  (`LetterSchedulerTests`).
* `LetterOrderingStrategy` exact orderings (V3 spec compliance).
* Difficulty adaptation hysteresis (`DifficultyAdaptationTests`).
* Progress / dashboard store JSON round-trip + corrupted-file
  recovery.
* CSV exporter columns including the new recognition-correct +
  Schreibmotorik dimensions.
* Stroke tracker proximity, soundEnabled gating.
* Confidence calibrator confusable-pair penalty + history boost.
* End-to-end tracing session (`EndToEndTracingSessionTests`).
* TracingViewModel lifecycle (background / foreground churn,
  showGhost regression, retain cycles).
* Accessibility VoiceOver labels.
* Velocity → audio speed mapping monotonicity.
* `bucketStrokesByTargetLetter` word segmentation including overflow
  clamping and empty buckets.
* `RecognitionResult` Codable round-trip (RecognitionSample).
* `ChildSpeechLibrary` German prompt content + `NullSpeechSynthesizer`
  recording.

### 10.4 CI pipeline

`.github/workflows/ios-build.yml`:
* Runs on the hosted **`xcode-27`** runner image (the label is the toolchain pin, `bin/toolchain.pin`; it ran `macos-26` / Xcode 26.4 until the 2026-10-01 pin).
* `xcodebuild test -only-testing:PrimaeNativeTests` against the iPad simulator matrix (iPad Pro 13-inch (M5), iPad (A16)); `PrimaeUITests` is built but not run in CI.
* Uploads `/tmp/TestResults.xcresult` and `/tmp/xcode-test.log` as
  artifacts.
* Greps the test log for `error:` / `#expect.*failed` /
  `XCTAssert.*failed` / `Test.*FAILED` and surfaces the matches.

`ipad-device-test.yml` (self-hosted MacBook, physical-device
validation) was removed on 2026-07-13 (`c6731761`); physical-device runs
are a local act (`docs/STUDY_DEVICE_DRYRUN.md`, CLAUDE.md).

### 10.5 Tests added in rounds 3 and 4 (audit response)

The round-3 audit identified seven test gaps; all closed:
* `LearningPhaseController.advance()` for the `.control` arm
  (`controlCompletesAfterOne`).
* `LetterScheduler.automatizationBonus` speed-trend ordering pinned
  through `recommendNext` (`automatisationBonusOrdersByTrend`).
* `OverlayQueueManager.enqueueBeforeCelebration` C-4 branch when
  celebration is the active overlay; W-25 branch when paperTransfer
  is the active overlay (that test went with the case, COVGAP15; the
  method and its other tests went in INTEG-COVGAP14-16, the manager in
  COVGAP17).
* `JSONProgressStore.recordVariantUsed` and
  `recordPaperTransferScore` round-trip after reload (the latter went
  with the field, COVGAP16).
* `FreeWriteScorer.formAccuracyShape` — identical, scribble,
  reversed-trace order invariance, empty inputs.
* `fastTouch_triggersPlay` deflaked: awaits
  `vm.awaitPlaybackDebounce()` (a `#if DEBUG` helper that yields on
  `playback.pendingTransition`) instead of sleeping 150 ms.
* `avAudioSessionInterruption_shouldResumeFalse_doesNotPlay`
  tightened from `playCount <= +1` to `== playsBefore`.

Round-4 added contract tests for the recent fixes:
* `progressForwarders_passThroughAndReadOnly` — W-5 forwarders never
  insert into the underlying store on a get.
* `multiCellActiveFrame_isNilForSingleLetter` — pin the W-24
  contract. (Deleted with `multiCellActiveFrame`, COVGAP12, 2026-12-14:
  no app caller after COVGAP11 removed the direct-phase dot overlay.)
* `assess_multiCell_emptyReferencesReturnsZero` and
  `assess_multiCell_filtersPointsByCellFrame` — W-26 multi-cell
  scorer.
* `d1_activeTimeAccumulator_pausesOnBackground` — the duration
  clock pauses on background and restarts on foreground (D-1).

### 10.6 Test coverage gaps (honest)

* **CoreMLLetterRecognizer**: no dedicated unit test for the
  model-loading + Vision-request path. The recognizer is exercised
  end-to-end via integration tests but the renderToImage / loadModel
  internals are unverified.
* **AudioEngine**: only sanity-skipped tests on simulator (lacks AVAudioSession route in CI).
* **PaperTransferView 3 s + 10 s timing** (view deleted, R-120; historical): the visual phase rotation
  uses real `Task.sleep` so it isn't deterministically tested. The
  state-mapping (.showLetter / .writePaper / .assess) is verified by
  inspection rather than assertion.
* **Variant strokes loading**: `LetterRepositoryTests` cover the bundle
  scan; the `toggleVariant()` method on the VM is unit-tested only via
  the no-variant case.
* **freeform recognition debounce**: the 1.2-second debounce is a
  real-time wait; unit tests exercise the controller's state but not
  the timing.

---

## 11. Thesis claims this code supports

| # | Claim | Status | Evidence / gap |
|---|-------|--------|----------------|
| 1 | Three-step gradual release pedagogy for digital handwriting (observe → guided → freeWrite) | **SUPPORTED** | `LearningPhase` keeps 4 cases for Codable; `activePhases` runs three since the 2026-09-18 `direct` cut (D5). `LearningPhaseController` enforces sequential advancement, each phase has distinct UI + scoring + scaffolding (see §3, §4.1). |
| 2 | Algorithmic spaced repetition applied to letter learning | **SUPPORTED** | `LetterScheduler` uses Ebbinghaus-style decay + accuracy + novelty weighting (see §4.10). `automatizationBonus` further deprioritises letters being automatised. |
| 3 | Fréchet distance as handwriting similarity metric | **SUPPORTED** | `FreeWriteScorer.discreteFrechetDistance` is the literal Eiter-Mannila implementation (see §4.12), applied per matched stroke pair inside the primary outcome `spatialDeviation` (2026-09-04); the whole-letter Fréchet column is retired. |
| 4 | Four-dimension Schreibmotorik motor assessment on tablet | **SUPPORTED** | `WritingAssessment` struct holds all four dimensions with the documented 0.40/0.25/0.15/0.20 weights summing to 1.0. Each dimension has its own algorithm with a unit test. Dimensions persist on `PhaseSessionRecord` and export as separate CSV columns. |
| 5 | On-device letter recognition via CoreML CNN | **SUPPORTED** | `CoreMLLetterRecognizer` loads `GermanLetterRecognizer.mlpackage` and runs Vision inference on a `Task.detached`. The model is bundled from `MLResources/` under a `.process` rule, which ships the compiled `.mlmodelc`; the raw `.mlpackage` (`Manifest.json` + `Data/`) is the authored source and the runtime-compile fallback. Inference never leaves the device. |
| 6 | Built-in A/B testing comparing adaptive vs. non-adaptive instruction | **SUPPORTED** | `ThesisCondition` provides three arms; `MovingAverageAdaptationPolicy` (adaptive) vs `FixedAdaptationPolicy` (control) selected by `TracingDependencies.live`; `ParticipantStore` persists stable UUID-derived assignment with explicit opt-in (see §4.14). Every dashboard write tags the condition so post-hoc analysis can split arms cleanly. |
| 7 | Fading feedback implements the guidance hypothesis | **SUPPORTED** | `feedbackIntensity` is a phase-pinned fade (observe 1.0 → guided 0.6 → freeWrite 0.0) gating haptics (> 0) in `TouchDispatcher`; real-time audio is not gated by it (removed 2026-09-06, AE-2b) (see §4.2). |
| 8 | Privacy-preserving on-device inference | **SUPPORTED** | The `CoreMLLetterRecognizer` runs entirely locally; the app contains no network sync code so nothing is transmitted; the participant UUID is randomly generated, not derived from device identifiers; export is share-sheet driven (manual). The data flow is verifiable from `TracingDependencies.live` (see §6.5). |

**Partially supported claims worth flagging in the thesis:**

* "Five-script support" — the SchriftArt enum has five cases but only
  Druckschrift (Primae) and Schreibschrift (Playwrite AT) are bundled.
  Grundschrift, Vereinfachte Ausgangsschrift, and Schulausgangsschrift
  are scaffolded for future work but won't render without a font drop.
* "Full alphabet coverage" — 26 uppercase + 26 lowercase + Ä Ö Ü ß
  all have a real baked `strokes.json` (the bake pipeline in §13 has
  shipped line-kind geometry for E F H I L T X Z + l v w x z plus
  multi-stroke A, with M N V W b as the original primitive-test seeds;
  remaining letters use the BFS-derived fallback path). **Audio**
  ships for 7 letters only (A F I K L M O); the other 52 letters
  render fine but fall back to TTS for any prompt that would normally
  use a recording.

---

## 12. Bibliography

In APA 7 format, sorted alphabetically.

Alamargot, D., & Morin, M.-F. (2015). Does handwriting on a tablet
screen affect students' graphomotor execution? A comparison between
Grades Two and Nine. *Human Movement Science*, 44, 32–41.
https://doi.org/10.1016/j.humov.2015.08.011

Alt, H., & Godau, M. (1995). Computing the Fréchet distance between
two polygonal curves. *International Journal of Computational
Geometry & Applications*, 5(1n02), 75–91.
https://doi.org/10.1142/S0218195995000064

Berninger, V. W., Abbott, R. D., Jones, J., Wolf, B. J., Gould, L.,
Anderson-Youngstrom, M., Shimada, S., & Apel, K. (2006). Early
development of language by hand: Composing, reading, listening, and
speaking connections; three letter-writing modes; and fast mapping in
spelling. *Developmental Neuropsychology*, 29(1), 61–92.
https://doi.org/10.1207/s15326942dn2901_5

Cepeda, N. J., Pashler, H., Vul, E., Wixted, J. T., & Rohrer, D.
(2006). Distributed practice in verbal recall tasks: A review and
quantitative synthesis. *Psychological Bulletin*, 132(3), 354–380.
https://doi.org/10.1037/0033-2909.132.3.354

Cohen, G., Afshar, S., Tapson, J., & van Schaik, A. (2017). EMNIST: An
extension of MNIST to handwritten letters. In *Proceedings of the
International Joint Conference on Neural Networks (IJCNN)* (pp.
2921–2926). IEEE. https://doi.org/10.1109/IJCNN.2017.7966217

Danna, J., & Velay, J.-L. (2015). Basic and supplementary sensory
feedback in handwriting. *Frontiers in Psychology*, 6, 169.
https://doi.org/10.3389/fpsyg.2015.00169

Ebbinghaus, H. (1885). *Über das Gedächtnis: Untersuchungen zur
experimentellen Psychologie*. Duncker & Humblot.

Eiter, T., & Mannila, H. (1994). *Computing discrete Fréchet
distance* (Tech. Rep. No. CD-TR 94/64). Christian Doppler Laboratory
for Expert Systems, Technische Universität Wien.

Fisher, D., & Frey, N. (2013). *Better learning through structured
teaching: A framework for the gradual release of responsibility* (2nd
ed.). ASCD.

Fréchet, M. (1906). Sur quelques points du calcul fonctionnel.
*Rendiconti del Circolo Matematico di Palermo*, 22(1), 1–72.
https://doi.org/10.1007/BF03018603

Grundschulverband. (2024). *Grundschrift — Förderkartei zur
Schreibmotorik*. Frankfurt am Main: Grundschulverband.

Kultusministerkonferenz. (2024). *Vereinbarung zur Arbeit in der
Grundschule* (revised). Berlin: Kultusministerkonferenz.

Marquardt, C., & Söhl, K. (2016). *Schreibmotorik: Schreiben lernen
leicht gemacht — Eine Praxishilfe der STEP-Schreibmotorik-Initiative*.
Cornelsen.

Pearson, P. D., & Gallagher, M. C. (1983). The instruction of reading
comprehension. *Contemporary Educational Psychology*, 8(3), 317–344.
https://doi.org/10.1016/0361-476X(83)90019-X

Schmidt, R. A., & Lee, T. D. (2005). *Motor control and learning: A
behavioral emphasis* (4th ed.). Human Kinetics.

Thibon, L. S., Gerber, S., & Kandel, S. (2018). The elaboration of
motor programs for the automation of letter production. *Acta
Psychologica*, 182, 200–211.
https://doi.org/10.1016/j.actpsy.2017.12.001

Vygotsky, L. S. (1978). *Mind in society: The development of higher
psychological processes* (M. Cole, V. John-Steiner, S. Scribner, & E.
Souberman, Eds.). Harvard University Press.

---

## 13. Stroke generation pipeline

The `strokes.json` files the app loads from `Resources/Letters/<X>/`
are baked offline by `scripts/generate_strokes_auto.py` from the
**rendered glyph** of `Primae-Regular.otf` (or another bundled font
for variant scripts). The pipeline is what every shipped letter goes
through. This section documents the architecture as of `main`; the
historical four-agent audit that motivated the current arm/joint
primitive split lives in `docs/STROKE_AUDIT.md`.

### 13.1 Pipeline at a glance

For each letter `X`:

1. **Rasterise.** `rasterize(letter, font_path)` draws the glyph at
   `RASTER_SIZE` (1024×1024) and returns a binary mask of the ink.
2. **Distance transform.** `scipy.ndimage.distance_transform_edt`
   produces a per-pixel `dt` (distance to nearest non-ink pixel) used
   for medial-axis snapping, end-distance-from-outline targeting, and
   gate analyses.
3. **Skeletonise.** `skimage.morphology.skeletonize` produces a
   deterministic 1-pixel-wide centerline. The Swift loader prefers
   this baked skeleton over any runtime-derived version (commit
   `77f1c22`); the bake-only path means the Swift side never re-derives
   the centerline at app launch.
4. **Author spec.** `LETTERS[letter]` (in `generate_strokes_auto.py`)
   declares each stroke as either `{"kind": "line", "anchors": [...]}`
   (chord-based composition through arm/joint primitives) or
   `{"path": [...]}` (Dijkstra-on-DT centerline routing through the
   ink — used for curved strokes like `b`'s bowl).
5. **Resolve anchors.** Each named anchor (`TL`, `BC`, `MR`, `T`,
   `UPPER_TOUCH`, etc.) resolves to a pixel via `resolve_anchor`. Names
   are font-independent — adding a new font requires zero per-letter
   tweaking. The bake aborts loudly if any anchor fails to resolve.
6. **Synthesise centerline.** For `line` strokes, run the arm and joint
   primitives (§13.3, §13.4) to produce a continuous polyline through
   the resolved anchors. For `path` strokes, route Dijkstra-on-DT
   between consecutive anchors.
7. **Resample.** `resample_uniform` resamples each stroke's polyline
   to a fixed checkpoint count.
8. **Gates.** Three numeric gates filter regressions: overshoot
   (samples leaving the mask), reversal (cosine-flip between adjacent
   tangents), and max-turn. Skip-index sets bypass gates at known
   discontinuities (apex windows for sharp/fillet joints — see §13.6).
9. **Write JSON.** Per-letter `strokes.json` lands in
   `PrimaeNative/Resources/Letters/<X>/`. The Swift loader reads it
   directly; nothing is re-derived at runtime.

### 13.2 Stroke spec architecture (`LETTERS` dict)

The `LETTERS` dict at the top of `generate_strokes_auto.py` is the
**authoritative spec table**. It replaces the old `LETTER_OVERRIDES`
name from the May audit — the dict now carries full per-stroke
construction specs, not just override coordinates. Each entry is a
list of `StrokeSpec` dicts in the order the child traces them.

Two stroke kinds coexist:

* **`{"kind": "line", "anchors": [a0, a1, …, an]}`** — chord-based
  composition. The polyline visits each anchor in order; for each
  consecutive pair `(a_k, a_k+1)` an **arm primitive** (§13.3)
  synthesises an arm polyline, and for each interior anchor `a_k`
  (`0 < k < n`) a **joint primitive** (§13.4) decides how the two
  adjacent arms meet.
* **`{"path": [a0, a1, …, an]}`** — Dijkstra-on-distance-transform
  centerline routing. Used for curved strokes where straight chords
  would cut whitespace; tip anchors get DT-gradient extension before
  routing (`extend_tip_inward`). The current curve-kind set is just
  `b`; the workstream for `l, t, f, j, r, i` is open and tracked in
  `docs/ROADMAP.md`.

`line` strokes accept optional parallel arrays `"arms"` (length
`n_anchors - 1`) and `"joints"` (length `n_anchors - 2`). Each entry
is either:

* `None` — use the default strategy (`smoothed_medial_axis` arm /
  `cubic_bezier_clamped` joint with `max_handle=70`).
* `"strategy_name"` — named strategy with default parameters.
* `{"strategy": "name", **params}` — named strategy with per-slot
  parameter overrides.

The default pair is what M / N / V / W (initial primitive-test seeds)
ship; the line-kind workstream's subsequent letters override per-slot.

### 13.3 Arm primitives (`ARM_STRATEGIES`)

Five strategies are registered. Each takes the rough anchor pixels at
both ends, the arm index `k`, and the total `n_arms`, plus the mask /
dt / skeleton fields. Each returns a list of `(x, y)` polyline points.

| Strategy | What it does | When to use |
|---|---|---|
| `chord` | Straight chord between the two rough anchors. 2-point polyline. | Tracer-test placeholder; not used by any shipped letter. |
| `bfs_raw` | BFS skeleton path, no smoothing. | Tracer-test placeholder. |
| `lsq_line` | Total-least-squares (SVD) line through trimmed BFS pixels; projects both endpoints onto the fit. | Replaced by `straight_line`; retained for byte-identity reference. |
| `smoothed_medial_axis` | BFS path with joint-adjacent trimming + moving-average smoothing. **Default.** | What M / N / V / W shipped at commit `6cf5740`; default for any letter that doesn't override. |
| `straight_line` | LSQ fit through skeleton pixels, project both endpoints, trim joint-adjacent ends, rasterise. | The line-kind workstream's primary arm. Supports asymmetric LSQ trimming (`fit_trim_start_pct` / `fit_trim_end_pct`), end-point overrides (`start_pixel` / `end_pixel` — used by shared-apex and T-junction pre-passes), and `end_distance_from_outline` (walk the fitted line until the dt target is hit — used for E / F / L bar equidistance). |

The `straight_line` arm's `end_distance_from_outline` option is what
makes E / F / L's three (or two) horizontal bars terminate at the same
distance from the right outline, despite the LSQ projection of TR / MR
/ BR each landing on a slightly different x. Without it, the bars
would visibly stagger.

### 13.4 Joint primitives (`JOINT_STRATEGIES`)

Seven strategies are registered. Each takes the two arms' polylines,
plus the mask / dt / anchor fields, and returns a joint dict carrying
the sampled polyline segments plus metadata (V, P_end, P_start,
trim_back, skip_indices, …) or `None` if the joint can't be
constructed (parallel arms, reversal, etc.).

| Strategy | What it does | When to use |
|---|---|---|
| `sharp` | Hard angular meeting at the natural arm endpoint, no smoothing. | Tracer-test placeholder. |
| `family_a_fillet` | Inscribed band-side fillet at the medial-axis joint, angle-adaptive apex offset. | Pre-line-kind construction (commit `4d6c286`); retained for byte-identity reference. |
| `quadratic_bezier_at_V` | Quadratic Bézier with control point at the math intersection V of the two fitted lines, exact C1 tangent continuity. | Pre-line-kind construction (commit `5592b63`); reference. |
| `cubic_bezier_clamped` | Cubic Bézier with both control points clamped at most `max_handle=70` toward V. | **Default joint.** What M / N / V / W ship. |
| `sharp_meeting` | True angular meeting at V (the math intersection of the two arm-line extrapolations), with skip-index marking around the apex sample. | Convex peaks where the V sits inside the cap rounding; used by line-kind M / N / V / W / Z. |
| `sharp_meeting_at_intersection` | As above, plus the bridge segments from each arm's natural endpoint to V are explicitly sampled. The contiguous out-of-mask window at the apex is recorded in `skip_indices`. | Default for line-kind multi-corner letters (M N V W Z). |
| `fillet_at_intersection` | Cubic Bézier arc between two trim points offset `trim_back` pixels back from V along each arm's tangent. Both Bézier control points sit at V, so the arc interpolates with tangent continuity at the seams and the midpoint sits 3/4 of the way from the chord-midpoint to V. Bridges from each natural arm endpoint to the trim point keep the chain continuous. | Apex placement for lowercase `v` (trim_back=24) and `w` (trim_back=40 uniform across all three joints). The `trim_back` parameter is what controls how far the rounded apex sits above the cap rounding — verified visually via the sweep workflow (§13.7). |

### 13.5 Multi-stroke letter machinery

Several letter-level pre-passes run before per-stroke construction so
that strokes sharing anchors meet exactly:

* **Per-letter anchor cache** (commit `f18cae5`). Same anchor name
  referenced across multiple strokes resolves once, snaps once, and is
  reused. Required for any multi-stroke letter where two strokes meet
  at a named anchor.
* **Letter-level line-fit pre-pass.** Each `straight_line` arm's LSQ
  fit (BFS path → SVD → centroid + direction) is computed once and
  cached by `(stroke_idx, arm_idx)`. Downstream shared-apex and
  T-junction pre-computes consume this cache.
* **Shared-apex pre-compute** (commit `e9cd0f3`). When the same anchor
  name terminates two `straight_line` arms across different strokes
  (e.g. `A`'s shared `T` apex on both BL→T and BR→T diagonals), the
  pre-compute intersects the two fitted arm lines and injects the
  intersection point as `start_pixel` / `end_pixel` into each arm via
  `arm_straight_line`'s override hook. Both strokes terminate on the
  exact same pixel.
* **T-junction pre-compute** (commit `e9cd0f3`). When a crossbar's
  endpoint lands on another stroke's centerline (`A`'s ML/MR meeting
  the diagonals; `E`/`F`/`H`/`L`/`T`'s horizontal arms meeting the
  vertical stem), the pre-compute finds the perpendicular foot of the
  crossbar endpoint on the host stroke's centerline and injects it as
  the arm's start/end pixel. Specified per-arm with
  `"t_junction_start": <host_stroke_idx>` / `"t_junction_end": …`.

These three pre-passes are what made the line-kind bulk commit
(`bd4e2d5`) possible: E / F / H / I / L / T / X / Z + l / v / w / x / z
restructured to multi-stroke specs with T-junctioned crossbars while
keeping M / N / V / W / b byte-identical.

### 13.6 Gates, skip-indices, determinism

The bake runs three numeric gates per stroke as a regression filter:

1. **Gate 1 — overshoot.** Count of polyline samples falling outside
   the ink mask. Skip-indexed samples are excluded.
2. **Gate 2 — reversal.** Count of consecutive-tangent pairs whose
   cosine is below `REVERSAL_COSINE_CUTOFF` (default −0.1, ≈ > 96°
   turn — direction flip). Skip-indexed samples are excluded.
3. **Gate 3 — max-turn.** Worst angular turn between any two
   consecutive tangents, in degrees.

All tuning constants (gate cutoff, arm trim percent, smoothing window,
cubic-Bézier max-handle, family-A fillet cap fraction, walk-plateau
slope threshold, fillet bridge reversal tolerance) are named at the
top of `scripts/generate_strokes_auto.py` so any sweep over them edits
one place. `scripts/render_sweep_grid.py` carries the same
`REVERSAL_COSINE_CUTOFF` named constant so the gate definition
matches across the bake script and the sweep tooling.

`sharp_meeting`, `sharp_meeting_at_intersection`, and
`fillet_at_intersection` joints mark their apex window in
`skip_indices`. For concave valleys (W's BL / BR, V's BC) the window
collapses to just the apex sample; for convex peaks where V sits
inside the cap rounding, it's a contiguous out-of-mask window around
the apex. Without skip-indices, gates 1 + 2 would flag every sharp
meeting as a reversal artefact.

The bake is **deterministic**: byte-identical output across repeated
runs is a release-blocking property. There's also a `b` **firewall** —
at commit `a803d9d` `b`'s `strokes.json` was hand-validated as
correct. Every subsequent script change is required to produce
byte-identical `b_l/strokes.json`. Any diff to `b` flags a regression
in shared code before it lands.

Both properties are codified in `scripts/verify_bake.sh` (as of 2026-10-14 it exits 2 "not applicable" because every Regular letter is a static artifact; see BAKE_INVARIANTS.md, Threshold 6) — it bakes
the LETTERS dict three times into a tmp dir, asserts byte-identity
across the three bakes, and diffs against HEAD's checked-in
`strokes.json` for every letter the dict covers. Exits non-zero on
drift. Run it before any commit that touches `generate_strokes_auto.py`.

### 13.6.1 Font-hash drift check

`generate_strokes_auto.py` writes `_meta.json` alongside the per-letter
`strokes.json` files, recording the SHA-256 of `Primae-Regular.otf`
used at bake time. On launch, `LetterRepository.verifyBakeMetadataOnce`
reads that hash, computes the SHA-256 of the bundled font, and emits
an OSLog warning if they diverge — that's the signature of a font
update without a re-bake, which would silently render strokes against
the wrong glyph. Never fatal; the app keeps running on the cached
polylines.

### 13.7 Visual sweep workflow

For any geometric or visual question with finite candidate options or
a single tunable parameter, the project's authoring rule is
**render-and-compare BEFORE proposing or committing a specific
construction**. The full workflow is captured in `CLAUDE.md` under
"Visual sweep workflow"; the short version:

1. Identify candidates (typically 4–6, including current `main` as
   baseline).
2. Author each variant as a `LETTERS[letter]` spec dict.
3. Drop the variants into a JSON document (`letters` + `variants` keys —
   see the `scripts/render_sweep_grid.py` module docstring for shape).
4. Run `python3 scripts/render_sweep_grid.py variants.json` — it bakes
   each variant, runs the numeric gates, and composes a contact-sheet
   PNG (rows = letters, cols = variants) with per-panel gate counts +
   per-joint metrics (V_sd, P_end dt, apex_sd).
5. Present the grid to the author. Wait for selection.
6. Set chosen value, bake, commit, push as a **single** commit.

Numeric gates filter; visual judgment decides. This is what shipped
the `v` / `w` `joint_fillet_at_intersection` trim_back values
(24 / 40 respectively) after the cubic-bezier-clamped sweep produced a
flat-bottomed U instead of the desired diagonal V.

### 13.8 Authoring a new letter

Operationally, adding or revising a letter is:

1. **Add a `LETTERS[letter]` entry** with anchors and per-stroke
   `arms` / `joints` overrides. Start from the closest already-shipped
   letter; copy its spec.
2. **Run the bake** for just that letter:
   `python3 scripts/generate_strokes_auto.py X`.
3. **Verify gates pass** in stdout; if not, debug via
   `scripts/skeleton_audit.py X` (per-letter skeleton diagnostics).
4. **Render a sweep grid** comparing the new letter against any
   plausible alternatives — `python3 scripts/render_sweep_grid.py
   variants.json`.
5. **Visual review** — eyeball the grid; pick the best column.
6. **Bake the chosen variant for all affected letters**, then run
   `./scripts/verify_bake.sh` to confirm determinism + byte-identity
   for unchanged letters (the b firewall is checked here too). Note: it
   currently exits 2 "not applicable" for the static corpus, so this step
   verifies nothing today; see BAKE_INVARIANTS.md, Threshold 6.
7. **Single commit** capturing the spec change + regenerated
   `strokes.json` files + a commit message describing the construction
   choice (and what was ruled out and why).

The script is at `scripts/generate_strokes_auto.py`. Auxiliary tooling
(skeleton audit, calibration → override, app-icon, letter-audio) is
in `scripts/` and documented in `scripts/README.md`.

---

# Appendix A — Architecture Quick Reference

_Compact one-page architecture map. Drilldown lives in §2 above._

```
PrimaeApp                           ← Primae/Primae/PrimaeApp.swift
└── MainAppView                     ← root, hosts WorldSwitcherRail + worlds
    ├── WorldSwitcherRail           ← persistent left rail; gear long-press → Parent Area
    ├── SchuleWorldView             ← guided 3-phase letter learning (observe → guided → freeWrite); study: + r40 letter-knowledge task, r27 pause and final test
    │   └── TracingCanvasView       ← Canvas: glyph + ghost + active path
    └── ParentAreaView (parental gate)
        ├── ResearchDashboardView   ← Schreibmotorik dimensions, KI predictions, condition arms
        ├── SettingsView            ← enrolment, comparison switches, final-test timing
        └── ExportCenterView        ← CSV / TSV / JSON share-sheet export
```

`TracingViewModel` is a single shared `@Observable` instance created in `PrimaeApp` and injected via `.environment(vm)`. All worlds read from it; only the calibrator and parent area mutate it directly.

## Key data flow on freeWrite end

```
endTouch → advanceLearningPhase
  ├─ runRecognizerForFreeWrite (background Task)
  ├─ phaseController.advance → recordPhaseSessionCompletion
  │   └─ progressStore + dashboardStore writes
  └─ recognizer Task → progressStore.recordRecognitionSample (no badge, no phrase)
```

No overlay is queued or shown after a letter: the overlay queue was deleted in COVGAP17 (last present at `b9e2399d`).

## Verbal feedback wiring

Children can't read fluently yet, so every numeric metric the data model captures is **only** spoken or rendered as visual encouragement (stars, colour swatches). Speech triggers:

| Trigger | Phrase source |
|---------|---------------|
| `load(letter:)` initial phase | `ChildSpeechLibrary.phaseEntry(currentPhase)` |
| `advanceLearningPhase` transition | `ChildSpeechLibrary.phaseEntry(newPhase)` |
| `appDidEnterBackground` | `speech.stop()` |

> **Study build (protocol r9, 2026-10-14; r27):** only the phase-entry phrases (observe "Schau genau hin.", guided "Jetzt du.", free-writing "Und jetzt ganz allein."), "Probier's nochmal." and the end-of-session "Super gemacht!" are heard, plus from r27 the final test's "Jetzt schreibst du sie alle noch einmal." (`final_intro`) and "Merk ihn dir gut." (`final_glimpse`), identically in every arm. They are the bundled recorded takes — five through r26, seven from r27 (`Resources/Prompts/MANIFEST.json`, `PromptPlayer`, `StudyVoiceoverPromptPlayer.studySpokenKeys`) — not `SpeechSynthesizer` output. From r27 "Super gemacht!" plays after the last final-test letter, no longer after the last training letter. The recognition line `ChildSpeechLibrary.recognition(_:expected:)` had no caller and was deleted (COVGAP16); the retrieval question (COVGAP14) and `praise(starsEarned:)`, the paper-transfer phrases and the `PromptKey` cases without a take (`phase_direct`, `praise_0`…`4`, `paper_*`; COVGAP15) were deleted, so every `PromptKey` is a recorded take. A missing take is a logged fault and silence, never a system-voice fallback, and a study session refuses to start when one of the set is missing (`RecordedPromptSet.refusal`).

## Letters with full support

**Geometry (strokes.json):** all 59 letters (26 upper + 26 lower + Ä Ö Ü ß)
ship a real baked `strokes.json`, produced by the bake pipeline documented
in §13. Coverage by primitive class:

* **Line-kind via arm/joint primitives** (§13.3): A, E, F, H, I, L, T, X,
  Z + l, v, w, x, z, plus the original primitive-test seeds M N V W b.
* **BFS-walks-skeleton fallback** (the historical path): everything else,
  including curve-heavy letters and Q-class bowl-with-tail topology
  pending the workstream noted in `docs/ROADMAP.md` and `docs/STROKE_AUDIT.md`.

**Audio:** 7 letters ship recordings (A F I K L M O). The other 52
folders contain `strokes.json` but no MP3s — phase scaffolding still
runs (the empty-strokes-skip branch is no longer triggered), and prompts
that would normally play a recording fall back to TTS (not in a study build, where a missing prompt take is a logged fault and silence).

---

# Appendix B — Research Export Schema

_Reference for analysts working with the CSV / TSV / JSON exports produced by `ParentDashboardExporter`. Update this appendix whenever the exporter shape changes._

## File-level header lines

Every CSV / TSV begins with comment lines starting `#`:

| Header | Source | Meaning |
|---|---|---|
| `# participantId=<UUID>` | `ParticipantStore.participantId` | Per-install UUID, kept in `UserDefaults`: it survives app updates and relaunches but NOT a reinstall (no iCloud entitlement exists). A proctor can put a known id back by hand for a delayed session (`ParticipantStore.restoreParticipant`); "Nächstes Kind" starts a new one. |
| `# enrolledAt=<ISO-8601>` | `ParticipantStore.enrolledAt` | First time the install opted into the thesis study. Only present when set. Written WITH fractional seconds (see "Format conventions"). |
| `# timezone=<IANA>` | `TimeZone.current.identifier` | Device timezone at export time. Useful for interpreting `recordedAt` columns. |
| `# droppedPreEnrolmentRows=<n>` | `ParentDashboardExporter.droppedRowCount` | r16. Phase and duration rows held for this block that were NOT exported in it (written before the enrolment, or under another enrolment's id); `0` when none. Always present from r16. |

Then a blank line, followed by five data sections and, from r40, a sixth for a child with a letter-knowledge task record. (In the combined export these headers and sections repeat per participant block; see §6.4.)

**Which rows a block holds (r16).** From r16 every phase and duration row carries the id of the enrolment live when it was written (`enrolmentId`, JSON only; the CSV's `participantId` column names the block). A stamped row is exported in the block of that id and in no other, whatever its `recordedAt`, so a device clock corrected backwards after enrolment no longer drops the child's later rows (before r16 they were silently excluded). A row without the stamp — every row written before r16, or while no child was enrolled — keeps the old time rule: exported when `recordedAt >= enrolledAt` (rows without `recordedAt` dropped), or always when the block has no `enrolledAt`. The rows a block's rule excludes are counted in `# droppedPreEnrolmentRows=` (JSON: `droppedPreEnrolmentRows`). In the JSON a raw trace is kept when an exported phase row links to it (`rawTraceID`), else by the time rule.

**Archive files that could not be loaded (r16).** The combined CSV / TSV starts, before the first participant block, with one line per participant-archive file the app could not load (set aside as undecodable now or on an earlier launch, or unreadable): `# setAside=<file name> participantId=<UUID>`, then a blank line. The id is read from the file name (empty if the name does not start with one), since the file's content is lost. Such a child appears in the enrolment block but has no participant block; this line says the data was lost, so the child must not be counted as a dropout. No line is written when every archive file loaded. From r27 the combined JSON carries the same files as `setAside` in its last element (§6.4).

**Withdrawals (R-060, 2026-11-29; per arm from r38, R-133).** When children were withdrawn and their data erased on the device (§6.5), the combined CSV / TSV starts (after any `# setAside=` lines) with `# withdrawals=<N>`, the total, then `# withdrawals.phoneme=<n>`, `# withdrawals.spatial=<n>` and `# withdrawals.silent=<n>` (each written, 0 included), then `# withdrawals.unattributed=<n>` only when it is non-zero, then a blank line. Counts per arm, with no id, time or subset, so a gap between children enrolled and children exported reads as withdrawal, not as dropout or lost data, and attrition can be reported by arm. A withdrawal is counted in the arm of the child's enrolment record, else the live child's assigned arm, else the arm all its sealed phase rows name; `unattributed` holds withdrawals whose arm the device could not read and every withdrawal counted under r34-r37, when the count was pooled (carried over unchanged). No line is written when there was none. The combined JSON carries the total as `withdrawals` and the per-arm counts as `withdrawalsByArm` (`phoneme`, `spatial`, `silent`, `unattributed` only when non-zero) in its last element, which is then written even when it holds nothing else.

## Format conventions (all CSV / TSV / JSON exports)

- **Timestamps** (`recordedAt` in every section, `# enrolledAt=`, the enrolment block's `enrolledAt`, and every JSON date) are ISO 8601 UTC **with fractional seconds**, e.g. `2026-10-26T07:33:20.250Z` (millisecond resolution). Before protocol r16 they had whole-second resolution, so rows recorded within one second tied. A reader must accept both forms: files exported before r16 carry `…20Z`. Python: `datetime.fromisoformat(s.replace("Z", "+00:00"))` accepts both on 3.11+.
- **Not-a-number** is written `NaN` (as in the store file), never C's `nan`. Applies to every fixed-point numeric field (`score`, `schedulerPriority`, the recognition and dimension columns, `spatialDeviation*`, durations). Parse with `float(s)`, which accepts `NaN`.
- **Undefined aggregates** are never written as `0`: a per-arm `averageFreeWriteScore_<arm>` row is omitted when the arm has no scored freeWrite row, and a `schedulerEffectivenessProxy_<arm>` row when fewer than two usable pairs exist or a variance is zero; the JSON's `thesisMetrics` dimension means are omitted when undefined. A defined mean of exactly 0 is still `0.0000`. (Before r16 the JSON wrote `0` and the CSV `0.0000` for the then-present pooled `averageFreeWriteScore`; the pooled rows were removed by audit R-031.)
- **Trailing newline.** The combined CSV / TSV ends with a single `\n` (after the enrolment block when present), so two exports can be concatenated without gluing the last row to the next file's first line. (Before r16 the last line was unterminated.)
- **Calendar.** Dates written as `yyyy-MM-dd` (the `date` column, the file-name date) are always Gregorian, in the device's time zone, whatever calendar the device is set to. Before r16 the `date` column followed the device calendar (e.g. `2569-10-26` on a Buddhist-calendar device) while the file name did not.

## Section 1 — Per-letter aggregates

One row per letter the child has practised. `averageAccuracy` was
removed from this row 2026-09-16 (supervisor ruling) — see the note
above §"Additional sections in the export" for why.

| Column | Type | Source | Range | Purpose |
|---|---|---|---|---|
| `letter` | string | `LetterAccuracyStat.letter` | A–Z, Ä, Ö, Ü, ß (uppercase) | Slicing key. |
| `sessionCount` | int | `accuracySamples.count` | ≥ 0 | How often practised. |
| `trend` | float | `LetterAccuracyStat.trend` | signed slope | Linear-regression slope over trailing 10 samples. |
| `recognitionSamples` | int | `LetterProgress.recognitionAccuracy.count` | 0–10 | CoreML readings retained. |
| `recognitionAvg` | float | mean of `recognitionAccuracy` | 0–1 | Mean **calibrated** confidence. |
| `speedTrend` | float-list (`;` joined) | `LetterProgress.speedTrend` | up to 50 | D-4 raised cap from 5 → 50. |
| `freeformCompletionCount` | int / blank | `LetterProgress.freeformCompletionCount` | ≥ 0 | Legacy, always blank in study builds: only the casual Werkstatt mode (never compiled into a study build) wrote it, and nothing writes it since P-14 (2026-12-06). Column kept, no schema change. |

**`retrievalAccuracy` REMOVED 2026-12-14 (COVGAP15, supervisor ruling).** It was
the last column of this block: the rolling mean of
`LetterProgress.retrievalAttempts` (cap 10), the outcomes of the P1 retrieval
prompt. COVGAP14 deleted the prompt, so nothing wrote the field in any build and
the column was always empty; no child session had been run, and no script under
`scripts/` or `research_data/` read it. The field, `ProgressStoring
.recordRetrievalAttempt` and the column are gone (last present at `ab35d20c`). A
progress file that still carries the `retrievalAttempts` key loads unchanged
(the key is ignored; `ProgressStoreTests
.progressFileWithRetiredRetrievalAttemptsKeyStillLoads`). The export carries no
format-version line of its own; rows stay stamped with `protocolRevision`.

## Section 2 — Per-day session durations

| Column | Type | Source | Purpose |
|---|---|---|---|
| `date` | string | `SessionDurationRecord.dateString` | `yyyy-MM-dd`, Gregorian, device time zone (r16: previously followed the device calendar). |
| `recordedAt` | ISO-8601 / blank | `SessionDurationRecord.recordedAt` | D-9: time-of-day analysis. |
| `durationSeconds` | float | `SessionDurationRecord.durationSeconds` | **Active** practice time. Pauses on background (D-1). |
| `wallClockSeconds` | float / blank | `SessionDurationRecord.wallClockSeconds` | T4: total time including backgrounded intervals. |
| `condition` | string | `SessionDurationRecord.condition` | `threePhase` / `guidedOnly` / `control`. |
| `inputDevice` | string / blank | `SessionDurationRecord.inputDevice` | T7: `finger` / `pencil` / blank. |
| `letter` | string / blank | `SessionDurationRecord.letter` | The practised letter (or word label) — per-letter time-to-complete without a `recordedAt` join. Blank for legacy records. |
| `audioCondition` | string / blank | `SessionDurationRecord.audioCondition` | Pilot audio arm (`phoneme` / `spatial` / `silent`) in effect for the session. Blank for legacy records. |
| `studyMode` | bool / blank | `SessionDurationRecord.studyMode` | Whether the session ran in study mode. Blank for legacy records. |
| `probe` | string / blank | `SessionDurationRecord.probe` | The cold-probe timepoint when the session was a probe (same stamp as the phase row's `probe`; from r27 `finalTest`, the pretest / post-test / delayed buttons having left the study build). Blank otherwise and for legacy records. |
| `participantId` | UUID | the participant block's id | Dedupe/merge key with `rowId`; present on every row (protocol r8, R-123). |
| `rowId` | UUID / blank | `SessionDurationRecord.rowId` | Row identifier. Blank on rows written before r8. |
| `trainedSubset` | string / blank | `SessionDurationRecord.trainedSubset` | The session's trained letters. Blank before r8. |
| `comparisonConfiguration` | string / blank | `SessionDurationRecord.comparisonConfiguration` | The comparison stamp (blank = pilot defaults). Blank before r8. Format: `name=value` pairs joined by `;`, one per setting that is NOT at its default, in the declaration order of `StudyComparisonConfiguration` (`Core/StudyComparisonSettings.swift`, `nonDefaultStamp`); the names are that struct's property names (26 since r18, 28 since r27 with `pauseSeconds` / `glimpseSeconds`; still 28 at r40, with `letterHoldSeconds` added and `cycleAllConditions` gone; e.g. `observePasses=2;pitchScope=spatialOnly` — since r26 `both` is the default and is not stamped). `docs/DECISIONS.md` r18 lists the switches and their defaults. |
| `protocolRevision` | int / blank | `SessionDurationRecord.protocolRevision` | `StudyProtocol.revision` when the record was written. Blank before r8. |

`condition == threePhase` does not imply four phases ran — the case label predates the `direct` phase.

## Section 3 — Per-phase records

One row per phase × letter session, chronological order. Selected by enrolment membership from r16 (see "Which rows a block holds"); unstamped rows are filtered by `enrolledAt` (D-7), and pre-D-3 nil-recordedAt rows are dropped when `enrolledAt` is set (D-8).

| Column | Source | Purpose |
|---|---|---|
| `letter` | `PhaseSessionRecord.letter` | Per-letter slicing. |
| `phase` | `PhaseSessionRecord.phase` | `observe` / `guided` / `freeWrite` (`direct` only on rows written before its 2026-09-18 cut). |
| `completed` | `PhaseSessionRecord.completed` | Selection criterion. |
| `score` | `PhaseSessionRecord.score` | **NOT one instrument across phase rows** — see §6.4's `score` row for the full breakdown (observe/direct constant 1.0, guided coverage, 1.0 on every completed row (B-16), freeWrite composite). Never pool across phase types. |
| `schedulerPriority` | `PhaseSessionRecord.schedulerPriority` | Scheduler priority at letter selection. |
| `condition` | `PhaseSessionRecord.condition` | A/B arm. |
| `recordedAt` | `PhaseSessionRecord.recordedAt` | D-3: dated learning curves. |
| `recognition_predicted` | `PhaseSessionRecord.recognitionPredicted` | CoreML top-1 letter (freeWrite rows since D-2). |
| `recognition_confidence` | `PhaseSessionRecord.recognitionConfidence` | **Post**-calibration probability, 0–1. From r16 the calibrator is applied to the softmax of the model's class scores (`CoreMLLetterRecognizer.softmax`). Before r16 it was applied to the raw score clamped to [0,1], and since the shipped model's scores are 2–18 the column took only the values 1.00 and 0.85 (confusable penalty); r15-and-earlier values carry no information beyond that penalty. |
| `recognition_confidence_raw` | `PhaseSessionRecord.recognitionConfidenceRaw` | T5: the **raw model score** of the top label, before softmax and calibration. Unbounded (2–18 on clean letters, near 0 or negative on scribbles): a model score, NOT a probability, in every revision. |
| `recognition_correct` | `PhaseSessionRecord.recognitionCorrect` | Match expectation? |
| `formAccuracy` | `PhaseSessionRecord.formAccuracy` | Schreibmotorik dim 1 (weight 0.40): `1 − spatialDeviation / (3 × radius)`, clamped to 0–1. From r16 the distance and the radius share one unit, the canvas height on both axes, and the radius is `checkpointRadius × glyph height`, so the tolerance scales with the glyph height only (see "Scoring in r16" below). Child-facing input, not the analysis outcome. |
| `tempoConsistency` | `PhaseSessionRecord.tempoConsistency` | dim 2 (weight 0.25): `1 − CV²` clamped to 0–1, higher = more even. From r16 the CV is of the WITHIN-STROKE speed over 0.1 s windows, and no window crosses a stroke boundary (pen lifts never count). Through r15 it was the CV of the inter-sample intervals with gaps ≥ 0.5 s dropped, which a 0.2–0.45 s lift drove to 0 and which did not see speed changes; r15-and-earlier values are not comparable. |
| `pressureControl` | `PhaseSessionRecord.pressureControl` | dim 3 (force variance, weight 0.15). |
| `rhythmScore` | `PhaseSessionRecord.rhythmScore` | dim 4 (active-time ratio, weight 0.20). |
| `inputDevice` | `PhaseSessionRecord.inputDevice` | D-6: disambiguates `pressureControl == 1.0`. |
| `audioCondition` | `PhaseSessionRecord.audioCondition` | Pilot audio arm: `phoneme` / `spatial` / `silent`. Appended after `inputDevice` so pre-pilot CSV parsers stay positionally compatible. |
| `trainedSubset` | `PhaseSessionRecord.trainedSubset` | The participant's trained 3-of-5 study letters (e.g. `AIM`) — partition trained vs untrained rows. Blank for legacy records. |
| `phaseDurationSeconds` | `PhaseSessionRecord.phaseDurationSeconds` | **Time outcome.** freeWrite rows only: measured-phase time = first sample → last sample, end-inclusive (§6.4.1). Excludes the trailing 2.0 s quiet-window auto-advance (`freeWriteQuietSeconds`) by construction; that constant is identical across arms. Blank otherwise. |
| `frechetDistance` | `PhaseSessionRecord.frechetDistance` | **RETIRED (2026-09-04):** exports as `frechetDistance_RETIRED_alwaysEmpty`, always empty. Was the raw whole-letter discrete-Fréchet distance (§4.12.1). The primary accuracy outcome is `spatialDeviation` (see "Scoring in r16" and "`spatialDeviation` across revisions" below). |
| `checkpointCoverage` | `PhaseSessionRecord.checkpointCoverage` | **Secondary accuracy outcome.** Reached ÷ total reference checkpoints for the freeWrite pass (0–1, 4 dp). Saturates at ceiling — §4.12.2. freeWrite rows only; blank otherwise and for legacy rows. |
| `protocolRevision` | `PhaseSessionRecord.protocolRevision` | Added 2026-10-04 after `comparisonConfiguration`; **no longer the last column**: `spatialDeviationRaw` (r6) and, from r8, the `phaseRowAppendedColumns` follow it (`participantId` … `deviceModel`, 28 from r8; plus 4 observe-sound columns from r11, 32; `soundEngine` and 4 envelope columns from r17, 37; 5 attempt columns from r25, 42; 7 from r27, 49; `recognizerModel` and `recognizerComputeUnits` from R-041, 51 — 81 columns in all). Which child-facing protocol revision wrote the row — `StudyProtocol.revision`, stamped when the record is created, never at export. The revisions and what changed in each are `StudyProtocol.history`. Blank for rows written before the field existed (revisions 1–3): separate those by `recordedAt` against the merge dates in `StudyProtocol.history` and the device's install log. |

> **This table is incomplete.** It does not yet list the columns between
> `checkpointCoverage` and `protocolRevision` (`spatialDeviation`,
> `strokeCount`, `strokeOrder`, `reversedStrokeCount`, `studyMode`,
> `probe`, `comparisonConfiguration`), nor the columns after it
> (`spatialDeviationRaw`, then `participantId`, `rowId`, `finalizedBy`,
> `probeAttempt`, `observeRestarts`, `strokesCancelled`, `routeChanges`,
> `interruptions`, `outputRouteAtStart`, `outputRouteAtEnd`, `outputVolume`,
> `outputLatency`, `otherAudioPlaying`, `secondaryAudioHint`, `voiceId`,
> `recognizerAvailable`, `guidedAccess`, `idleTimerDisabled`, `lowPowerMode`,
> `thermalState`, `batteryLevel`, `launchId`, `previousRunAbnormal`,
> `appVersion`, `buildConfiguration`, `buildUUID`, `osVersion`,
> `deviceModel`, then from r11 `observeLossesDuringSound`,
> `observeLossesWithoutSound`, `observeSoundSeconds`,
> `observeSoundDeliveredSeconds`, from r17 `soundEngine`, `liftHoldSeconds`,
> `stallSeconds`, `strokeGaps`, `strokeGapMedianSeconds`, from r25
> `freeWriteAttempt`, `attemptCheckPassed`, `attemptCheckScore`,
> `attemptCheckLengthRatio`, `attemptCheckExtraReversals`, and from r27
> `spatialFitShearDegrees`, `armSoundDelivered`, `glimpseSecondsPlanned`,
> `glimpseSecondsShown`, `pauseSecondsPlanned`,
> `glimpseHiddenToFirstTouchSeconds`, `glimpseRestarts`, and from R-041
> `recognizerModel`, `recognizerComputeUnits`; §6.4 describes
> the r17-r27 and R-041 columns). `voiceId` holds, from r9, the recorded prompt set
> (`rec:kiki:<12 hex>`; rows of r8 and earlier carry the device voice
> identifier or nothing; the id changed at r27, when the set grew from
> five to seven phrases).
>
> **`finalizedBy`** is `child` (the session's own flow), `background`
> (the app went to the background), `navigation` (the proctor moved on;
> also every `completed: false` row) or, from r16, `export`: the proctor
> started a research export while a finished free-writing production was
> still held unscored by the open parent area, and the export screen
> recorded it first (`TracingViewModel.finalizeHeldTrialForExport`), or,
> from r25, `attemptRejected`: a training free-writing attempt the
> attempt check rejected (`completed: false`, its own raw trace).
>
> **The r11 observe-sound columns (record-only; `PhaseDelivery`).** They are
> filled on `observe` rows only. They are empty on every other phase's row
> and on every row written before r11.
>
> | Column | Type | Meaning |
> |---|---|---|
> | `observeLossesDuringSound` | int | Audio outputs lost (iOS: old device unavailable) in this observe phase while the arm's dot-tracked observe sound was playing. The rest of that sound was cut and is not replayed. |
> | `observeLossesWithoutSound` | int | Outputs lost while no observe sound was playing: during the instruction cue, the gap before the presentation, a held observe, or after the sound had already been cut. In an arm with no observe sound, every loss counts here. |
> | `observeSoundSeconds` | float, 3 dp | How long the observe sound ran, from its start to its stop (the phase's end, a load, an interruption), whatever the output did. The fade-in and fade-out are not separated out. |
> | `observeSoundDeliveredSeconds` | float, 3 dp | The part of `observeSoundSeconds` before the output was lost. Delivered ÷ ran is the share of the observe sound the child could hear. |
>
> The semantics are the same in every arm. A silent-arm observe row carries
> `observeLossesDuringSound` 0, `observeSoundSeconds` 0.000 and
> `observeSoundDeliveredSeconds` 0.000. So does a sound arm whose observe
> sound was not claimed (Einmal pro Kondition, the spatial axis-sweep
> switch, whose old 2 s sweep these columns do not measure). A loss during
> the cue counts as without sound: the sound then starts on the output that
> is present and is delivered in full. A cut observe sound is recorded
> only and never replayed (David, 2026-10-21: record only; docs/DECISIONS.md,
> protocol revision 11). The `frechetDistance` row above
> is retired: it now exports as `frechetDistance_RETIRED_alwaysEmpty`. The
> authoritative order is the header array in
> `ParentDashboardExporter.swift`.

> Blank ≠ 0 in this section. A `0` in `spatialDeviation` means a perfect
> overlay and a `0` in `checkpointCoverage` means no checkpoint was
> reached; rows that never measured the quantity are empty.

**Scoring in r16 (freeWrite rows).** Rows of protocol revision 16 and
later are scored differently from earlier ones; do not pool across the
boundary without re-deriving from Section 3b.

- *Unit.* `spatialDeviation`, `spatialDeviationRaw` and the radius behind
  `formAccuracy` are in canvas HEIGHTS on both axes. Through r15 x was in
  canvas widths and y in canvas heights, so a vertical error weighed the
  canvas aspect ratio times a horizontal one: 1.45× on the study iPad
  (canvas 1270 × 874 pt in its exported traces), 1.73× on the
  1084 × 626 pt A16 cell the tests use. The production test
  (`StrokeProcessScorer.isProduction`, 2 % of the extent) uses the same
  unit: on the study iPad a horizontal mark now counts from ≈17.5 pt
  instead of ≈25.4 pt (A16 cell: ≈12.5 pt instead of ≈21.7 pt).
- *Fit.* The r6 bounding-box fit is taken over the MATCHED strokes only
  (match, fit, re-match). Extra strokes (a stray contact, a palm) no longer
  move it; through r15 one 3 pt contact far from the letter multiplied
  `spatialDeviation` 5–13×. The box is read off the drawn strokes
  resampled at 1/120 of their height (≈2.5 pt), not off the raw samples,
  and an axis sets the scale only when the reference spans at least a
  quarter of its larger extent on it (`fitAxisMinShare`), so I's narrow,
  jitter-sized width no longer drives its fit.
- *Sampling.* Every drawn stroke is resampled to a fixed arc-length spacing
  (1/40 of the reference height, ≈7 pt) before the Fréchet comparison, so
  the value no longer follows the digitiser's sample count.
- *Fit with a shear, r27.* `spatialDeviation` (not `spatialDeviationRaw`)
  is measured after a translate, a UNIFORM scale AND a horizontal shear of
  the drawn strokes, x' = x + tan(θ)·(y − cy), cy the fit strokes' bounding-box
  centre y, in the same canvas-height frame. θ is the angle within ±15° that
  minimises the deviation: a 5° grid outward from 0 (a tie keeps the
  smaller |θ|), then a golden-section search inside the bracket around the
  best grid point to 0.1°, over the same matched strokes the r16 fit uses.
  The same rule for every letter. Why: the Regular font leans about 4°
  (I 3.8°, F 3.9°, L 3.6°, start to end of the first stroke in the glyph's own
  proportions; CoreText bbox of `Primae-Regular.otf`, height 787 units, widths
  A 559, F 433, I 120, L 410, M 724), a child draws the I upright, and before
  r27 that was charged as error (an upright I, F or L scored 0.02-0.03; now
  below 0.0004). Rotation, stretch, mirror and upside-down are still NOT
  normalised, and ±15° stops short of a letter that falls over: a letter
  slanted 25° keeps most of its error (I 0.09, F 0.08, L 0.09-0.14 measured).
  The reference the child sees does not change. θ is exported per row as
  `spatialFitShearDegrees`. The stars read the same fitted value
  (`FreeWriteScorer`'s form term, `max(0, 1 − spatialDeviation / (3 × radius))`),
  so a child who draws upright now earns more form, as intended. The
  attempt check (`FreeWriteAttemptCheck`) has its own alignment and is
  unchanged. `StrokeProcessScorer.analyze(…, shearLimitDegrees: 0)` reproduces
  the pre-r27 primary exactly.
- *`spatialDeviation` across revisions.* The column has meant four
  things under one name: unfitted before r6; fitted (translate + uniform
  scale) with the axes normalised separately, r6-r15; the same fit in canvas
  heights on both axes, matched strokes only, r16-r26; and from r27 that fit
  plus the shear. Rows from different revisions are not pooled; read the
  value with `protocolRevision`.
- *Means exclude probe rows, r27.* `averageFreeWriteScore_<arm>`,
  `averageFreeWriteScore_audio_<arm>`, `letterByArm`, `letterByAudioArm` and
  the dashboard's mean and scheduler proxy read training free-writing rows
  only (`PhaseSessionRecord.isScoredFreeWrite` now requires `probe == nil`);
  a cold-probe row, the r27 final test included, stays in the per-row export
  and never enters them. Before r27 a pretest row was averaged into its arm's
  training mean. The Schreibmotorik dimension means
  (`averageFormAccuracy` and its three siblings) still read every completed
  free-writing row with a form value.
- *Re-derivation from Section 3b:* divide both point axes by
  `canvasSize.height`, multiply the reference's x by
  `canvasSize.width / canvasSize.height`, then run
  `StrokeProcessScorer.analyze`.

**Analyse per letter.** A, F, I, L, M are not structurally comparable —
M alone is a single stroke of 200 checkpoints. Do not pool
`spatialDeviation`, `checkpointCoverage`, or `phaseDurationSeconds`
across letters (§4.12.3).

## Section 3b — Raw traces (JSON export only)

The JSON archive carries a `rawTraces` array the CSV/TSV omit. Each
entry is one freeWrite trial: `id`, `letter`, `recordedAt`, `points`
(canvas-space), `timestamps`, `forces`, `strokeStartIndices`, and
`canvasSize`. Join to Section 3 on `PhaseSessionRecord.rawTraceID`.

Normalised coordinates are recovered losslessly as
`points[i] / canvasSize`; the normalised path is not stored because it
would be redundant. This archive is what makes every scalar above
re-derivable offline — see §6.4.2.

## Section 4 — Aggregate metrics (`metric,value`)

- The pooled `phaseCompletionRate_<phase>`, `averageFreeWriteScore` and `schedulerEffectivenessProxy` rows were REMOVED (audit R-031): they pooled protocol revisions, probe rows and comparison rows. Analysis recomputes from the per-row section.
- Per-arm: `averageFreeWriteScore_<arm>`, `schedulerEffectivenessProxy_<arm>` (D-7 / D-10); a row is omitted when undefined.
- Per-AUDIO-arm: `averageFreeWriteScore_audio_<audioArm>` — the pilot's primary between-subjects IV, stratified alongside (not instead of) the pedagogical axis.
- Schreibmotorik dimension means: `averageFormAccuracy`, `averageTempoConsistency`, `averagePressureControl`, `averageRhythmScore` (when ≥ 1 freeWrite session has dimensions).

## Section 5 — Per-arm letter aggregates (D-5)

`letterByArm,<letter>,<arm>,<sampleCount>,<averageScore>` — derived from `phaseSessionRecords` so between-arm letter-level analyses have a clean source.

Audio-axis twin: `letterByAudioArm,<letter>,<audioArm>,<sampleCount>,<averageScore>` (own sub-header row), same derivation keyed on `audioCondition`.

## Section 6 — Letter-knowledge task (protocol r40)

Written at the END of a participant's block, after an empty line, only when the child has a task record (a block without one is unchanged). It has its own header row, and every data row starts with the tag `letterKnowledge`. There is one row per study letter (I L F A M) in the order of the tiles as the child saw them:

`letterKnowledge,letter,tilePosition,tapped,tapOrder,tapOffsetSeconds,judgement,taskStartedAt,taskEndedAt,skipped,protocolRevision`

| Column | Meaning |
|---|---|
| `letter` | The study letter on the tile. |
| `tilePosition` | 1-5, left to right. The order is shuffled per child, fixed by participant-UUID bytes 12 and 13 (`LetterKnowledgeTask.tileOrder`; bytes 0, 9 and 15 carry the assignments). |
| `tapped` | `true` once the child tapped the tile. |
| `tapOrder` | 1 for the first tile tapped, 2 for the second, and so on. Empty if the tile was not tapped. A repeat tap changes nothing. |
| `tapOffsetSeconds` | Seconds from the task's start to the first tap on this tile. Empty if the tile was not tapped. |
| `judgement` | The proctor's mark: `correct`, `incorrect` or `noName` (re-marking is allowed and the last mark counts). An untapped tile is `notTapped`. The field is empty only for a tapped tile left unmarked when the proctor skipped. |
| `taskStartedAt` / `taskEndedAt` | When the task screen first appeared, and when the proctor ended or skipped it. |
| `skipped` | `true` if the proctor skipped the task from the research dashboard. |
| `protocolRevision` | The revision the task ran under (40 or later). |

The record survives the proctor's "Nächstes Kind" sealing: it is part of the child's `DashboardSnapshot` and so reaches `primae_progress_ALL_…` for archived and current children alike. A child who tapped a tile, or whose task the proctor ended or skipped, counts as a participant (`participantDidAnything`) even with no phase rows. A child who was only shown the task does not. In the JSON export the record is the participant's `letterKnowledge` object, absent when there is none.

## JSON export

Contains the full `DashboardSnapshot` plus a `thesisMetrics` block. Use it when you need raw `recognitionSamples`; CSV / TSV is the tabular surface. `thesisMetrics` holds only the four Schreibmotorik dimension means (`averageFormAccuracy`, `averageTempoConsistency`, `averagePressureControl`, `averageRhythmScore`), each omitted when undefined; its `averageFreeWriteScore`, `schedulerEffectivenessProxy` and phase-completion rates were removed (audit R-031). Dates follow the format conventions above (fractional-second ISO 8601 strings).

The recognizer's `topThree` candidate list is not exported. In the app it is ordered by calibrated confidence (r16), while `recognition_predicted` stays the model's raw top-1; the two can name different letters when the confusable-letter penalty reorders a close pair.

---

# Appendix C — Phoneme audio authoring guide (P6)

_Companion guide for ROADMAP §P6 — phoneme audio integration. The
recorded-phoneme production procedure (no-schwa articulation, D6 stop
handling, recording checklist) lives in `docs/SOUND_PRODUCTION_SPEC.md`;
this appendix holds the integration details + the per-letter IPA target table._

## Why phonemes

The app's existing audio plays the **letter name** (German /aː/, /beː/, …). Phonemic awareness — recognising the *sound* `A` makes (/a/ as in *Affe*) — is the load-bearing pre-reading skill German Volksschule curricula teach in parallel with handwriting. Adding phoneme audio lets the parent toggle between names and sounds (Adams 1990; *Beginning to Read*).

## Filename convention

Drop phoneme recordings into the existing per-letter directory:

```
PrimaeNative/Resources/Letters/<base>/
    <base>_phoneme1.mp3
    <base>_phoneme2.mp3        # optional second voice / take
    <base>_phoneme3.mp3        # optional third voice / take
```

`<base>` is the **uppercase** letter directory (`A`–`Z`, `Ä`, `Ö`, `Ü`, `ß`). The leaf filename must contain `_phoneme` (case-insensitive) — that's the partition rule in `LetterRepository.partitionPhonemeAudio`. Existing letter-name recordings (`A1.mp3`, etc.) keep working unchanged; the repository scan picks up both populations.

Supported formats: `.mp3`, `.wav`, `.m4a`, `.aac`, `.flac`, `.ogg`.

## Recommended specs

- 44.1 kHz / 48 kHz, 16-bit / 192 kbps mp3 or higher
- 0.6–1.2 seconds per take
- ≤ 50 ms pre-roll silence
- Loudness target `-16 LUFS` to match existing letter-name tracks

## Voice variants

The existing layout ships 1–3 takes per letter (`A1.mp3`, `A2.mp3`, `A3.mp3`). The child cycles via two-finger swipe. Phonemes inherit the same gesture: swipe cycles `<base>_phoneme1`, `_phoneme2`, `_phoneme3`.

Recommended mix:
1. Neutral adult German voice (clear articulation; matches existing letter-name set)
2. Second adult voice in different timbre
3. A higher-pitched / younger-sounding take — Mayer & Sims (1994) personalisation principle suggests peer-aged voice boosts engagement

## Production — recorded, not synthesised

The pilot phoneme set is **recorded by a human voice**, not generated by ElevenLabs: a TTS engine returns the letter *name* or a word, not a sustained isolated phone, and gives no control over the no-schwa articulation. The full production procedure — the no-schwa Anlaut rule, the D6 stop-consonant handling, and the recording-session checklist — lives in `docs/SOUND_PRODUCTION_SPEC.md`. The articulation target per letter is the IPA table below.

The articulation rule, in one line: speak only the German phoneme, not the letter name — for `A` produce `/a/` as in *Affe*, not `/aː/` as in the alphabet song; brief and clean, under ~1 second, no schwa, no syllable.

## German phoneme reference (target IPA per letter)

| Letter | Phoneme | German example |
|---|---|---|
| A | /a/ | *Affe* |
| B | /b/ | *Ball* |
| C | /ts/ or /k/ | *Cent* / *Computer* (use /k/ as primary) |
| D | /d/ | *Dach* |
| E | /ɛ/ or /eː/ | *Bett* / *Esel* (use /ɛ/) |
| F | /f/ | *Fisch* |
| G | /ɡ/ | *Gabel* |
| H | /h/ | *Haus* |
| I | /ɪ/ or /iː/ | *Igel* (use /ɪ/) |
| J | /j/ | *Jahr* |
| K | /k/ | *Kuh* |
| L | /l/ | *Löwe* |
| M | /m/ | *Maus* |
| N | /n/ | *Nase* |
| O | /ɔ/ or /oː/ | *Ofen* (use /ɔ/) |
| P | /p/ | *Papa* |
| Q | /kv/ | *Quelle* (digraph; record as a unit) |
| R | /ʁ/ or /ɐ/ | *Rad* (German R, not rolled Spanish) |
| S | /s/ or /z/ | *Sonne* (use /z/ at word start) |
| T | /t/ | *Tisch* |
| U | /ʊ/ or /uː/ | *Uhu* (use /ʊ/) |
| V | /f/ | *Vater* (German V usually /f/) |
| W | /v/ | *Wasser* |
| X | /ks/ | *Hexe* (digraph) |
| Y | /y/ or /ʏ/ | *Yacht* (rare; use /y/) |
| Z | /ts/ | *Zoo* (always /ts/, not English /z/) |
| Ä | /ɛ/ | *Äpfel* |
| Ö | /ø/ or /œ/ | *Öl* |
| Ü | /y/ or /ʏ/ | *Über* |
| ß | /s/ | *Straße* (unvoiced — important: NOT /z/) |

Citation: Krech, E.-M. et al. (2009). *Deutsches Aussprachewörterbuch*. de Gruyter.

## Verification checklist

After dropping new files into the bundle:
1. Run the app, Settings → Lautwert → toggle "Lautwert wiedergeben" on.
2. Tap a letter that has phoneme recordings — phoneme plays, not the name.
3. Two-finger vertical swipe cycles through takes (toast: "Ton 1 von 3" etc.).
4. Tap a letter without phoneme recordings — letter-name fallback plays, never silence.
5. Toggle Lautwert off — name audio resumes immediately.

## Coverage tracking

Status values: ⏳ pending · 🟡 partial (1–2 voices) · ✅ complete (3 voices).

| Letter | Status | Voices | Notes |
|---|---|---|---|
| (add rows as letters are recorded) | | | |

---

---

_End of document. Last updated 2026-05-14 against `main` (commit `e76d8a5`) after the line-kind stroke workstream — §13 added covering the bake pipeline, ARM_STRATEGIES + JOINT_STRATEGIES registries, multi-stroke machinery, gates / skip-indices, and the visual sweep workflow. Outstanding work lives in `docs/ROADMAP.md`. The historical four-agent audit that motivated this work lives in `docs/STROKE_AUDIT.md`. Code-level invariants (read before touching fragile code) live separately in `docs/LESSONS.md` — that file is a contributor guardrail, not reference documentation, and is intentionally kept out-of-band so a maintainer reads it in full instead of skimming an appendix._
