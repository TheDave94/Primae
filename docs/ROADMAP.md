# Roadmap — Primae

See `docs/BAKE_INVARIANTS.md` for permanent bake invariants — apply to every letter, every weight, every bake.

_Single forward-looking work log. Last updated 2026-08-19 against `main` (commit `cb7291d`), after a full read-only reconciliation against code and git history. Only items still requiring work appear here — every shipped item has been removed. Shipped items live in commit history._ _[2026-11-06: the r17 LOOPX row was added; the 2026-08-19 reconciliation itself has not been re-run.]_

_**Correction (2026-09-03), itself now superseded (2026-09-14):** the 2026-09-03 pass reverted H5 to outstanding after measuring no phoneme files on disk. That measurement was correct **at the time**; it no longer describes the current state — the 5 pilot study-letter recordings landed `92d399e` (2026-09-14) and H5 is closed (see §2 below). Left here so the correction history isn't silently erased, not as current fact._

_**Correction (2026-11-18), status lines only:** a status-line pass against `main` at `6495b506`, not a full reconciliation. R-074 is on `main` (`6495b506`, #134): `PenDownForce.normalised` at `TracingCanvasView.swift:1190`, two new tests in `PenDownForceTests.swift`, and the first-estimate caveat documented at the enum. Six items are in review, not on `main` at that commit, and this file carried no status line for any of them: R-088 (#136, `test/r088-cadence`, `c54623c5`: 21 frames delivered where the guide owed 61 under a 12x loaded tick, now every due frame is emitted); R-084 (#138, `test/r084-note`, `78de9936`, evidence `docs/audit/R-084-stall-idle.md`: per-sample Task churn real at 240 Hz, the recorded harm refuted, 0.01–0.02 % of a core, closed as no-change); R-104 and R-091 (#137, `test/r091-direct-touch`, `09453f44` and `006cad5f`, evidence `docs/audit/R-104-audio-tests.md`: the 37 `AudioEngineTests` skip at `AudioEngineTests.swift:51`, so the scheme skip stays; the tracing canvas now declares `.accessibilityDirectTouch` with `.requiresActivation` and `.silentOnTouch`); and R-098 and R-085 (#139, `test/perf-r098-r085`, `9f473676` and `5b674bf9`: the dead CoreML compile fallback deleted; `visibleLetterNames` cached and invalidated). No line here is marked done on the strength of a branch. (#139 has since landed as `d24899ac`, 2026-11-18; D11#5's fallback sentence is corrected in place below. #136, #137 and #138 have landed too, all 2026-11-18: `12abd8bd`, `84703b0d`, `aae48f73`; the direct-touch declaration is at `TracingCanvasView.swift:568`.)_

_**Correction (2026-11-23), currency pass against `main` at `584aec27` (protocol r27):** line references, the U5 / r17 LOOPX / r18 rows, the D10 stub and the Fréchet note below are brought current, each with its evidence in place. Still not a full reconciliation._

_**Correction (2026-11-28), against `main` at `45dee907`:** the surviving parts of an unlanded 2026-11-25 currency pass (branch `t3/docs-roadmap-currency`, `e3d52d1d`) are applied, each re-checked against code: the shipped D8 row leaves the engineering table and the open SDK27 residue takes its place, and the next-sprint list matches the tables. That pass's SDK27 entry rewrite is dropped, because #155 moved the deprecations and rewrote the entry. Also recorded: R-014 (§4), the retired F2 orientation-settle instrument (SDK27 item 2), and where the pitch bake-off code survives (D13). Still not a full reconciliation._

---

## At a glance — what's next

### Your ball (asset work + device validation)

| Item | Owner action | Why it matters | Effort |
|---|---|---|---|
| **U5** Pencil squeeze validation | iPad with a squeeze-capable Apple Pencil (Pencil Pro) — confirm the system delivers the squeeze, a non-study build replays once per squeeze / double-tap (no double-fire with a finger tap), and a study build stays silent | [2026-11-24] Squeeze wired: `pencilInteraction(_:didReceiveSqueeze:)` next to `didReceiveTap` in `TracingCanvasView.swift`, both through one decision, `PencilReplayGate` (`.ended` only, preferred action respected, study no-op) plus a shared 0.5 s `ReplayDebounce`; pinned by `PencilReplayGateTests`. In a study build both gestures play nothing by design (`replayAudio()` stays a no-op; ruling in `docs/DECISIONS.md`, "U5"; no protocol bump). Remaining: the hands-on device check. See U5 below, audit R-096. [2026-12-07: N/A for the study. The study iPad is an iPad Pro 12.9-inch 5th gen (iPad13,8), which does not support the Pencil Pro, and the protocol's input device is the finger (r38, audit T-33); David has no Pencil Pro. Open only if a squeeze-capable device is ever used.] | **N/A on the study iPad** |
| **r17 LOOPX** transitions | Listen to `listening.html` (lane LOOPX, before/after WAVs of every scenario), then trace on the iPad candidate: strokes started 0.4-1.1 s after a pause or a lift, both sound arms; run `PrimaeUITests` (passcode) | The pop at a stroke begun inside the stop fade is fixed by a crossover; a rate-dependent TDPSOLA artefact on A (rate != 1) and a rare antiphase dip on the carrier remain and are reported, not fixed (LOOPX.md). [2026-11-23: the r17 candidate is superseded by the r18–r27 builds (`572b2e92` … `28136d3c`). The crossover is still the transition path (`LiveSonificationKernel.swift:103`, pinned by `LoopXRegressionTests`, unchanged since `aab86e9d`), so a device check now runs on the current build. Git records no outcome of this listening check.] [2026-11-29: CLOSED by the device instrument on `779c007a`. `LoopXDiagnosisTests` on the iPad (`Primae-DeviceTests`): `Executed 2 tests, with 0 failures` (`testAppScenarios` 4.98 s, `testDetectorControls` 2.64 s). Detector controls: steady playback at rate 1 and 0.7 gives 0 events for all 6 sources (A, F, I, L, M phoneme, spatial carrier); a hard cut and a restart are caught for all 6; a 3/4-period jump is caught for I, L, M and the carrier and missed for A and F; an aligned 1-period jump is missed for all 6. Scenario events by nearest mechanism mark within 15 ms (S1-S4, both arms): 28 `none`, 24 `open` (a stroke start); no event falls on a restart inside the stop fade. The reported residues remain: the A resonance event (`hf+res` 3.9, every A scenario) and the carrier dip in a stroke begun inside the stop fade (S4, `dip+res` 7.3).] | **Done (device)** |
| **r18** switchable sonification dimensions | Try the eight switches and six strengths on the iPad with the supervisors | **Landed as protocol r18 (2026-11-07)** with the six strengths frozen at their pre-try-out values (David's call). Every switch defaulted to r17 behaviour, so the pilot was unchanged; a try-out that moves a strength is a later protocol revision. [2026-11-23: no longer every switch. r26 (`dc3edfbf`) moved `pitchScopeDefault` `.spatialOnly` → `.both` and `pitchRangeCentsDefault` 2400 → 1200 (`StudyComparisonSettings.swift:510`, `:520`). From r27 (`28136d3c`) the Vergleichsmodus switches lock after a child's first row (`SettingsView.swift:338`), so a try-out runs before a child's first row.] | **~1 session on device** |
| **U10** VoiceOver walkthrough | iPad with VoiceOver enabled — walk every screen, watch for skipped elements / misordered focus / Switch Control routing / Dynamic Type clipping | Required before submitting the thesis externally. [2026-11-01: the automated audit (2026-10-21) and #80 are done, see U10 below; what remains is human-only: what VoiceOver actually speaks and in what order, the gear long-press under VoiceOver, Switch Control and AssistiveTouch.] [2026-12-07: David's VoiceOver pass on the study iPad found nothing ("Voiceover seems fine"); Switch Control and AssistiveTouch were not reported on and stay open.]  [2026-12-14: CLOSED. Switch Control and AssistiveTouch are N/A for the study build (David 2026-12-14): the children trace with the Pencil or a finger under a proctor, and no study session runs with a switch or AssistiveTouch.] | **Closed** (N/A for the study build, David 2026-12-14) |

### Engineering ball (in-loop sessions with me)

_No item open (2026-11-30). The SDK27 residue row is removed: lane SIRI (2026-11-29) observed a real interruption by another audio client on the iPad (a Clock timer alarm, `testClockTimerInterruptsVoice`); what a real interruption has not shown, a posted `recommendation=1`, is covered by the forged-notification tests and stated in SDK27, §4, item 1._

Everything in the **post-thesis** section (F1–F13) waits until the thesis ships.

**P7** (thesis KUG compliance/formatting pass) — CORRECTED same day: mostly already done (see §1 below), not blocked on anything.

**P6** (phoneme audio recordings) dropped from this table 2026-09-14: the pilot only ever needed the 5 study letters (A, F, I, L, M), and those shipped as H5 (§2 below, `92d399e`) — nothing here still blocks the study. The remaining ~25 letters × 3 takes are casual-app scope, and the casual app is out of scope for as long as it stays paused (CLAUDE.md, "The casual path is paused"); re-filed as F13, §5 POST-THESIS.

---

## What's already shipped this session (for context — not action)

This list is intentionally collapsed; the detail lives in commit messages. Removing the duplication that previously lived in `docs/ROADMAP_V5_DEFERRED_NOTES.md`.

- **Thesis data correctness:** condition-tagged samples, timezone header, wallClockSeconds, raw recognition confidence, researcher arm override, input-mode on durations, EXPORT_SCHEMA appendix.
- **Pedagogical features:** self-explanation re-animation on misrecognition, errorless first-3-sessions ramp, daily goal pill, spaced-retrieval testing prompts (P1 — `RetrievalScheduler`, `RetrievalPromptView`, opt-in toggle, motorSimilarity-cluster distractors, `retrievalAccuracy` CSV column; the prompt chain deleted by COVGAP14, the column removed by COVGAP15, protocol r39), backward-chaining direct-phase toggle (P5), onboarding A/B variants with first-completion lock (U4), phoneme audio infrastructure (P6 — toggle + filename convention + scanner partition).
- **UX:** reward-celebration overlay, Schreibmotorik dimension sparklines, gold-tint token unification, celebration haptic, speech-rate slider, Bob-the-dog start-cue dwell, **full Primae rebrand** (repo + Xcode project + bundle ID + every screen restyled), **dark-mode parity (U11) via Asset-Catalog colorsets** (38 tokens; light + dark variants per colorset; flips via the parent-area Erscheinungsbild picker — System / Hell / Dunkel).
- **Tech debt:** `PaperTransferView` deterministic timing seam, CoreML classifier-closure protocol seam (D3) with 7 pipeline tests, **VM God-object decomposition (D1) fully shipped**: `RecognitionTokenTracker` (D1a, recognition tokens off the VM), `TouchDispatcher` (D1b, touch-session state + `beginTouch`/`updateTouch`/`endTouch` flow + 5 helpers + `mapVelocityToSpeed`), `PhaseTransitionCoordinator` (D1c, `advanceLearningPhase` + post-phase pipeline + `commitCompletion`). VM down from 2350+ to ~2030 lines; CI timeout caps; accessibility partial (Schreibqualität rows collapse to single VoiceOver elements). Dormant infrastructure (`SchemaMigrator` framework, `Spacing.swift` token mirror, `App/PrimaeNativeApp.swift` library-side App stub) was later removed; reintroduce from git history when the consuming feature actually arrives.
- **Proctor batch enrolment (2026-10-01, PR #22; device-verified 2026-10-02, PR #24):** enrolling the next child is a **double-tap on the rail bar** revealing a "Nächstes Kind" button — the same bar as the gear, no navigation, no Settings, no force-quit, no per-child share sheet. `NextParticipantControl` owns the confirm dialog and the "Neues Kind bereit" alert and is shared with the Research Dashboard button, so both entry points run one flow. [2026-11-23: since `48798d5d` (#65) the rail confirms with a non-blocking toast and only the Research Dashboard shows the alert (`NewChildReadyPresentation`, `NextParticipantControl.swift:116-127`).] Two former frictions were removed. The per-child export: `resetForNewParticipant()` seals the outgoing child to `ParticipantArchive/`, and `allParticipantExportSources` = `archived + [current]` (`current` only if that child did anything: `participantDidAnything`, R-059, r8) puts every archived child into the single end-of-session `primae_progress_ALL_…_all<N>` export — **but it was not fully redundant**: the seal is conditional on the child having a phase row or a session duration (#21's phantom guard), so a child enrolled and stopped before finishing a letter was in neither path. **Evidence (`9c1499a4`, #22, read bare 2026-10-05):** the per-child export that commit removed wrote only that child's `participantId` and `enrolledAt` (`ParentDashboardExporter.jsonData`/`SnapshotWithMetrics` carries no `audioCondition`/`trainedSubset` field) — so #22 is where the id/enrolment-time pair for a zero-row child was lost; the arm was never captured for one by any mechanism before protocol revision 4 (#34), which added the enrolment log (`EnrolmentLog.swift`: one record per enrolment — id, enrolment time, arm, subset, revision, plus from r8 the comparison stamp, voice id, device/audio environment and build stamps — exported as its own trailing block, never counted in `all<N>`). And the "Neustart erforderlich" prompt, which was obsolete (arms re-derive in place since 2026-09-14). **Proctor procedure is now: enrol → session → double-tap → next, and ONE combined export after the last child.** The confirm copy is corrected to state that fonts/calibrations ARE deleted (`clearAllCalibrations()` runs in the reset — the old dialog claimed the opposite). Three defects were caught by the UI tests while landing it and fixed at the source: the tap catcher shipped inert (a container only hit-tests where it draws, and `worldButtons` is compiled out in a study build), putting the gesture on the rail stole the gear's long press (moved into the rail's `.background`), and unmounting the button on hide also destroyed the alert it presents (the control now stays mounted, hidden by opacity/hit-testing/accessibility). **Verified on the PHYSICAL iPad 2026-10-02: all 7 `PrimaeUITests` pass there**, including `testRailDoubleTapEnrolsNextChildWithoutParentArea` and `testSecondEnrolmentUsableWithoutRelaunch` — which required unblocking device UI testing itself (PR #24: `PrimaeUITests` carried no `DEVELOPMENT_TEAM` and so inherited an account-less team, exactly the defect `b1ab17a` had fixed for the unit-test target only; plus a stale team-signed runner installed on the device). The full causal chain is in CLAUDE.md.
- **Stroke geometry workstream:** bake pipeline rewritten with composable arm/joint primitives (5 arm strategies + 7 joint strategies; see `docs/APP_DOCUMENTATION.md` §13). skimage-skeletonize baked into `strokes.json`; Swift loader prefers baked. Line-kind letters with arm/joint primitives ship for A, E, F, H, I, L, T, X, Z + l, v, w, x, z, plus the original M N V W b seeds. v / w apex placement via `joint_fillet_at_intersection` (trim_back=24 / 40). **Phase 2b Track B drift-from-reference gate set** enforced via `bake-gates.yml`: G1 asymmetry-profile (Pearson ≥ 0.2005), G3 perpendicular-deviation-on-straight (≤ 2.05 px), G4 junction-tangent-kink (≤ 4.43°). G2 turn-angle Pearson investigated 2026-05-23, not viable as freeze-gate metric. G5 (2026-05-24) wires the gates into CI. Open follow-up for the bake pipeline (Light + future fonts only; Regular ships as hand-calibrated artifact since `6a85811c`): Q-class topology (Q a_l ä_l g_l q_l ü_l) and ß resolver work.

---

Effort key: **S** = under 1 day · **M** = 1–3 days · **L** = 3+ days · **XL** = multi-week
Priority key: **P1** = thesis-blocking · **P2** = thesis-strengthening · **P3** = post-thesis polish

Detail sections follow with effort, file list, citations, failure modes per item.

---

## 1. THESIS-CRITICAL

### P6 — Phoneme audio recordings — CLOSED for the pilot, 2026-09-14 (H5, `92d399e`)

The pilot's 5-letter study set (A, F, I, L, M — locked, `docs/SOUND_PRODUCTION_SPEC.md:6`) each has a `<base>_phoneme1.wav`, landed and gated permanently in CI — full detail at H5, §2 below. That was the only part of the original P6 ask that could block the study, and nothing here does anymore. The full-alphabet remainder (takes 2/3 for these 5 letters, all three takes for the other 25) is casual-app scope and moved to **F13, §5 POST-THESIS** — re-scoped there, not dropped, since the casual path is paused rather than deleted.

---

### P7 — Thesis KUG compliance / formatting pass *(mostly already done; two small placeholders remain)*
**Effort:** S · **Priority:** P3

**CORRECTED 2026-09-06 (same day as first written).** The entry as originally
written here said this waits on Ch.1/6/7 being drafted, on the strength of
`docs/REVIEW_2026-09-01.md`'s (`master-thesis`) §F.4 finding that those
chapters were template placeholders. That was wrong: re-read directly against
disk, `content/01-introduction.typ` (17 lines), `06-evaluation.typ` (68
lines) and `07-conclusion.typ` (19 lines) are substantive drafted prose, and
`thesis.typ`'s English abstract, Kurzfassung, acronym-list note and keywords
are likewise real, not template text — all drafted **the same day** as the
review that flagged them (`docs/THESIS_STATUS.md` §0 and
`docs/THESIS_FRAMING.md` §3 both say "Drafted 2026-09-01"; the review's own
top banner says "corrections applied the same day," which the first pass at
this entry missed). The mistake was citing §F.4's diagnostic list (the
pre-correction state) as current fact without checking that banner.

**What's actually still open, re-verified against disk 2026-09-06:**
1. `thesis.typ:14` — `#let thesis-title = [Primae]`, still a literal
   placeholder. `THESIS_FRAMING.md:220-227` (thesis repo) names a working
   title and says explicitly "to replace." Trivial edit, but not before a
   title is chosen — thesis writing, not formatting.
2. `thesis.typ:28` — `#let thesis-date = [Month Year]`, still literal.
   Fill in at submission time; there's nothing to decide, just nothing to
   fill in yet.
3. Spelling/wording consistency (§F.3 of the review — British vs. American
   mixed, one proper-noun inconsistency, Ch.5 jargon headings):
   `docs/THESIS_STATUS.md` reports British spelling normalised, but this was
   NOT independently re-verified repo-wide this session — treat as
   reported-fixed, not confirmed-fixed, until someone greps for it.

**Verified fixed, no longer open (checked directly, not taken from the
review):** cross-references (§F.1 — `thesis.typ:90` has the
`heading.where(level:1)` supplement fix; `02-background.typ` uses
`@ch-evaluation`/`@ch-methodology` labels, not hardcoded numbers);
bibliography rendering (§F.2 — per `THESIS_STATUS.md` §0); List of
Figures/Listings (§F.4 — no longer necessarily empty: `content/03-
architecture.typ`, `04-implementation.typ`, `05-methodology.typ` now contain
5 `#figure(...)` calls between them); keywords (`thesis.typ:35` now reads
"letter learning, sonification, phoneme, handwriting, iPad, pilot study,
Druckschrift" — describes the thesis, not the old iOS-generic list).
`typst compile thesis.typ` exits 0, 75 pages, only the two known font
warnings (re-run 2026-09-06).

Nothing here is Primae's to action — it's thesis-repo prose/formatting, and
what remains (title choice, date, one unverified spelling pass) is a final
proofread pass near submission, not blocked engineering work.

---

## 2. PILOT STUDY — freeze items & known issues

_Consolidated from the former `PILOT_READINESS.md` (2026-06-20). The decision rationale for everything here lives in `docs/DECISIONS.md`; this section holds the **work** (freeze items) and the **open issues/residuals**._

### Freeze items — HIGH (pilot cannot run as designed without these)

| # | Item | Type | Reuse / notes |
|---|------|------|---------------|
| H1 | `PilotAudioCondition: { phoneme, spatial, silent }` enum + assignment. _(2026-07-06: the third arm was redesigned from `arbitrarySound` to `spatial` — spatial 2D sonification, pen Y→pitch / X→pan on a shared carrier tone; the assignment machinery is unchanged.)_ Pedagogical flow held constant (D1), so this is the audio dimension only. **SHIPPED (`279d553`, 2026-06-20)** — orthogonal to `ThesisCondition` (UUID byte 15, decorrelated from byte 0), with override, enrollment, and exporter stamping; `PilotAudioConditionAssignmentTests`. | Build | Slotted into existing UUID-modulo assignment + override + enrollment + per-arm exporter, as planned. |
| H2 | Arm-aware audio selection — `activeAudioFiles(for:)` branches on the pilot arm. **SHIPPED (`b212e82`, 2026-06-20; arm redesigned 2026-07-06)** — `.silent → []`, `.spatial → [SpatialSonification.carrierToneFile]` (one shared, letter-independent carrier; deliberately no name-audio fallback), `.phoneme → phoneme/name per toggle` (H2.1 tightened this; see known issues); `AudioArmRoutingTests`. | Build | Single chokepoint as planned. Both sound arms share the `setAdaptivePlayback` rate+pan coupling; the spatial arm ADDITIONALLY drives pitch from pen Y (`setSpatialPitch`, per-tick, spatial-only) — the arms are matched on rate+pan and differ in pitch-drive + sound identity (reframed matching discipline; DECISIONS.md study-design header and D2 row brought current 2026-09-04). _[Superseded by protocol r26 (2026-11-16): `pitchScopeDefault = .both`, so by default BOTH sound arms are pitched from pen Y, ±600 cents (`pitchRangeCentsDefault = 1200`); the arms now differ by default in sound identity only. "Nur Raumklang" remains a Vergleichsmodus setting.]_ |
| H3 | Silent-arm codepath. **SHIPPED (with H2, `b212e82`)** — `.silent` returns `[]` and every read site short-circuits on an empty list, so no file loads and no coupling fires. `AudioEngine.swift` untouched (stable/fragile). | Build | Delivered via the H2 chokepoint, as planned. |
| H4 | ~~Arbitrary-sound asset set~~ **SUPERSEDED (2026-07-06):** the third arm is now spatial 2D sonification; its only asset — the seamless 440 Hz triangle carrier `Resources/Sonification/spatial_carrier.wav` — is bundled. No per-letter abstract sounds are needed; the Groß-Vogt abstract-sound design ask is off the critical path. (DECISIONS.md D2-supersession entry brought current 2026-09-04.) | — | `SOUND_PRODUCTION_SPEC.md` carries a 2026-09-04 status banner (ruling C3-5) scoping §5/abstract-sounds to the full-scale study's fourth arm, not the pilot — no longer stale against code. |
| H5 | P6 phoneme recordings — **SHIPPED (`92d399e`, 2026-09-14).** All five files landed as WAV — `<base>_phoneme1.wav` under `Resources/Letters/{A,F,I,L,M}/` — with zero code changes (`findAudioAssets`'s supported-extension set already included `wav`; `partitionPhonemeAudio`'s `_phoneme` substring match has no extension check). Verified at runtime, not just read: CI on the real bundle (`BundleLetterResourceProvider`) flipped `studyLetterPhonemesResolve` from a `withKnownIssue` to a real pass; the wrapper is removed (`ResourceResolutionTests.swift`), turning the H5 check into a permanent gate. | Assets | Closed. |
| H6 | Post-test reachability for the two untrained study letters — the within-child trained-vs-untrained contrast the design depends on. Re-scoped 2026-09-03 to what the pilot's stated outcome (Fréchet deviation + time) actually needs: the production measure `freeWrite` already scores. The original 3-modality (recognition/production/letter-sound) battery was NOT built — out of scope for the pilot; `PostTestController`/distractor-picker/researcher-start-screen never existed and don't need to now. **SHIPPED (`598fcbf`, 2026-09-03)** — `TracingViewModel.startPostTest(letter:)` loads either untrained letter and jumps the phase controller straight to `freeWrite` (observe/guided skipped entirely — reaching either would BE training the letter), via a one-shot override consumed in `load(letter:)`. No new export tagging needed: `trainedSubset` was already stamped on every row. `ResearchDashboardView` gets a studyMode-only trigger. `StudyLetterSetTests` covers reachability, refusal of a trained letter, refusal outside studyMode, and that the override doesn't leak into the next normal load. **WIDENED by protocol r12 (2026-10-21, David: "Cold probe for all")**: the post-test now accepts all five study letters, cold and sound-off; a trained letter's final training free-writing is practice, and the export derives a post-test tag for it only on rows recorded under r1-r11. **REMOVED from the study build by protocol r27 (2026-11-23):** the proctor's probe buttons (pretest, post-test, delayed) are compiled out (`ResearchDashboardView`'s `postTestSection` is `#if !STUDY_BUILD`); the session now ends in an automatic final test of the three trained letters from memory (`probe` = `finalTest`). `startPostTest(letter:)` and the `StudyProbe` cases remain so earlier rows decode. | Build | Reused `loadLetter` (never gated by `visibleLetterNames` — only the UI pickers were) and the existing `LearningPhaseController.resume(at:)`, as planned. |

> H5 is the pilot-arm dependency of the same recordings §1 P6 (now closed) and F13 (§5) describe — this row is the one that actually gated the study; F13 is the leftover full-alphabet work, post-thesis.

### Known issues / residuals

_Pilot-blocking and tracked-not-built issues consolidated from PILOT_READINESS (2026-06-20)._

**Known issue — CalibrationStore override-shadow (pilot-blocking).**
- This shadow is now a thesis-truth-condition: Ch.5's reframe asserts every child traces the identical frozen stimulus, which is false on a device where CalibrationStore overrides outrank the bundle for Druckschrift. Fix (study-mode guard + cleared overrides) is required before the pilot, not optional hardening.
- **RESOLVED — `studyMode` mechanism complete and operable (CI-green):** the `studyMode` flag (off by default, persisted) + the `resolvedStrokes(for:)` guard + the researcher toggle + the (font-scoped) clear-overrides control are all built, reachable in ResearchDashboardView, and CI-green (commits `84b759e`, `fd2b789`). The thesis-truth-condition now has a working, reachable mechanism.
  - **Precise guard invariant (cite THIS, not the broader version):** the calibration override is read in exactly **two** places — the guarded resolve `resolvedStrokes(for:)` (`TracingViewModel.swift:494`) and the export path `loadAllEffectiveStrokes` (`:5036`). `studyMode` ON forces bundle geometry at the guarded resolve. NOTE: multi-cell **word mode** loads non-active cells' bundle strokes directly (`:193`) WITHOUT going through `resolvedStrokes` — this is safe (that path never reads an override), but it means the precisely-true invariant is "**the override is read in 2 sites**," NOT "all scored geometry routes through one chokepoint." Ch.5's identical-frozen-stimulus truth-condition rests on this, so cite the 2-read-sites invariant.
  - **clear-overrides scope is FONT-SCOPED, not global:** the clear-overrides control — and the new-participant reset's calibration wipe, which calls the same `clearAllCalibrations()` — resolves to `clearAll(for: vm.schriftArt)`, deleting only the **active** font's calibration directory; other `SchriftArt` calibration dirs survive. Harmless for the Druckschrift-only pilot (the active font IS the pilot font), but the wipe is **not global**.
  - **Test coverage:** bundle target pinned by `StrokeGeometryGoldenTests`; additionally `StudyModeGuardTests.swift` exercises the guard against a **real persisted override** (ON → bundle, OFF → override) — stronger proof than the golden test alone.
  - Remaining deferred: the post-guard on-device golden layer pinning the font-derived bbox→cell mapping (waits on the new font).

**Known issue — phoneme arm depends on `enablePhonemeMode` (pilot-blocking, H2.1).**
- H2 routes `activeAudioFiles(for:)` on the audio arm, but the `.phoneme` branch deliberately preserves the legacy parent toggle: `enablePhonemeMode ? phonemes : name audio`. This keeps casual/non-enrolled users byte-identical. **The cost:** a phoneme-arm study device with `enablePhonemeMode` OFF plays the letter **name** audio (`/aː/`) instead of the **phoneme** (`/a/`) — a silent confound that corrupts the IV with **no error surfaced**. The `.silent` and `.spatial` arms are unaffected (they ignore the toggle).
- **RESOLVED — H2.1 shipped (`724d664`, 2026-06-20):** when `studyMode` is on, the `.phoneme` arm forces `phonemeAudioFiles` regardless of the toggle, resolved at **letter-load** in `activeAudioFiles(for:)` (`TracingViewModel.swift:1946`), never on the per-tick `updateAdaptivePlayback` path — the matching-discipline coupling stays file-list-agnostic. `studyMode` OFF preserves the exact pre-pilot toggle behaviour (casual users byte-identical). Tests cover both toggle states under `studyMode`.
- **Residual CLOSED (2026-09-14, H5 shipped):** the degrade-to-name-audio fallback this residual described is now dormant for the pilot's five study letters — all five have a phoneme recording, verified above. `pilotAudioLogger.warning` and the ResearchDashboard phoneme-coverage census remain in place as a general-case guard (any future letter without a recording still degrades and surfaces), but no study letter is in that state.

**Known issue — new-participant reset→relaunch window — ✅ CLOSED 2026-10-01 (PR #22); the window itself closed 2026-09-14.**
- **The premise of this entry was false as of 2026-09-14 and the alert outlived it by 17 days.** It read: the reset regenerates participant identity (new UUID → re-randomised arms) "but the running VM holds `thesisCondition`/`audioCondition` as `let` captured at init, so the new arms only take effect on app relaunch — enforced by a 'Neustart erforderlich' alert." The in-place re-derive shipped 2026-09-14: `resetForNewParticipant()` calls `reapplyParticipantIdentity()`, which re-derives the live arm assignment and loads the incoming child's first trained letter WITHOUT a relaunch, pinned by `NewParticipantResetTests.reappliesIdentityWithoutRelaunch` (asserts `participantIdentityChanged == false`, live `audioCondition`/`trainedSubset` already the new child's, `sessionBlockReason == nil`). The alert was never taken out, so the app kept instructing a proctor through a force-quit per child. PR #22 removed it.
- **The mislabeling residual is therefore GONE, not merely mitigated.** It required a record written between the reset and the relaunch, carrying the new `participantId` under the old arm. There is no interval in which the two can disagree: the arms are re-derived as part of the reset, before any tracing surface is reachable. The "optional hardening" below (a reset-pending flag gating `recordPhaseSession`) is **withdrawn as unnecessary** — it would guard a window that no longer exists.
- **What replaces the protocol mitigation:** the proctor's per-child procedure is now **double-tap the rail → "Nächstes Kind"**, and the device is ready for the next child immediately (no relaunch, no per-child export). See "Proctor batch enrolment" under *What's already shipped this session*.

**Investigated — Fréchet primary measure is cross-lift-safe (no fix needed, 2026-06).**
- [2026-11-23: the measure this entry investigated is gone. `caff3472` (#21) deleted `referencePolyline` and the concatenated-polyline Fréchet; `formAccuracy` now reads `measures.spatialDeviation` (`FreeWriteScorer.swift:232-240`), the mean of per-stroke Fréchet distances over matched stroke pairs (`StrokeProcessMeasures.swift:47-60`, `:110-120`), which never concatenates strokes. The bullets below are the 2026-06 record.]
- The cross-pen-lift concatenation in the Fréchet primary measure (`FreeWriteScorer.score` → `formAccuracy` → `referencePolyline`) was investigated and found **Fréchet-SAFE**. `referencePolyline` concatenates all strokes into one polyline and resamples by arc length, bridging each lift gap with a phantom diagonal — but discrete Fréchet couples the trace's gap-bridge to the reference's gap-bridge at matching arc-length fractions, so the phantom diagonal **cannot inflate the score beyond the real per-stroke error** (empirically **≤1.4% on real letters, 0 in most cases, always toward HIGHER scores** — removing inflation can only reduce distance).
- The genuine cross-lift "tank" the older docstring describes was on the **Hausdorff `formAccuracyShape`** (freeform / Werkstatt path), which is **already per-stroke-densified**. It is NOT the recorded thesis measure.
- **No fix to the primary measure is warranted.** Threading `strokeStartIndices` through the outcome variable to shift it ≤1.4% would add risk for no benefit; the guarded-geometry "strong reason" is absent.
- **Replica validation** (faithful Double-precision reimplementation of referencePolyline + arc-length resample + discrete-Fréchet DP + `radius*3` scaling): real **A / T / H** (multi-stroke) and **I** (single-stroke) bundle letters, plus synthetic **long-gap**, **length-mismatch**, and **gross-displacement** regimes. Single-stroke moved exactly 0; multi-stroke moved ≤+0.017, always up.

---

## 3. UX — DEFERRED

### U5 — Apple Pencil squeeze *(squeeze and double-tap wired; study no-op by design; needs a hands-on device check)*
**Effort:** S (already done in code) — but **0–1 days for device validation** · **Priority:** P3

**Status.** Wired into `PencilAwareCanvasOverlay`. `UIPencilInteraction` is installed lazily; squeeze and double-tap both trigger `vm.replayAudio()`. [2026-10-14 correction, `60e8b805`: only the double-tap is delegated, through `pencilInteractionDidTap` (`TracingCanvasView.swift:932`), which is deprecated; `pencilInteraction(_:didReceiveSqueeze:)` is not implemented anywhere, so a squeeze fires nothing. And `replayAudio()` is `guard !studyMode` (`TracingViewModel.swift:1663-1680`), so in a study build neither gesture plays sound. Audit R-096, E2-08.] [2026-11-23: `664bbb0d` (#88) replaced the deprecated `pencilInteractionDidTap` with `pencilInteraction(_:didReceiveTap:)` (`TracingCanvasView.swift:1308`); the squeeze is still unimplemented, and the study-mode guard is now `TracingViewModel.swift:1928`.] Devices without `UIPencilInteraction` support pass nil and the interaction is never installed. [2026-11-24: the squeeze is wired. `pencilInteraction(_:didReceiveSqueeze:)` and `pencilInteraction(_:didReceiveTap:)` forward `.squeeze(phase)` / `.tap` through one closure to `TracingViewModel.handlePencilGesture`, which asks `PencilReplayGate.shouldReplay` (squeeze acts on `.ended` only; `UIPencilInteraction.preferredSqueezeAction` / `preferredTapAction` respected, `.ignore` and `.runSystemShortcut` do nothing; study mode never replays). Before this the tap path ignored `preferredTapAction`. `replayAudio()` admits one replay per 0.5 s across every entry (`ReplayDebounce`), so a squeeze plus a finger tap replays once. In a study build both gestures stay silent BY DESIGN (seat ruling, `docs/DECISIONS.md` "U5", no protocol bump). Pinned by `PencilReplayGateTests` and three VM tests in `AudioArmRoutingTests`. A `UIPencilInteraction` callback cannot be driven from a test, so the device check below remains.]

**What's still needed (hands-on).** Real iPad with a squeeze-capable Apple Pencil (Pencil Pro; the 2nd gen has the double-tap only), in your hand. Check:
- A study build: squeeze and double-tap play nothing (by design).
- A non-study build: squeeze fires the audio replay once per squeeze (not a "switch tools" default action; a preference of "Off" does nothing).
- Double-tap (the legacy gesture) also fires the audio replay.
- Finger-only sessions never invoke the handler.
- Audio doesn't double-fire when squeeze + finger-tap occur in rapid succession.

If any of those fails on device, the fix is in `PencilReplayGate` (the decision) or the two `Coordinator.pencilInteraction` delegate methods (the forwarding).

---

### U10 — Accessibility audit *(CLOSED 2026-12-14)*

**Closed (David 2026-12-14).** The VoiceOver pass found nothing (2026-12-07). Switch Control and AssistiveTouch are N/A for the study build: a proctor sits with every child, the children trace with the Pencil or a finger, and no session runs with a switch or AssistiveTouch. The checklist below is kept as the record.

**Effort:** S–M · **Priority:** P3

**What's already done (on `main`).**
- Schreibqualität dimension rows collapse to one VoiceOver element per row ("Form, 78 Prozent") instead of three separate focuses.
- Reward badges, daily-goal pill, settings additions, celebration overlay all carry combined-element labels + hints.
- Sparkline view is `accessibilityHidden(true)`.

**What's still needed (real iPad with VoiceOver enabled).** [2026-11-01: the 2026-10-21 automated audit and #80 (see the two paragraphs below this list) settled the Dynamic Type clipping check and the "Weiter" focus-order question (moot in the study build). Only the human-only parts remain, flagged "Still needs a human" below: what VoiceOver actually speaks and in what order, the gear long-press under VoiceOver, Switch Control, and AssistiveTouch. The bullets are kept as the original checklist.]
- Walk every screen in VoiceOver order. Watch for skipped elements, misordered focus, ambiguous labels.
- Verify the order of focus in `SchuleWorldView` after a phase advance — does the "Weiter" button get focus before the celebration is announced, or vice versa?
- Switch Control routing — direct-phase dot taps need to be reachable via the switch.
- AssistiveTouch overlay — confirm the touch-handler hierarchy doesn't block AssistiveTouch's hit-testing.
- Dynamic Type stress test — the dashboard rows should not clip at the largest accessibility text size.

**Recommendation.** Schedule 2–3 hours with VoiceOver enabled on the iPad before submitting the thesis to anyone external.

**Automated audit, 2026-10-21 (iPad13,8, Debug-Study).** `PrimaeUITests/AccessibilityAuditUITests` runs `performAccessibilityAudit()` on every screen the study build compiles (tracing per phase, parent area, enrolment confirm and ready alert, the blocked-start gate on a fresh install) at the default and the largest accessibility text size, and records element order per screen. Fixed: the parent-area gear was exposed as an image, now carries the button trait (`WorldSwitcherRail.swift`). Moot in the study build: the "Weiter vs celebration" order (the celebration overlay is not compiled in) and the direct-phase dots (the direct phase does not run). Open, David's call: at the largest text size the "Neuer Teilnehmer" confirm in the parent area is unreachable (visual change; the rail's "Nächstes Kind" path works); whether the new-child toast is announced to VoiceOver; whether the gear gets an accessibility action, which would bypass the 2 s long-press gate. **Still needs a human on the iPad:** what VoiceOver actually speaks and in what order (the audit cannot confirm hidden elements are skipped), the gear long-press under VoiceOver, Switch Control and AssistiveTouch. Receipt: `wt-primae-audit-notes/lanes-2026-10-21/B/RECEIPT.md`.

**Follow-ups landed 2026-10-21 (#80).** The three open items above are settled. At the largest text size the "Neuer Teilnehmer" confirm is a sheet with its buttons pinned, so it is reachable (before/after screenshots in the receipt below). The new-child toast posts a VoiceOver announcement. The gear gets no accessibility action, so the 2 s gate stays; its hint now tells a VoiceOver user to double-tap and hold. The audit's guided trace now draws the letter along its real strokes (`LetterTracer`, #79), so the natural freeWrite screen is audited by assertion instead of best effort. **Still needs a human on the iPad:** what VoiceOver speaks and in what order, whether double-tap-and-hold opens the parent area, whether the toast announcement is heard, Switch Control, AssistiveTouch, and the full 2–3 hour walkthrough above. Receipt: `wt-primae-audit-notes/lanes-2026-10-21/F/RECEIPT.md`.

---

## 4. TECHNICAL DEBT

### D11 — Measurement-layer correctness residuals
**Effort:** S each · **Priority:** P1 for the two data-integrity items — all five now CLOSED

Found by the 2026-08-19 reconciliation; none of these was previously tracked.

1. ~~**Pre-enrolment filter guards only the raw rows.**~~ **CLOSED (`881116b`, 2026-09-03,
   found already merged to `main` — this entry was just never marked).** `ParentDashboardExporter
   .swift` now filters ONCE into `enrolledRecords` and every aggregate (`averageFreeWriteScore_<arm>`,
   `schedulerEffectivenessProxy_<arm>`, `letterByArm`, `letterByAudioArm`) reads that, never
   `snapshot.phaseSessionRecords` directly — see the `D11#1` comment at the filter site.
2. ~~**Scheduler proxy assumes array order is chronological.**~~ **CLOSED (this pass, 2026-09-04).**
   Both `ParentDashboardStore.schedulerEffectivenessProxy` and `ParentDashboardExporter`'s per-arm
   proxy now `.sorted { ($0.recordedAt ?? .distantPast) < ($1.recordedAt ?? .distantPast) }` before
   pairing consecutive records — see the `D11#2` comments at both sites.
3. ~~**Export failure policy is implemented but undecided.**~~ **CLOSED (2026-11-16).** The
   policy is recorded in `docs/DECISIONS.md`, "Export failure policy": the research export fails
   loud, the retained `Exports/` copy fails soft, and the destructive new-participant step is gated
   on the seal (R-050), not on an export, since #22 removed the per-child export. The original
   wording ("all three call sites", "gated behind a successful export") predates #22.
4. ~~**Golden-file export test.**~~ **CLOSED (2026-11-16,
   `ExporterGoldenFileTests.combinedCsvMatchesGoldenByteForByte`).** The real
   `ParentDashboardExporter.combinedDelimitedData` runs over a fixed, literal-only snapshot
   (`GoldenExportFixture`: three children covering every thesis and audio arm, a pre-enrolment
   row, a rejected r25 attempt, a cold pretest probe row, an enrolment-only dropout, with
   build/environment stamps) and is compared as raw bytes to `GoldenExportExpected.csv`, a
   checked-in Swift literal (no resource, so it also runs on the iPad); a second test
   (`goldenKeepsItsCoverage`) stops the golden being regenerated from a thinner fixture. The only
   machine-dependent byte was the `# timezone=` header, now injected through a `timeZone:`
   parameter (default `.current`, production output unchanged); no column is masked.
   `ExporterArmStratificationTests`' structural coverage stays alongside it. (The "DEFER 22"
   pointer resolved to nothing and was removed 2026-11-01.)
5. ~~**CoreML model is compiled at runtime.**~~ **CLOSED (`1d9ff92`, 2026-08-19).** The model
   moved to its own resource root (`PrimaeNative/MLResources/`) carrying `.process`, scoped
   away from the 87 identically-named `strokes.json` files under `Resources/`. Loader and test
   (`modelShipsCompiled`) both walk the same probe list. **Corrected 2026-11-18:** the runtime
   `compileModel(at:)` fallback this line described was DELETED in `d24899ac` (#139, audit
   R-098) — `LetterRecognizer.loadModel` now refuses a candidate that is not already compiled
   (`candidates.first(where: { $0.isCompiled })`), so a raw `.mlpackage` is unsupported, not
   merely unexpected.

---

### Direct-phase cut *(was headed "D12") — EXECUTED 2026-09-18; the 2026-09-16 "SUPERSEDED" verdict was itself superseded*
**Effort:** — · **Priority:** closed

This entry used to be headed "D12", which collided with a *different* `D12` in
`docs/DECISIONS.md` (the score composite's floor — an unrelated decision). The two files run
independent D-series, so the same number meant two different things depending which doc you were
in. Retitled 2026-09-16 to give the number back; the item itself is unchanged below.

**CORRECTED 2026-10-01.** The historical paragraph below was written 2026-09-16
and was true for two days. David re-ruled on 2026-09-18 — "the whole
tapping the points part should go" — and the cut is LIVE:
`LearningPhaseController.activePhases` filters `.direct` out of
`.threePhase` (`e77a96ff`), a session runs observe → guided → freeWrite,
and the export writes three rows per letter (one per scored phase).
`LearningPhase.direct` the CASE stays — it is `Codable`, stored rows
reference it, and `rawValue` ordering is relied on. `docs/DECISIONS.md`
D5 records the executed cut (the 2026-09-16 reversal is kept there as
history); the remaining lag is thesis prose — Ch.3 and Ch.6 still
describe four phases, and that move is David's.

*Historical, accurate 2026-09-16 → 2026-09-18, kept for the record:*
Closed, not deferred. `docs/DECISIONS.md` D5 locked the cut of the `direct` phase
(→ `observe → guided → freeWrite`) on a six-paper evidence read, but the cut was never executed —
`LearningPhase.swift:17` still declares `direct = 1` and the exporter deliberately iterates it.
David's ruling of 2026-09-16 keeps the four-phase flow and marks D5 **superseded** rather than
executing it: the app has shipped the Direct phase since `559a1df` (2026-04), Ch.3 and Ch.6 are
already written around the four-phase flow, and the pilot instrument is verified working on it.
Read D5 for the full reasoning and its blast-radius estimate. If the Direct phase turns out to
matter to the outcome, that is a finding for the main study, not a pilot blocker.

> Note for the next reader: the D8/D9/D10/D11 numbers also collide between this file and
> `docs/DECISIONS.md` (this file's D8 is the canvas redraw profile; DECISIONS' D8 is the primary
> outcome). Only the D12 collision is resolved here. Flagged, not fixed.

---

### SDK27 — iOS 27 SDK deprecation residue *(the deprecations moved 2026-11-24, lane SDK27; `docs/DECISIONS.md`, "SDK27")*
**Effort:** S · **Priority:** P3

A Debug-Study device build now prints no Swift deprecation warning in either target, `AudioEngine.swift`
included (interruptions from the iOS 27 didBecomeInactive / resumptionRecommendation pair through
`AudioSessionInterruption`; `connectNode` / `playAudio()`; `installAudioTap`).
**Done 2026-11-25: main-thread session calls and the QoS test warning** (DECISIONS "SDK27" item 8). Every
engine start goes through `EngineStartGate` (configuration off the main thread, then `activate(options:)`,
then the start), and the looping file uses `.dataRendered` (iPad probe: `.dataPlayedBack` raised the
priority-inversion warning, `.dataRendered` did not). The IO buffer is
set off the main thread too (in the gate's prepare before every activation, and on a route change through
`EngineStartGate.performSessionWork`). Device evidence: `/tmp/dd-sdk27-s5-results/final-targeted3.xcresult`,
eleven audio suites (incl. `IOBufferOffMainDeviceTests`), 113 tests, 0 failed, 0 skipped, `warningCount` 0,
empty runtime-issue summaries (no Hang Risk); mutation checks 5/11, 4/43 and 4/11 RED. What is left:
1. **A real interruption by another audio client: observed on the iPad 2026-11-29 (lane SIRI, below); a posted `recommendation=1` is not.** Until then: `SessionInterruptionUITests`
   raises Siri through `XCUIDevice.siriService` with `-popCapture` logging `session.inactive` /
   `session.resumption`, and attaches a tracing-screen screenshot; the "Enable UI Automation" passcode sheet
   stopped it (2026-11-24). Run it once with someone at the iPad, pull
   `Documents/popcap/sdk27siri-*/events.tsv` with `xcrun devicectl device copy from`, and check: a
   `session.inactive source=2` while sounding, the voice stopped, and resumption only after
   `recommendation=1`. → **2026-11-29 (lane SIRI):** observed. `XCUIDevice.siriService` does not reach the app (no `app.resign`, no `session.*` lines; same as 5ddbe541). A real Clock timer alarm does: `session.inactive source=2 reason=0` 1.14 s into the observe voice, `voice.interruption began intent=true` 0.12 s later, no `session.resumption` posted and no resume, then the voice sounds again in guided. `check_interruption_capture.py` GREEN. Not observed in a real interruption: a posted `recommendation=1` (covered by the forged-notification tests). `testSiriInterruptionIsLogged`, which passed while observing nothing, is removed (INTEG-R34); `testClockTimerInterruptsVoice` is the instrument.
2. **`UIRequiresFullScreen`: removed (protocol r30, David's ruling 2026-11-26, "Real fix + turn prompt").** All
   four iPad orientations are declared; the session is kept landscape at runtime (orientation lock) and a portrait
   or windowed scene holds it under the turn prompt. Zero build warnings. Re-run `SceneResizeUITests` on every
   iPadOS update of the study iPad; keep the iPad on Full Screen Apps (DECISIONS "Landscape without
   UIRequiresFullScreen").
   [2026-11-28: the F2 orientation-settle instrument (branch `t3/f2-scene-resize-orientation-settle`,
   `7d9f0c2c`, not on `main`) is retired: it settled a launch lock that r30 removed, and #157 (`6db1682f`)
   rewrote `SceneResizeUITests`. DECISIONS, same section, records what it was and what was not carried over.]
3. **By ear, in each arm (phoneme, spatial, silent), on the integration build.** Not possible from a seat;
   owned by INTEG's per-arm walk-through.

### T1 — Test-instrument residuals *(recorded 2026-11-16, after #113/#114; code in place and device-verified 2026-11-16)*
**Effort:** S each · **Priority:** P3

1. **`LiveSonificationOnsetDeviceTests.testTouchToOnsetPerArm` does not guard the output route.** It asserts the L4 bound (median touch → speaker onset ≤ 70 ms per arm) whatever `AVAudioSession.currentRoute` is; the route is printed (`route=`), never checked. The speaker figure adds the session's `outputLatency`, which on a Bluetooth A2DP route is far larger than on the built-in speaker, so the test can fail for the route, not the voice: relayed from the 2026-11-16 device run on AirPods, 193 ms (phoneme) / 180 ms (spatial). Fix: skip (`XCTSkip`, naming the route) unless the output port is the built-in speaker, so a red result means the bound, and a run on headphones reports a skip rather than a pass or a false failure.
   **Done (code):** `OnsetOutputRoute.skipReason` skips before measuring and again once the session is active; `OnsetOutputRouteTests` pins the decision. Device-verified 2026-11-16 (full `PrimaeNativeTests` green on the iPad, Release-Study): breaking the speaker-only check turns `OnsetOutputRouteTests` RED. **Residual CLOSED (2026-11-24, lane T1R):** the skip no longer needs AirPods to be checked. The per-arm run is a seam, `OnsetPerArmRun` (`LiveSonificationOnsetDeviceTests.swift`), with the session's output ports, output latency, format, the measurement and the settle injected; `testTouchToOnsetPerArm` runs it live against `AVAudioSession.sharedInstance()`, and `OnsetPerArmRunTests` (3 tests, normal suite) runs it on a stubbed route: a non-speaker route (A2DP, Headphones) skips before measuring; a route that is reported only after activation skips after the first arm; the speaker measures both arms and applies the 70 ms bound. Mutation-checked on the iPad (Debug-Study): deleting the first `XCTSkip` throw turns `OnsetPerArmRunTests` RED (3 tests, 2 failures, `testNonSpeakerRouteSkipsBeforeMeasuring`); deleting the second turns it RED (3 tests, 4 failures, `testRouteReportedOnlyAfterActivationSkipsAfterTheFirstMeasurement`); restored, the onset suites are GREEN (5 tests, 0 failures; speaker median phoneme 30.8 ms, spatial 15.8 ms). Receipts: `/tmp/dd-t1r/{r1,m1,m2}.xcresult`.
2. **`PhaseDotIndicator`'s Reduce Motion `onChange` (#114, F3) has no test.** `PhaseDotIndicatorTests` (`ChildFacingCountsTests.swift`) cover `dot(for:)`; the pulse stopping or resuming when Reduce Motion changes while the indicator is shown is view animation state, which nothing in either test target observes. Covering it means extracting the pulse decision into a value (the `CanvasDrawPlan` pattern, CLAUDE.md "Test Infrastructure" 3) and testing that.
   **Done (code), with audit F2:** `PhaseDotPulse.step`/`scale` decide the pulse for `onAppear` and `onChange`; `CanvasDrawPlan.ghost` and `TracingCanvasView.inkDrawOps` hand the canvas its ghost stroke and ink casing as values (`CanvasDrawnStyleTests`, `PhaseDotPulseTests`). Device-verified 2026-11-16: the plan's ghost stroke, the ghost opacity constant, casing width, casing-before-ink order, pulse scale, current-dot guard, the pulse's appear target and its Reduce Motion animation choice were each mutated on the iPad, and each mutation turned at least one of the two suites RED (7 tests ran in every round).

### R-014 — `StrokeMapping.map` scales the checkpoint radius by sqrt(w·h), the tracker by height *(recorded 2026-11-28; Done 2026-11-28; landed in #163 (`779c007a`))*
**Effort:** S · **Priority:** P3

**The divergence.** Two functions map a letter's bbox-relative strokes into a cell, and they scale `checkpointRadius` differently:
- `StrokeTracker.cellDefinition(from:glyphRect:)` (`PrimaeNative/Core/StrokeTracker.swift:215`) uses `checkpointRadius * gr.height`, the rule since protocol r16 (#90, `4ca16ee2`, audit B-2). This is the definition the scored trackers load: `TracingViewModel.reloadStrokeCheckpoints` (`TracingViewModel.swift:5129`). The guided checkpoints, the sound gate (`StrokeContext.swift:197`) and `formAccuracy` all read it.
- `StrokeMapping.map(_:into:)` (`PrimaeNative/Features/Tracing/StrokeMapping.swift:31-32`) still uses `checkpointRadius * (gr.width * gr.height).squareRoot()`, the pre-r16 rule the 2026-10 audit flagged as R-014 (a narrow I about 2.5-3x stricter than M).

**Who reads the sqrt radius on `main` (2026-11-28).** `StrokeMapping.map` feeds `mappedStrokes` (`TracingViewModel.swift:244`; the canvas's `gridCellStrokes` and `rawGlyphStrokes`, whose readers use the checkpoint positions, not the radius) and `applyCalibration` (`TracingViewModel.swift:4093`, which loads it into the tracker), whose only callers are in `StrokeCalibrationOverlay`, compiled out of the study build (`#if !STUDY_BUILD`, `StrokeCalibrationOverlay.swift:6`). So no study-build path is known to score with the sqrt radius today. The hazard is latent: one rule in two places, and a future reader of the mapped radius would get the old one. `StudyComparisonSettings.swift:368` still describes the sqrt rule as what the app does; that comment is stale for the scored path.

**The fix exists, unapplied.** Branch `t3/r014-checkpoint-radius-height`, `ab725b62` (2026-11-25, on `8bb28162`): `StrokeMapping.map` delegates to `StrokeTracker.cellDefinition`, so the two cannot disagree, and `StrokeMappingCacheTests` pins the height rule. It is not on `main`.

**Before applying it.** This is the scoring geometry: it touches the mapping every arm's tracker is built from. Apply it only under the careful-change procedure (CLAUDE.md, "Careful-change areas"): read `docs/LESSONS.md` on `StrokeTracker`, a full `PrimaeNativeTests` run on the iPad, `ScorerExactGoldenTests`, `StrokeGeometryGoldenTests` and the `LetterTracer` UI tests in every arm, and a mutation check of the new test. If the re-check finds any study-build reader of the mapped radius (the reading above says there is none), the change moves what a child is scored against, and it is a protocol revision with evidence, not a refactor.

**Done (code), 2026-11-28 (lane R014, branch `t3/r014` on `d46e9e23`):** `ab725b62` cherry-picked without conflict, so `StrokeMapping.map` delegates to `StrokeTracker.cellDefinition`, and the `StudyComparisonSettings` space caveat now names the height rule. Reader re-check with `STUDY_BUILD` on: every scorer reads `tracker.definition` (guided tracker, sound gate, `FreeWritePhaseRecorder`, `PhaseTransitionCoordinator`, `FreeWriteAttemptCheck`), which `reloadStrokeCheckpoints` loads from `cellDefinition`; the only tracker load from `StrokeMapping.map` is `applyCalibration`, whose callers are `#if !STUDY_BUILD`; the canvas, guide animation, observe audio and direct dots read positions or counts, never the radius. So this is a refactor, not a protocol revision. Device-verified on the iPad (Debug-Study): `StrokeMappingCacheTests`, `ScorerExactGoldenTests`, `StrokeGeometryGoldenTests` and `GlyphCellMappingGoldenTests` GREEN (19 tests in 4 suites); mutation (radius back to `sqrt(w*h)` in `map`) turns `StrokeMappingCacheTests` RED (5 tests, 1 failed). `StrokeTrackerRegressionGateTests` 5/5 before (`d46e9e23`) and after; timings within 10% (update clock 0.232 → 0.251 ms, CPU 5428 → 5440 kI), load/reset physical-memory delta 0 kB both times (the process peak, one sample, read 137725 → 157992 kB; `StrokeTracker.swift` is untouched). The full suite and the `LetterTracer` UI tests per arm belong to the integration run.

---

### D8 — Canvas redraw frequency profile
**Effort:** S (profile only) — could expand to M if a real bottleneck surfaces · **Priority:** P3

**Why deferred.** No measured evidence of a problem. On an M-class iPad it's probably fine; on an older iPad (A12 / iPad 8th gen) high-velocity drawing might drop frames because the freeWriteRecorder appends per touch event, the VM publishes the change, the canvas re-renders, the canvas re-builds the path, the GPU rasterises.

**What to do.**
1. Open Instruments → Time Profiler → run a guided session for ~30 seconds at high velocity.
2. Check the SwiftUI Update Profiler for `tracingCanvas` body invocations / second.
3. If sustained >60 invocations / sec, two cuts available:
   - Wrap static layers in `Equatable` subviews (glyph image, ghost lines, start dots only change when `currentLetterName` / `schriftArt` / `showGhost` / `phaseController.showCheckpoints` change). `.equatable()` lets SwiftUI skip body re-eval when those don't change.
   - Throttle recorder writes to ~30 Hz (every other touch event). Coalescing halves redraw count without the child noticing.

**Recommendation.** Don't pre-optimise. Profile only after a real classroom user reports lag or the device-test job reports a frame drop.

**Measured 2026-10-21 (iPad13,8, 120 Hz, Debug-Study, synthetic finger drags 150–3200 pt/s, N=50).** `TracingCanvasView.body` evaluations per touch event = **0** (live ink is read inside the Canvas closure), so the >60 body-invocations/s trigger above is not met and `.equatable()` layers would not help. The Canvas closure redraws once per accepted ink point, capped at the display rate (~120/s here, ≤60/s on a 60 Hz iPad), at ~1.5 ms per draw of the 8.3 ms budget, with 0 hitches over 25 drags. The metric to watch is Canvas draws, not body. Unmeasured: GPU raster time (no Instruments trace from a sandboxed seat), Apple Pencil input, and older iPads. Receipt: `wt-primae-audit-notes/lanes-2026-10-21/C/RECEIPT.md`.

---

### D9 — Renderer architecture open questions — SETTLED 2026-11-24

All four questions are decided, with evidence, in `docs/DECISIONS.md`, "Renderer architecture (ROADMAP D9)": ink widths are absolute points handed to the canvas as `CanvasDrawPlan.ink` (no visual change); a stroke keeps its touch-down device in both directions (protocol r28); no finger/Pencil tolerance split for the study; no glyph fade-out inside tracing. Kept as a stub because the D-number collision note above refers to it. Residual: the Q3 split is to be re-derived from the pilot's own rows if they show a device effect.

---

### D13 — Phoneme pitch-shift quality — SETTLED 2026-11-26 (protocol r31)

The phoneme arm's pitch shifter is TDPSOLA2 (`TDPSOLA2Options.production`), chosen from the iPad measurements because the blind rating could not separate the voiced candidates; evidence, trade-offs and gates in `docs/DECISIONS.md`, "Phoneme pitch shift: TDPSOLA2". [2026-11-28, protocol r33: `.production` adds items 11, 15 and 17 (the bench's C3d-C5-M17, item 17 ramped in over +400 .. +500 c); `docs/DECISIONS.md`, "Phoneme renderer R33 (C3d-C5-M17)".] The spatial carrier keeps the r28 output bit for bit. Residual: F at +600 c reads −0.68 dB on the device against ≤0.5 dB in the renderer, from the 44.1 → 48 kHz output conversion's roll-off, not from the shifter. [2026-11-28: the bake-off reports are in `docs/pitch-bakeoff/`. The candidates that lost (WorldRT, PitchBank) and the bench harness are not on `main`; they survive on branch `lane/pitch-bakeoff-close` (`0d12c736`) and as `docs/pitch-bakeoff/PITCH-close.patch`.]

---

### D10 — Self-hosted CI runner toolchain drift — CLOSED 2026-07-13 (obsolete, not fixed)

The job this item tracked no longer exists. `c673176` (2026-07-13) retired the self-hosted
MacBook jobs — "hosted macos-26 simulator matrix only" — eleven days after the 2026-07-02
re-break this section described. `grep -rn "self-hosted" .github/` returns nothing; the
workflow now runs `stroke_audit`, `xcode_test`, `study_build`. Kept as a stub because two
other docs still reference the removed `ipad-device-test.yml`
(`docs/APP_DOCUMENTATION.md:223`, `:1826`) and `docs/PROJECT_STATUS.md:31` still lists the
self-hosted runner as live. [2026-11-23: both now record the removal —
`docs/APP_DOCUMENTATION.md:227` and `:2168`, and `docs/PROJECT_STATUS.md:7`'s historical
banner; only that snapshot's body (`:51`) still lists the runner. `ios-build.yml` now runs
`stroke_audit`, `resource_presence`, `project_invariants`, `unwired_guards`, `xcode_test`,
`release_study_tests` and `study_build`, none self-hosted.]

**Consequence that outlives the item.** The on-device golden layer left open under the
CalibrationStore known-issue in §2 named this runner as its precondition. There is now no
device CI at all, so that work is not merely blocked — it needs re-scoping as a manual
on-device act (like the pilot artefact build in CLAUDE.md) or dropping.

---

## 5. POST-THESIS

These are worthwhile additions once the thesis ships. None of them is a thesis-blocker.

**Prerequisite for all of F1–F12, recorded 2026-09-13, UPDATED 2026-09-14:** the
casual `Debug`/`Release` path is paused, not deleted (`CLAUDE.md`, "The casual
path is paused") — CI no longer builds, tests, or compares it against study.
As of 2026-09-14 this went one step further: `STUDY_BUILD` is unconditional in
`Package.swift` (`CLAUDE.md`, "STUDY_BUILD made unconditional"), so the casual
configuration cannot even LINK anymore, not just "isn't exercised." Every item
below assumes a working casual build; restoring active casual CI is the first
act of resuming any of them, not a side effect of picking one up. Concrete
pieces of that restoration, already scoped so nobody re-derives them from
scratch:
1. Remove (or make conditional) the `.define("STUDY_BUILD")` swiftSettings
   entries in `Package.swift` (`PrimaeNative` and `PrimaeNativeTests` targets)
   — this is the actual gate now; without this step nothing else here matters.
2. Re-add a CI job/step that builds `Debug`/`Release` again (removed:
   "CONTROL B", "Build the normal build for comparison"; the identity-scan
   step's normal-side checks were rewritten to study-only, not just skipped —
   restoring the comparison means writing that half back, not un-skipping it).
   `CONTROL A` ("Debug-Study without the flag must FAIL to link") is also gone
   and would need re-adding IF the flag goes back to being conditional rather
   than unconditional — re-derive it from `CLAUDE.md`'s description of what it
   asserted, don't assume the old removed step can just be pasted back
   unchanged, since the mechanism it was guarding no longer exists in the
   same shape.
3. Flip the main `xcode_test` job's `-configuration Debug-Study` back to
   `-configuration Debug` (or whichever configuration makes sense at that
   point). The 2026-09-13 caution here — "12 of 72 test files construct
   non-study scenarios... may not even compile" — was checked directly on
   2026-09-14 and did NOT hold up: a full sweep found zero test-file
   references to any symbol `STUDY_BUILD` compiles out of the package, and
   no test constructs an unpinned `TracingDependencies()` that would
   inherit the compile-time default. That specific worry can be retired;
   re-verify quickly rather than re-deriving from scratch, since whatever
   code exists by the restoration date may have drifted from what was
   measured here.
4. Restore a second scheme if casual needs to coexist with study again.
   There is exactly one scheme now, `Primae` (2026-09-14) — the old
   `Primae` scheme, which pointed at casual Debug/Release, was DELETED
   (not renamed) once its Debug/Release link target stopped existing;
   `Primae-Study` was renamed to `Primae` to take its place. Restoring
   casual therefore needs a scheme recreated from scratch pointed at
   Debug/Release (e.g. `Primae-Casual` or similar — don't reuse the name
   `Primae` for it, that name now means "the one scheme," and re-splitting
   it back into two without a clearly different name is exactly the "which
   one do I pick" trap this collapse existed to close), not un-deleted.

### F1 — App Store readiness pass
**Effort:** L · **Priority:** P1 (post-thesis)

Privacy Manifest shipped 2026-07-07 (`UserDefaults` CA92.1 + file-timestamp C617.1 for the container writes; CoreML has no required-reason category, so nothing to declare there). `ITSAppUsesNonExemptEncryption=NO` shipped the same day. Remaining: app icon set at every required size. iPad screenshots (5–7 stills covering Schule / Werkstatt / Fortschritte / Eltern-Dashboard). Marketing copy in German + English. App Store Connect "Privacy Practices" section: "Daten werden auf dem Gerät gespeichert; keine Übertragung." TestFlight build with crash-reporting opt-in.

### F2 — Lowercase letters + diacritics complete
**Effort:** XL (subsumes T1's full-alphabet scope) · **Priority:** P1 (post-thesis if T1 ships demo set only)

26 lowercase + Ä Ö Ü ß as full citizens. ~30 letters × 2–3 hours each = 60–90 person-hours.

### F3 — CloudKit sync
**Effort:** L · **Priority:** P1 (post-thesis)

A child using the app on multiple iPads should see unified streak + progress. Implement as a CloudKit-backed sync that pushes `ProgressRecord` and `StreakRecord` snapshots after each phase completion. Privacy: zone-per-participant, no PII, opt-in at first launch. Depends on F1. (Scaffolding for this — `CloudSyncService` protocol + `NullSyncService` + `SyncCoordinator` — was removed from `main` to drop dormant code; reintroduce together with the real CloudKit conformer.)

### F4 — Teacher dashboard (multi-child)
**Effort:** L · **Priority:** P2

Per-classroom view that shows N children's progress side-by-side. Auth via "School Code" (a 6-letter shared secret per teacher). Read-only initially; later add per-child homework assignment. Depends on F3.

### F5 — Numbers + basic punctuation
**Effort:** M · **Priority:** P2

Add `0–9` and the period/comma/question-mark glyphs. Infrastructure is letter-agnostic; ~12 new bundled glyphs.

### F6 — Additional cursive scripts
**Effort:** L · **Priority:** P2

The `SchriftArt` enum has five cases; only Druckschrift (Primae) and Schreibschrift (Playwrite AT) are bundled. Add Grundschrift, Vereinfachte Ausgangsschrift, and Schulausgangsschrift once a license-compatible font ships. The code path is already in place — just unblock with font licensing.

### F7 — Apple Watch streak companion
**Effort:** M · **Priority:** P3

A single complication that shows the current streak. Tapping opens the Schule world. WatchKit extension + WCSession to read `streak.json` from the App Group. Depends on F1.

**Consequence of the 2026-09-07 study-build bundle-ID split (`CLAUDE.md`, "Study builds"): the App Group this item needs is scoped to the CASUAL app's bundle identifier (`com.flamingistan.primae`) only.** Study now ships under its own, separate `com.flamingistan.primae.study`, with no shared container between the two — verified, not assumed (see `CLAUDE.md`). Whoever builds this companion should create the App Group under the casual bundle ID and expect it to reach only the casual app's `streak.json`; it will not, and should not, see anything a study build wrote. That's correct, not a gap to close — a study instrument is deliberately isolated from the casual app's data.

### F8 — Mac Catalyst
**Effort:** M · **Priority:** P3

`Package.swift` already targets `macOS 15.0`. Polish keyboard mappings (arrow keys for letter nav, Return to advance) and ship a Catalyst build. Depends on F1.

### F9 — Localization beyond German
**Effort:** M · **Priority:** P3

Architecture is German-only by design (curriculum-specific). For German-speaking children abroad, English UI labels with German letter content might help bilingual classrooms. Wrap UI strings in `Localizable.strings`; ship `de` (canonical) and `en` (UI only — letter content stays German).

### F10 — Switch Control + AssistiveTouch overlay
**Effort:** S–M · **Priority:** P3

For motor-impaired children, expose the direct-phase dot tap as a Switch Control target and render a parallel "Switch Control hint" overlay that highlights the next-expected dot in high contrast.

### F11 — iOS 27 SDK move ✅ **DONE 2026-10-01**
**Effort:** S–M · **Priority:** was P1 (post-pilot; hard deadline if the App Store mandates the iOS 27 SDK)

**LANDED 2026-10-01.** `bin/toolchain.pin` is the single place the pin lives:
**Xcode major 27**, CI runner label `xcode-27`, deployment target 27.0.
Applied: `Package.swift` tools-version `6.3` → **`6.4`** (required — `.iOS(.v27)`
does not exist in 6.3; the compiler rejects the manifest), `.iOS(.v26)` →
`.v27`, all 12 `IPHONEOS_DEPLOYMENT_TARGET` `26.0` → `27.0`, CI
`runs-on: macos-26` → `xcode-27`.

**Both gates cleared, measured:**
- **CI availability** — `xcode-27` is the correct label (see the corrected note
  below; the earlier `macos-27` search was the wrong identifier).
- **Xcode 27 stability** — the `-O` gate, which was the real one. A
  `Release-Study` `-O` build SUCCEEDED on Xcode 27.2, and `PrimaeNativeTests`
  is green (1045 tests, 0 failed, 0 skipped) under the pinned config. This is
  the gate that mattered because swiftlang/swift#88173 is an `-O`-only inliner
  crash in exactly this project's configuration.

**⚠️ CONSEQUENCE: iOS 26 devices can no longer install this build.** The study
iPad runs iOS 27.2 (measured 2026-10-01), so the pilot is unaffected, but a
school iPad on iOS 26.x could not install it. Taken on explicit instruction
rather than derived — reverting is a separate decision, not a cleanup.

**Still true:** the pin is by MAJOR version, so it cannot distinguish 27.0
from 27.2, and this machine has both. Record the EXACT build with the
artefact (`build_study.sh` prints it on every run). Pin = what we accept; build
stamp = what actually ran.

**Historical — the gates as they stood when this was open:**

Per the 2026-07-07 readiness audit the app already satisfies both mandatory iOS 27 migrations (never used `UIDesignRequiresCompatibility`; pure SwiftUI App lifecycle), uses none of the reported deprecations (`UIScreen.main`, SceneKit), and no AVAudioSession / AVSpeechSynthesizer deprecations surfaced — `AudioEngine.swift` is unthreatened. [2026-10-14 correction: false under the iOS 27 SDK. `AudioEngine.swift:100-101` (`connect`), `:477` and `:589` (`play()`), `:156` and `:674` (`InterruptionType`) and `:686` (`InterruptionOptions`) are deprecated in iOS 27.0 (audit A1w-01..07, A2-sdk27-17; the warning list is the audit lane's build, not re-built here). The file stays frozen pending the D7 AudioEngine ruling. 2026-11-24: all moved under David's "nothing is off limits" ruling, lane SDK27; see DECISIONS "SDK27".] The move is therefore a toolchain bump, gated on:
- **Xcode 27 stability** — early betas crash the compiler; there is a known inliner crash with exactly our configuration, `-default-isolation MainActor` + `-O` (swiftlang/swift#88173). **Verify a Release build, not just Debug CI, before adopting.**
- ~~**CI availability** — no `macos-27` hosted runner and no Xcode 27 on the `macos-26` image yet.~~ **CORRECTED 2026-08-18: this blocker was false.** A hosted image labelled **`xcode-27`** has existed since **2026-07-16**. The 2026-07-07 gate searched for a `macos-27` label, which is not how the image is named, and the negative result was recorded as an availability blocker rather than as a failed search. Nothing was blocking CI adoption from 2026-07-16 onward. Lesson worth keeping: a gate that searches for the wrong identifier returns "absent" indistinguishably from "does not exist" — the same failure shape as the identity scan reading the wrong binary (`9b01dcd`).
- **Toolchain pin** — the operator decided on 2026-08-18 that Xcode 27 applies across every Apple project in the estate, pinned by MAJOR version (not exact build), with the pin living **in each repo** and this workstation authoritative, CI following. Recorded at homelab-architecture #624, `decisions/DECISION-LOG.md`, slug `xcode-27-toolchain-decision-2026-08-18` — read it there, not from a relay. Primae's pin shape is still to be chosen; `estate-app` #32 uses a `bin/toolchain.pin` data file plus a verify leg that reads it, which is one shape and not a mandate. Until a pin lands, the device procedure in CLAUDE.md is the only thing recording which compiler built a pilot artefact. [2026-10-14: the pin landed 2026-10-01 as `bin/toolchain.pin` (major 27, label `xcode-27`, target 27.0); CI reads it via `scripts/check_toolchain_pin.sh` (#48).]
- Optional modernization to fold in: Icon Composer layered `.icon` (current icon is the classic PNG light/dark/tinted set — still works) and a String Catalog if F9 localization happens.
- **Partial evidence toward the `-O` gate (2026-08-19, unrecorded until now):** this workstation
  measures Swift 6.4 / Xcode-beta, and PR #11 (`1df0feb`) reports a successful local
  `Release-Study` `-O` compile on Xcode 27 beta. That is one clean compile, not a cleared gate —
  swiftlang/swift#88173 is an inliner crash, so absence on one build is weak evidence.

### F12 — Xcode MCP bridge ✅ **ADOPTED 2026-10-01** *(was: declined 2026-08-15)*
**Effort:** S to adopt · **Priority:** P3 (post-pilot only)

**ADOPTED 2026-10-01** (commit `599436fb`, `.mcp.json` at repo root as the
conditions below require) — this entry said "declined" for weeks after that
commit landed, which is exactly the doc-currency failure this project keeps
measuring. Corrected here.

It is **already load-bearing**: the CLI is how the F11 pin was verified from a
Claude Code seat at all. Bare `xcodebuild` package resolution fails from this
seat (`permissionDenied`); `xcodebuildmcp` resolves, builds, and runs the full
suite successfully. See CLAUDE.md's superseded-block note.

How the conditions below are met:
- **Pinned to a named workspace/scheme, checked in** — `.mcp.json` is tracked at
  the repo root, not `~/.claude.json`. In practice every invocation passes
  `--project-path` / `--scheme` explicitly on the command line rather than
  relying on session defaults.
- **Reports which surface it built** — the CLI prints the derived-data path,
  selected tests, and result bundle on every run.
- **`xcodebuild` remains the documented fallback** — unchanged in CLAUDE.md and
  the workflows' own history.

Note the CLI is a *different* tool from the `xcrun mcpbridge` server in
`.mcp.json`; both are the "Xcode MCP bridge" this entry meant.
**Effort:** S to adopt · **Priority:** P3 (post-pilot only)

An Xcode MCP bridge would let a session drive builds / tests / simulators directly instead of shelling out to `xcodebuild`. **Declined for now**, and the reason is structural rather than a matter of taste: this project exposes **two build surfaces** — the SPM package (`Package.swift` → `PrimaeNative`, where `PrimaeNativeTests` actually lives) and `Primae/Primae.xcodeproj` (three schemes) — and a bridge binds to one workspace at a time. A bridge pointed at the wrong surface reports green for a target nobody meant to validate, and that failure is silent: a green is a green. Not an acceptable risk while the study configuration is frozen and heading into device validation, where a false green propagates straight into the pilot.

Conditions for revisiting, after the pilot has run:
- The bridge can be pinned explicitly to a named workspace **and** scheme, and that pin is checked in — not inferred per session.
- It reports which surface it built, in its output, on every invocation.
- The `xcodebuild` invocations in this file and CLAUDE.md remain the documented fallback, so a bridge failure degrades to the known-good path.

**If adopted, it must be declared in a tracked `.mcp.json` at the repo root — never in `~/.claude.json`.** A user-level registration is invisible to the repo, unreviewable in a diff, and would not travel with a fresh clone: two sessions on the same commit could then be validating different targets with no record of the difference.

### F13 — Phoneme recordings, full alphabet *(moved from §1 P6, 2026-09-14 — pilot subset already shipped, see H5 §2)*
**Effort:** XL (recording + voice direction work) · **Priority:** P1 (post-thesis, i.e. once casual resumes — see this section's prerequisite note above)

Phonemic awareness (Adams 1990) predicts later reading acquisition; pairing handwriting practice with the *sound* the letter makes (`/a/` as in *Affe*) instead of just its name (`/aː/`) is curriculum-aligned for German Volksschule. This is why the item carries a thesis-strength P1 even though it's post-thesis-timed: it's not polish, it's the casual app's version of a feature the pilot already validates on its 5-letter subset.

**Already in code (on `main`), pilot-proven:**
- `LetterAsset.phonemeAudioFiles: [String]` — populated by `LetterRepository.partitionPhonemeAudio` from the bundle scan.
- `enablePhonemeMode: Bool` UserDefaults toggle, threaded through `TracingDependencies` and the VM.
- All 7 audio call sites routed through `activeAudioFiles(for:)`. Toggle-on with no phoneme recordings → silent fallback to letter-name set — so an incomplete recording set degrades safely rather than breaking.
- SettingsView "Lautwert" section with the toggle + Adams 1990 caption.

**What's still needed, once casual CI resumes:**
1. **Audio recordings**, convention `<base>_phoneme<n>.<ext>` per Appendix C in `docs/APP_DOCUMENTATION.md`, three takes per letter, 30 letters. Only `_phoneme1` exists so far, and only for the 5 pilot letters (`ls PrimaeNative/Resources/Letters/{A,F,I,L,M}/ | grep phoneme`, 2026-09-14) — takes 2/3 for those 5, and all three takes for the other 25, are open.
2. Per-letter IPA target table is in Appendix C; the recording procedure (no-schwa Anlaut articulation, D6 stop-consonant handling, checklist) is in `docs/SOUND_PRODUCTION_SPEC.md`. Clean-up (trim silence, normalise to -16 LUFS, export at 44.1 kHz mono) is the per-file labour.
3. **Bundle wiring.** Drop the files into `PrimaeNative/Resources/Letters/<base>/`. Repository scan picks them up automatically; no Swift code changes required — reconfirmed by the pilot subset landing with zero code changes.
4. **Verification checklist** (in the appendix): toggle on → tap → phoneme plays; two-finger swipe cycles through takes; toggle off → name resumes.

**Citations.**
- Adams, M. J. (1990). *Beginning to Read: Thinking and Learning about Print*. MIT Press.
- Krech, E.-M. et al. (2009). *Deutsches Aussprachewörterbuch*. de Gruyter.

---

## Recommended ordering for the next sprint

The at-a-glance table at the top of this file is the authoritative version. Repeated here as a flow:

1. **U5 device validation** — single iPad session: 30 minutes for the squeeze and double-tap check with a squeeze-capable Pencil (Pencil Pro; the squeeze is wired since `8bb28162`, #154, and a study build plays no replay by design, see U5). (U10 left this item on 2026-12-14: the VoiceOver pass found nothing on 2026-12-07, and Switch Control and AssistiveTouch are N/A for the study build, David 2026-12-14.) Get these out of the way before a thesis reviewer ever opens the app.
2. **r18 try-out** (the r17 LOOPX check closed on the device 2026-11-29, see the r17 LOOPX row) — on the current build, both sound arms; a try-out runs before a child's first row, because the Vergleichsmodus locks after it (r27).

The SDK27 residue (a real interruption by another audio client) left this list on 2026-11-30: lane SIRI observed one on 2026-11-29 (SDK27, §4, item 1).

P6's pilot-blocking piece shipped 2026-09-14 (H5) and is off this list; its full-alphabet remainder moved to F13, §5, post-thesis.

**D8 canvas redraw profile** was measured 2026-10-21 (zero body re-evaluations per touch; nothing to optimise) and is off the tables. **D9** was settled 2026-11-24 (`ebfbfe0f`, #153). **F1–F13** are post-thesis full features.

---

_Update this file by removing rows as they ship, not by adding ✅ markers — the deferred / open list should always read as a forward-looking work log. Shipped items live in commit history._
