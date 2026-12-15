# Decisions — Primae pilot study

**Purpose.** The single decision ledger for the pilot study: locked decisions, open design decisions (D-series), their evidence bases, and the design constraints that govern them. Read this for *why* the pilot is shaped the way it is.

Companion docs: `docs/ROADMAP.md` holds the *work* (pilot freeze items H1–H6, known issues/residuals); `docs/PROJECT_STATUS.md` holds the *capability census*; `docs/SOUND_PRODUCTION_SPEC.md` holds the sound-asset *production procedure*. This file holds *decisions*. (Consolidated from the former `PILOT_READINESS.md`, 2026-06-20.)

**Study design (locked 2026-05-29; third arm redesigned 2026-07-06; sound and voiceover revised 2026-10-04).** Three-arm between-subjects pilot: phoneme sonification / spatial sonification (pen position → pitch + pan on a neutral carrier; supersedes the engagement-matched arbitrary-sound arm, see D2) / silent control. N≈40 kindergarten/Vorschule. Single session 10–20 min. In the sound arms, writing produces the arm's sound in every TRAINING writing part, including free-writing (D14), and the sound plays for the whole observe animation; the final test (r27) is sound-off in every arm (the cold probes were sound-off from r12). From r26 the pen's height pitches both sound arms. The silent arm writes in silence throughout. All arms hear the same voiceover (D15). Framed as a pilot throughout. *(Header brought current 2026-09-04; it had still named the arbitrary-sound arm. Revised 2026-10-04: it had said "Sound-off post-test". Revised 2026-11-23: it had said the outcome passes sound, and named pitch for the spatial arm only.)*

**Governance (David, 2026-05-30).**
- No in-app consent / minor-assent UX required; KUG ethics does not require committee approval for this pilot. → consent UX is NOT a freeze item.
- All design decisions are David's; supervisors expected to follow sound reasoning (no external approval gate). Quality control is the soundness of the design itself — there is no committee backstop, so the reasoning must hold.

---

## The governing constraint (from the thesis prose, §2.6)

The thesis commits the app's audio to four things and **deliberately leaves the acoustic coupling parameter unspecified**: content = the **phoneme**; timing = **during tracing / real-time / continuous**; coupling = **to the movement of the trace** (parameter unnamed — "velocity-coupled" was deliberately edited out to "trace-coupled"); form = **Anlaut/no-schwa** (sustained continuants, clean-burst stops).

**The load-bearing constraint (§2.6, the matching discipline):** for the phoneme-vs-arbitrary contrast to isolate phonemic content, the phoneme arm and the arbitrary-sound arm must be **matched on every property of the audio — timing, and in particular any coupling of the sound to the movement of the trace — so the only difference is whether the sound is the letter's phoneme.**

Implications:
- Whatever the coupling is (current rate+pan, or rate+pan+pitch), it must run through the **same shared code path** for both the phoneme and arbitrary arms. The app's architecture already supports this: both arms call the same `setAdaptivePlayback`; only `activeAudioFiles(for:)` returns different files. The shared-path architecture and the matching discipline align perfectly.
- The silent arm has no audio regardless.

---

## Locked decisions

- **D1 — Arm structure: audio-only-varies.** Every participant gets the SAME pedagogical flow; the three arms differ ONLY in audio (phoneme / spatial / silent — the middle arm was arbitrary-sound until 2026-07-06). NOT a crossed pedagogical×audio design. Simplifies the arm build to swap-enum + branch-audio.
- **D5 — `direct` phase: CUT (move to three-phase `observe → guided → freeWrite`). RULED 2026-09-18 — the cut is EXECUTED.** David: *"The whole tapping the points part should go."* `LearningPhaseController.activePhases` excludes `.direct` for `.threePhase`, and `advance` walks the active list rather than `rawValue + 1` (those two agreed only while every phase was active). The `LearningPhase.direct` CASE REMAINS — it is `Codable`, stored rows reference it, and `rawValue` ordering is relied on — but no session runs it.

  **HISTORY, kept because a log is a log.** Originally decided on a six-paper both-sides evidence read (see "Evidence base for D5"); carried since 2026-09-04 as "decided, NOT executed". **2026-09-16: SUPERSEDED — the four-phase flow is KEPT.** That entry closed the fork by keeping the app as built: Direct had shipped since `559a1df`; two thesis chapters (Ch.3 §"The learning flow", Ch.6 §"Randomisation and apparatus preconditions") were already written around four phases; the instrument was verified on that flow; and — still true, and unaffected by the cut — the traced process measures (stroke count, order, reversed-direction) are provably uncontaminated by Direct-phase tapping, because `tapDirectDot` never touches `activePath`, `freeWriteRecorder` or `RawTraceStore`.

  **THE 2026-09-16 ENTRY NAMED ITS OWN COST, AND THAT LIST IS NOW THE WORK.** It wrote that executing the cut "would mean ~12 Swift files, two docs, and tests, plus rewriting Ch.3 and Ch.6, then re-verifying the instrument." Executed and measured 2026-09-18:
  - **The export is THREE rows per letter, not four.** `PhaseTransitionCoordinator` writes one row per SCORED phase, so no `direct` row is written for any letter in any arm. This is an analysis-shape change and three test files pinned the old count.
  - **D12's mathematical floor of 0.5 is now 1/3** — with three phases only `observe` scores an unconditional 1.0.
  - **`ThesisCondition.threePhase.displayName` read "Vier Phasen"** while the flow ran three. Corrected.
  - **Ch.3 and Ch.6 still describe the four-phase flow.** NOT YET MOVED — this is the outstanding thesis work the cut implies, and the same class as the glissando: the code changed first, the prose must follow.
  - Dead-but-kept until 2026-12-14, then DELETED as unreachable (COVGAP11: `DirectPhaseDotsOverlay`, `PulsingDot`; COVGAP12: `tapDirectDot` and the view model's direct-phase state (`directTappedDots`, `directPulsingDot`, `directNextExpectedDotIndex`, `directArrowStrokeIndex`, `LetterCell.directTappedDots`, `multiCellActiveFrame`); last present at `cabe0937`). The `.direct` case and the `.direct` branches of `isTouchEnabled` / `showCheckpoints` / `useCheckpointGating` remain.

- **D8 — Primary accuracy outcome: order-invariant spatial deviation
  via STROKE CORRESPONDENCE, not shape normalisation and not discrete
  Fréchet on a concatenated path.** **REDEFINED 2026-10-05 (protocol
  revision 6): the distance is now measured AFTER a translate +
  uniform-scale fit of the drawn letter's bounding box onto the
  reference's — read "Redefinition 2026-10-05" at the end of this entry
  before acting on the paragraphs below, which record the 2026-09-04
  design.** SUPERSEDES an earlier same-day
  design (symmetric Hausdorff over the whole trace, `da83821`–`b9f9d16`)
  that was itself a correction of the original primary outcome (raw
  discrete Fréchet over the whole concatenated trace, which penalised a
  spatially correct letter traced in an unusual stroke order).
  Two shape-normalisation approaches were explicitly REJECTED for this
  outcome: Procrustes analysis (rotation/scale fitting) and whole-trace
  Hausdorff. Reasoning: scale and rotation are already controlled by
  this task's design — a fixed reference and a defined canvas — so
  normalising them buys nothing, and rotation-invariance is actively
  WRONG here (a letter drawn upside down is an error, not a nuisance
  parameter to fit away). Whole-trace Hausdorff was order-invariant at
  the point-cloud level but still discarded stroke IDENTITY entirely —
  it could not distinguish "every point is near some reference point"
  from "each of MY strokes corresponds to one of THE REFERENCE's
  strokes," which is the invariance this study actually needs.
  The outcome measure is now `StrokeProcessMeasures.spatialDeviation`
  (`StrokeProcessScorer.analyze`): each traced stroke is matched to its
  best-fitting reference stroke — order-invariant by construction, since
  matching decides pairing, not arrival order — then discrete Fréchet
  distance (Eiter & Mannila 1994) is measured WITHIN each matched pair.
  The primary outcome is the mean of the matched pairs' distances.
  Fréchet is NOT retired by this redesign — its earlier "concatenated
  whole path" application is; the algorithm itself is now the
  within-pair engine.
  ONE computation now produces the primary AND the process secondaries:
  the recovered pairing IS `strokeOrder` (comma-joined matched-reference-
  stroke indices, e.g. "1,0" for a reversed-order two-stroke letter,
  with "-" for an unmatched extra stroke); a stroke-count mismatch
  (more or fewer traced strokes than the reference) IS `strokeCount`
  compared against the reference's own per-letter count; and per-pair
  orientation choice (each candidate pair tried both directions, cheaper
  wins) IS `reversedStrokeCount` — direction handled IN the pairing
  decision, not normalised away, because a reversed stroke is a process
  finding worth recording, not noise to erase from the distance.
  `PhaseSessionRecord.frechetDistance` (the RETIRED whole-path secondary
  from the previous design) stays declared and Codable for backward
  compat but is never populated going forward — the sequence signal it
  used to approximate is `strokeOrder`/`reversedStrokeCount` directly
  now, which is exact rather than an inflated-distance proxy.
  LITERATURE: "stroke correspondence search" is the established term in
  the handwriting-RECOGNITION literature (not morphometrics, which
  doesn't treat this problem) — Kaneko et al.'s stroke-order-free/
  stroke-number-free method (USPTO 5,796,867), surveyed in "Comparative
  performance analysis of stroke correspondence search methods for
  stroke-order free online multi-stroke character recognition" (Front.
  Comput. Sci., Springer), which names five representative methods
  (cube search, bipartite weighted matching, individual correspondence
  decision, stable marriage, deviation-expansion). Bipartite weighted
  matching is the Hungarian/Kuhn-Munkres assignment algorithm; unequal
  stroke counts are the linear sum assignment problem with error-
  correction (LSAPE).
  SIMPLIFIED deliberately for this domain: exhaustive search over the
  small assignment space (bundled Latin letters have at most a handful
  of strokes) replaces the Hungarian algorithm — same optimum, no new
  dependency, runs once per phase completion, not per frame. Matching is
  FORCED to maximum cardinality (exactly `min(traced, reference)` pairs)
  rather than using LSAPE's tunable null-match cost — this domain has no
  calibration evidence for such a threshold, and the count difference
  alone already reports extra/missing strokes.
  Implemented: `14e20ff` on `feat/order-invariant-primary-outcome`,
  full rationale in `StrokeProcessMeasures.swift`'s header.

  **Note 2026-10-04 (D14):** D8's measure is unchanged. In the phoneme
  and spatial arms the outcome passes it scores are produced with the
  arm's sound present: the silent-arm return is the only arm check
  before the coupling (`TouchDispatcher.swift:355-358`), and a probe
  whose arm recording is missing is refused
  (`TracingViewModel.probeArmAudioMissingReason`,
  `TracingViewModel.swift:2058`, checked at `:2042`).
  Rationale: not recorded (David, 2026-10-05); decision stands as ruled.

  **Redefinition 2026-10-05 (David's ruling; protocol revision 6) — the
  primary outcome is position- and size-free.** David, 2026-10-05,
  after his own test of the pilot build ("the letter still has the
  mask"): the letter's mask must go; *"it must be tracked wherever on
  the screen it is drawn and can it then be compared to an ideal letter
  drawing of the same letter for scoring."* No further rationale is
  recorded.
  - **What the measure is now.** Before the stroke-correspondence search,
    the drawn points are mapped by ONE translate + UNIFORM scale that fits
    the bounding box of the drawn strokes onto the bounding box of the
    reference strokes: centres aligned, scale `s = min(ref.w / drawn.w,
    ref.h / drawn.h)`, aspect kept, no rotation
    (`StrokeProcessScorer.fitToReference`, `StrokeProcessMeasures.swift:233`,
    applied at `:192`). The pairing, the within-pair discrete Fréchet
    distance and the mean over matched pairs are unchanged
    (`correspondence`, `:260`). Rotation is still not normalised: an
    upside-down letter remains an error. **r27 adds a horizontal shear
    within ±15° to this fit (`spatialFitShearDegrees`); see Protocol
    revision 27, "Slant is not an error".**
  - **Degenerate input.** An axis whose extent is ≤ 1e-6 on either side
    (a straight vertical or horizontal stroke, or such a reference) is
    left out of the scale and the fit uses the other axis; with no
    fittable axis the scale is 1 (translation only). A drawing whose
    larger extent is below 2% of the canvas (`scribbleExtent`, `:218`;
    ≈25 pt on the study iPad; ruled 2026-10-05) is moved but NOT scaled,
    so a tap or scribble is not inflated to letter size. Empty input and
    a trace with no stroke of ≥ 2 samples still return nil. No division
    by a degenerate extent, so the fit cannot produce NaN.
  - **LIMITATION, stated plainly.** The fit uses the bounding box of ALL
    drawn strokes, as ruled. A stray mark far from the letter widens that
    box, so the fit for the WHOLE attempt is distorted — every matched
    stroke is scaled and moved by it, and the attempt scores worse than
    the letter alone would — even though the stray stroke itself stays
    unmatched and does not enter the average. Pinned by
    `StrokeProcessMeasuresTests.extraTracedStrokeIsUnmatched`.
  - **Secondary.** The unnormalised distance — exactly the pre-r6
    primary — is kept as `spatialDeviationRaw`
    (`StrokeProcessMeasures.spatialDeviationRaw`, solved by its own
    assignment at `:206`; `PhaseSessionRecord.spatialDeviationRaw`,
    `ParentDashboardStore.swift:142`; exported as the LAST CSV column,
    `ParentDashboardExporter.swift:238`, value at `:335`). The process
    secondaries (`strokeOrder`, `reversedStrokeCount`) come from the
    fitted pairing. *[Correction 2026-10-14, as of `60e8b805`: no longer the
    LAST column. Protocol revision 8 (#47) appended 28 columns after
    `spatialDeviationRaw` (`ParentDashboardExporter.phaseRowAppendedColumns`,
    `participantId` … `deviceModel`); the file:line anchors in this entry have
    moved.]*
  - **Score and stars.** `formAccuracy` reads the same fitted distance
    (`FreeWriteScorer.swift:205`), so the free-writing score and the stars
    derived from it are position- and size-free too (ruled 2026-10-05:
    the score uses the normalised value, same as the primary outcome).
  - **What it supersedes above.** "scale and rotation are already
    controlled by this task's design … so normalising them buys nothing"
    — superseded for translation and scale; rotation unchanged. "position
    and scale are meaningful here" (`StrokeProcessScorer.analyze` doc, before r6)
    — now true of `spatialDeviationRaw` only.
  - **Data.** `spatialDeviation` changes meaning at revision 6: rows with
    `protocolRevision` < 6 (or empty) carry the unnormalised distance and
    no `spatialDeviationRaw`. Read `protocolRevision` before pooling.
  - **Pinned by** `StrokeProcessMeasuresTests` (`offsetLetterIsFitted`,
    `scaledLetterIsFitted`, `stretchedLetterKeepsItsError`,
    `upsideDownLetterIsAnError`, `letterIIsFitted`,
    `zeroWidthReferenceFitsOnHeight`, `tinyScribbleIsNotInflated`,
    `zeroLengthStrokeIsFinite`, `fitWithoutAFittableAxisTranslatesOnly`),
    `MeasurementLayerTests.offsetIsFreeInThePrimaryAndCostsInTheRaw` and
    `.spatialDeviationRawReachesStoreFileAndCSV`, and
    `PhaseRecordAttachmentTests.freeWriteRowCarriesAllNineMeasurementFields`.

- **D9 — Pre-task sound-arm demonstration: both arms taught, not
  matched in form.** **THE SPATIAL DEMONSTRATION'S FORM IS SUPERSEDED —
  RULED 2026-09-18; read "Correction 2026-09-18" at the end of this entry
  before acting on the arm description below. The spatial arm plays a
  STEADY CARRIER, not the sweep described here.** **THE STEADY CARRIER
  IS ITSELF REVERSED 2026-10-05 (protocol revision 5): the observe sound
  now tracks the animated dot — read "Reversal 2026-10-05" at the end of
  this entry.** Both sound arms
  (`.phoneme`, `.spatial`) get a
  brief, scripted demonstration immediately before the tracing task
  begins for each letter — not audio-coupled to the child's own trace.
  The `.phoneme` arm gets a sound-letter exposure: the letter's own
  phoneme, played once. The `.spatial` arm gets an axis demonstration:
  a scripted pitch/pan sweep across the FULL canvas range (independent
  of the specific letter's own stroke shape, so every participant hears
  the same full-range sweep regardless of which letter loads first).
  Both are capped by the same 2.0 s window
  (`PreTaskDemonstration.duration`) and run through the same code path
  (`TracingViewModel.armPreTaskDemonstration`).
  The `.silent` arm gets NO audio added — but NOT nothing: the
  ghost-letter animation (`LetterAnimationGuide` /
  `AnimationGuideController`) that already precedes tracing in every
  arm, unchanged, IS its matched non-auditory equivalent. Every arm
  already got the same visual demonstration, of the same duration,
  before this change; the sound arms now layer their own scripted sound
  onto that same window, and silent doesn't.
  THE REASON THE DEMONSTRATION EXISTS AT ALL (unchanged by the
  2026-09-14 correction below, and still doing real work): a
  demonstration can INSTALL a crossmodal mapping rather than reveal one
  that was already there. If only one arm's tracing-task audio had been
  preceded by a demonstration, that arm's later coupling wouldn't just
  be "the arm's sound" — it would be "the arm's sound, already taught."
  That would confound the arm contrast with having been taught, not
  with what the sound itself is.

  **Correction 2026-09-14 (supervisor ruling, Option C) — "matched in
  duration and form" was the wrong specification; the implementation
  was not wrong.** Found by cross-checking the implementation against
  the thesis's stated symmetry claim, not the reverse: the code was
  read first (`PreTaskDemonstration.swift`,
  `TracingViewModel.armPreTaskDemonstration`), the five delivered
  phoneme recordings were measured directly (1.965–2.000 s, varying by
  letter because each is a real spoken instance of that letter's own
  phone), and only then was the thesis checked against those two facts
  — where "matched in duration and form" turned out to describe
  neither the code's guarantee (duration only) nor the audio (which
  cannot be form-matched without ceasing to be phonemic).
  - **Why they differ.** The two demonstrations do different jobs. The
    spatial demonstration exists to teach a mapping the child has no
    other way to infer: pen position maps to pitch and pan only
    because the pilot invented that mapping, so the demonstration must
    show the mapping's full range — which is why it is scripted,
    synthetic, and identical in shape on every letter. The phoneme
    demonstration exists to present the letter-sound pairing the study
    trains: the letter's own phoneme, spoken once, the same stimulus
    (modulo natural recording variation) the child hears coupled to
    their own trace immediately after. Forcing the phoneme
    demonstration into the spatial demonstration's shape — synthetic,
    uniform, identical regardless of letter — would mean replacing or
    distorting a real spoken sound to hit a shape, which manufactures
    exactly the kind of unnatural stimulus the phoneme arm exists to
    avoid. Forcing the spatial demonstration into the phoneme
    demonstration's shape — one static instance rather than a swept
    range — would stop it from demonstrating the mapping at all.
    Matching them in form was never achievable without breaking the
    thing each one exists to do.
  - **What survives.** The finding behind D9 — a demonstration can
    install a mapping rather than reveal one — still holds, and it is
    still what the demonstration is for: it is why BOTH sound arms get
    one, not only the arm whose mapping needs teaching. What the
    finding requires is that neither arm is uniquely taught; it does
    not require the two demonstrations to be identical in shape. "Both
    arms receive a demonstration, so neither is singled out for having
    been taught" is the operative claim now. "Matched in duration and
    form" is retracted as its restatement — duration alone is still
    true by construction (see above); form is not, and was never the
    part doing the work.
  - **The residual, disclosed, not dismissed.** The two sound arms'
    demonstrations differ from each other in duration and structure:
    the spatial sweep is fixed and synthetic, identical regardless of
    letter; the phoneme exposure is a real spoken recording whose
    natural length varies letter to letter (1.965–2.000 s measured) and
    is capped to the same nominal window, so its precise temporal shape
    is not uniform the way the sweep's is. This sits beside the
    C2-1 asymmetry below (the silent arm gets no demonstration at all)
    as a second, distinct asymmetry — both intrinsic to what each arm's
    manipulation actually is (a taught synthetic mapping vs. a trained
    natural sound vs. no sound), and neither is claimed to be
    controlled. State both in thesis Ch.6 §Threats to validity beside
    the acoustic-matching asymmetry (thesis ledger T2), as one
    paragraph's two halves, not as a solved problem.

  NOT trace-coupled: driven by a fixed scripted timeline
  (`PreTaskDemonstration.axisSweep`, or a single phoneme play), never
  by `TouchDispatcher`'s live-touch coupling — a distinct mechanism
  from the §2.6-governed tracing-task coupling. Cancelled the instant a
  real touch begins (`TouchDispatcher.beginTouch` →
  `TracingViewModel.cancelPreTaskDemonstration()`), so a scripted demo
  point is never still writing to `setAdaptivePlayback`/
  `setSpatialPitch` once the child's own trace starts driving them.
  Pilot-only: gated on `studyMode`, the same gate H2.1 uses to force
  phoneme content — casual, non-study sessions are unaffected.
  No new persisted field: this is real-time playback only, nothing is
  recorded to `PhaseSessionRecord` / the CSV export for it.
  Implemented: `PreTaskDemonstration.swift`,
  `TracingViewModel.armPreTaskDemonstration`, wired at both of
  `load(letter:)`'s fresh-letter entry points (`.observe` and
  direct-to-`.guided`); deliberately NOT wired at the H6 post-test
  freeWrite entry (`startPostTest`) — reaching that letter at all is a
  cold, untrained probe, and a demonstration would train the very thing
  the probe depends on not having happened.

  - *Limitation recorded 2026-09-05 (supervisor ruling C2-1), extended
    2026-09-14.* The silent arm receives no demonstration because it
    has no mapping to demonstrate; a blank interstitial would be a
    confound, not a control. All three arms therefore differ from each
    other in what precedes the tracing task: two get an
    interaction/exposure period the third does not, and — per the
    2026-09-14 correction above — the two that do get one differ from
    each other in it. Stated together in thesis Ch.6 §Threats to
    validity beside the acoustic-matching asymmetry (thesis ledger T2).
    No time-on-task cost: the demonstration is layered inside the
    observe window (two guide-dot cycles, 5–11 s on A F I L M) that
    every arm runs identically.

  **Correction 2026-09-18 (David's ruling) — THE SPATIAL SWEEP IS OUT;
  the spatial arm now plays a STEADY CARRIER for the same 2.0 s
  window.** David: the glissando "was just distracting not helping",
  and **the study contrasts SILENCE vs LETTER-UNRELATED SOUND vs
  PHONEME.**
  - **Why the sweep had to go.** Under that contrast the sweep was not
    serving the symmetry it was written for — it was breaking it. The
    phoneme arm's demonstration is a pure EXPOSURE: here is the sound,
    and nothing beyond it. The sweep made the spatial arm's
    demonstration a MAPPING LESSON — a different KIND of event rather
    than the same event with different audio. A steady carrier for the
    same two-second window is the matched demonstration the contrast
    requires: each arm presents its own sound, for the same length, and
    teaches nothing beyond it. This supersedes in part the 2026-09-14
    correction above, whose "the two demonstrations do different jobs"
    reasoning rested on the spatial demonstration's job being to teach
    the mapping.
  - **What changed in code.** `6fb7233` removed the scripted sweep.
    `PreTaskDemonstration.axisSweep` survives ONLY behind
    `StudyComparisonSettings.spatialAxisDemonstration` — OFF by default,
    matching the ruling — as a researcher affordance for hearing the old
    behaviour, NOT as an open protocol question. At that default the
    `.spatial` branch runs the carrier at fixed rate, centre pan and
    zero pitch offset for the full window
    (`TracingViewModel.armPreTaskDemonstration`).
  - **The demonstration still exists, and for the same reason.** A
    demonstration can install a mapping rather than reveal one, so both
    sound arms get one and neither is uniquely taught. What the ruling
    removes is one arm's demonstration TEACHING the very mapping it is
    meant to make legible; the exposure frame is now the operative one
    for both sound arms.
  - **The residual, restated.** The "residual, disclosed" paragraph
    above describes the spatial side as "fixed and synthetic ... the
    sweep's". That no longer matches the delivered stimulus. The two
    sound arms still differ from each other — a real spoken recording
    with natural length variation capped to the window, versus a
    synthetic carrier held steady — and that remains a disclosed,
    uncontrolled asymmetry, but it is no longer the sweep-versus-
    recording asymmetry. Ch.6 §Threats to validity must be updated with
    it (thesis ledger T2).
  - **A fault, not a quiet skip.** The `.spatial` branch's empty-samples
    guard used to `return` silently, so a session could run and be
    analysed as though the arm had been delivered. It now logs a fault
    (`5a59c36`), matching the standard this file already states for the
    phoneme branch's equivalent case.
  - **THE THESIS HAS NOT MOVED — this is the outstanding work.** The
    thesis still describes the sweep. Measured 2026-09-20: **6**
    locations state it as present (strict), **12** if locations
    presupposing a mapping-teaching demonstration are counted too —
    `content/04-implementation.typ:17`, `docs/DECISIONS.md:118`,
    `docs/DECISIONS.md:127-130`, `docs/THESIS_FRAMING.md:485-487`,
    `docs/design-facts.json:40`, `docs/design-facts.json:56`, plus
    (loose) `content/02-background.typ:107`,
    `content/06-evaluation.typ:62`, `content/07-conclusion.typ:9`,
    `docs/DECISIONS.md:141-142`, `docs/DECISIONS.md:181`,
    `docs/THESIS_FRAMING.md:499-501`. **Prose and fact must move in the
    same pass or the check fails for a reason that is correct:**
    `design-facts.json` requires the literal string "axis demonstration"
    for `content/04-implementation.typ` and `docs/THESIS_FRAMING.md` —
    NOT for the background chapter — and `check_design_currency.py`
    enforces it as a whitespace-normalised substring test.

  **Revision 2026-10-04 (protocol revision 4, PR #34) — in a study
  session the sound arms hear their sound for the WHOLE observe
  animation; that replaces the 2.0 s demonstration window. The
  steady-carrier ruling of 2026-09-18 stands.** Facts re-read at
  `9d8e0df3` (main), file:line.
  - Rationale: not recorded (David, 2026-10-05); decision stands as
    ruled.
  - **What replaced it.** *(Superseded 2026-10-05 by Option B, PR #39 —
    see "Revision 2026-10-05" below; kept as the r4 record.)* On a study
    load that lands in observe,
    `claimWholeObserveSound(for:)` (`TracingViewModel.swift:2403`,
    called at `:3393`) decides whether the arm gets the whole-observe
    sound; when it does, `armPreTaskDemonstration` is NOT called for
    that load (`TracingViewModel.swift:3394-3396`). The sound starts
    once, after the observe instruction: `armWholeObserveSoundAfterCue`
    (`TracingViewModel.swift:2459`, called at `:3441-3443`) waits
    `observeCueToSoundGapSeconds`, 2.0 s in production
    (`TracingDependencies.swift:244`), then calls
    `startObservePhaseAudio` (`TracingViewModel.swift:2378`). It does
    not start if observe has already been left or the arm changed in
    the meantime (`TracingViewModel.swift:2465-2468`).
  - **Steady.** `startObservePhaseAudio` sets neutral rate and centre
    pan (`TracingViewModel.swift:2381`) and, for the spatial carrier,
    zero pitch (`:2382-2384`) before playing. Nothing in it couples
    pitch or pan to the animated dot, and touch is disabled in observe
    (comment at `TracingViewModel.swift:2374-2375`).
  - **Length.** *(Superseded 2026-10-05 by Option B, PR #39 — below.)*
    The old window was capped for both arms by
    `PreTaskDemonstration.duration` = 2.0 s
    (`PreTaskDemonstration.swift:68`). The whole-observe sound runs
    from the end of the 2.0 s cue gap to the end of the observe phase,
    in both sound arms alike.
    Rationale: not recorded (David, 2026-10-05); decision stands as
    ruled.
  - **Where the 2.0 s window still runs.** `claimWholeObserveSound`
    returns false, and the load falls back to `armPreTaskDemonstration`,
    for: the spatial arm with the researcher-only axis-sweep switch on
    (`TracingViewModel.swift:2405`;
    `StudyComparisonSettings.spatialAxisDemonstration`,
    `StudyComparisonSettings.swift:231-235`, off by default at `:232`);
    and a condition already demonstrated under the "Einmal pro
    Kondition" switch (`TracingViewModel.swift:2406-2409`; key
    `de.flamingistan.primae.comparison.oncePerCondition`,
    `StudyComparisonSettings.swift:404`, off by default at `:405`). It
    also returns false, and logs a fault, when the arm has no audio
    file for the letter (`TracingViewModel.swift:2410-2413`). The
    silent arm gets no sound in either path (`TracingViewModel.swift:2404`).
  - **Order of what the child hears.** *(Still true; with Option B the
    animation, too, starts after the cue — below.)* "Schau genau hin." first
    (`TracingViewModel.swift:3476-3482`, every arm; the phrase is at
    `SpeechSynthesizer.swift:210`), then the arm's sound after the
    2.0 s gap.
    Rationale: not recorded (David, 2026-10-05); decision stands as
    ruled.
  - **Sentences of the original D9 body that this revision
    supersedes** (among them "Both are capped by the same 2.0 s
    window"): Rationale: not recorded (David, 2026-10-05); decision
    stands as ruled.

  **Revision 2026-10-05 (PR #39, P4 Option B; PR #40, probe label) —
  in a study session the observe ANIMATION and the arm's sound start
  together, 2.0 s after the observe instruction starts, in all three
  arms.** Facts re-read at `0d1e3493` (main), file:line.
  - **Why (supervisor ruling 2026-10-05, Option B).** Under r4 the
    animation started 0.3 s after the load while the sound waited
    2.0 s for the cue, and observe ends after ONE animation pass
    (`armObserveAutoAdvance`, `TracingViewModel.swift:2511`,
    `completeObservePhase` at `:2530`). So every animation ran its
    first ~1.7 s with no sound, and a short letter heard only its end
    (I, ~1 s, on the study iPad; device run R01, 2026-10-05). No gap
    could make "instruction first" and "sound for the whole animation"
    both true while the animation ran during the instruction.
  - **The shipped mechanism.** In study mode the load arms one
    presentation (`armStudyObservePresentation`,
    `TracingViewModel.swift:3408`; armed at `:3470-3471`, after the
    file reload). `armObservePresentationAfterCue`
    (`TracingViewModel.swift:2475`) sleeps
    `observeCueToPresentationSeconds` (renamed from
    `observeCueToSoundGapSeconds`; 2.0 s, `TracingDependencies.swift:255`)
    plus the researcher spacing (`:2478`; default 0,
    `TracingDependencies.swift:146`), and then, in the same main-actor
    turn, starts the animation (`:2486`) and, if a sound arm claimed it,
    the steady whole-observe sound (`:2487-2488`). The silent arm, and
    any arm whose sound is not claimed, gets the same delay and the
    animation alone. The cue is spoken at the load, before either
    (`TracingViewModel.swift:3505-3511`). The sound stops when observe
    ends: `resetForPhaseTransition` (`:3008`) calls `audio.stop()`
    (`:3091`). It is never skipped for timing: the only stand-down is a
    phase the proctor already left (`:2482-2483`). An arm change drops
    only the claimed sound (`TracingViewModel.swift:1651`), so observe
    still ends.
  - **Steady, unchanged.** `startObservePhaseAudio`
    (`TracingViewModel.swift:2388`) still sets neutral rate, centre pan
    and zero carrier pitch before playing (D9 correction 2026-09-18).
  - **Where the 2.0 s demonstration window still runs.** As in the r4
    revision above, the researcher-only axis-sweep and once-per-condition
    paths fall back to `armPreTaskDemonstration`
    (`TracingViewModel.swift:3422-3424`) at the load. They run only when
    the whole-observe sound is not claimed, so nothing is doubled.
  - **Timing on the study iPad** (canvas 1270×874; pass = 1.0 s hold +
    motion at 0.36 units/s, then a 0.5 s pause before observe ends):
    animation + sound start at 2.0 s for every letter; observe ends at
    I 4.74 s, L 5.13 s, F 5.45 s, A 6.39 s, M 8.32 s (r4: 3.04 / 3.43 /
    3.75 / 4.69 / 6.62 s). Observe is 1.7 s longer per letter; the pass
    itself is unchanged.
  - **Pinned by** `ProtocolMatrixTests.shortLetterObserveIsWholeAtTheProductionGap`
    (production 2.0 s gap, letter I, all three arms;
    `PrimaeNativeTests/ProtocolMatrixTests.swift:404`). The device
    re-measure on `0d1e3493` passed all 12 runs (R01–R12): in both sound
    arms observe read a silent cue window and then sound from window 2.
  - **Probe label (PR #40).** The probe's closing window for a phase is
    now emitted before the phase advances
    (`PhaseTransitionCoordinator.swift:86-87`), so it carries the ENDING
    phase's name. Before, observe's last window was labelled "guided".
    Pinned by `ProtocolMatrixTests.probeClosingWindowNamesTheEndingPhase`
    (`:496`).
  - Rationale: not recorded (David, 2026-10-05); decision stands as
    ruled.

  **Reversal 2026-10-05 (David's ruling; protocol revision 5) — THE
  STEADY CARRIER IS REVERSED: in a study session the observe sound
  TRACKS the animated dot in both sound arms, the way it tracks the
  child's pen.** David, after his own test of the pilot build: *"When
  the letter drawing is shown the audio is not tracked like it is when
  I draw the letter myself."*
  - **The 2026-09-18 reasons this reverses, as recorded above.** David:
    the glissando *"was just distracting not helping"*, and *"the study
    contrasts SILENCE vs LETTER-UNRELATED SOUND vs PHONEME."* The
    correction's argument: the phoneme arm's demonstration is a pure
    exposure, the sweep made the spatial arm's a mapping lesson, and *"a
    steady carrier for the same two-second window is the matched
    demonstration the contrast requires: each arm presents its own
    sound, for the same length, and teaches nothing beyond it."* The
    scripted full-range sweep stays out: what replaces the steady
    carrier is the letter's own path, not the axis sweep, and
    `PreTaskDemonstration.axisSweep` is unchanged behind its
    researcher-only switch.
  - **The shipped mechanism.** ONE mapping is used by the pen and the
    dot: `ArmCoupling` (`ArmCoupling.swift`) — rate from velocity in
    pt/s via `TouchDispatcher.mapVelocityToSpeed`, pan from x when
    `panningEnabled`, pitch from y in the spatial arm only (r5–r25;
    from r26 in both sound arms). The pen
    calls it from `TouchDispatcher.updateAdaptivePlayback`
    (`TouchDispatcher.swift:400-401`); the dot from
    `TracingViewModel.handleGuideFrame` (`TracingViewModel.swift:2435`),
    fed by `AnimationGuideController.onFrame`
    (`TracingViewModel.swift:1369`). A still dot (the 1.0 s start hold,
    each stroke's start dwell, the end of the pass) plays on at the
    slowest rate (velocity 0 → 0.5), with no pause. A stroke-to-stroke
    jump is excluded from the velocity (`.jump` frames are ignored).
    `startObservePhaseAudio` (`TracingViewModel.swift:2399`) now sets
    the dot's first point at velocity 0 before playing, instead of
    neutral rate, centre pan and zero pitch.
  - **Disclosed: in the spatial arm the observe pitch carries the
    letter's vertical contour.** The carrier's pitch follows the dot's
    y as it follows the pen's, so during observe the spatial arm hears
    the shape of the letter it is about to write; the phoneme arm gets
    rate and pan only, as while writing (r5–r25; from r26 the phoneme
    arm also carries the contour). Rationale: not recorded beyond
    David's words above; decision stands as ruled.
  - **Presentation start (same revision).** The observe animation and
    the sound start together 1.0 s after the spoken observe instruction
    ENDS, or 3.0 s after it starts if no end is reported, whichever is
    first, in all three arms (`TracingDependencies.swift:256-257`). The
    end comes from the speech seam's new end-of-utterance callback
    (`SpeechSynthesizing.setUtteranceEndHandler`,
    `SpeechSynthesizer.swift:38`, default no-op for stubs;
    `UtteranceEndRelay`, `:191`). Only the FIRST observe cue's end after
    the latest load counts; a callback for an earlier load's cue or for
    any other utterance is ignored (`cueUtteranceEnded`,
    `TracingViewModel.swift:2574`; `armObservePresentationAfterCue`,
    `:2528`). This replaces the fixed 2.0 s from the cue's start
    recorded in the 2026-10-05 revision above. *[Correction 2026-10-14: from
    protocol revision 9 the end comes from the END OF THE RECORDING of the
    observe instruction, not from the speech synthesiser's end report; the
    1.0 s / 3.0 s rule and the stale-cue handling are unchanged. The
    recording, `phase_observe.mp3`, is 1.25 s, where the system voice took
    about 2.4 s, so the presentation starts earlier. See the D15 correction
    below and `StudyProtocol.history` r9.]*
  - **Sound envelope (same revision; all writing phases, both sound
    arms).** Fade-out 0.4 s (was 0.12), set at the engine's construction
    site (`SoundEnvelope.makeAudioEngine`, `TracingDependencies.swift:196`;
    `AudioEngine.swift` not edited); a still pen keeps sounding 0.3 s
    (was 0.12); a pen lift holds the sound 0.8 s (was an immediate
    stop), and a re-touch inside the hold keeps it
    (`PlaybackController.requestIdleAfterHold`, called at
    `TouchDispatcher.swift:264`). *[Correction 2026-10-14: the re-touch
    clause was specified here but NOT delivered by r5 or r6: the touch-down
    reloaded the arm file, which hard-stopped the held sound, and nothing
    restarted it. Protocol revision 7 (#46) delivers it; rows with
    `protocolRevision` 5-6 did not have it. See `StudyProtocol.history` r7.]* The three values are one block,
    `SoundEnvelope.swift`, deliberately not a `StudyComparisonSettings`
    switch.
  - **Protocol revision 5.** `StudyProtocol.revision` = 5
    (`StudyProtocol.swift:44`), history row at `:58`. It also records
    PR #39's observe timing change, which shipped without the bump this
    rule requires; rows written between #39 reaching the device and r5
    carry 4.
  - **Pinned by** `ProtocolMatrixTests`: `observeSoundTracksTheDot`,
    `observeDotJumpIsNotVelocity`,
    `shortLetterObserveIsWholeAtTheProductionGap` (production 1.0 s /
    3.0 s, letter I, all three arms), `cueEndStartsThePresentation`,
    `fallbackStartsThePresentation`, `staleAndOtherUtterancesAreIgnored`,
    `envelopeValues`, `liftHoldsTheSound`,
    `reTouchInsideTheHoldKeepsTheSound`, `stallIsThreeTenths`.

- **D10 — Stroke-correspondence matching-policy parameters: DEFERRED
  pending pilot data.** D8's exhaustive-search assignment forces
  maximum cardinality (exactly `min(traced, reference)` pairs always
  matched) rather than LSAPE's tunable null-match cost, and aggregates
  matched-pair distances by MEAN rather than MAX. Both are genuine
  policy choices with real alternatives, not settled facts — and both
  were made under time pressure, before any child had traced anything
  on the redesigned instrument.
  DECISION: do not tune these further now. The right calibration
  evidence — real traced strokes, real extra/missing-stroke patterns,
  real per-stroke distance distributions — does not exist yet and
  guessing a null-cost threshold or an aggregation function ahead of it
  would be exactly the kind of pre-data guess the pilot exists to
  replace. What WOULD settle it: pilot (or even pre-pilot calibration-
  round) freeWrite traces, scored under both the current forced-max-
  cardinality/mean policy and at least one alternative (e.g. a null-cost
  LSAPE variant, or max-aggregation), compared for whether they produce
  materially different spatialDeviation rankings or flag different
  strokes as extra/missing. If they agree in practice, the choice
  doesn't matter and the simpler policy (current) stays. If they
  diverge, that divergence — not a guess — is what should decide.
  Not blocking: the current, simpler policy is a defensible default
  (documented in `StrokeProcessMeasures.swift`'s header) and ships as
  the pilot's primary outcome as-is.

- **D11 — Confidence-calibrator history boost was fed the wrong
  instrument; fixed.** `ConfidenceCalibrator`'s practised-letter boost
  requires historical geometric form accuracy but was silently fed CoreML
  recognition CONFIDENCE (`LetterProgress.recognitionAccuracy`) at both
  call sites — no channel carrying real form-accuracy history existed
  anywhere in the codebase before this fix. Same class of defect as the
  resource-bundle bug that kept the CoreML model from loading (#13): the
  study's own outcome computed by the wrong instrument, silently, because
  nothing failed loudly. Consequence: a letter with >= 5 recognition
  samples averaging >= 80% CONFIDENCE (regardless of actual handwriting
  quality) triggered a 10% confidence boost that flows directly into
  `PhaseSessionRecord.recognitionConfidence`/`recognitionConfidenceRaw` —
  exported study outcome columns. Not deferrable — fixed immediately,
  not held for sign-off, on the same footing as any other correctness
  bug: `LetterProgress.formAccuracyHistory` (new field, populated from
  the freeWrite phase's own `WritingAssessment.formAccuracy`) now feeds
  the boost instead. Existing-records impact: this sandboxed seat has no
  device/simulator data to inspect directly; the app is pre-pilot (no
  participant enrolled yet), and the bug has been present since the
  CoreML recognition feature's earliest tracked commit
  (`e9c08f1`, 2026-04-29). `scripts/audit_form_score_confound.py` lets
  anyone with a real `progress.json` (e.g. pulled from a dev/test
  device) compute the actual affected letters and confidence inflation,
  rather than relying on this analytical bound.
  Implemented: `dfae2de` on `feat/order-invariant-primary-outcome`.

- **D12 — The score composite has a mathematical floor; `averageAccuracy`
  dropped from the export as a result (ruling, David, 2026-09-16).** **THE
  FLOOR IS 1/3, NOT 0.5 (re-measured 2026-09-18).** This entry was written
  under the four-phase flow and its arithmetic changed when `direct` left
  the session (D5 above): with three phases only ONE term is an
  unconditional `1.0`. The ARGUMENT is unaffected — a fixed uninformative
  floor still inflates the composite — but every `0.5` below is now `1/3`,
  and any analysis that hard-coded 0.5 is wrong.
  `PhaseSessionRecord.score` is not one
  instrument across phase rows, and never was: `observe` is always exactly
  `1.0` (a completion marker, not a measurement), `guided` is
  checkpoint-proximity COVERAGE, and `freeWrite` is
  `WritingAssessment.overallScore`, a weighted 4-dimension composite
  (Form 40% + Tempo 25% + Druck 15% + Rhythmus 20%) — see
  `ParentDashboardStore.swift:10-37`. `LearningPhaseController
  .overallScore` (`:108-111`) is the UNWEIGHTED MEAN of every active
  phase's `score`, so under the CURRENT three-phase flow one of its three
  terms is unconditionally `1.0` and the composite has a mathematical FLOOR
  of **1/3** — a child who traces nothing correctly in `guided` and
  `freeWrite` (both 0) still yields exactly 1/3. (Under the four-phase flow
  it was 0.5, from two unconditional terms.) It is not merely an
  average of incomparable quantities: it is systematically inflated by
  a fixed, uninformative floor. The flow is the
  `ThesisCondition` case named `threePhase`, a Codable-rawValue
  stability artifact whose `displayName` was "Vier Phasen"
  (`ThesisCondition.swift:16-18`) — read the case name as historical,
  not as a phase count. **That label was corrected to "Drei Phasen" on
  2026-09-18**: it stopped being defensible as a historical name when the
  flow actually became three phases (D5), leaving it a plain mislabel in
  the proctor's picker. `.guidedOnly`/`.control` (single active phase)
  have no floor, because nothing else is in the average to dilute it.

  **What the floor does NOT touch, traced hop by hop 2026-09-16 rather
  than assumed.** No outcome Ch.6 of the thesis defines is affected.
  Ch.6 §"Outcome measures" defines the primary outcome
  (`spatialDeviation`) and the secondaries (`strokeCount`,
  `strokeOrder`, `reversedStrokeCount`) as computed by stroke
  correspondence directly from the raw persisted trace (D8) — a
  separate computation path from `score`/`overallScore`, sharing no
  code with it. The exporter's own cross-arm FreeWrite aggregates
  (`averageFreeWriteScore_<arm>`, `letterByArm`, `letterByAudioArm`)
  already filter to `phase == .freeWrite` only, fixed in the 2026-09-04
  audit for exactly this reason. The floor reaches neither. Its other
  consumer, `LetterProgress.bestAccuracy`, is likewise not a confound:
  it drives `LetterScheduler`'s adaptive priority and
  `LetterPickerBar`'s partial-progress tint — operational and
  child-facing UI, never an exported outcome — and D1 holds the
  pedagogical flow constant across all three pilot audio arms.

  **The one place it did reach, and the ruling.** The per-letter
  `averageAccuracy` column was emitted unfiltered by phase AND by arm,
  fed by `PhaseTransitionCoordinator.swift:384`'s `Double(vm
  .phaseController.overallScore)` — the floored composite itself. It
  read like a real accuracy measure and was not one, a latent trap for
  anyone running exploratory analysis on the CSV beyond the three
  pre-specified contrasts. DROPPED from the CSV header and the matching
  per-letter row in `ParentDashboardExporter.swift` (`:213`), with
  `docs/APP_DOCUMENTATION.md`'s export-schema appendix updated to
  match. The underlying `LetterAccuracyStat.averageAccuracy` model
  property was deliberately LEFT INTACT — it still backs the
  parent-facing `ParentDashboardView` and `ResearchDashboardView`,
  neither of which reads the CSV, so nothing broke there. Guarded by
  `csvDoesNotContainRemovedAverageAccuracyColumn`
  (`PrimaeNativeTests/ParentDashboardExporterTests.swift:37`), which
  fails if the column returns. Implemented: `7305c55` on
  `feat/order-invariant-primary-outcome`; CI-verified (run
  `35109807497`, all 7 jobs).

  **Recorded late, deliberately noted.** This entry was cited from
  eight places in the repo before it existed — `ParentDashboardStore
  .swift:36`, `LearningPhaseController.swift:96-97`,
  `ParentDashboardExporter.swift:108`, and
  `PhaseTransitionCoordinator.swift:40`/`:533` in code;
  `APP_DOCUMENTATION.md:1425`/`:1498` in docs; and
  `ParentDashboardExporterTests.swift:33` — plus the handoff. So the
  ledger carried a hole exactly where its own series already skipped
  the number. Written 2026-09-16 to close it, not drafted then.

- **D13 — Sound delivery is matched across the two sound arms in
  LEVEL and in MOVEMENT-CONTINGENCY (rulings AE-1, AE-2, AE-2a, AE-2b,
  David, 2026-09-06).** Three points, each with the argument that
  decided it, because the next reader should see why:
  1. *Per-file loudness normalisation, RMS over the steady state.*
     Every file the engine loads is played at the gain that brings its
     RMS to one target — the bundled spatial carrier's own RMS (0.1463
     full-scale), so the verified carrier is unity and the phonemes are
     matched to it. RMS, not peak: peak equalises the loudest sample,
     and fricatives and vowels have very different crest factors, which
     is the vowel/continuant line the letter set spans — peak would
     leave most of that bias in place. Steady state, not the whole
     file: onset and release drag a phone's average down by an amount
     that also differs between fricatives and vowels. Measured once per
     file (20 ms windows within −6 dB of the loudest window), clamped
     ±18 dB and logged when the clamp bites (`AudioEngine+Loudness`).
     Side effect worth stating: this also removes the between-arm level
     difference the thesis records as a limitation.
  2. *Both sound arms go silent when the pen is not moving.* The
     argument for the other side is real: the carrier encodes position,
     not movement, so a held tone during a pause is still "true". It
     lost to this: if the phoneme arm fell silent on a pause and the
     spatial arm did not, the arms would differ in something other
     than what the sound carries — the same class as the silent-arm
     confound fixed the same day. The manipulation is what the audio
     encodes, not whether audio is present. The spatial mapping loses
     nothing: it resumes the moment the pen moves, at the pitch and pan
     of wherever the pen now is; a child who pauses and hears nothing,
     then moves and hears the position, gets a cleaner mapping than one
     who hears a held tone that means nothing during the pause.
     Mechanism: a pen that stops sends no samples, and only a sample
     could request idle, so every active sample arms a 0.12 s stall
     timeout (`PlaybackController.armStallIdle`); pinned by
     `bothSoundArms_stopOnPause_resumeOnMove` for both arms. (From r17
     the stall is 0.3–0.6 s, scaled by the adaptive lift hold:
     `SoundEnvelope.swift:108-109,135-136`.)
  3. *Rate does not move pitch — verified, not changed.* The ruling
     AE-1 premise ("playback-rate pitching contaminates the spatial
     arm's pitch with stroke velocity") does not hold: rate and pitch
     both go through the one `AVAudioUnitTimePitch` (pitch-preserving
     time-stretch; independent cents), no varispeed path exists, and
     Ch.4 states it. The rate coupling is the matched design across both
     sound arms and stays. Driven rather than read:
     `testTimePitchRate_doesNotMovePitch_varispeedDoes` (hardware suite)
     renders 440 Hz through the unit at rates 0.5/1/2 (→ 440), ±1200
     cents (→ 880/220) and through a varispeed unit at 2.0 (→ 880, the
     confound the ruling describes). (From r17 the arm sound is TD-PSOLA
     in `LiveSonificationAudio`, not `AVAudioUnitTimePitch`; rate still
     does not move pitch there, L1.)
  Implemented: `605f8f0` (1, 3) and the follow-up commit (1 steady
  state, 2) on `feat/order-invariant-primary-outcome`.

- **D14 — The sound arms sound while writing in EVERY writing part,
  including free-writing and the outcome passes; no sound-free pass
  exists, by design (David, 2026-10-04; implemented in #27,
  `90874e13`, 2026-10-03).** **REVISED 2026-10-05 (protocol revision 6):
  in free-writing and the probes the sound is no longer gated on the
  letter path — read "Revision 2026-10-05" at the end of this entry.**
  **SUPERSEDED by r12 (cold probes sound-off) and r27 (final test
  sound-off in every arm; probes removed from the study build).**
  David: *"children would not understand if not all letter-writing
  parts produce the sound."*

  *What it replaces.* The header's "Sound-off post-test" and the
  2026-09-04 gate that idled playback in study-mode free-writing
  (removed in `90874e13`, formerly `TouchDispatcher.swift:356-359`).
  D8's outcome passes (pretest, untrained post-test and delayed cold
  probes; the trained letters' final training free-writing) are
  produced WITH the arm's sound in the phoneme and spatial arms.
  *Superseded by r12 (2026-10-21): every cold probe (pretest, post-test
  on all five letters, delayed) is sound-off in every arm, and a trained
  letter's final training free-writing is practice, not an outcome pass.*

  *What the code does (`9d8e0df3`).* Sound requires the pen to be on
  the letter path and moving: `shouldBeActive = shouldPlayForStroke &&
  smoothedVelocity >= playbackActivationVelocityThreshold`, with
  `shouldPlayForStroke = vm.strokeTracker.isNearStroke`
  (`TouchDispatcher.swift:421-423`). The threshold defaults to
  `StudyComparisonSettings.soundGateVelocityFloorDefault`
  (`TouchDispatcher.swift:49-50`), which is 0 pt/s
  (`StudyComparisonSettings.swift:339`). After the silent-arm return
  (`TouchDispatcher.swift:355-358`) there is no phase or probe check
  before that gate. A cold probe lands in free-writing
  (`TracingViewModel.swift:3292-3296`) and loads the arm file like
  any letter (`TracingViewModel.swift:3425-3426`). The silent arm has
  no audio file at all (`activeAudioFiles`,
  `TracingViewModel.swift:1550-1551`).

  *Consequence for the thesis.* In the sound arms the outcome passes
  are measured with the arm's sound present, and because sound
  requires the pen on the letter path it is also on-path feedback
  that only the sound arms receive *(supervisor analysis from the
  code, not a ruling)*.

  *Data.* Rows recorded before #27 reached the device were produced
  sound-off. The export's `protocolRevision` column
  (`ParentDashboardExporter.swift:228-233`, value at `:327`;
  `StudyProtocol.revision` = 4 at `StudyProtocol.swift:44`) is empty
  for rows written before revision 4 (#34), so it does not separate
  pre-#27 rows from rows written between #27 and #34; that cut-over
  has to be recovered from `recordedAt` against the install log.
  *[Correction 2026-10-14, as of `60e8b805`: `StudyProtocol.revision` is
  9, and the `protocolRevision` column is no longer the last column of a
  phase row (see the D8 correction). The anchors above are as of the
  revision-4 reading.]*

  **Revision 2026-10-05 (David's ruling; protocol revision 6) — the
  on-path gate is removed from free-writing and every cold probe; guided
  keeps it.** David, 2026-10-05: the letter's mask must go; *"it must be
  tracked wherever on the screen it is drawn and can it then be compared
  to an ideal letter drawing of the same letter for scoring."* No further
  rationale is recorded.
  - **What the code does now.** `shouldPlayForStroke = ungated ||
    vm.strokeTracker.isNearStroke`, with `ungated` true in the
    `.freeWrite` phase (`TouchDispatcher.swift:434-435`). The session's
    free-writing and every cold probe run in that phase, so in the sound
    arms the sound follows the pen anywhere on the canvas; the
    out-of-bounds edge still stops it, and the silent arm still returns
    before the coupling. Guided keeps the proximity gate.
  - **The on-path confound recorded above is removed in free-writing and
    the probes.** The *Consequence for the thesis* paragraph's "because
    sound requires the pen on the letter path it is also on-path feedback
    that only the sound arms receive" no longer holds for the outcome
    passes from revision 6: sound there carries no information about
    whether the pen is on the reference letter. It still holds for
    guided. The outcome passes remain produced WITH the arm's sound.
  - **Data.** Rows with `protocolRevision` < 6 (or empty) were produced
    with the on-path gate in the sound arms.
  - **Pinned by** `ProtocolMatrixTests.freeWritingSoundsAnywhere`
    (session free-writing, both sound arms, a pen far from letter I) and
    `.guidedStaysGated`. (From protocol r12 the cold probes are sound-off,
    see "Protocol revision 12" below, and left this test.)

- **D15 — The spoken content is IDENTICAL in all three arms (David,
  2026-10-04; implemented in #34, `875104d5`, protocol revision 4).**
  **THE SPEECH MECHANISM DESCRIBED BELOW IS SUPERSEDED 2026-10-14
  (protocol revision 9): the five study phrases (seven from r27, which
  adds `final_intro` and `final_glimpse`) are now RECORDED audio —
  read "Correction 2026-10-14" at the end of this entry before acting on
  "What the speech is" and "Speech pin".**
  ("Instructions only" was a supervisor paraphrase of this rule,
  withdrawn the same day.)
  David: *"children cannot read; the voiceover is the same for every
  child so it cannot bias the results."*

  *What the speech is (measured at `9d8e0df3`).*
  - **Live text-to-speech, not a recording.** `AVSpeechSynthesizer`,
    wrapped by `AVSpeechSpeechSynthesizer`
    (`SpeechSynthesizer.swift:117`). No recorded prompt files are
    bundled: `Resources/Prompts/` holds only `tap.wav`,
    `tap_wrong.wav`, `tick_stroke.wav` and a `README.md`, so
    `PromptPlayer.play` falls back to `speech.speak(fallbackText)`
    (`PromptPlayer.swift:138-153`).
  - **Voice.** The first installed German voice of `.enhanced`
    quality, else the first German voice, else the `de-DE` system
    default (`SpeechSynthesizer.swift:135-141`). It is chosen from
    what the device has installed, so it is a property of the iPad
    and the same for every child on that iPad. Which voice the study
    iPad resolves to is UNMEASURED.
  - **Rate 0.42** (`SpeechRate.standard`, `SpeechSynthesizer.swift:55`),
    **pitch multiplier 1.05** (`:133`), **volume 0.9** (`:162`).

  *What the study voiceover consists of (revision 4).*
  - **Spoken, identically in all three arms:** "Schau genau hin."
    (observe, once per observe phase, before the sound arms' observe
    sound starts), "Jetzt du." (guided), "Und jetzt ganz allein."
    (free-writing) (`SpeechSynthesizer.swift:210-213`); "Probier's
    nochmal" when the pen leaves the canvas in guided
    (`TouchDispatcher.swift:171`); and the end-of-set "Super
    gemacht!". The prompt phrases are filtered by construction in
    `StudyVoiceoverPromptPlayer.studySpokenKeys`
    (`PromptPlayer.swift:70-73`); "Probier's nochmal" reaches every
    arm through the same real synthesiser.
  - **Not spoken, in any arm:** the score-dependent praise tiers
    (unreachable in study mode), retrieval and paper-transfer phrases.
  - **(Superseded by r13, 2026-10-21: no arm hears them.)
    Non-speech sounds (stroke tick, end-of-set chime) follow the
    arm:** the phoneme and spatial arms hear them, the silent arm does
    not. The tick existed at baseline but was inaudible in study mode
    until #27 turned speech on; the end-of-set chime was added in #27.
  - **No cue on a cold-probe landing** (it lands in free-writing, not
    observe), in any arm: the cue requires the observe phase
    (`TracingViewModel.swift:3476-3477`).

  *Speech pin — RULED (supervisor ruling, 2026-10-05; implemented in
  #37, `9d8e0df3`).* A study build fixes the rate at
  `SpeechRate.standard` (0.42) regardless of anything stored on the
  device (`SpeechRate.effective`, `SpeechSynthesizer.swift:60-67`),
  and the "Sprache" picker is compiled out
  (`SettingsView.swift:140-141`, `#if !STUDY_BUILD`); Settings applies
  `SpeechRate.effective()` on appear (`SettingsView.swift:472-473`).
  The voice is NOT pinned by identifier: it is displayed, read-only,
  in the research dashboard behind the parental gate
  (`ResearchDashboardView.swift:240`, `SpeechVoiceInfo.dashboardText`
  at `SpeechSynthesizer.swift:105`; the rate at
  `ResearchDashboardView.swift:243`) for the proctor to record at
  session start, and it is not exported.
  Rationale: not recorded (David, 2026-10-05); decision stands as
  ruled.

  **Correction 2026-10-14 (protocol revision 9, PR #50, `60e8b805`) — the
  five study phrases are RECORDED, not live text-to-speech. For those
  phrases this supersedes the "Live text-to-speech, not a recording" and
  "Voice" bullets under "What the speech is" and the whole "Speech pin"
  paragraph. The rule that the spoken content is identical in all three
  arms is unchanged.**
  - **What it is now.** Five bundled mp3 takes in `Resources/Prompts/`
    (seven from r27, which adds `final_intro` and `final_glimpse`),
    voice "Kiki" (ElevenLabs `eleven_multilingual_v2`, stability 0.55,
    similarity 0.80, style 0.10): `phase_observe` "Schau genau hin.",
    `phase_guided` "Jetzt du.", `phase_freewrite` "Und jetzt ganz
    allein.", `retry_cue` "Probier's nochmal.", `celebration` "Super
    gemacht!". `Resources/Prompts/MANIFEST.json` pins each file's sha256
    and the set id `rec:kiki:a889eab2b793`;
    `scripts/check_study_prompts.py` (CI) fails on any other mp3 or any
    changed byte. `PromptPlayer` plays them behind
    `StudyVoiceoverPromptPlayer`, whose `studySpokenKeys` filter gains
    `.retryCue` in r9 ("Probier's nochmal." was spoken straight through the
    synthesiser before); its other keys are unchanged.
  - **No fallback; refusal.** A study session refuses to start when any
    of the five is missing or differs from the manifest
    (`RecordedPromptSet.refusal`, surfaced through
    `studyPreconditionFailure`). A missing take is a logged fault and
    silence, never the system voice (`PromptPlayer`: the speech fallback
    is off in a study build).
  - **What the export says.** `voiceId` holds `rec:kiki:` plus the first
    12 hex characters of the SHA-256 over the five files in the order
    observe, guided, free-writing, retry, celebration, on phase rows and
    enrolment records. Rows of r8 and earlier carry the device voice
    identifier (r8) or nothing (r1-r7).
  - **What r8 did in between.** Protocol revision 8 (#47) pinned the
    first-used German system voice, stamped it on every row as `voiceId`,
    refused a session whose pinned voice was gone, and added a proctor
    re-pin. So "Which voice the study iPad resolves to is UNMEASURED" and
    "The voice is NOT pinned by identifier … and it is not exported" above
    were already false from r8, before r9 replaced the mechanism.
  - **What no longer applies.** The device's German system voice does not
    matter to a study session, so a missing or changed system voice no
    longer refuses it. The 0.42 rate pin governs the synthesiser, which a
    study session no longer uses for these five phrases.
  - **The end-of-set phrase.** Before r7, a cold probe of the trained
    set's last letter also spoke "Super gemacht!" and chimed (the reading
    in the audit's H2-01); r7 (#46) stopped that, so the "end-of-set
    'Super gemacht!'" bullet above is now accurate as written.
  - **Observe timing:** see the D9 correction on the cue end (r9).
  - The reason for choosing recordings is not recorded in the repo; the audit register's D6 states the trade-off (recordings freeze voice and duration, and contradict this entry's live-TTS wording). Any thesis passage that describes the voiceover as the iPad's system voice is stale by r9 (the thesis repo was not checked here).

- **Protocol revisions 7, 8 and 9 — record of what landed on 2026-10-14
  (PRs #46, #47, #50). A log, not a ruling.** The authoritative
  child-facing text of every revision is `StudyProtocol.history`
  (`StudyProtocol.swift`); this entry says only which decisions above each
  touches. `StudyProtocolTests` pins the history's order and dating.
  - **r7 (#46, merged 2026-10-14 18:44 UTC).** Touches D9/D14: a pen put
    back down inside the 0.8 s lift hold keeps the sound; the audio engine
    follows an arm change in the same app run and every arm change or new
    child resets rate, pan and pitch (under r1-r6 a phoneme child after a
    spatial child could hear phonemes pitch-shifted by up to ±1200
    cents). Touches D8: a slow pen now leaves ink and is recorded (the
    jitter filter measures from the last kept point), and a free-writing
    contact counts as a production only with at least two points spanning
    at least 2% of the canvas. Touches D15: a probe of the last trained
    letter no longer ends the set; after the set ends the chevrons and
    the random-letter action hold.
  - **r8 (#47, merged 2026-10-14 18:46 UTC).** Touches D9: `.inactive`
    suspends the session instead of finalising it, and an interrupted
    observe restarts from the instruction cue in every arm. Touches D15:
    voice pinned and stamped (superseded by r9, above). Touches the
    export: new phase-row columns after `spatialDeviationRaw`,
    `protocolRevision` no longer last, new fields on duration rows and
    enrolment records, a NaN phase score stored as NaN. Identity, arm
    assignment and archive seal are written durably.
  - **r9 (#50, merged 2026-10-14 20:24 UTC per `git log`;
    `StudyProtocol.history` still has `mergedAtUTC` and `pullRequest` nil
    for it at `60e8b805`).** The D15 correction above.
  - **Numbering warning.** The 2026-10-13 audit register numbers its owner
    decisions D1-D14; those are NOT this file's D-series (this file's D6 is
    the stop-consonant looping note, D7 the pitch evidence). The audit's
    "D6" (voice and prompts) became r9. The audit's "D9" (interrupted
    observe) was implemented as its recommended default, restart from the
    cue, in r8. The audit's "D7" (AudioEngine, route and other-audio
    policy) produced a proctor banner and per-row route and other-audio
    stamps (r8) and no `AudioEngine.swift` edit; blocking a sound-arm
    session on a non-headphone route was not implemented. (Corrected
    2026-10-21: this used to say the file "is unchanged since `f3630289`".
    That held through r9, but `git log -- PrimaeNative/Core/AudioEngine.swift`
    shows two later edits, neither of them for D7: #61 (`b1aa0ee9`) arms
    the signal probe at engine construction and adds a debug state
    summary, and #68 (`1dcdc62d`) resolves the audio file through
    `PrimaeBundle.audioURL` instead of the engine's own lookup.) Both were applied as the audit's recommended defaults and stand until changed here.
  - File:line anchors quoted in D8-D15 were measured at `9d8e0df3` and
    `f3630289`; `TouchDispatcher.swift`, `TracingViewModel.swift` and
    `ParentDashboardExporter.swift` have changed since (#46-#50). Search by
    symbol.

- **Protocol revision 11 — the observe row records a lost output (lane E,
  2026-10-21). RECORD-ONLY: no change to what any child sees or hears, in
  any arm.** The authoritative text is `StudyProtocol.history` (r11).
  - **The gap it closes.** A sound-arm child whose headphones go during the
    dot-tracked observe sound loses the rest of it, and it is not replayed
    (D9: observe is never heard from the middle). The same loss during the
    instruction cue costs nothing: the sound starts later on the output
    then present. Up to r10 the observe row showed either case only as
    `routeChanges >= 1` and a different `outputRouteAtEnd`, so partial and
    full exposure could not be told apart (audit lane A, 2026-10-21, §4a).
  - **What r11 records.** Four phase-row columns after `deviceModel`,
    filled on observe rows only: `observeLossesDuringSound`,
    `observeLossesWithoutSound`, `observeSoundSeconds` and
    `observeSoundDeliveredSeconds`. The design is counts plus two
    durations, not one flag. Counts, because a phase can lose its output
    more than once. Both durations, because the length of the observe sound
    depends on the letter, the number of observe passes and when the
    proctor moves on, so delivered seconds alone cannot be read as a share.
    Delivered ÷ ran can.
  - **Same semantics in every arm.** The silent arm has no observe sound.
    Its observe rows carry `observeLossesDuringSound` 0 and both durations
    0.000, and any loss counts as without sound. A sound arm whose observe
    sound was not claimed (Einmal pro Kondition, the spatial axis-sweep
    switch) records the same way.
  - **CLOSED 2026-10-21 (David, 2026-10-21: record only).** The question
    was: should a cut observe sound be replayed, for example by restarting
    observe from the cue, as an interruption does (D9 / R-006)? Ruling 2b,
    option A: no. A cut observe sound is recorded only, in r11's columns,
    and never replayed. Nothing a child hears changes; recorded in
    `StudyProtocol.history` with r12.

- **Protocol revision 12 — cold probes are sound-off in every arm (David,
  2026-10-21, ruling 2a, option C: "probes silent").** The authoritative
  text is `StudyProtocol.history` (r12).
  - **The ruling.** In the two sound arms the trace-coupled arm sound does
    not play during any cold probe: pretest, post-test and delayed
    (`startColdProbe(letter:kind:)`, rows tagged `PhaseSessionRecord.probe`).
    The session's own free-writing keeps the arm's sound (the 2026-10-02
    lift, ungated since r6 / D14). Guided, observe and the silent arm are
    unchanged. The five recorded spoken prompts are unchanged and identical
    in every arm (D15).
  - **What changes for a child.** In the phoneme and spatial arms, a child
    writing a probe letter now hears no arm sound while writing: no
    playback and no rate, pan or pitch coupling. Under r2-r11 the probe's
    writing sounded exactly like the session's free-writing. Practice
    (guided and the session's free-writing) sounds as before.
  - **Why.** Every arm is now tested under identical sound-off conditions,
    so a probe score measures the child's own production and is not
    sound-guided performance. Practice keeps the sound, which is where the
    arms are meant to differ. This restores the "sound-off post-test" of the
    locked pilot design for the outcome passes; the thesis statements of a
    sound-off outcome pass now match the code again.
  - **What the code does.** `TouchDispatcher.updateAdaptivePlayback` returns
    idle before `ArmCoupling.apply` when `vm.currentProbe != nil`, the same
    short-circuit as the silent arm. `currentProbe` is set from the probe
    override at `load(letter:)` and cleared on every training load, and it
    is the value the rows are stamped with, so the gate and the record
    agree on which free-writing was a probe.
  - **Post-test for all five letters (David, 2026-10-21, "Cold probe for
    all"), same revision.** The post-test probe accepts every study letter
    (`StudyProbe.posttest.permits`), so the trained letters get a cold,
    sound-off post-test after their last session, like the untrained ones.
    A trained letter's final training free-writing is practice, with the
    arm's sound, not the post-test; every outcome measure is sound-off.
    Before r12 the post-test accepted the untrained pair only, and a
    trained letter's post-test was its final training free-writing (thesis
    Ch.6). The research dashboard offers the post-test on all five letters,
    and the `allFiveLetters` comparison switch no longer refuses it (the
    trained/untrained contrast is still unavailable there; `trainedSubset`
    "AFILM" marks it). From r12 the export no longer derives a
    post-test tag for the final training freeWrite; earlier rows keep it
    (`ParentDashboardExporter.derivedTrainedPostTestIndices` tags a
    letter's final training freeWrite only when that row's
    `protocolRevision` is <= 11, or absent, which can only be pre-r12;
    supervisor ruling 2026-10-21). So an r12 trained letter has exactly
    one "posttest" row, its cold probe.
  - **Left as is, for David.** `startColdProbe` still refuses a probe when
    the current arm's recording for that letter is missing (r4, P2 "no
    outcome pass runs silent in a sound arm"). Under r12 the probe does not
    play that recording, so the refusal no longer protects the probe
    itself; it still keeps the arm's assets checked before a probe runs.
    Whether to keep it is not decided here.
  - **Data.** Probe rows with `protocolRevision` 2-11 were written with the
    arm's sound in the sound arms; r1 probes and r12+ probes were sound-off.
  - **Pinned by** `ProtocolMatrixTests.coldProbesAreSilentInTheSoundArms`
    (three probes, both sound arms), `.soundArmsSoundInEveryPracticePass`
    (guided and session free-writing still sound) and
    `.silentArmMakesNoSoundInAnyWritingPass` (unchanged).

- **Protocol revision 13 — no sound effects in any arm (David,
  2026-10-21, "do all 3 as you said", approving the supervisor's
  recommendation).** The authoritative text is `StudyProtocol.history`
  (r13).
  - **The ruling.** The stroke-completion tick (`playStrokeTick`) and the
    end-of-set success chime (`playSuccessChime`), heard in the phoneme and
    spatial arms only under r4-r12, are removed in EVERY arm.
    `StudyVoiceoverPromptPlayer` now plays no sound effects at all and
    has no per-arm state (`soundEffectsAllowed` is gone). Haptics are
    unchanged. The tap chimes are only called in the direct phase, which
    study sessions do not run. Non-study behaviour is unchanged.
  - **What changes for a child.** Phoneme and spatial children no longer
    hear a tick when a stroke completes in guided, nor a chime at the end of
    the set; the spoken "Super gemacht!" still ends it. The silent arm hears
    what it heard before. The five spoken prompts are identical in every arm.
  - **Why.** Both effects are supplementary auditory feedback (knowledge of
    results, a reward) that two arms received and the silent arm did not: a
    confound on the sound-versus-silence contrast, which should differ only
    in the arm's own sound. r4 equalised the spoken prompts on the same
    grounds; r13 does the same for the non-speech effects.
  - **Data.** Rows with `protocolRevision` 4-12 in the sound arms were
    written with the tick and chime; r13+ rows were not.
  - **Pinned by** `ProtocolMatrixTests.noSoundEffectsInAnyArm` (the
    voiceover, three arms) and `.studySessionRequestsNoTickOrChimeInAnyArm`
    (stroke completion in guided, three arms) and
    `StudyCleanConfigTests.endOfSet_celebratesOnceAndHandsTheDeviceBack`
    (the end of the set, three arms).

- **Protocol revision 14 — headphones required in the sound arms (David,
  2026-10-22: "Headphones should be no but for testing especially
  automated one it should work without"); enrolment leaves the first
  trained letter parked (audit R-007).** The authoritative text is
  `StudyProtocol.history` (r14).
  - **Headphones.** In every arm (the silent arm from r16, B6) a study
    session runs only while a headphone-class output is connected (wired, Bluetooth, USB:
    `HeadphoneRequirement.headphonePortTypes`). Without one,
    `studyPreconditionFailure` returns "Keine Kopfhörer verbunden …" and the
    session screen is the "Studie kann nicht starten" stop, live with the
    route: unplugging mid-letter stops the letter and refuses touches;
    plugging back in resumed it where it was, and an observe sound cut by
    the unplug was not replayed (r14 and r15; r11 records the cut). From
    r16 the unplug is an interruption (B1): a cut observe phase restarts
    from its instruction cue, with the animation and the arm's sound from
    the start (`TracingViewModel.restartInterruptedObserve`, counted in
    `observeRestarts`); guided and free writing resume where they were,
    with the stroke in progress cancelled. The panning-off comparison
    configuration (built for a loudspeaker) is unaffected; the silent arm
    was unaffected until r16. This closes the open question the 2026-10-13 audit called
    D7 ("blocking a sound-arm session on a non-headphone route was not
    implemented"); no `AudioEngine.swift` edit.
  - **The test waiver.** Automated tests run without headphones. The
    launch argument `-allowNonHeadphoneRoute`
    (`HeadphoneRequirement.testWaiverArgument`) waives the requirement;
    only test tooling (XCUITest, `xcodebuild`, `devicectl`) can pass a
    launch argument, so no on-device control can turn it off. Every UI
    test launches through `XCUIApplication.primaeUnderTest()`, which adds
    it; the unit-test stub sets `requiresHeadphones: false`. Every phase
    row records the output route, so a waived run is visible in the export.
  - **Enrolment parks (R-007).** Under r1-r13 in-place enrolment started
    the first trained letter's observe at once, so its demonstration and
    arm sound played before that letter's cold pretest. Enrolment now leaves
    it parked, as a fresh launch does.
  - **Pinned by** `HeadphoneRequirementTests` (both sound arms stopped on
    the speaker, the stop following the route both ways, silent arm,
    panning off, waiver) and
    `BatchSessionFlowTests.enrollingLeavesTheFirstLetterParkedForTheColdPretest`.

- **Protocol revision 15 — the outgoing child's in-flight letter is
  recorded under the outgoing id before the seal (audit R-015).** The
  authoritative text is `StudyProtocol.history` (r15). Record-only: nothing
  a child sees or hears changes. "Nächstes Kind" and "Teilnehmer
  wiederherstellen" now record the letter on screen as a letter change does
  (`TracingViewModel.recordOutgoingInFlightLetter`), then seal, then switch.
  Under r1-r14 the switch discarded that trial (review 2026-09-05), so an
  end-of-session abandonment never got its `completed: false` row, a
  finished but unscored free-writing was lost, and a child who stopped
  inside their first letter was not sealed. That review's purpose, nothing
  of the outgoing child under the incoming id, is kept by the ordering. A
  pen still down at the reset is ended first (`endTouch()`), so a freeWrite
  stroke in progress closes and records `completed: true`, as backgrounding
  does.
  - **Pinned by** `NewParticipantResetTests` (`inFlightGuidedIsSealedUnderTheOutgoingId`,
    `finishedUnscoredFreeWriteIsSealedUnderTheOutgoingId`,
    `childWhoStoppedInsideLetterOneIsArchived`,
    `restoreRecordsTheLiveChildsInFlightLetterBeforeTheSeal`,
    `sealFailureDoesNotDuplicateAbandonmentRowOnRetryOrNextLoad`) and
    `AuditThirdPassTests.resetClosesTheOutgoingTrial`.

- **Protocol revision 16 — bug-hunt rounds 2026-11-01/02, David's rulings of
  2026-11-02.** The authoritative text is `StudyProtocol.history` (r16); the
  findings, the fix plan and every ruling are in
  `wt-primae-audit-notes/fix-2026-11-02/` (FIXPLAN.md, RULINGS.md, l1-l9.md).
  - **Headphones in every arm (B6).** The r14 requirement now covers the
    silent arm, so the spoken prompts reach all three arms through the same
    transducer (round-1 PROTOCOL D-2: a second between-arm difference). The
    proctor banner shows in every arm.
  - **Unplug = interruption (B1).** Losing the headphones mid-letter is a
    `.headphones` interruption: the letter freezes; on re-plugging a cut
    observe phase restarts from its instruction cue (D9 default), the same
    path as R-006, and guided or free writing resume where they were. Under r14
    the observe demonstration ran on behind the stop and "Jetzt du." played
    (round-1 C-1/C-2, reproduced 4/4 on the iPad).
  - **AudioEngine (bounded override, C1-C3).** David allowed a change to
    `AudioEngine.swift` for exactly three defects: the full-level burst at the
    end of every faded stop (`timePitch.reset()` before the volume restore),
    resume intent captured during a stop fade (`isFadingOut`), and
    `resumeAfterLifecycle` returning before it cancels pending work. Pinned by
    `AudioEngineRenderPinTests` (device, mixer tap) and the re-enabled
    `AudioEngineTests.testPendingSafeEnginePause_cancelledByResume`. The
    file's DO-NOT-MODIFY status is otherwise unchanged.
  - **Guided tracking (B7, B8, B9; StrokeTracker targeted by David).** One
    sample consumes every following checkpoint within the radius; the radius
    scales with glyph height only and the hit test is isotropic. A
    path-length gate against scribbles was ruled, measured unworkable (the
    winning "scribbles" on I are near-straight lines: any gate that cut them
    rejected 25-45 % of wobbly child-like traces) and re-ruled: a straight
    line through I's checkpoints counts as an I. Guided durations are not
    comparable with r1-r15.
  - **Scoring (B8, B11, B13, B15, B16).** Isotropic normalisation by canvas
    height; bounding-box fit on matched strokes only, with an axis setting the
    scale only when the letter spans at least a quarter of its larger extent
    on it (David kept this extra rule: it removes I's jitter-driven fit; clean
    I deviation 0.098 -> 0.021); arc-length resampling before Frechet (M's
    rate spread rose 7 % -> 19 %, under the 20 % pin); tempo from within-stroke
    windowed speed, lifts ignored; recogniser confidence through softmax.
    The guided phase score of a completed row is always 1.0 (B-16): D12's
    "guided = coverage" reading holds for abandoned rows only.
  - **Analysis-plan rulings, no code (B12, B14, B18).** spatialDeviation is
    pre-registered jointly with strokeCount (a missing stroke costs nothing);
    Form, not the freeWrite composite, is the cross-arm outcome (the
    composite has a 0.40 floor for finger input); the sound onset (~0.25 s,
    spatial ~30 ms after phoneme, unchanged by per-frame pitch) is a constant
    confound. Text for METHODOLOGY / the thesis is David's.
  - **Allocation (B5).** uuid % 3 stays (plain randomisation); the Research
    Dashboard shows the per-arm and per-subset tally the thesis
    (`06-evaluation.typ:49`, "running counts") refers to.
  - **Phantom enrolments (B2).** An outgoing child with no activity at all is
    dropped from the enrolment log at the next "Nächstes Kind". A child who
    sat down and did nothing is therefore not in the export.
  - **Procedure (B21, B22).** Never restore an iPad backup onto the study
    device; tap "Nächstes Kind" before exporting (the export also records a
    finished held free-writing itself). Both in `docs/STUDY_DEVICE_DRYRUN.md`.

- **Protocol revision 17 — live sonification engine, phoneme onsets, sound
  envelope by stroke, end screen, A/Ä stroke direction (David's rulings of
  2026-11-02 to 2026-11-06).** The authoritative child-facing text is
  `StudyProtocol.history` (r17); the rulings are in
  `wt-primae-audit-notes/latency-2026-11-02/RULINGS.md`, the measurements in
  the files named per decision.
  - **Engine (L1-L4, 2026-11-02; final 2026-11-03).** The arm sound is
    rendered by a TD-PSOLA grain engine of our own (`Core/Sonification/`,
    `LiveSonificationAudio`) in a node beside `AudioEngine`, replacing
    `AVAudioPlayerNode` -> `AVAudioUnitTimePitch`. Why: first pen move ->
    audible was 230 ms (phoneme) / 268 ms (spatial) in r16 (`LAT.md`); the
    target was <= 70 ms. Measured on the study iPad, loudspeaker route,
    Debug-Study: median 13.3-15.8 ms, max 18.3 ms, N = 8 per arm
    (`env3/ENV3.md`, "Onset instrument"; headphone routes unmeasured). It
    also removes the r16 spatial-after-phoneme onset confound (+35 ms). One
    path for both arms (L2): the spatial carrier is the same recording
    transposed per grain; a phoneme keeps its pitch at every rate (L1:
    rate never moves pitch; from r26 the pen's height does pitch the
    phoneme, see r26).
    Selection: a blind listening trial (35 trials) found no difference by
    ear, an in-app A/B against a second engine (BungeeLL) was preferred
    "a bit" for TD-PSOLA, and the bench favoured or tied it on every axis
    but two far inside their gates, at a third of the CPU
    (`OPT-T.md`, `OPT-B.md`, `BAKEOFF.md`; David 2026-11-03). Scope of
    both comparisons: the phonemes were at pitch 0 throughout (r17 held
    the phoneme's pitch, L1) and varied only in rate; pitch shifting was
    exercised on the spatial carrier only (the bench's pitch scenarios
    and the in-app A/B's spatial step). From r26 the phoneme is pitched
    by height, and no engine comparison covered that. David (2026-11-23)
    recalls A/B-testing time-shift only. The second
    engine, its switch and its tests are not shipped. I/O buffer 5 ms
    (was 21.3 ms). `AudioEngine.swift` changed by one method,
    `attachLiveSonificationNode` (graph wiring, L3; `R17-AudioEngine-diff.md`).
    Every phase row stamps `soundEngine` ("TDPSOLA").
  - **Transitions: no cuts or clicks (LOOPX, 2026-11-03).** A stroke begun
    inside the 0.4 s stop fade used to cut the sound for ~5 ms; it now
    crosses over (equal power, 20 ms), a switch of file fades in 20 ms (was
    3 ms), and the onset ramp is 8 ms (`LOOPX.md`, `pop2/POP2.md`: the 8 ms
    ramp is the shortest at which the carrier, the only clean tone, is below
    its steady state on every onset; its benefit on a phoneme is
    UNMEASURED by the meter, floor +-1 dB). A restart while the same sound
    still sounds continues the voice instead of replaying the attack
    (POP2 "resume, not crossover": a crossover of unrelated phase cancels,
    A mean -2.3 dB, worst -7.4). Clicks that depended on the playback rate
    were fixed inside TDPSOLA (David, "fix the clicks", 2026-11-03); the
    loop wrap is checked by a level/brightness step meter, not a click
    detector (`SEAM2.md`).
  - **Sound envelope by stroke (2026-11-05, every sound arm and phase that
    sounds).** The sound starts at once with the stroke and fades at once
    when the letter's last stroke ends (raised cosine, 50 ms, the shortest
    that stayed within ~2 dB of each sound's own roughness; `ENV3.md` 1c).
    Between strokes the hold adapts to the child: hold = clamp(2.0 x median
    of the last 5 lift-to-next-touch gaps, 0.5 s, 2.5 s), seeded at the old
    0.8 s; the stall cutoff scales with it (0.3 s x hold/0.8 s, 0.3-0.6 s).
    Why: David asked for it ("scaled based on the letter writing speed of
    each child"). The constants come from a model simulation, not child data
    (`env3/holdsim.txt`; no child gap data exists), so the new export
    columns `liftHoldSeconds`, `stallSeconds`, `strokeGaps`,
    `strokeGapMedianSeconds` are the data to re-tune from. A pitch jump over
    300 cents while the sound is held glides over 40 ms (F's second stroke
    in the spatial arm jumped +1041 cents; splatter -8.0 dB at 40 ms
    against -0.1 dB with no glide, `env3/pitchstep-sweep.txt`). A's loop-wrap pulse (ratio 2.63/2.43/2.55
    at rates 0.5/1/2) is reduced to 1.57/1.47/0.95 by a pitch-synchronous
    pre-blend (`ENV3.md` 3). L is equalised like A, I and M (`scripts/equalise_phoneme_periods.sh`,
    120 ms smoothing). Crackle in the phoneme sounds tracks the source
    recording (A worst), not the engine: no code change (`ENV3.md` 4).
  - **Phoneme onsets and the F loop (2026-11-05/06).** Each phoneme file
    opens with the recording's own onset (A 422, I 96, L 132, M 153, F 179
    ms), played once whenever the sound starts from silence, then the loop.
    Why: David, "the onsets help, especially for F", and he asked for onsets
    on all five (`onset/ONSET.md`). F's loop is L5 (4 s, equalised toward his
    own F attack; "L5 is definitely best", `floop/FLOOP.md`); synthetic F
    was rejected ("sounds like noise"), so F remains David's recording and
    its quality is open. AE-2 loudness is measured on the loop part only.
    New file sha256 first 16 hex: A 82662b128b859223, F 87f66b505d50c9ec,
    I 14fcbd97b618663e, L fa54666a0a254a68, M ecd939f12b27bb67
    (`r17d/R17D.md`).
  - **Coupling map M3 and F unstretched (supervisor, under David's
    delegation of 2026-11-06).** Pen speed -> rate: 0.8 at <= 50 pt/s, 1.0
    at 150, 1.25 at >= 400, piecewise linear, both arms (r5-r16: 0.5 at 50,
    2.0 at 800, rate 1 at 300 pt/s). Why: David heard 0.5x as bad for every
    F loop and 1x as tied to too high a stroke speed; the lane's data put
    98.4 % of scripted pen time at the 0.5 clamp (`rate/RATE.md`; scripted
    touches, no child data). The unvoiced F plays at natural speed whatever
    the pen speed (U1): the only variant with 0 % repeated frames, and noise
    has no tempo. Within the phoneme arm F's sound therefore does not follow
    pen speed. Accepted by ear 2026-11-06 ("Everything sounds good to me
    now").
  - **Observe dot unchanged at 0.36 units/s (supervisor, 2026-11-06).** The
    R17D build had slowed it to 0.171 so the demonstration played at rate
    1.0; that made every demonstration 2.1x longer, changing session time
    and the 20 s dry-run window for no sound gain David could hear. Under
    M3 the demonstration plays at about rate 1.17 (315 pt/s along vertical
    strokes) (`r17e/R17E.md`). Supersedes "guide speed set so the
    demonstration plays at rate 1.0".
  - **A and Ä stroke direction (2026-11-04).** Stroke 0 of A (Regular,
    Light and Schulschrift) and of Regular Ä now runs bottom-left to the
    apex ("the stroke should not go down but up"); strokes 1 and 2 are
    unchanged. For A this restores the pre-`caff3472` direction of stroke 0
    (digest-identical, `uix/UIX.md` 1), superseding the 2026-10-01 apex-down
    correction for that stroke only. G7 admits the change through three
    allow-list entries dated 2026-11-06 (`scripts/g7_allowlist.json`); their
    `candidateCommit` is a zero placeholder to replace with the squash sha.
  - **Session end screen (2026-11-04, approved on the iPad).** After the
    set's last letter a child-facing visual screen with a victory animation
    (`SessionEndScreenView`): no new sound (the recorded "Super gemacht!"
    stays), no score or star count, identical in every arm, shown once per
    child and only when every letter has a completed free-writing row. No
    export field (David: "it is just for the child"), hence no schema change
    from the screen. `docs/STUDY_DEVICE_DRYRUN.md` no longer says nothing
    is drawn at the end.
  - **Record-only parts.** The r16 `mergedAtUTC` / `pullRequest` (2026-11-02
    13:17, #90) are filled in; r17's are filled in (2026-11-06 11:19, #91).
  - **Pinned by** `LiveSonificationKernelTests`, `LiveSonificationAudioTests`,
    `SonificationRealtimeTests`, `StrokeEnvelopeTests`, `PhonemeOnsetTests`
    (incl. the dot pin), `SeamMeterTests`, `LoopX*` / `Pop*` regression
    suites, `ProtocolMatrixTests`, `VelocityMappingTests`,
    `StrokeGeometryGoldenTests`, `SessionEndScreenUITests`; mutation checks
    per lane in the files above. Last full device run: 1594 tests in 201
    suites passed (Release-Study and Debug-Study), AudioEngineTests 37 of
    37 via `Primae-DeviceTests` (`r17e/R17E.md`).

- **Protocol revision 18 — switchable sonification dimensions
  (2026-11-07).** Fourteen new rows in the proctor comparison
  section let David and the supervisors choose which properties of the
  writing movement the sound carries; every row defaults to r17 behaviour, so
  an install changes nothing until a switch is flipped. Why: the app
  hard-wired speed -> rate, x -> pan, y -> pitch (spatial arm only) and
  on-letter gating; distance from the stroke, direction along it, pen
  pressure and dysfluency were not sonified at all, so the supervisors'
  question — does the phoneme add anything over a sound that reacts to the
  writing? — could not be explored on the device
  (`wt-primae-audit-notes/r18dim/sonification-dimensions-spec.md`).
  - **The eight switches** (German label as shipped; default): `rateCoupling`
    "Tempo folgt dem Stift" (on); `pitchScope` "Höhe steuert Tonhöhe" (Nur
    Raumklang; its third state "Beide Klang-Arme" pitch-shifts the phoneme
    through TD-PSOLA); `pitchRangeCents` "Tonumfang der Höhe" (2 Oktaven =
    2400 cents); `soundGatingEnabled` "Ton nur auf dem Buchstaben" (on);
    `distanceToneEnabled` "Klang: Abstand vom Strich (dunkler, leiser)"
    (off); `directionMuteEnabled` "Klang: Richtung am Strich (rückwärts
    stumm)" (off); `pressureLoudnessEnabled` "Stiftdruck steuert die
    Lautstärke (Apple Pencil)" (off); `dysfluencyRoughness` "Klang: Stocken →
    Rauheit" (off).
  - **The six strengths** (Stepper label; default): `distanceToneFarLevelDB`
    "Abstand: Dämpfung am Rand" (-12 dB); `distanceToneFarCutoffHz` "Abstand:
    Grenzfrequenz am Rand" (800 Hz); `directionMuteBackwardCosine` "Richtung:
    Rückwärts-Schwelle" (-0.25); `pressureLoudnessRangeDB` "Stiftdruck:
    Lautstärkeumfang" (18 dB); `dysfluencyRoughnessDepth` "Rauheit: Tiefe"
    (0.8, shown as 80 %); `dysfluencyRoughnessRateHz` "Rauheit: Rate" (40 Hz).
    **Frozen at these values as the defaults-when-on** (David 2026-11-07:
    land with the current values rather than wait for the try-out; tuning
    them after a try-out on the iPad is a later protocol revision).
  - **Matching discipline.** Each switch drives both sound arms through the
    same coupling function (`ArmCoupling.parameters`), so the phoneme-vs-
    spatial contrast stays matched; only `pitchScope` can separate the arms
    and defaults to the r17 spatial-only behaviour.
  - **Stamp.** All fourteen new keys are appended to the existing
    per-session/enrolment `nonDefaultStamp` (26 fields in total), so no
    exported row can hide which dimensions were on; the export schema is
    unchanged. `StudyProtocol.revision` is 18.
  - **Verification.** Full `PrimaeNativeTests` on the physical iPad,
    Release-Study, on the landed content (revision 18): 1668 tests in 211
    suites passed (`r18dim/int/logs/l1-full-rel-r18.log`); `AudioEngineTests`
    via `Primae-DeviceTests` on the iPad: 37 tests, 0 failures, on the same
    code before the revision bump (`r18dim/int/logs/n6-audioengine.log`).
    A review found one defect (a session launched in the silent arm never
    delivered the roughness strengths to the engine), fixed with a device
    regression test; three mutations the tests first missed (s7-3, s7-3b,
    s7-8b) are now caught (`r18dim/int/REPORT.md`).
  - **Not done.** PopCapture phoneme A on the device: the XCTest "Enable UI
    Automation" sheet asks for the iPad passcode (the simulator fallback
    passed). The six strengths were not tried on the iPad before freezing.
    Review items N4 (the axis demonstration ignores the pitch switch), N8
    and N10 (a reversed-then-stopped pen stays muted with the direction
    switch on) are open for David (`r18dim/review/REVIEW.md`).

- **Protocol revision 19 — r18 review follow-ups N10 and N4 (2026-11-07).**
  Two defects the r18 review left open for a decision
  (`wt-primae-audit-notes/r18dim/review/REVIEW.md`, N4 and N10), both in
  settings a proctor must switch on. Nothing changes at the defaults: the
  comparison stamp of an untouched session is still empty and the r18
  behaviour is reproduced value for value. Design notes:
  `wt-primae-audit-notes/r19/REPORT.md`.
  - **N10 — a reversed-then-stopped pen stayed muted.** With "Klang: Richtung
    am Strich" on, `StrokeMovementTracker` kept the last movement while the
    pen was stationary, so a child who reversed and then held still inside
    the gate heard nothing, and a lift after a reversal played a muted tail.
    Decided: "no movement, no direction". The tracker now forgets its
    direction (and re-anchors) when no kept sample (>= 1.5 pt from the last
    kept point, the existing jitter hysteresis) has arrived for the child's
    stall cutoff (`StrokeTempo.stallSeconds`, 0.3-0.6 s), so a stopped pen is
    not muted and a pen that resumes starts from its own new direction. **No
    new constant**: both numbers already decide when the pen counts as still.
    At the lift the mute is cleared when the last written tone was muted
    (`settleCouplingAtLift`), so the tail is never muted by a past reversal.
    A pen still moving backwards, however slowly, stays muted. Limit: a
    finger held perfectly still sends no samples, so the engine's stall idle
    (the same cutoff) ends the sound at the moment the tracker would unmute;
    the unmute is audible for a pen that keeps sending samples (Apple Pencil
    jitter) and for the lift tail. Whether there is sound at all is decided
    exactly as before.
  - **N4 — "Höhe steuert Tonhöhe" did not reach the axis demonstration.** The
    researcher-only pre-task axis sweep (Achsen-Vorführung, off by default)
    wrote `SpatialSonification.pitchCents(forNormalizedY:)` unconditionally,
    so with the pitch switch on Aus it still swept pitch. Decided: route it
    through `pitchCoupling.cents(forNormalizedY:arm:)`, the function the pen
    and the observe dot use. Aus writes no pitch (the sweep still pans); a
    smaller "Tonumfang der Höhe" narrows the sweep; at the default (Nur
    Raumklang, 2400 cents) the call returns the r18 expression, asserted
    sample for sample. **Clarification:** the axis demonstration exists only
    in the spatial arm (the phoneme arm's pre-task demonstration is the plain
    window and has no sweep), so "Beide Klang-Arme" adds nothing to it: it
    uses the same range as the other scopes. No phoneme-arm sweep was added
    (a new behaviour, not routing). The two Settings hints are corrected (the
    pitch-scope hint no longer says the demonstration ignores the switch; the
    axis-demonstration hint names the switch).
  - **Stamp / record.** No new setting, no export change.
    `StudyProtocol.revision` is 19; the r18 entry's merge metadata is filled
    in (2026-11-07 17:10 UTC, #92).
  - **Verification.** Full `PrimaeNativeTests` on the physical iPad,
    Release-Study, on the landed content (revision 19): 1677 tests in 211
    suites passed (`r19/logs/full-rel.log`); `AudioEngineTests` via `Primae-DeviceTests` on the
    iPad: 37 tests, 0 failures
    (`r19/logs/ae.log`). New tests (`StrokeToneTests`,
    `AxisDemonstrationSwitchTests`): 34 tests in 4 suites failed with 2 issues before the fix
    and passed after
    (`r19/logs/a1-new-tests.log`, `a2-new-tests.log`). Mutation checks on
    the device, each RED then restored, counts read from the logs (`r19/logs/m-*.log`):
    N10 never forgets 18 tests in 2 suites failed, 5 issues; no unmute at the
    lift 18/2, 2 issues; `penMoved` never called 18/2, 2 issues; N4
    demonstration ignores `pitchCoupling` (the r18 write) 11 tests in 1
    suite, 19 issues; scope ignored 11/1, 1 issue; span ignored 11/1, 18
    issues; default not the r18 value 11/1, 13 issues.
  - **Not done.** The audible N10 unmute was not heard on the iPad (the
    tests pin the values written to the engine, not what a child hears).
    A phoneme-arm axis sweep is not built.

- **Protocol revision 20 — the r18 audio stages measured on the iPad, and
  smoother transitions (2026-11-08).** Lane R20 measured what the r18
  sonification switches cost and how they move, on the study iPad, and
  changed implementation details that the numbers showed were wrong. Nothing
  changes at the defaults: with every switch off the render is the r17 render
  bit for bit (pinned by the existing r18/r19 tests, all green) and the
  comparison stamp of an untouched session is still empty. No switch,
  strength or default-when-on value is added or changed. Full report:
  `wt-primae-audit-notes/r20/REPORT.md` (the measurements and changes),
  `r20/REPORT-FIN.md` (the onset question, the landing).
  - **Why.** r18 shipped the stages with design numbers ("about 12 ms at 512
    frames, mute complete in ~100 ms") that were never read off the output at
    the I/O size the iPad really runs. Measured: 235.2 source frames per call
    (the 44.1 kHz node behind the mixer's converter; 256 hardware frames at
    48 kHz; `env3/raw/env3/*/rt.tsv`). All figures below are Release-Study on
    the iPad, read from the rendered output (`R20StageSupport`, a second
    kernel with every stage off as the sample-for-sample reference).
  - **A1 cost: not a problem.** Per call (budget 5333 us), all stages on adds
    1.7 us (r19) / 2.4 us (r20) to a 3.5 us kernel: 0.10-0.11 % of the budget
    (mean and p99); the worst single call in any configuration is 55.1 us
    (r19) / 44.4 us (r20), 1 %. The roughness `cos()` is +0.8 us (0.016 %):
    no phasor table was built. r20's per-sample pressure curve costs +0.7 us
    more than r19's per-call ramp (0.013 %), accepted
    (`r20/logs/a-measure.log`, `b-all-measure.log`).
  - **A2 time constants: they depended on the buffer.** r18/r19 smoothed once
    per audio buffer, so tau changed with the buffer: tone gain / mute tau63
    3.3 / **6.0** / 13.1 ms at 128 / 235.2 (the iPad) / 512 frames, mute
    -60 dB at 21.4 / **39.4** / 85.8 ms; the code comment's 12 ms and 100 ms
    are the 512-frame column. The iPad's real value was half of the stated
    one. The pressure gain was smoothed only inside one call (tau63 3.3 ms,
    99 % at 5.3 ms on the iPad), the cutoff 3.4 ms. r20: gain, mute and
    pressure **6.0 ms at every size** (mute -60 dB at 41.5 ms), cutoff 12.1-
    15.3 ms (12 ms target) (`a-measure.log`, `a-measure2.log`,
    `b-all-measure.log`).
  - **A3 clicks.** Against r17's own transitions on the same sounds (stop fade
    +0.1 / -0.1 / +0.2 dB, letter-end raised cosine 50 ms +1.5 / +1.3 / +0.7
    dB of high-frequency share, carrier / I / A): r19 opening the distance
    filter (800 Hz -> 20 kHz) made the largest sample step **4.34x** the
    sound's own on the carrier (I 0.73x, A 0.72x), because the filter
    coefficient jumped at the call edge while the filtered state lagged;
    r20 0.99x (reproduced offline 4.46x -> 0.99x). A pressure jump 1 -> -18 dB
    splattered **+2.2 dB** (carrier; I -0.7, A -0.4) in r19, **+0.5 dB** in
    r20. The mute steps, level steps, distance-far on, roughness start/stop/
    steady and a pressure ramp at 120 Hz were all at or below the r17 fade
    reference in r19 and stay within 0.1 dB (`a-measure.log`,
    `a-measure2.log`, `b-all-measure.log`).
  - **A4 direction-mute chatter** (real view model and dispatcher, synthetic
    pen 150 pt/s at 120 Hz, heading at the -0.25 threshold = 104.5 degrees,
    toggles of the mute written per second): r19 5.20 / 5.60 / 6.80 per second
    at 0.3 / 0.7 / 1.5 pt of position jitter (23 flickers shorter than
    100 ms at 0.3 pt); r20 0.20 / 1.20 / 3.60. With +-8 degrees of wobble at
    0.7 pt: 4.20 -> 1.20. The jitter values are assumptions (Pencil ~0.3, a
    finger ~0.7 or more); the grid is the evidence. A clean reversal is
    unchanged: mute 150 ms after the reversal, unmute 83 ms after the turn,
    identical for margin 0 and 0.3 (`a-measure.log`, `b-all-measure.log`,
    `b-hyst1.log`).
  - **A5 onset with each switch on** (the r17 instrument, N = 8, mixer tap;
    +5.8 ms outputLatency = speaker): no stage adds measurable latency to
    the carrier (10.0-15.0 ms at the mixer in every scenario, before and
    after, inside the method's 2.5 ms resolution). Distance on moves the
    phoneme arm's -20 dB point to 40.0 ms (control 22.5-25.0): the recorded
    phoneme's first 70 ms are brighter than its vowel, so the 4 kHz low-pass
    lowers them more; that is the sound's shape, the carrier does not move.
    The "all on" phoneme row is an instrument artefact (the roughness
    developed from the scheduler's jitter before the reference window) and
    is skipped by the assertion (`a5-onset-base2.log`, `a5-onset-after.log`).
  - **Decisions (implementation, targets unchanged).** (1) Smoothing in
    seconds: tone gain and mute 6 ms, pressure gain 6 ms, per-sample one-pole
    (the roughness depth already was, 30 ms); cutoff 12 ms in the log domain.
    Rule: the smallest tau whose mute splatter stays at or below r17's own
    letter-end fade on the same sound. Mute-on splatter, carrier / A, at tau
    3 / 6 / 12 / 20 ms: +1.5 / +1.0, **+0.6 / -0.3**, +0.3 / +0.1, +0.2 / -0.1
    dB (A's letter-end reference is +0.7: 3 ms fails). 6 ms is also what the
    iPad already did at its buffer, so the gain and mute a child heard in
    the r18 try-out do not change; 12 ms and 20 ms buy about 0.3 dB and delay the
    mute to -60 dB at 83 ms and 138 ms (`b-sweep1.log`). The cutoff is 12 ms
    because the 2-pole candidate opens 1.47x / 1.17x / **1.09x** / 1.07x at
    tau 3 / 6 / 12 / 20 ms; the distance changes slowly, so a slower cutoff
    costs nothing. (2) The filter coefficient is interpolated across each
    call and is 1 (the signal itself) at and above the 20 kHz bypass
    frequency, so opening the filter ends continuously. (3) Direction-mute
    hysteresis, `StrokeTone.releaseMarginCosine = 0.3`: the mute starts below
    -0.25 and, once on, ends only above +0.05 (the pen no longer moving
    backwards at all). The state is the last tone the touch path wrote
    (`lastCouplingParameters`, nil at the lift): no new state; pure
    `StrokeTone.make` defaults to no hysteresis (the observe dot has none).
    Toggles at 0.7 pt jitter for margins 0 / 0.2 / 0.3 / 0.4: 5.6 / 2.2 /
    1.2 / 0.7 per second, clean-reversal latency unchanged at every margin;
    0.3 is the largest margin that still releases only when the pen is not
    moving backwards at all (0.4 would hold the mute through a pen already
    81 degrees off the stroke) (`b-hyst1.log`). (4) Not changed, by
    measurement: the roughness oscillator and smoothing, `AudioEngine.swift`,
    `StrokeTracker.swift`, every default.
  - **Decided 2026-11-08: one-pole and 6 ms stay; no protocol revision.**
    David listened to the blind A/B below and could not hear a clear
    difference, and asked for a decision from the data. The supervisor kept
    the one-pole: if the study's own listener cannot tell the two apart, a
    child will not either, so a switch would cost a protocol revision and buy
    nothing audible. The one-pole is also the measured filter (no filter-open
    click, 0.99x; no added carrier latency), while the 2-pole's firmer
    darkening would likely push the phoneme's -20 dB onset point further than
    the +15 ms the one-pole already adds with distance on (A5) — unmeasured,
    and on the arm whose point is an intelligible phoneme. 6 ms stays because
    it is the smallest tau within r17's letter-end splatter (above); 12 ms
    only slows the mute. The 2-pole code stays in the kernel, unwired.
    What was offered: a 2-pole (Butterworth TPT state-variable, -3.01 dB at the cutoff,
    11.8 dB/octave measured between 2x and 4x) exists in the kernel
    (`TPTLowpass`, `setStrokeLowpassSlope(.sixDB | .twelveDB)`, default
    `.sixDB`) and is NOT wired to any setting. Shipping it as a study switch
    needs a `StudyComparisonSettings` key, its stamp, a settings row and a
    protocol revision (the `distanceToneFarCutoffHz` change set). Page:
    `wt-primae-audit-notes/r20/listening-r20.html` (sha16 eaf8f8331bd187c2;
    key `listening-r20-key.txt`): section 6 is the blind A/B (one-pole against
    2-pole), 1b hears the tau at 3 / 6 / 12 / 20 ms, 2-5 the click fixes, the
    pressure jump, the chatter with and without hysteresis, and the scripted
    pen on the letter I in both arms through the real engine, r19 against r20.
    The click fix, the pressure smoothing and the hysteresis are not a choice.
    The filter part of this decision was superseded the same day by David's listening (r21, below); 6 ms stands.
  - **The phoneme arm's onset figure in r17 is stale (a correction, not a
    change).** r17's text and entry give first move -> audible as a median of
    13.3-15.8 ms at the speaker, both arms. For the phoneme arm that held until
    R17D (2026-11-05/06) put each phoneme's recorded onset at the head of its
    file; since then the same instrument
    (`LiveSonificationOnsetDeviceTests`, the letter I, unchanged) reads 22.5-
    27.5 ms at the mixer, 28.3-33.3 ms at the speaker: R17D's own first device
    run, 2026-11-06 00:52, 22.5 / 28.3 (`r17d/logs/iter1-dbg-device.log`), the
    same in r17e (`r17e/logs/unit-rel.log`), and on unmodified main in R20
    A5 (`r20/logs/a5-onset-base2.log`). The spatial arm is unchanged (mixer
    10.0-12.5, speaker 15.8-18.3 ms). **It is the recording, not the engine.**
    Measured on the iPad per letter, with the pre-R17D file (loaded without
    its onset, the same engine and view model) against the shipped file: the
    engine's first non-zero sample reaches the mixer 10.5-12.5 ms (median)
    after the first move in every one of the ten cells, before and after, but
    the -20 dB point (the first 5 ms window at >= -20 dB re the sustained
    level) moves from 10.0-12.5 ms to 25.0 (I), 27.5 (L), 25.0 (M), 25.0 (F)
    and, for A, stays at 12.5 ms (A's rough start already sits at about -20
    dB). Why: the recorded onsets start quieter than the sustained sound they
    lead into (the letter I, in 10 ms steps from 10 ms after the first move:
    -44 -19 -27 -16 -23 -16 dB re sustained, then 0 dB from 70 ms; time to
    -6 dB 70 ms, was 15 ms), so the
    level criterion is met 12.5-17.5 ms after the first sample (offline,
    through the same kernel: I 12.5, L 17.5, M 12.5, F 12.5, A 0.0 ms; the
    pre-R17D files 0.0 ms for all five). R17D's own notes predicted "up to
    +16 ms, unmeasured on the device" (`onset/ONSET.md`, "Reading"); measured
    +15 to +17.5 ms. Of the other changes R17D made, the exemption of the
    onset from the AE-2 gain measure is a constant per file and the observe
    start's dropped 120 ms fade-in is not on the stroke path, so neither enters
    a stroke-start figure. In words for a reader of the r17 entry: the 13.3-
    15.8 ms is the spatial arm's, and the phoneme arm's until R17D; for the
    phoneme arm as shipped (r17, R17D onwards) read 28.3-33.3 ms to the
    -20 dB point at the speaker, of which about 11 ms is the engine and the
    sound's own quiet start the rest, with the sound audible from its first
    sample. The L4 bound (<= 70 ms at the speaker) holds for every phoneme
    (largest single reading 35.8 ms). No sound was changed.
    Data: `r20/logs/fin-split.log` (device), `r20/fin/logs/offline.log`
    (offline, `r20/fin/drv/`).
  - **Stamp / record.** No new setting, no export change.
    `StudyProtocol.revision` is 20; the r19 entry's merge metadata is filled
    in (2026-11-07 19:18 UTC, #93).
  - **Verification.** Full `PrimaeNativeTests` on the physical iPad,
    Release-Study, on the landed content (revision 20): 1692 tests in 214 suites passed
    (`r20/logs/fin-full2.log`); the 26 instrument and capture tests
    (`R20StageMeasurementTests`, `R20OnsetDeviceTests`, `R20Capture*`,
    `R20OfflineListening*`) skip in a plain run, opt-in with
    `TEST_RUNNER_R20_INSTRUMENTS=1`; `AudioEngineTests` via
    `Primae-DeviceTests` on the iPad: 37 tests, 0 failures (`r20/logs/fin-ae.log`). New
    tests (`AudioStageSmoothingTests`, four suites: smoothing in seconds at 64
    to 1024 frames, the 2-pole, the hysteresis, a settled stage equal to the
    r17 render bit for bit): with the r18 suites 53 tests in 7 suites passed
    (`r20/logs/b-reg2.log`). Mutation checks on the device, each RED then the
    clone reset, counts read from the logs (`r20/logs/m-*.log`): gain back to
    a per-call fraction 8 tests in 1 suite failed, 9 issues; pressure back to
    a per-call fraction 8/1, 5; filter coefficient stepped at the call edge
    8/1, 1; cutoff a per-call fraction 8/1, 5; no snap back to neutral 8/1,
    1; hysteresis margin not passed by the touch path 3/1, 2; `wasMuted`
    ignored 3/1, 4; 2-pole with the wrong Q 4/1, 3; slope switch ignored 4/1,
    1. The iPad's container (10 enrolments, 9 archived children) was
    identical, file for file by sha256, before and after every run.
  - **Not done.** Nothing was listened to by David yet (the page above). No
    CI or simulator run (no iPad simulator on this Mac; the device suite is
    the measurement). The audible effect of the hysteresis and of the click
    fixes was not heard by the lane, only measured. The phoneme arm's onset
    is not changed, and r17's text is not edited.

- **Protocol revision 21 — the distance dimension's low-pass is the 2-pole
  (David's choice by ear, 2026-11-08).** Nothing changes at the defaults: the
  distance dimension is off by default, with every switch off the render is
  the r17 render bit for bit (pinned) and the comparison stamp of an untouched
  session is still empty. With "Klang: Abstand vom Strich (dunkler, leiser)"
  on, the sound is darkened by a 2-pole, 12 dB/octave Butterworth low-pass
  (Zavalishin TPT state-variable, `TPTLowpass`) in BOTH sound arms instead of
  r18-r20's one-pole, 6 dB/octave, at the same cutoffs (20 kHz = no filter on
  the stroke, 800 Hz at one gate radius and beyond, log-interpolated). It is
  not a new setting: the one-pole and the unused slope switch
  (`setStrokeLowpassSlope`, `LowpassSlope`) are removed, and while the cutoff
  is at the 20 kHz top the filter is not run at all. No `StudyComparisonSettings`
  key, stamp or settings row. Full report:
  `wt-primae-audit-notes/r21/REPORT.md`.
  - **Why.** The r20 lane built the 2-pole as an unwired candidate and put the
    one-pole against it in a blind A/B (`r20/listening-r20.html`, section 6:
    the carrier, the phoneme I and the rough A through the kernel, and two
    captures of the scripted pen on the letter I through the real engine, one
    per arm; key `listening-r20-key.txt`). The first listening (above) was
    inconclusive and the supervisor kept the one-pole; later the same day,
    listening to the same section again, David picked the 2-pole in all 5
    rows. That is the
    study's own listener choosing the firmer darkening, so it ships. The
    supervisor's earlier worry (the 2-pole would push the phoneme's -20 dB
    onset point further than the one-pole) was measured below instead of
    assumed.
  - **Edge step, measured on the iPad (Release-Study; the sound's own largest
    sample-to-sample step as the unit; `r21/logs/m2-a3a2a1-final.log`).**
    Opening 800 Hz -> no filter: carrier 1.09x (the one-pole 0.99x),
    I 0.63x, A 0.81x. Closing no filter -> 800 Hz: carrier 1.01x, I 0.59x,
    A 0.50x. Splatter against the sound's own HF share: opening +0.1 dB,
    closing -0.3 dB (carrier); distance-far on +0.2 dB (r17's own letter-end
    fade: +1.5 dB). The cutoff glide, fitted by replaying the 2-pole through
    the engine's chunking (`R20.fitCutoffTau`): tau 12.00 ms, residual 0, at
    128 / 235.2 / 256 / 512 / 1024 frames (`r21/logs/m4-a2-fit.log`; the old
    one-pole inversion of `cutoffTrack` cannot read a 2-pole and is gone). Cost
    per call (budget 5333 us), distance + the rest all on: 6.3 us mean, p99
    6.54 us, 0.12 % of the budget (r20: 6.0 us); distance on alone (the "tone"
    row, -12 dB + 800 Hz) 4.9 us (r20 4.5 us); worst single call 50.7 us, 1 %
    (same log).
  - **Onset (the supervisor's open question), phoneme and spatial arm: the
    real view model, touch path and engine on the iPad, the letter I, guided
    phase, a stroke at 150 pt/s, clock at the first move sample, first 5 ms
    window >= -20 dB re steady at the mixer; medians, ms; `r21/logs/m1-onset-base2.log` (one-pole against 2-pole, same
    run) and `r21/logs/m5-onset-final2.log` (the shipped 2-pole).**
    Phoneme arm: dimension off 25.0 (both runs); pen 0.5 gate radius off the
    stroke: one-pole 37.5, 2-pole 30.0 (m1) / 27.5 (m5); 0.8 gate radius:
    one-pole 65.0 (speaker 70.8), 2-pole 67.5 (speaker 73.3) in both runs.
    Spatial arm: 12.5 in every cell. The engine's first non-zero sample
    reaches the mixer ~10-13 ms after the first move in every cell (medians
    9.8-13.1),
    so the filter adds no latency; the carrier is not delayed. The 2-pole is
    not worse than the one-pole (better at 0.5, +2.5 ms = one resolution step
    at 0.8): no stop.
    **Level, not latency, and not new:** far from the stroke (0.8 gate
    radius) the phoneme's -20 dB point is 65-68 ms with EITHER filter,
    because the darkening removes most of the high-frequency energy of the
    recorded phoneme's start (the letter I, 10 ms steps from 0 ms, re steady: -134 -54 -37 -37 -28 -36 -19 -5 dB at 0.8, against
    -158 -44 -19 -26 -16 -24 -16 0 off; `env0-110ms` column of the logs), so
    about its first 65 ms sit more than 20 dB below the rest of the sound. It
    is the dimension doing its job, present since r18 (r20 A5 saw +15 ms at
    half a radius), and it touches the L4 bound of 70 ms at the speaker at
    0.8 gate radius with either filter (70.8 one-pole, 73.3 2-pole). The
    child-facing text of the r21 entry says so. The bound holds in the
    default state, on the stroke and half a radius off it (33.3-35.8 ms at the
    speaker at 0.5 for the 2-pole). The onset instrument is a scratch test
    (clone commit `bdf4796a`, `r21/clone`), not in the landing.
  - **Tests.** `AudioStageSmoothingTests`: `TwoPoleLowpassTests` (renamed "R21
    the distance low-pass is the 2-pole") now pins that the render at 800 Hz
    IS the TPT Butterworth of the unfiltered sound (carrier and phoneme,
    within 1e-5 of the peak), that it is darker than the old one-pole above
    3 kHz and bounded, the Butterworth response, stability under a cutoff
    jumping between 100 Hz and 20 kHz every call; `StageSmoothingSecondsTests`
    adds closing without a step (carrier, I, A), the render at the 20 kHz top
    with the level moving equal to the r17 render times the gain curve bit for
    bit (the filter is not in the path) and the cutoff glide fitted through
    the 2-pole. The r20 slope-switch tests and instrument renders of the
    one-pole are removed; the opt-in R20 instruments stay opt-in.
  - **Mutation checks on the device (Release-Study; clone reset after each;
    counts read from `r21/logs/m-*.log`).** RED: the one-pole instead of the
    2-pole 4 tests in 1 suite failed, 2 issues; the 2-pole replaced by a
    pass-through while the cutoff is below the bypass 14 tests in 2 suites, 15
    issues; the cutoff approach a per-call fraction 10/1, 7; the bypass branch's gain
    not snapping back to 1 10/1, 1; the bypass branch's gain times 0.9999
    10/1, 1; wrong Q (0.5 instead of sqrt 2 damping) 4/1, 3. GREEN, and why: the bypass skip removed 14 tests in 2 suites
    passed: it is an optimisation, not behaviour (with the wet mix at 0 the filter
    branch returns the sample untouched, bit for bit; the bit-exact pin
    `noFilterAtTheTop` is what proves it); the wet mix stepped at the call edge, and the
    filter's entry state not carried (two variants, 10 and 14 tests passed): these
    change only the first call after the filter leaves the bypass, where the
    cutoff is still ~20 kHz and the wet mix starts at 0, so the difference is
    a few samples at a level below anything the closing-step measure (1.01x)
    can see. Not killed, judged equivalent in effect.
  - **Stamp / record.** No new setting, no export change.
    `StudyProtocol.revision` is 21; the r20 entry's merge metadata is filled in
    (2026-11-08 15:08 UTC, #94); the r21 entry's own metadata is for the
    landing.
  - **Verification.** Full `PrimaeNativeTests` on the physical iPad,
    Release-Study: 1694 tests in 214 suites passed
    (`r21/logs/full-rel.log`; XCTest part 47 tests, 24 skipped = the
    simulator-only skips and the opt-in instruments, 0 failures);
    `AudioEngineTests` via `Primae-DeviceTests` Debug-Study: 37 tests, 0
    failures (`r21/logs/ae.log`). The iPad's container (10 enrolments, 9
    archived children) was identical, file for file by sha256, before and
    after the runs.
  - **Not done.** The audible effect on a child was not tested (David heard the
    two filters; the study has no listener of age 5-6 for it). No CI or simulator run.
    The listening page's section 6 is kept as the record; its device
    captures (the "svf12" files) came from the r20 build.

- **Protocol revision 22 — A's recorded onset is kept under digital full
  scale at A's loudness gain (audit 2026-11-10, lane ONSET-CEILING).**
  Phoneme arm, letter A only. One glottal pulse in A's recorded onset (file
  samples 2671-2692, 60.6-61.0 ms into the file; about 44 ms after the sound
  starts, since the renderer starts at the analysis onset, file sample 756)
  peaks at -4.01 dBFS; A's AE-2 gain is +5.92 dB (1.9767, measured on the
  loop part since R17D), so the renderer's output reached +1.91 dBFS, 10
  samples over full scale, on every start from silence (a stroke after a real
  stop, the observe demonstration), the same at every rate (the onset plays
  at rate 1). The r17 captures on the study iPad show the same +1.91 dBFS at
  the kernel and up to +0.09 dBFS on the main mixer after the constant-power
  pan (`r17d/raw/r17d/*/kernel.wav`, `mixer.wav`). Whether the iPad's output
  stage clipped those samples, and whether that was audible, was never
  measured; the change removes the condition instead of measuring its
  effect. The fix: at renderer init, after the onset is restored as recorded
  (R17D, ONSET.md section 7.3), the samples of the onset (file start to the
  loop start) whose value times the gain the kernel plays them at exceeds
  -0.5 dBFS get one smooth local dip (`TDPSOLAOnsetCeiling`: flat at
  ceiling / peak across the group of over-ceiling samples, raised-cosine
  tapers of 4.3 ms = 190 samples each side). For A: 2.41 dB deep across file
  samples 2671-2706, the dip spans 2481-2896 (416 samples, 9.4 ms); peak
  after the change -0.500 dBFS. Everything else is bit-identical. Reports and
  scripts: `wt-primae-audit-notes/audit-2026-11-10/onset-ceiling/REPORT.md`
  (offline), `.../onset-ceiling/MUTATION-REPORT.md`,
  `.../r22-device/REPORT.md` (the iPad).
  - **Why this design and not another.** Lowering `loudnessTargetRMS` for
    all files changes every stimulus in both arms by 2 dB and ends the
    carrier's unity gain (AE-2); capping A's gain breaks the level match
    between letters; scaling A's whole onset changes the onset-to-loop level
    step over 0.4 s; a limiter in the real-time render path is new real-time
    code for a defect fixed at init.
  - **Is the file peak the whole problem? Measured offline, not assumed.**
    Every study stimulus through the renderer sources (`swiftc -O` driver,
    32 s each including the onset, 512-frame chunks) at rates 0.8, 1, 1.25,
    the carrier also at 0, +-530 and +-1200 cents, times the file's gain:
    before, only A passes full scale (10 samples at every rate, peak
    +1.91 dBFS); F -1.48, I -10.04, L -10.88, M -11.07, carrier -12.00 dBFS,
    0 samples over. Overlap-add at rates other than 1 pushes no other file
    over. A's loop after the onset peaks -7.3 dBFS. After: 0 samples over
    full scale or over -0.5 dBFS in all 30 renders; F, I, L, M and the
    carrier renders are bit-identical (sha256); A differs only inside the
    dip, by at most 2.41 dB (largest absolute change -10.4 dBFS after the
    gain). The renderer at gain 1 (every other test builds its sources at
    gain 1) is bit-identical to before, so no existing golden moves.
  - **Design points settled by measurement.** Ceiling -0.5 dBFS at the
    kernel output: at full pan the constant-power pan passes the kernel level
    to one channel, so neither channel can exceed it; the distance
    dimension's 2-pole low-pass (off by default) raises a peak by at most
    0.033 dB over these renders (A at 12 kHz: -0.467 dBFS, under full scale;
    before the change the same filter left 31 samples over full scale across
    the renders). Taper one pitch period of A (233 Hz): 0.5, 1, 2 and 4
    periods all bring the peak to -0.500 dBFS with less than 0.7 % of the
    change's energy above 3 kHz; one period keeps the change short (9.4 ms)
    while covering the pulse's own period on each side. The taper length was
    set by this measurement, not by ear.
  - **On the study iPad (2026-11-10).** The engine's own output, captured by
    `PopCapture` during the scripted phoneme-arm session on A (Debug-Study
    built with optimisation, the r17d recipe; loudspeaker route, 48 kHz,
    5.33 ms buffer, no dropped sample in any ring): each of the nine A
    onsets from silence peaks at -0.500 dBFS at the kernel output, 0 samples
    over full scale and 0 over -0.5 dBFS in the whole capture; the r17
    capture of the same script, read with the same script
    (`r22-device/onset_level.py`), has +1.907 dBFS and 10 samples over full
    scale at each of its seven A onsets. Main mixer: no sample at or over
    full scale (peaks -2.35 / -2.66 dBFS; r17: +0.09 dBFS, 2 samples). The
    two captures are separate runs of the script, so only "none over full
    scale" and the kernel level are the finding, not the exact mixer peak.
    In the F session the nine F onsets are unchanged (-4.051 dBFS in the
    first 200 ms, before and after); its last onset is A's observe
    demonstration, which the app reaches after F, and it moved from
    +1.907 to -0.500 dBFS like the others.
  - **Tests.** `OnsetCeilingTests` (new, 8 tests): the pure function (a pulse
    over the ceiling comes out at it; the gain is applied; samples outside
    the dip are bit-identical and the dip spans the group plus one taper each
    side; the dip's gain moves by no more than a raised-cosine slope per
    sample; under-ceiling input, a bad gain or a pulse outside the range are
    returned unchanged; the constants), every study file at its REAL gain
    stays at or under the ceiling at rates 0.8, 1, 1.25 (carrier +-530
    cents), and A at its gain differs from A at gain 1 only inside file
    samples 2481-2896, by at most 2.5 dB, the twin included. Full
    `PrimaeNativeTests` on the study iPad, Release-Study with testability,
    Xcode 27.2 (27B52): 1705 tests in 216 suites passed (1697 in 215 before
    this change). Mutation checks on the iPad, suite filter, 8 tests in 1
    suite in every run: the limit call removed, `makeRenderer` without the
    gain, the twin without the gain, the taper replaced by a step, the margin
    inverted, detection without the gain, detection outside the range and the
    ceiling constant changed each turn the expected test RED. Widening the
    limited range from the onset to the whole buffer stays GREEN: on today's
    files no loop sample reaches the ceiling, so that bound changes nothing
    and no test pins it. These runs were made on the tree before this entry,
    the r22 history text and four code comments were finalised (the suite's
    display name lost the word "DRAFT"); no test reads those texts.
  - **By ear.** Not judged by ear before it landed. A Release-Study build
    of this change was on the study iPad for a listening pass (phoneme arm,
    pen-down from silence, the observe demonstration); David chose to land
    on the measurements instead (2026-11-11: "Just land it, I'll tell you
    if I find something when actually using the app"). What he reports
    from use is recorded here when it comes.
  - **Stamp / record.** No new setting, no export change.
    `StudyProtocol.revision` is 22.

- **Protocol revision 23 — the tracing screen's guide marks are easier to
  see (design audit 2026-11-10, findings 4, 6, 7, 10, 11).** Every arm and
  every phase identically: what the child sees changes, nothing the child
  hears or does, so the contrast between the arms is untouched.
  - **What changed.** Ghost line light blue #93C5FD solid (5.0 to 1 on the
    glyph; was 1.17). Start dots opaque with a 3 pt paper outline and a
    white tick on a finished stroke (done, active and pending now differ in
    form; were green, blue, grey at 75 %, 2.0 to 3.0 to 1 on the glyph). The
    ink keeps its colour and widths and gets a 3 pt paper casing per side
    (edge 8.6 to 1 on the glyph; the ink alone was 2.40). Phase dots 12 pt,
    brand blue (5.17 on white; was 3.62), pending ring #64748B 2 pt (4.76;
    was 1.74), no pulse under Reduce Motion. Status bar hidden on the
    child's screen. Values: `TracingCanvasStyle.swift`, pinned by
    `TracingCanvasStyleTests`.
  - **How it was chosen.** For each finding, two candidates and the current
    screen were rendered in the running app on the study iPad (a scratch
    build with launch-argument switches, never landed) and laid out as
    A / B / C crops of the same state on the r23 design canvas
    (https://claude.ai/artifact/CDC9uj3JTJ489DxF61hB23; shots in
    `wt-primae-audit-notes/audit-2026-11-10/design-round/shots/candidates`).
    David delegated the pick (2026-11-11: "I rely on you to take the right
    decision on the rest"); the seat took candidate B throughout. The
    rejected options: a paper-coloured dotted ghost line (reads as gaps in
    the letter), a single start dot (drops the order of the strokes still
    to come), a lighter ink over the glyph only (the ink would change colour
    between guided tracing and free writing).
  - **Not changed.** Glyph, paper, red endpoint ring, observe guide dot,
    chevrons (44 pt: the proctor's control on the child's screen; a study
    session advances on its own, and a larger target invites accidental
    taps). Audit findings 1 and 2 concern the `direct` phase, which no study
    session runs since D5.
  - **Stamp / record.** No new setting, no export change.
    `StudyProtocol.revision` is 23.

- **Protocol revision 24 — the child's ink is no longer cut where two
  strokes meet (audit 2026-11-15, finding A-1).** Every arm and every phase
  identically: what the child sees changes, nothing the child hears or
  does, so the contrast between the arms is untouched.
  - **The defect.** r23 gave each ink stroke a 3 pt paper-coloured casing
    and drew the strokes one by one, casing then ink. In free writing the
    stroke being written is drawn before the finished strokes, so each
    finished stroke's casing painted a 3 pt paper gap into the new stroke
    wherever it reached an earlier one (A's crossbar, F's arms, L's foot,
    M's corners). The gap closed when the pen lifted. It was in r23's code
    from the start; r23's tests checked the style constants, not the
    drawing, and the design canvas showed ink after the pen lifted.
  - **What changed.** `TracingCanvasView` collects the cell's ink and
    `drawInk` paints every casing before any ink, so a casing never covers
    ink. Pinned by `InkLayerOrderTests`, which renders the real function
    with a layout pass and samples the pixels inside the later stroke's
    casing band (with controls for ink away from the crossing and for a
    casing band alone); the old order turns it red.
  - **Not changed.** Ink colour, widths and casing width, the glyph, the
    r23 guide marks, every sound, switch and default, the comparison
    stamp, the export. `StudyProtocol.revision` is 24.

- **Protocol revision 25 — the free-writing attempt check (David's ruling
  2026-11-15).** On the iPad the free-writing phase accepted any ink, a
  scribble included. Ruling, verbatim: "Reject only non-attempts: empty
  canvas, random scribble, or ink nowhere near the letter's shape, using the
  per-stroke fit (geometry only, no recognizer veto). Same rule in all three
  arms, at most 2 retries then it moves on, every attempt plus the attempt
  count go into the export. … Wobbly but real letters always pass." Refined
  the same evening: must pass wobble up to ~10 % of the glyph height, aspect
  0.6–1.5, slant ±15°, any size and position, strokes somewhat out of place,
  a stray mark, a multi-stroke letter in one stroke; must reject empty,
  scribble, single line, circle, clearly wrong letter; stroke order and
  direction are not checked in free writing (they stay enforced in observe /
  direct / guided); after 2 retries move on with no failure message.
  - **Scope.** Study TRAINING free writing that the child finishes (the
    lift's quiet window), every arm identically. Never a cold probe (an
    outcome measure) and never a production the proctor's navigation, the
    backgrounding or the export closes.
  - **The rule** (`FreeWriteAttemptCheck`). The ink is aligned to the letter:
    rotation −15…+15° in 5° steps, then a bounding-box fit with x and y
    scale allowed to differ by up to 1.6×, the box taken over the matched
    strokes or all ink, whichever aligns better. Over ALL the ink, coverage
    (reference within 1.5 checkpoint radii of ink) and precision (ink within
    1.5 radii of the reference) must both reach 0.80, for an alignment whose
    ink length is 0.5–3.5× the letter's; and the ink may have at most 9
    sharp direction reversals (> 120°) beyond the letter's own. No
    recognizer, no stroke order, no direction. The reference is the
    canvas-mapped letter the tracker uses and the raw-trace export writes as
    `referenceStrokes` (checkpoint radius 0.0478 on the 1270 × 874 canvas).
  - **Calibration** (MEASURED on the Mac with the app's own code,
    `wt-primae-audit-notes/attempt-check-2026-11-15/`, out7.txt): 9 real
    adult traces and 122 distorted correct letters all pass (weakest 0.83: I
    with a stray mark 0.2 of the letter's height); 76 of 79 non-attempts are
    rejected (the three that pass: a slanted single line for I, an X for A, a
    box for M); 31 of 40 wrong letters are rejected. **Known leniency:** a
    wrong letter that contains the target passes (L for I, A for F, M for
    A); L for I scores 0.8516 on the iPad against the 0.80 bar, matching the
    Mac's 0.852. The real traces are adult traces; no child trace has been
    checked yet.
  - **What the child gets on a rejection.** The canvas clears and the child
    hears the recorded "Probier's nochmal" (one of the five study phrases,
    already used in every arm by the guided-phase off-path cue) with its
    toast; no overlay, no badge, no score. The third attempt is accepted
    whatever it is, silently.
  - **Data.** Each rejected attempt is its own free-writing row —
    `completed: false`, `finalizedBy: attemptRejected` — with its own raw
    trace and measures, so no attempt's ink is lost (fixes audit 2026-11-15
    B finding 2). Every free-writing row carries `freeWriteAttempt` (1-based)
    and the check's `attemptCheckPassed`, `attemptCheckScore`,
    `attemptCheckLengthRatio`, `attemptCheckExtraReversals`, appended last
    after the r17 envelope columns; on probe and proctor-closed rows they are
    passive. The capped third attempt is `completed: true` with
    `attemptCheckPassed: false`. The dashboard's phase completion rate
    ignores rejected attempts.
  - **Design consequence, for the analysis.** Training trial counts now vary
    between children (1–3 free-writing attempts per letter), and the number
    of retries follows writing quality, so it can differ by arm. This
    reverses the earlier rule "study sessions never retry" (it guarded
    exactly this). The outcome blocks (pretest, post-test, delayed) are not
    affected. The attempt count is exported so it can be reported per arm
    (a fidelity / feasibility measure). It is NOT a covariate: it is
    measured after randomisation and can be caused by the arm, so adjusting
    for it would bias the arm contrast (EMA 2015 guideline on baseline
    covariates; ICH E9(R1) treatment-policy estimand). The primary analysis
    stays as ch. 6 specifies; the arm effect it estimates now includes any
    effect of the arm on the number of attempts. The rule is the same in
    every arm, but what a child gets (the number of attempts) can differ by
    arm, so "only the audio differs" holds for what the app does, not for
    the practice a child receives.
  - **Not changed.** The scores (form score, raw distance, formAccuracy, …),
    the probes, every sound and switch, the comparison stamp.
    `StudyProtocol.revision` is 25.

- **Protocol revision 26 — height pitches both sound arms, over one octave
  (David's choice 2026-11-16).** David chose to pitch the phoneme as well as
  the carrier ("Shift F's noise", range ±600), after listening to renders of
  the real kernel (`wt-primae-audit-notes/r26-pitch-2026-11-15/wav`,
  `wav-F-spectral`, SEQ and GLIDE files), and OK'd the implementation the
  same night. *(Noted 2026-11-23.)* These were renders of the shipped
  engine only (`r26-pitch-2026-11-15/wav`: ±600, SEQ, GLIDE, r17range);
  there was no A/B against another engine or method, and the r17 engine
  choice never exercised pitched phonemes. David (2026-11-23): the pitched
  phoneme sounds bad to him; the spatial arm's pitch sounds fine. Noted
  only, no behaviour change.
  - **Defaults.** `StudyComparisonSettings.pitchScopeDefault` `.spatialOnly`
    → `.both`; `pitchRangeCentsDefault` 2400 → 1200 (±600 cents). Both sound
    arms go through the same `ArmCoupling` mapping, so at the same height
    they get the same cents, for the pen and for the observe dot. The spatial
    carrier's range narrows with it, 220–880 Hz → 311–622 Hz. `PitchCoupling`'s
    own struct defaults stay the r17 values as a fixed reference; nothing in
    the app uses them as the study's defaults.
  - **F.** F's phoneme is unvoiced (no pitch marks), and TD-PSOLA played its
    noise grains at `inc = 1` whatever the cents, so F did not change with
    height at all, even with "Beide Klang-Arme" (measured in the r26
    renders). Now the unvoiced branch resamples each grain by the pitch
    ratio, `inc = pf`, as the carrier's branch already did
    (`TDPSOLA.spawnNext`). The read stays inside the guarded source
    (`guardFrames` 4096, clamped `read`). MEASURED on the renders:
    zero-crossing rate −600 cents 7668 Hz (0.72×), 0 cents 10699 Hz,
    +600 cents 12939 Hz (1.21×); RMS −1.7 dB on both sides; peak −2.2 / −4.0
    dBFS. At 0 cents `pf == 1` exactly, so F is bit for bit r25 there
    (`TDPSOLAIdentityTests` still pins it against the frozen r17 copy).
  - **Disclosure: F's height cue is brightness, not pitch.** A fricative has
    no pitch to shift; what the child hears is the noise moving up or down in
    brightness. The voiced phonemes (A, I, L, M) and the carrier shift in
    pitch. At +600 cents the resampled noise reaches close to the top of the
    band and aliases a little; it is audible only as a slight harshness on
    the upshift and was judged acceptable by ear.
  - **Phoneme demonstration.** The kernel keeps its last pitch, and the
    phoneme arm's pre-task demonstration did not reset it (it never had to:
    before r26 the phoneme was never pitched). It now writes 0 before it
    plays, as the spatial arm already holds the carrier at 0, so the
    demonstration plays the recording's own pitch and never the previous
    letter's last pen height.
  - **Design consequence, for the analysis.** Both sound arms now carry the
    same height→pitch mapping, so the phoneme–spatial contrast is the
    sound's content (the letter's phoneme against a letter-unrelated
    carrier), with the spatial mapping held equal between them; before r26
    the mapping was part of the spatial arm only. The r18 matching note
    ("only `pitchScope` can separate the arms") now holds at the default
    with nothing separating them. The thesis text that says only the
    spatial arm is pitched (ch. 1, 4, 6, 7) needs David's redlines in
    master-thesis.
  - **Comparison stamp (r18 semantics).** The stamp lists switches that
    differ from the CURRENT defaults. An r26 row with an empty stamp ran
    Beide / 1 Oktave; an r26 row stamped
    `pitchScope=spatialOnly;pitchRangeCents=2400` ran the r25 pitch
    behaviour; an r25 row with an empty stamp ran Nur Raumklang / 2 Oktaven.
    Read the stamp together with `protocolRevision`, as the
    `StudyProtocol.swift` header requires when a default moves.
  - **Tests.** `PitchScopeTests` pins the r26 defaults, the shared cents in
    both arms, F brighter/darker at ±600 within 3 dB and F at 0 cents
    unchanged; the stamp, store, observe (P4), B18 and axis-sweep tests now
    read the defaults instead of assuming the r25 values;
    `PreTaskDemonstrationTests` pins the phoneme demonstration's pitch reset.
    `TracingDependencies.stub` now carries the r26 pitch defaults like every
    other study switch (not `PitchCoupling.default`, the r17 reference);
    tests about carry-over and sweep mechanics pin the r18–r25 coupling
    (`spatialOnly`, 2400 cents) explicitly, and `AudioArmRoutingTests` pins
    that the phoneme arm's touch is pitched at the default and not under
    Nur Raumklang.
  - **Not changed.** The sounds themselves, rate, pan, gating, every other
    switch and default, the probes, the scores, the export schema.
    `StudyProtocol.revision` is 26.

- **Protocol revision 27 — one session: training, a silent pause, a final
  test from memory (David's design, GO given 2026-11-23; David delegated
  the remaining choices to the seat the same day, "make sure you can't
  answer the open questions yourself from context and the thesis").**
  - **Session.** Each child trains the three letters of its subset (pool
    A F I L M, `TrainedLetterSubset`), in the study's order
    (`.motorSimilarity`), each through observe → guided → freeWrite with its
    arm's sound, as in r26. The training freeWrite is the child's "first
    try": reported descriptively per arm, not used as a covariate (it is
    measured after randomisation and can be caused by the arm; same
    reasoning as r25's attempt count).
  - **Pause.** After the third letter, a silent screen on which the child
    taps bubbles. No sound, no letters. Length is a researcher setting,
    30–60 s in 5 s steps, default 45 s.
  - **Final test.** All arms, sound off, the three trained letters in the
    SAME order as training. Per letter: the letter is shown as a plain glyph
    (no animation, start dots, arrows, numbers or sound) for a researcher
    setting of 1–3 s (slider, 0.5 s steps, default 3 s), then hidden; the
    canvas is empty and the child writes from memory. No feedback, no retry.
    The letter ends when the child taps a check button (an icon, no text),
    as David's design says, and NOT on the 2 s quiet window the training
    freeWrite uses: writing from memory invites longer pauses between
    strokes, and a quiet window would cut a letter off mid-recall. The
    writing time is the first-to-last-sample span in both, so the end
    trigger does not enter it.
  - **Spoken prompts (recorded, Kiki voice).** Once after the pause, before
    the first test letter: "Jetzt schreibst du sie alle noch einmal." (new).
    During each glimpse: "Merk ihn dir gut." (new). When the empty canvas
    appears: "Und jetzt ganz allein." (existing). At the end of the test:
    "Super gemacht!" (existing; it moves from the end of training to the end
    of the test). The recorded set grows from five phrases to seven, so its
    `setId` changes; David records the two new phrases with his ElevenLabs
    key.
  - **Why the same order.** It gives no arm an order advantage, and it
    maximises the shortest lag between a letter's training and its test
    (the last-trained letter waits for the pause plus two test letters).
    Reverse order would test the last-trained letter from short-term memory;
    random order adds variance with no benefit at n per arm this small.
  - **Rejected (David).** Free recall (a 5–6-year-old cannot be asked to
    recall "the letters you learned" without naming them); a picture cue
    (adds a new visual association variable); a letter-name or phoneme cue
    (it is the phoneme arm's own sound and would favour that arm).
  - **Removed from the protocol.** The pretest, untrained letters, the
    post-test of all five letters and the delayed test. The proctor's probe
    buttons (pretest, post-test, delayed) leave the study build; the
    `StudyProbe` cases stay so earlier rows still decode. `allFiveLetters`
    leaves the settings screen and is held off in the study build (three
    trained letters per child is the design). Ch. 2 already treats a missing
    retention test as a limitation to be stated (02-background.typ:74);
    that sentence now applies. Consequence for ch. 6: without a
    pretest there is no ANCOVA covariate; the arm comparison is on the final
    test alone. The ch. 6 analysis text is David's.
  - **Measures.** The main question is HOW the letter is written. Primary:
    `spatialDeviation` and the writing time (`measuredSpanSeconds`, first to
    last sample) of each final-test letter, read together. Secondary:
    stroke count, stroke order, reversals. New per final-test row: planned
    and actual glimpse seconds, the pause length, and the latency from the
    glimpse hiding to the first touch.
  - **Interruptions during the pause, the intro and the glimpse (seat
    ruling 2026-11-23, lane B2; derived from r8 and r16, not new policy).**
    The final test obeys the interruption model the training does (r8: a
    scene leaving `.active` suspends the session instead of finalising it;
    r15/r16: unplugging the headphones is an interruption; the parent area
    too). While ANY of them covers the session the stage's timer is stopped
    and nothing advances. When the last one lifts: the PAUSE continues with
    the time it had left (the time spent interrupted does not count); the
    INTRO replays from the start of its prompt with a fresh fallback, as an
    interrupted observe restarts from its cue (R-006); a GLIMPSE that was
    showing restarts in FULL, with its prompt, so the child gets the planned
    exposure, and `glimpseSecondsShown` is the last, uncut showing. The cut
    is recorded: new final-test column `glimpseRestarts` (last column; 0
    for an uncut glimpse, empty on every other row). A letter that opens
    while the session is covered shows its glimpse when the cover lifts, and
    that is not a restart. WRITING needs no new rule: it runs the
    free-writing path (a stroke under the pen is cancelled and counted in
    `strokesCancelled`; `.inactive` records nothing; `.background` closes a
    finished production with `finalizedBy = background`, as in training).
    One addition for the final test only: because it has no quiet window to
    re-arm, a production whose last stroke was cut brings up the check
    button on resume, or the letter would keep its ink and have no way to
    end. The `interruptions` column still counts every cover of the letter on
    screen; it cannot say in which stage. Not recorded: interruptions of the
    pause and the intro have no row of their own (no letter is loaded then).
    The set of covers is the study's existing one (scene, parent area,
    headphones): the view model has no separate audio-session-interruption
    source (`AudioEngine` handles the engine side only), so one that does not
    also take the scene out of `.active` (UNMEASURED which ones do: an alarm,
    Siri) does not freeze the stage timers. Adding that source would be a
    change to the interruption model itself, not to the final test.
  - **Slant is not an error (David, 2026-11-23: "the font letter for I is
    slightly tilted but the children will most likely draw it vertical … I
    don't want this to be punished").** Before r27 the fit was translate +
    uniform scale only, so an upright I scored the font's lean as error.
    MEASURED 2026-11-23 on the Regular strokes (the study build always loads
    Regular, R-035), start → end of each stroke, in the glyph's own
    proportions (the checkpoints are glyph-bbox-relative; bbox from
    CoreText on `Primae-Regular.otf`, height 787 units, widths A 559, F 433,
    I 120, L 410, M 724): the I leans 3.8°, the F and L verticals 3.9° and
    3.6°. (Two earlier readings the same day, 23.5° and 32°, applied the
    wrong aspect and are void.) From r27 the fit also applies a horizontal
    shear, the one within ±15° that minimises the deviation, the same rule
    for every letter. ±15° covers the font's 4° lean with room for a child's
    own slant either way, and stops short of forgiving a letter that falls
    over. Rotation is still NOT normalised, and a stretch, a mirror and an
    upside-down letter are still errors. The reference the child sees does
    not change. The fitted shear is exported as a new column;
    `spatialDeviationRaw` (unfitted) stays.
  - **Export fixes (audit 2026-11-23).** The per-arm summary means exclude
    probe and final-test rows (`isScoredFreeWrite` had no probe filter, so a
    pretest row was averaged into a training mean). `strokeOrder` is quoted,
    so a German-locale spreadsheet does not read `0,1` as a decimal. The
    combined JSON (the only format with raw traces) gains the enrolment
    block. A final-test row records that no sound was delivered.
  - **`spatialDeviation` across revisions.** It has meant three different
    things (unfitted before r6; fitted, per-axis units r6–r15; canvas-height
    units r16–r26) and r27 adds a fourth (with the shear fit). Rows from
    different revisions are not pooled; read the value with
    `protocolRevision`. RELAYED (2026-10-21): no session with a child has
    been run yet, so every earlier row is dry-run data.
  - **Settings screens (audit 2026-11-23).** Controls that do nothing in the
    study build are removed (Studienarm override and counts,
    Spaced-Repetition section, calibration-override wipe). The five probe
    buttons become one read-only "Abschlusstest" section with the pause and
    glimpse settings. The Vergleichsmodus switches lock after a child's
    first row, as the overrides already do, and the enrolment record is
    re-stamped after a relaunch. Sub-settings under a switch that is off
    are disabled and not stamped. Texts that are wrong under r27 are
    rewritten (three phases, three letters, no Vortest/Nachtest). The
    research screen shows the protocol revision, the enrolment state and a
    pending relaunch; the Schreibmotorik means and the phase table separate
    test rows.
  - **Not changed.** The arms, every sound and its mapping, the training
    phases and their scoring, the comparison stamp's semantics.
    `StudyProtocol.revision` is 27.
  - **Tests (Lane B, final-test flow; written, not yet run).**
    `FinalTestFlowTests.swift` pins, hermetically (the settings through the
    dependency seams, a manual clock at the `finalTestSleep` seam, a fake
    seven-take prompt set, a temp dashboard store): the decisions as plain
    values (`FinalTestRules`: order, touch acceptance per stage, glyph and
    scaffolding per stage, check button, quiet window, next index, subset
    restriction of `StudyProbe.finalTest`); the bubble model
    (`PauseBubbles`: pure function of index and age); the whole flow order
    (third letter → pause, no celebration, no end screen, navigation held →
    intro once → one glimpse per trained letter in training order → "Super
    gemacht!" once → end screen → set held); the pause and the glimpse
    lasting exactly their settings (asserted on the requested duration, over
    30/45/60 s and 1/2/3 s); touches ignored during the glimpse (with the
    control that the same touch is taken once writing); the check button
    appearing only after ink and ending the letter, while the quiet window
    does NOT (the one test that waits out 2 s); one row, no retry cue, no
    praise; no arm sound in each of the three arms (engine play count unchanged
    while writing); a final-test probe not refused for a missing arm recording
    (control: the pretest is); the four export fields (measured shown time and
    hide-to-touch latency distinct from the planned values) and their CSV
    columns (last, empty on other rows); the settings' defaults, ranges,
    clamping, stamp and reset; revision 27; the prompt set needing seven
    takes in manifest order, and the refusal text naming both new files.
    Old tests changed because r27 changes them legitimately: the end of
    training starts the pause instead of celebrating (`StudyNavigationFixTests`,
    four in `StudyCleanConfigTests`), the end-screen decision (rewritten), the
    comparison-field counts (26 → 28: stamp, seam defaults, fixtures, control
    domains), the voiceover whitelist, the exporter golden and the
    column-order tests, `allFiveLetters` held off (`AllFiveLettersRowTruthTests`)
    and the five → seven prompt counts. Until the two takes are recorded and
    `MANIFEST.json` carries their real hashes, every test that verifies the
    REAL bundled set fails by design (`RecordedPromptSetTests`,
    `ResourceResolutionTests.studyPromptsAreBundled`, the voice-pin tests, and
    any study fixture that drives touches with spoken feedback on the real
    bundle).

- **Provenance note on r9 builds from `bbd03b0e` (#62), 2026-10-21.** #62
  (2026-10-16 16:10 UTC) recovered a lost output by restarting playback,
  which the stall timer cut about 0.3 s later. That made a short,
  unrecorded blip of the arm's file in any phase. It still stamped
  `protocolRevision` 9, and #66 (`184527e6`) removed the blip without a
  bump. So rows written by a build from `bbd03b0e` up to `184527e6` carry
  r9 but could include that blip after a route recovery. Separate them by
  `buildUUID` / `appVersion` (r8 columns). RELAYED, not measured here:
  the artefact built from `bbd03b0e` and installed on the study iPad held
  dry-run data only (David, recorded in the lane rules of 2026-10-18,
  `wt-primae-audit-notes/LANE-RULES-2026-10-18.md:7`).

---

## Open design decisions (David's, no external gate)

| # | Decision | Why it matters | Status |
|---|----------|----------------|--------|
| D2 | Arbitrary-sound arm design: what IS the engagement-matched, non-phonemic, coupling-matched control loop? | A wrong control confounds the central phoneme contrast — no committee backstop. Must be loopable + speed-couplable; must run the identical coupling path (matching discipline). Liking-match informed by the listening study. | **SUPERSEDED 2026-07-06** — the third arm is spatial sonification (pen Y → pitch over 220–880 Hz r17–r25, 311–622 Hz from r26, on a 440 Hz triangle carrier, X → pan, same rate/pan coupling; `PilotAudioCondition.spatial`, ROADMAP H4, thesis Ch.4). The per-letter abstract-sound design below (resolved 2026-06-20) is retained for the full-scale study's fourth arm (thesis Ch.7), not the pilot. *(Row brought current 2026-09-04.)* |
| D3 | Post-test outcome design: what each of the 3 modes measures; scoring; recognition distractor choice; production prompt (NB: a sound prompt in a sound-off test is a contradiction — resolve). Which is the PRIMARY outcome. | Defines what the study measures. | **CLOSED 2026-09-04 against D8** (thesis ledger T1): the pilot's outcome is letter production only — primary = order-invariant spatial deviation by stroke correspondence, secondary = stroke count/order/direction, writing time read jointly; recognition and letter–sound tests are not in the pilot (H6 re-scoped 2026-09-03). |
| D4 | Which outcomes to RUN in the pilot. Build-all-three decided (H6); *running* all three in a 10–20 min kindergarten session is a methods question (attention budget; multiple-comparison load on N≈40). Settings toggle moves this to pilot-run time; does not dissolve it. | Session feasibility + analysis validity | **RESOLVED 2026-11-01 by the H6 re-scope** — H6 was re-scoped 2026-09-03 to the production measure only (`docs/ROADMAP.md`, H6: the 3-modality battery was NOT built), so only the production outcome exists and there is no run-selection to make. (The earlier "Build all three (decided)" no longer holds.) |
| D6 | Stop-consonant under continuous looping. The loop+speed-couple principle works naturally for continuants (/m/, /f/, /l/ stretch and loop). Stops (/b/, /k/, /t/) have no steady state to loop/stretch. What does the phoneme arm play for stops? (Also applies to the arbitrary loop.) Intersects the no-schwa spec. | Phoneme-arm fidelity for ~⅓ of letters | **MOOT for the pilot (2026-11-01):** no stop consonant in the study set. `TrainedLetterSubset.studyLetters` = A, F, I, L, M, and their phonemes (`LETTER_PHONEMES` in `scripts/generate_letter_audio.py`; the five `*_phoneme1.wav` files) are vowels or continuants (/a/, /f/, /i/, /l/, /m/). Open for full-alphabet work (post-thesis, F13). Original status: OPEN — sound-domain, likely Groß-Vogt |
| D7 | Pitch coupling. The `pitchCents` knob is wired but undriven. The thesis prose leaves the acoustic parameter unspecified, so adding pitch is **fidelity-permissible** (neither described nor contradicted) — IF applied identically across phoneme+arbitrary arms (matching discipline). | Intervention enrichment with documented multi-parameter caveat | RESOLVED 2026-05-30 — **pitch IN the pilot.** Rationale: (a) fidelity-permissible per thesis prose; (b) closest same-age precedents — Ecalle 2021 (5yo, trajectory→pitch+brightness, sonification group beat controls) and Groß-Vogt 2024 (first-graders, pen-y→pitch) — both used pitch without reported harm; both FULL-read and already cited in §2.6; (c) no contraindication in the coupling sweep (see *Evidence base for D7* below); (d) already wired (`pitchCents` knob). **CONDITIONS (non-negotiable):** (1) **matching discipline** — identical pitch coupling in BOTH phoneme and arbitrary arms, only the audio file differs (the shared `setAdaptivePlayback` path makes this automatic); (2) **honest framing** — in Ch.5/methodology, pitch is a design choice consistent with precedents, NOT an evidence-backed component; (3) **documented limitation** — the pilot intervention is a three-parameter coupling (rate+pan+pitch), so an effect cannot be attributed to any single parameter; single-parameter isolation is an explicit future-study direction. |
| D7-sub | Pitch mapping target — `pitchCents` is wired but what movement parameter drives it is undecided (y-position? curvature? something else?). | Defines the pitch axis of the coupling | **DECIDED BY IMPLEMENTATION, not a fresh call — ledger corrected 2026-09-11.** Pen Y, linear-in-cents (`SpatialSonification.pitchCents(forNormalizedY:)`, called from `TouchDispatcher.swift` via `setSpatialPitch`). This entry said "OPEN — decide at build time" after build time had already decided it; nobody had come back to close it. The "matched across arms per D7 condition (1)" clause in the prior wording is stale for a separate reason (the third arm is now spatial sonification, not an arbitrary-sound arm matched on every property — see the supersession notice at the top of this file) and is deliberately not rewritten here, since D7 condition (1)'s wording is thesis-adjacent and this correction is scoped to the sub-question this row is actually about. (r26: the height→pitch mapping is again identical in both sound arms at the default.) |

> Freeze items (H1–H6) that these decisions gate now live in `docs/ROADMAP.md` → *Pilot study — freeze items*.

---

## D2 — RESOLVED (2026-06-20), then SUPERSEDED (2026-07-06): arbitrary arm = distinct abstract sound per letter

> **Superseded for the pilot.** The pilot's third arm is spatial sonification (see the header and the D2 row above); nothing in this section describes the pilot artefact. Kept as the design record for the full-scale study's fourth arm.

> **Production detail: see [`docs/SOUND_PRODUCTION_SPEC.md`](SOUND_PRODUCTION_SPEC.md)** — the procedure companion for producing both pilot sound-asset sets (phonemes + abstract sounds) to one standard. This ledger keeps the *decision/status*; the spec keeps the *how*.

The arbitrary-sound control arm is a DISTINCT, NON-REFERENTIAL abstract sound per letter — structurally parallel to the phoneme arm (unique sound per letter), differing from it in exactly ONE dimension: whether that per-letter sound is a phoneme or a meaningless designed sound.

Rationale: This isolates the variable of interest (phonemic vs. non-phonemic coupled sound) while controlling for letter-DISTINCTNESS. A single shared sound (rejected) would confound non-phonemic-ness with non-distinctness — the phoneme arm gives each letter a distinct anchor, so the control must too. A small assigned bank (rejected) introduces un-pre-registered sound-collision variance. Letter-associative (Affe/Auto, rejected) risks teaching the letter via Anlaut association (covert second intervention) AND can't cover the full alphabet coherently (no unambiguous associative sound exists for many letters).

Downstream commitments (NOT yet done):
- ~[N] abstract sounds to DESIGN (one per letter in the pilot set): non-referential, mutually distinct, distinct from the phonemes, and sustainable under continuous time-stretch/loop (same steady-state constraint as the phonemes — D6-adjacent).
- ENGAGEMENT-UNIFORMITY is the validity burden: the set must be perceptually matched (no sound accidentally more/less engaging than the phonemes or each other). This is where Groß-Vogt's sonification expertise applies — D2's DECISION is made; the EXECUTION (designing perceptually-matched sounds) is the Groß-Vogt ask.
- ACCIDENTAL-MEANING AUDIT before the pilot: naive-ear pass over the full set to flag any sound that evokes a word/animal/object (which would re-introduce Anlaut contamination). Pre-pilot QA step.
- H4 wiring (drop-in once sounds exist): the arbitraryAudioFiles slot is built and waiting (commits 279d553/b212e82); H4 sources the assets into it.

---

## Evidence base for D5 (`direct` cut)

Six papers read in full (both sides):
- **Merritt et al. 2020** (Frontiers): instructed stroke order ≤ self-directed for <4.5yo (recognition, novel symbols); effect gone by 4.5yo — below the pilot's ~6yo target. Off-population caution, not a rebuttal.
- **Bara & Bonneton-Botté 2018** (Percept Mot Skills): kindergarten (5y4mo) controlled trial. Visuomotor (motor practice of direction) > visual (arrows-only ≈ `direct`'s shown-not-practiced cue). The arrows-only group LOST. Benefit came from *practicing* direction, not being *shown* it → the work lives in `guided` (tracing), not `direct`.
- **Berninger et al. 1997** (J Educ Psychol): numbered-arrow stroke cues (≈ `direct`) effective only COMBINED with writing-from-memory, not alone; outcomes fluency/composition, not recognition; at-risk first-graders. Supports cues-fused-with-production, not a standalone cue phase.
- **Thibon et al. 2018** (Acta Psychologica; the app's own `direct` citation): purely DESCRIPTIVE (6–9yo kinematics, per-stroke motor programs); no efficacy claim. App §4.4 honestly says so.
- **Zemlock et al. 2018** (Reading and Writing): production > viewing for recognition; any symbol production helps (not stroke-order-specific). Supports having a production phase (`guided`/`freeWrite` already do).
- **Parkinson & Khurana 2007** (abstract only): stroke order primes recognition in ADULTS; may not transfer to children still varying their order.

**Conclusion:** No controlled evidence that a standalone, show-don't-practice, pre-tracing stroke-cue phase aids early letter recognition in the ~6yo regime. The well-supported finding is "motor production helps" — which `guided`/`freeWrite` already deliver. The two closest-analog conditions (Bara arrows-only, Berninger cue-alone) underperformed. By the best-practice standard, `direct` does not earn its place → cut to three-phase.

---

## Evidence base for D7 (pitch RESOLVED)

**Same-age precedents (FULL-read, already cited in thesis §2.6):**
- **Ecalle et al. 2021** (Hum Mov Sci): 5-year-olds, sonification group (trajectory → pitch + brightness) outperformed controls on letter learning. Pitch present in the intervention, no reported harm.
- **Groß-Vogt et al. 2024**: first-graders, pen y-position → pitch mapping. Pitch present, no reported harm.

**Adult-only coupling-sweep papers (abstract-only):** Maslovat, Effenberg & Schmitz 2018, Ghai 2019, Frid. Surveyed at abstract level for the evidence-AGAINST question; LOW/VERY-LOW Ch-2-relevance.

**Honesty note.** The verdict "keep speed-coupling; pitch defensible" rests on an **abstract-level literature survey** (adequate for the evidence-AGAINST question, since a contraindicating study would surface in its abstract), **NOT full reads**. The same-age justification (Ecalle 2021, Groß-Vogt 2024) IS full-read (already cited in the thesis). The adult pitch papers (Effenberg & Schmitz 2018, Ghai 2019) are abstract-only and would need full reads only if Ch.5 methodology cites them.

**Conclusion.** No contraindication for adding pitch to the coupling. Pitch joins rate + pan as the third coupling parameter, under the three D7 conditions (matching discipline, honest framing, documented multi-parameter limitation).

---

## Parent-area gate (decided 2026-11-01, under David's 2026-10-14 delegation; feedback welcome)

- **Decision.** The 2 s gear long-press (`WorldSwitcherRail.gearHoldSeconds`) and the rail double-tap ("Nächstes Kind") are accepted as the gate to the parent area under proctor supervision. A PIN is not added: the app is child-facing, a PIN adds friction to every proctor action, and the proctor is present by protocol.
- **Mitigation.** The run-book enables Guided Access for each session (iOS Settings, Accessibility, Guided Access), which keeps the child inside the app (`docs/STUDY_DEVICE_DRYRUN.md`, section 0). The app already records whether Guided Access was on, per phase row, as the `guidedAccess` column (`DeliveryRecord.swift`, from `UIAccessibility.isGuidedAccessEnabled`).
- **Residual.** A child holding the gear for 2 s can still open the parent area; every destructive action behind it has a confirmation dialog.

---

## Data at rest (decided 2026-11-01, under David's 2026-10-14 delegation; feedback welcome)

- Default iOS file protection (`NSFileProtectionCompleteUntilFirstUserAuthentication`) is kept; `.complete` is not set, because it makes writes fail while the device is locked and could lose child data mid-session (`docs/AUDIT_2026-10-01.md`, F4).
- Per-child data are excluded from backup (R-061), to make thesis §6.8 true.
- On-device erasure (R-060) waits on the withdrawal policy, to be settled in the supervisor meeting. → **2026-11-29:** built; see "Withdrawal and erasure (R-060)" below.

---

## Withdrawal and erasure (R-060) (decided 2026-11-29, lane ERASE, dispatched by the supervisor seat; recorded as item 4 of protocol revision 34, integration INTEG-R34; feedback welcome)

- **Authority, stated plainly.** No withdrawal-policy ruling of David's is on file. The TRIAGE row cites "Policy D5"; no such policy is defined in this repo (D5 here is the `direct`-phase cut), and the only rule on record is the "Data at rest" bullet above, which deferred erasure to a policy. The supervisor seat dispatched the build on 2026-11-29; everything below is a seat decision David may override.
- **What it does.** Research Dashboard → "Teilnahme widerrufen / Daten löschen": the proctor picks ONE child by participant id (every id the device holds anything of: sealed sessions, set-aside archive copies, enrolment records, the live child), confirms, and the app deletes, in this order: every export file in `Exports/` and tmp/ whose bytes name the id (a combined export goes whole; the other children are still on the device and the next export writes them again; an unreadable export file goes too, since it cannot be shown not to hold the child); for the child on the device, the live stores (as a hand-over wipes them, without recording the in-flight trial) and the identity keys, so the device stands un-enrolled as a fresh install does; the set-completion entry; the enrolment record; every archive file of the id (each session, a set-aside copy, a staging leftover). Each delete is checked on disk. The order keeps the archive and the enrolment record last, so a failure part-way leaves the child listed and the action can be run again (`ParticipantErasure.swift`).
- **What stays: a count, nothing else.** *(Superseded in part 2026-12-07 by R-133, protocol r38: the count is now kept per arm; see "R-133" below. The rest of this entry stands.)* `UserDefaultsWithdrawalTally` keeps how many children were withdrawn on the device, incremented once per completed erasure, and the export writes it as `# withdrawals=<N>` (JSON: `withdrawals`). No id, no time, no arm, no subset. **Why keep it at all:** without it a withdrawn child's enrolment simply vanishes, and the analysis cannot tell "enrolled n, withdrew k, analysed n−k" from a dropout or from lost data — the export already separates those two (`# setAside=` for lost files, the enrolment block for dropouts), and a third silent cause would blur both. A count is not personal data and identifies nobody. **Why not more:** an arm or a timestamp per withdrawal would, for a small pilot whose proctor knows which child withdrew, disclose that child's assignment — data about the child that the withdrawal asked to remove. Attrition by arm for withdrawals is therefore not reportable from the device; the thesis reports withdrawals as one number.
- **Limits.** Copies that already left the device (shared, AirDropped, pulled with `devicectl`) are outside the app's reach and must be deleted where they are; the dashboard text says so. A live store file set aside as undecodable (`StoreFileQuarantine`) cannot be attributed to a child without decoding it and is not touched. Uninstalling the app remains the way to erase everything.
- **Proposed protocol history text (number assigned at integration):** "R-060: a child can be withdrawn and erased on the device (Research Dashboard, 'Teilnahme widerrufen / Daten löschen'): archive, enrolment record, set-completion entry, export copies naming the child and, for the live child, the live stores and identity. The combined export gains a leading `# withdrawals=<N>` line (JSON: `withdrawals` in the last element), a count only, written only when N > 0; an export without withdrawals is unchanged."

---

## R-133 — withdrawals are counted per arm (decided 2026-12-07 by the supervisor seat, audit T-31 option A; lane R38-WITHDRAW; protocol r38; reverses the arm-less count of R-060)

- **Authority, stated plainly.** A seat decision on audit item T-31, like R-060 itself; no ruling of David's on withdrawal policy is on file. David may override it.
- **What changed.** `UserDefaultsWithdrawalTally` keeps one count per arm (`de.flamingistan.primae.withdrawalCount.<phoneme|spatial|silent>`) instead of one pooled count. `ParticipantErasure.arm(of:live:)` reads the withdrawn child's arm BEFORE anything is erased: the child's last enrolment record (written from the assignment at enrolment), else the live child's assigned arm, else the arm all of the child's sealed phase rows name when they agree; when none of these says, the withdrawal is counted as unattributed. The export keeps `# withdrawals=<N>` (now the total, so a reader of the r34-r37 line reads the same number) and adds `# withdrawals.phoneme=<n>`, `# withdrawals.spatial=<n>`, `# withdrawals.silent=<n>` (each written, 0 included, when N > 0) and `# withdrawals.unattributed=<n>` (only when non-zero); the JSON's last element keeps `withdrawals` and adds `withdrawalsByArm`. Still no id, no time, no subset. An export without withdrawals is unchanged.
- **Migration, no loss.** An r34-r37 build counted under `de.flamingistan.primae.withdrawalCount` with no arm. That key is read unchanged as the `unattributed` bucket (and a withdrawal of unknown arm still adds to it), so nothing is rewritten at upgrade and a pooled count can be neither lost nor attributed to an arm it was not known to be in. Pinned by `ParticipantErasureTests.pooledCountMigratesAsUnattributed`.
- **Why the R-060 reasoning does not hold.** R-060 kept no arm because "an arm … would, for a small pilot whose proctor knows which child withdrew, disclose that child's assignment". The proctor already knows it: the proctor enrols the child, fits the headphones and sees and hears which arm the child is in (sound or silence, phoneme or tone) at every session, so an arm count discloses nothing to the one person who can link it to a child. To anyone else the count is anonymous: no id, no time, no subset, and the export holds no record of the withdrawn child to link it to. What the arm-less count cost was real: attrition by arm could not be reported.
- **Why per-arm attrition matters.** Dropout that differs between arms biases the comparison of the analysed children, because the children who remain in each arm are no longer comparable to those randomised (Dumville, Torgerson & Hewitt 2006, *BMJ* 332:969-971, "Reporting attrition in randomised controlled trials": attrition is to be reported for each group, and attrition that differs between groups, in number or in reasons, threatens the validity of the comparison). CONSORT 2010 item 13b asks, for each group, the losses and exclusions after randomisation, with reasons; a withdrawal is such a loss. Reported as one pooled number, a withdrawal could not enter the CONSORT flow diagram by arm, which is what T-31 named.
- **Not affected.** A dropout (a child who stopped, not withdrawn) keeps its `EnrolmentRecord` and its arm, as before. A withdrawn child's records are still erased in full (R-060, unchanged).
- **Thesis.** `content/06-evaluation.typ` (ethics paragraph, "withdrawals are therefore reported as one number, not by arm") and `content/03-architecture.typ` (the export's fourth rule, "cannot be attributed to an arm") describe r34-r37 and move with this revision; not changed by this lane (thesis repo).
- **Tested.** `ParticipantErasureTests`: `countsTheEnrolledArm`, `armFallbacks`, `pooledCountMigratesAsUnattributed`, `exportLinesPerArm`, and the end-to-end `erasesArchivedChildCompletely` / `exportAfterWithdrawalOmitsChild` (the withdrawn child's enrolment names `spatial` while its rows say `phoneme`, so a count read from the rows shows).

---

## R-134 — an enrolment with no activity stays unrecorded; allocation rests on the procedure (ruled 2026-12-07 by David, audit T-29 option A; no app change, no protocol revision)

- **Ruling, in David's words.** Asked whether the export should keep a record of enrolments discarded with no activity (option B: a separate audit block with id, time, arm and subset; option C: only a count, like withdrawals) or stay as it is (option A: procedural rule plus a disclosed limitation), David answered on 2026-12-07: "I think A should be fine, I don't know what an empty enrollment would even say since I do the enrollement".
- **What it means.** The r16 B2 rule stands: an outgoing child with no activity at all is dropped from the enrolment log at the next "Nächstes Kind" (`TracingViewModel.dropOutgoingEnrolmentIfInactive`), so re-enrolling to obtain a different derived arm leaves no trace in the export. That bypass of the fixed override rule (thesis ch. 6, "Allocation, blinding and preconditions") is closed by procedure, not by the app: the researcher enrols only with the child present and never enrols again to change an arm. The thesis states the rule and reports it as a limitation.
- **Not changed.** No code, export field or protocol revision; the override rule, the dashboard tally and the r16 B2 drop are as at `067f6a89`.

---

## Export failure policy (D11 item 3, recorded 2026-11-16; describes code already on main at `154c895a`, no behaviour change)

ROADMAP D11 #3 asked for the policy to be written down. As built:

- **The research export fails loud.** The study build has one export
  path: the parent area's export buttons → `makeResearchExport` →
  `ParentDashboardExporter.combinedExportForSharing`. Encoding and the
  temp-file write throw `ExportError`; the parent area shows an error and
  no share sheet. No partial file is offered. (The per-child dashboard
  export, `ParentDashboardView`, is `#if !STUDY_BUILD` and not part of the
  study.)
- **The retained copy fails soft.** The copy kept under `Exports/` for
  `devicectl` retrieval (R-062) is logged as a fault when it cannot be
  written, and the share sheet still opens: the export itself succeeded,
  the stores are intact, and blocking the share would lose the one copy
  the proctor can take away now.
- **The destructive step is gated on the SEAL, not on an export.** Since
  #22 there is no per-child export. "Nächstes Kind" wipes the live stores
  only after `sealOutgoingParticipant()` has confirmed the outgoing
  child's archive on disk; if the seal cannot be confirmed, nothing is
  wiped, the id is unchanged and `participantSealFailure` is set (audit
  2026-10-13, R-050). A failed export therefore never costs data: every
  child's rows stay in `ParticipantArchive/` and the export can be
  retried.
- ROADMAP D11 #3's wording ("all three call sites", "gated behind a
  successful export") predates #22 and is superseded by the above.

## SDK27 — off the iOS 27 deprecated audio-session and engine APIs (decided 2026-11-24, lane SDK27; no protocol change)

David, 2026-11-24: the iOS 27 deprecation work is to be done now, and "nothing is off limits … if you
touch a core component, test it extra thoroughly", which brought `AudioEngine.swift`'s own deprecations
into scope. Source of truth for every replacement: the iPhoneOS27.2 SDK headers and the AVFAudio
`.swiftinterface`, not memory.

**1. Interruptions come from the iOS 27 pair, through one mapping.** `AVAudioSession.interruptionNotification`
and its `InterruptionType` / `InterruptionOptions` payload are deprecated "in favour of
AVAudioSessionDidBecomeInactiveNotification and AVAudioSessionResumptionRecommendationNotification"
(`AVAudioSessionTypes.h`). `AudioSessionInterruption` (`Core/AudioSessionInterruption.swift`) reads that pair
for BOTH `AudioEngine` and `LiveSonificationAudio`, and their r16 state machines are unchanged — only where
an event comes from changed. The mapping:

| notification | context | event |
|---|---|---|
| didBecomeInactive | `source == .system` | `.began` |
| didBecomeInactive | `source == .app` | none |
| didBecomeInactive | no context | `.began` |
| resumptionRecommendation | `.shouldResume` | `.ended(shouldResume: true)` |
| resumptionRecommendation | `.shouldNotResume` | `.ended(shouldResume: false)` |
| resumptionRecommendation | no context | `.ended(shouldResume: false)` |

Why: r16 B1/C2 require "stop on an interruption, resume only when the system recommends it". The old
notification never fired for the app's OWN `setActive(false)`, and `didBecomeInactive` does
(`DeactivationSource.app`), so `.app` must map to nothing or a proctor-side deactivation would read as an
interruption; the app ships no such call (`AudioEngine.swift`: "Intentionally does NOT call
setActive(false)"), but tests do. A deactivation without a context fails SAFE (silence): the system took the
session. A resumption without a context means "do not resume", as the old `.ended` without an options key did.
The first resumption recommendation after an un-ended interruption keeps R5's rule: an explicit `play()`
outranks a stale flag.

Evidence (physical iPad, iPadOS 27, Debug-Study): (a) a REAL system-posted didBecomeInactive, from our own
`setActive(false)` in `SessionDeactivationDeviceTests`, carries a `DeactivationContext` with
`source == .app` (raw 1) and no `interruptionContext`, and the mapping returns none; (b) `AudioEngineTests`
37/37 and `AudioEngineRenderPinTests` 4/4 (B1/C2 incl. the C2 control that DOES resume) pass on forged
notifications built from GENUINE context objects (`ForgedSessionNotifications`: the contexts' `init` is
NS_UNAVAILABLE, so they are allocated through the runtime after checking the backing ivar exists); (c) every
mapping row and both owners' wiring were mutation-checked RED on the iPad.
NOT observed: a real interruption by ANOTHER audio client (Siri, a call). `SessionInterruptionUITests` raises
one through `XCUIDevice.siriService` with `-popCapture` logging both notifications, but the device's
"Enable UI Automation" passcode sheet stopped the run; it needs a human at the iPad once. → **2026-11-29 (lane SIRI):** observed. `XCUIDevice.siriService` does not reach the app (no `app.resign`, no `session.*` lines; same as 5ddbe541). A real Clock timer alarm does: `session.inactive source=2 reason=0` 1.14 s into the observe voice, `voice.interruption began intent=true` 0.12 s later, no `session.resumption` posted and no resume, then the voice sounds again in guided. `check_interruption_capture.py` GREEN. Not observed in a real interruption: a posted `recommendation=1` (covered by the forged-notification tests). `testSiriInterruptionIsLogged`, which passed while observing nothing, is removed (INTEG-R34); `testClockTimerInterruptsVoice` is the instrument. The SIRI run's portrait tracing screenshot (the "I" stroke horizontal while the log said Landscape Right) is a capture artefact, not a canvas/chrome mismatch: a live `xcrun devicectl device capture screenshot` during tracing (INTEG-R34, 2026-11-29, `integ34/live-tracing-2.png`) shows the session landscape, the rail on the left and the "I" vertical, and that frame turned 90° clockwise reproduces the XCUITest shot element for element (XCUITest saves the native-portrait framebuffer without the interface rotation). Nothing to fix.

**2. The observers register synchronously.** `AudioSessionInterruption.observe(on:_:)` creates the two
notification sequences in the caller (registration happens when a sequence is created) and returns ONE task
that ends both loops, so `AudioEngine`'s observer store and `nonisolated deinit` keep their shape. Measured
reason: a first version that created the sequences inside a task missed `AudioEngineTests`' first post
(9 RED), one task hop later than the old single observer. `LiveSonificationAudio` gained a
`notificationCenter:` seam (default `.default`) so its end-to-end test posts on a private center and cannot
reach another suite's voice under Swift Testing's parallelism.

**3. `connect` / `play()` → `connectNode` / `playAudio()`.** The iOS 27 forms throw where the deprecated ones
raised an Objective-C exception. `AudioEngine.init` surfaces a failed graph connect as its existing init toast
("Audio nicht verfügbar") and logs it; `attachLiveSonificationNode` and both `play` sites log, and a failed
`playAudio()` leaves `isPlaying` false instead of claiming playback. Success paths are unchanged.

**4. Measurement taps.** The shipped taps (`AudioSignalProbe`, `PopCapture`) were already on
`installAudioTap` (iOS 27); the three device instruments in the test target
(`LiveSonificationOnsetDeviceTests`, `R20OnsetDeviceTests`, `R20CaptureDeviceTests`) moved too, reading the
read-only buffer's channel spans. Before/after on the iPad (speaker route, N = 8 per cell): the R17 onset
spatial arm 10.0 / 15.8 ms (mixer / speaker median) both times, phoneme 22.5 → 25.0 / 28.3 → 30.8 ms; the
14 R20 scenario cells move by at most one 2.5 ms analysis step, in both directions (e.g. distance phoneme
27.5 → 25.0, direction phoneme 25.0 → 22.5, off phoneme 22.5 → 25.0); LOOPX-PAN and POP2 IOBUF identical.
Read as run-to-run quantisation, not a shift.

**5. Fonts (R-099, already moved).** `CTFontManagerRegisterFontURLs` behind the async gate shipped in
`47182bbe`; this lane device-verified it: `FontNameResolutionTests`, `FontRegistrationGateTests` and the new
`FontSpecimenRenderTests` (renders Primae / PrimaeText / Primae-Cursive / PlaywriteAT against the system font
and requires distinct glyphs; PNGs in the app container under `Documents/sdk27-fonts/`) pass on the iPad and
go RED when the CoreText registration is removed. The planned tracing-screen screenshot needs the same
UI-automation passcode as item 1 and was not taken.

**6. `UIRequiresFullScreen` (corrected 2026-11-26).** This item said the key was "left as is, deliberately" until
the OS ignores it. That was a seat's text, written in #155, not David's ruling. David ruled on 2026-11-26 ("Real fix +
turn prompt"): the key is removed and the session is kept landscape at runtime (protocol r30, "Landscape without
UIRequiresFullScreen"). `UIWindow(frame:)` in three test files moved to `init(windowScene:)` (`TestWindow`).

**7. Session activation: launch goes async, the two restarts stay synchronous (seat ruling, option 1).** The
runtime issue "can lead to UI unresponsiveness if called on the main thread … consider the asynchronous
activate/deactivate API" comes from Primae's own synchronous `setActive(true)` calls (a UI run that never
launches Primae reports none). `AudioEngine.init` now activates with iOS 27's `activate(options:)` and makes
the first `engine.start()` after it completes, in the same order as before. Both `startIfNeeded` sites
(`AudioEngine`, `LiveSonificationAudio`'s output) keep the blocking call. Their callers read `isRunning`
immediately after `startIfNeeded()` returns (the 2026-09-15 fix: `loadAudioFile`, `attemptResumePlayback`,
the voice's play and resume), so the start has to have happened by then. An async activation would leave
those checks reading a start that has not happened yet. The warning those two sites raise is accepted: they
run only when the engine is not running (first sound after a lifecycle suspend or an interruption), not on
every touch, and `play()`'s per-touch reactivation was already moved off the main thread.

**8. Superseded 2026-11-25 (same lane): one start gate, no main-thread session call, no accepted warning.**
Item 7's two synchronous `startIfNeeded` sites are gone. Measured on the iPad first: a cold launch's first
sound reached a synchronous site before `init`'s activation had returned, so the engine started on an
activation still in flight, and each engine built into an active, differently configured session raised one
SessionCore "Hang Risk" from `setCategory` on the main thread.
- *Start gate.* `EngineStartGate` (`Core/EngineStartGate.swift`) is the only place the shared engine starts:
  prepare (the session configuration, off the main thread through `EngineStartGate.offMain`; `setCategory` has
  no asynchronous form and is skipped when the session is already configured that way) → `activate(options:)`
  → `engine.start()` → queued continuations. `AudioEngine.init`, `AudioEngine.startIfNeeded` and the live
  voice's `SourceNodeOutput` all go through it; requests during an activation join it and the engine starts
  once. The 2026-09-15 contract (a caller that asked for a start does not abandon its play) is now a
  continuation, `startIfNeeded(then:)`, instead of reading `isRunning` straight after a blocking start. When
  the engine already runs, the continuation runs at once, so the per-touch path is unchanged.
- *Late startup error.* A failed launch start is now known only after the activation, so
  `AudioControlling.settleStartup()` (default no-op; `AudioEngine` awaits the gate, the wrappers forward) lets
  `TracingViewModel` raise the same toasts after it: "Audio nicht verfügbar" for a failed configuration, "Ton
  konnte nicht gestartet werden" for a failed first start. Without it the move would have lost main's toast.
- *Loop callback.* `scheduleLooping` uses `.dataRendered`, not `.dataPlayedBack`. iPad probes, one per
  callback type: `.dataPlayedBack` made the next `player.stop()` (and a schedule onto a stopped engine) wait on
  a lower-QoS thread (the "User-interactive … waiting on a lower QoS thread" test warning); `.dataRendered` and
  `.dataConsumed` did not. `.dataRendered` fires earlier than `.dataPlayedBack` only by the output latency, so
  the loop restarts at the same point within a few milliseconds. This is the only timing change in this item.
- *IO buffer off the main thread.* `setPreferredIOBufferDuration` (the r17 IO buffer,
  `SoundEnvelope.applyPreferredIOBuffer`) also has no asynchronous form, and on the main thread with the
  session active it was a runtime "Hang Risk" (TESTWARN's device runs) at two sites. At launch it was applied
  ONCE, on main, before the engine existed; it now runs in the gate's off-main prepare
  (`AudioEngine(sessionPreparation:)` from `SoundEnvelope.makeHostEngine`), so it is applied before EVERY
  activation: at launch and at every reactivation after an interruption or a lifecycle suspend. That is
  harmless: it is the same request on the same route, and repeating it changes nothing. On a route change it
  runs through `EngineStartGate.performSessionWork`, off the main thread, after any session work and
  activation already in flight; an activation begun later waits for it. Measured at launch and on a route
  change: the effective buffer is 5.333 ms. A reactivation was not measured (that device test does none).
- *Evidence* (physical iPad 00008103-000E60311AE8801E, iOS 27.3, Debug-Study, squashed as the lane's single
  code commit): `/tmp/dd-sdk27-s5-results/final-targeted3.xcresult`, eleven suites (`AudioEngineTests`,
  `AudioEngineRenderPinTests`, `LiveSonificationOnsetDeviceTests`, `SessionDeactivationDeviceTests`,
  `EngineStartGateTests`, `LiveSonificationAudioTests`, `SilentLaunchEngineErrorTests`,
  `PopOnsetRegressionTests`, `R20CaptureDeviceTests`, `R20OnsetDeviceTests` with `R20_INSTRUMENTS=1`,
  `IOBufferOffMainDeviceTests`): 113 tests, 0 failed, 0 skipped, `warningCount` 0, every issue summary empty
  (no test warning, no runtime issue, no Hang Risk); IO buffer calls `launch:main=false`, `route:main=false`.
  The one later change, a 2 s bound (with an explicit failure) on a blocking spin in
  `EngineStartGateTests`, is covered by `green-gate-x3.xcresult`: that suite with `-test-iterations 3`, 10
  tests × 3 repetitions, 0 failed, 0 skipped, `warningCount` 0. RED, with the IO buffer on main at both sites
  (`red.xcresult`): 2 of 22 tests failed, each for its own reason. Mutation checks on the iPad, all reverted:
  off-main prepare run on main, late toast removed and start before activation turned 5 of 11 tests RED; a
  synchronous start in `startIfNeeded` / `SourceNodeOutput` and a no-op `ArmGatedAudio.settleStartup` turned
  4 of 43 RED; `performSessionWork` run inline on main (`mut2.xcresult`) turned 4 of 11 RED (the device
  test's route-change call on main, `sessionWorkRunsOffMain`, `laterActivationWaitsForSessionWork` with its
  named timeout issue, `sessionWorkFollowsPendingActivation`), each for its own reason.
  Not yet measured: a by-ear check in each arm (phoneme, spatial, silent), which is the INTEG walk-through's.

**Study session: unchanged in every normal path except item 8's loop restart, which `.dataRendered` moves
earlier by the output latency (a few milliseconds).** No change to what a session does or shows; interruption
handling keeps the r16 rules. No protocol revision bump.

---

## Renderer architecture (ROADMAP D9; decided 2026-11-24, lane D9, under David's 2026-11-24 rulings "the renderer questions should be done now" and "nothing is off limits")

Four questions carried since the 2026-05-25 migration of `docs/RENDERING.md`. Each is settled below with its evidence. (Not a D-number: ROADMAP's D9 and this file's D9 already collide, see the ROADMAP note.) Net effect on the study: **protocol r28**, for question 2 only. Questions 1, 3 and 4 leave the study session as it was at r27.

- **Q1 — Display/ink band width and finger/Pencil scaling: absolute widths in points, a hard per-stroke device switch, no scaling to the canvas or the letter. No visual change.**
  - *Evidence.* `docs/BAKE_INVARIANTS.md` §5.3 already rules that stroke width is absolute, not proportional to letter size: a pen leaves a mark of the same width whether the child writes 1 cm or 10 cm letters. Points are close to physical on iPad by Apple's design; on the study iPad (iPad13,8, 264 ppi at 2x, 132 pt per inch) 1 pt = 0.19 mm, so finger ink 14 pt = 2.7 mm, Pencil ink 8-22 pt = 1.5-4.2 mm, ghost line 6 pt = 1.2 mm. The study runs on that one iPad model, so a canvas-relative rule would buy nothing there and would make a different iPad show a different stroke. Tying the ink to the tracker's checkpoint radius was rejected: the radius is a hit TOLERANCE (about 42 pt on the study canvas, derived from the 30 pt on the 626 pt-high A16 test cell scaled to the 874 pt study canvas), not a display width, and the two should not move together.
  - *Crossfade vs hard switch.* A stroke has one device for its whole life (Q2), so there is nothing to crossfade within a stroke; between strokes the width follows the stroke's own device. Lifted free-writing strokes stay drawn at the finger width whatever the device (what stays on screen is the record the scorer reads), as at r27.
  - *Against the §5.3 suggestion of ~1 mm Pencil ink.* Not adopted: that is a suggestion for a precise writer, the children are five, and thinner ink would be a child-visible change with no evidence it helps.
  - *Implemented.* The widths are named values in `TracingCanvasStyle` ("Ink widths") and reach the canvas as `TracingViewModel.CanvasDrawPlan.ink` (`InkWidths`: live, completedFreeWrite, retained, lingering); the Canvas closure replays them and holds no width literal for ink (CLAUDE.md, Test Infrastructure 3). Same points as r27 (finger 14, Pencil 8 + 14 x pressure, retained 12, lingering 14). Pinned by `RendererD9Tests` (three tests; mutation-checked on the iPad: a retained width of 14 and a plan that ignores the Pencil's pressure each turn a test RED).

- **Q2 — Mid-stroke device change: the stroke keeps the device it started with; a move or lift from the other device is ignored. Protocol r28.**
  - *Evidence.* A `UITouch`'s `type` cannot change during the touch, so a "device change mid-stroke" can only be a SECOND contact from the other device while the first is down (a resting finger or knuckle under a Pencil, a Pencil touched down during a finger stroke). The 2026-09-05 review already pinned the session to its touch-down device (`TouchDispatcher.sessionIsPencil`) and ignored the other device's lift. Re-reading the move path found that the device of a MOVE was inferred from `vm.pencilPressure != nil`, and the Pencil overlay leaves that stamp set from its last move until its lift. So a Pencil move during a finger stroke was dropped, but a finger move during a Pencil stroke read as the Pencil: its points joined the Pencil's ink, fed the guided tracker and the sound coupling, and entered the free-writing record and its scores. The existing test ("a pencil move or lift during a finger session is ignored, and vice versa") tested only the first direction.
  - *Decision.* Ignore, not re-style or split: the stroke is the child's one movement, the second contact is incidental, and re-styling mid-stroke would make one stroke two widths. The overlays now name the device of every move (`updateTouch(…, fromPencil:)`); the inference remains only for callers that do not say.
  - *Protocol.* A child who moves a finger on the canvas while the Pencil is down sees and is scored differently from r27, so this is r28 (`StudyProtocol.history`). A finger-only or Pencil-only session is unchanged sample for sample.
  - *Tested.* `RendererD9Tests.fingerMoveDuringPencilStrokeIsIgnored` and `pencilMoveDuringFingerStrokeIsIgnored`. Mutation on the iPad: restoring the r27 inference turns the first RED (the finger's point entered the record and the ink).
  - *Not changed.* `InputModeDetector` still counts the second contact's touch-down; it demotes only at a sequence change after 60 s without a Pencil and three finger touch-downs, and under studyMode it does not rebuild the grid, so one incidental contact does not move `inputDevice`.

- **Q3 — Pencil vs finger scoring tolerance: NO split for the study. `StrokeTracker.swift` unchanged.**
  - *Evidence.* (1) The primary outcome (D8, spatial deviation by stroke correspondence) is a distance computed from the free-writing trace; the tracker's hit radius does not enter it. The radius (`checkpointRadius` 0.1 x glyph height in every Regular letter, x `radiusMultiplier` 1.0 in a study session) governs guided completion and, through `soundGateRadiusFactor`, when the sound arms sound (D13). (2) The protocol fixes one device for every child, the finger (David, 2026-12-07, audit T-33); the app records it per row (`inputDevice`) and does not enforce it. A device-dependent radius would make the delivered sound and the guided difficulty depend on the device within each arm, a confound with nothing to gain. (3) There is no data from which to derive a Pencil tolerance: no child has yet used the pilot build, and the `docs/BAKE_INVARIANTS.md` §5.4 recipe ("~50% of the display band's half-width") gives 1.5 pt (0.3 mm) against the 6 pt ghost line, far below what a five-year-old holds a pen to, and a figure measured against the glyph's own stroke would still need child data to justify. (4) `inputDevice` is on every row, so device can be a covariate after the pilot without changing what children experience.
  - *Revisit when* the pilot's own rows show a device effect on guided completion or sound delivery; derive any split from those rows, as a new revision.

- **Q4 — Glyph fade-out during tracing: NOT adopted. The glyph stays persistent in observe and guided; the model is withdrawn BETWEEN phases, as now.**
  - *Evidence.* The controlled evidence favours producing the letter from a model or from memory over faded tracing, not fading within a trace. Hirsch & Niedermeyer (1973, *Journal of Educational Research* 67(2), 81-86; kindergarten, tracing with prompts that were faded vs copying) found copying ahead of faded tracing (verified at abstract and secondary-citation level; the ERIC scan ED106864 has no text layer and the publisher page refused the fetch, so the full text was not read). Berninger et al. (1997, *Journal of Educational Psychology* 89(4), 652-666; 144 at-risk first-graders randomised to six conditions) found numbered-arrow cues combined with writing FROM MEMORY the most effective treatment (verified at abstract level; already in this file's D5 evidence base). Single-case reports of prompt fading (e.g. tracing prompts faded by performance for two preschoolers with developmental delays, ERIC EJ1101773, 2013) are too small to set a design. The guidance hypothesis (Salmoni, Schmidt & Walter 1984, *Psychological Bulletin* 95(3), 355-386) is the reason to withdraw guidance, and the study already withdraws it in steps: observe (animated model), guided (glyph, ghost line and start dots), free-writing (no model), and from r27 a final test from memory after a pause.
  - *Why not fade inside guided.* It would add a scaffold schedule with weaker evidence than the memory phases the session already has, change the guided stimulus for every arm, and make the guided phase's own completion depend on how much glyph was left when the child traced.
  - No code change, no protocol change.

## U5 — Apple Pencil squeeze plays nothing in a study session (ruled 2026-11-24 by the supervisor seat; no protocol bump)

The Pencil squeeze is now wired (`pencilInteraction(_:didReceiveSqueeze:)`
in `TracingCanvasView.swift`) next to the double-tap, and both go through one
decision, `PencilReplayGate` (`PencilReplayGate.swift`): a squeeze acts only
on `.ended`, each gesture respects its own system preference (`.ignore` and
`.runSystemShortcut` do nothing), and every replay entry shares one 0.5 s
debounce (`ReplayDebounce`), so a squeeze and a finger tap in quick
succession replay once.

**In a study build the squeeze, like the double-tap, plays nothing.**
`TracingViewModel.replayAudio()` stays a no-op under `studyMode`, and the gate
refuses first. An on-demand replay would give a child extra, child-controlled
audio exposure that differs across children and arms (the silent arm has no
file to replay), which the design does not describe. This is the same
reasoning as the 2026-09-04 `replayAudio` gate; nothing a child hears in a
study session changes, so there is no protocol revision.

What remains is a hands-on check on the iPad with a squeeze-capable Pencil
(Apple Pencil Pro): the system delivers the squeeze, a non-study build
replays once per squeeze, and a study build stays silent (ROADMAP U5).

## Rotation and UIRequiresFullScreen (2026-11-24/25, lanes IOS27WIN and INTEG13; ruling A, no protocol revision)

**Superseded 2026-11-26 by protocol r30 ("Landscape without UIRequiresFullScreen", below).** The key is gone; ruling A's intent (the session is landscape and full screen) is kept at runtime. The rest of this section is the record of how that was decided and measured; the resize-safety code it describes stays.

iOS 27 UI-test runs on the study iPad logged that `UIRequiresFullScreen` is deprecated and that support for all orientations and resizing will be required. The Study configurations set `INFOPLIST_KEY_UIRequiresFullScreen = YES` with iPad orientations landscape-only (2026-09-15). Lane IOS27WIN removed the key, declared every orientation and replaced the plist lock with a scene request + orientation lock (`StudySceneGeometry`), recorded at the time as protocol r29. **David ruled A on 2026-11-25: the study build stays landscape-only and full screen, as on main.** The key and the landscape-only orientations are back, `StudySceneGeometry` is gone, and r29 never shipped.

- *Sources (Apple, read 2026-11-24).* TN3192 "Migrating your app from the deprecated UIRequiresFullScreen key" (revised 2026-10-09): deprecated from iPadOS 26; **from iOS 27 and iPadOS 27 the key no longer opts an app out of resizing** when built with the iOS 27 SDK (the scene is resized discretely instead), unless `UIRequiresFullScreenIgnoredStartingWithVersion` names 27 or earlier; an app should support all orientations; `UISceneSizeRestrictions.minimumSize` is a best-effort preference that does not prevent rotation; `prefersInterfaceOrientationLocked` (iOS 26+) asks to lock the scene's CURRENT orientation and is honoured only while the scene is centred, the size of the screen and not occluded, without guarantee. `UIViewController.supportedInterfaceOrientations`: an app that supports multitasking must support all orientations, and the method is not called for it. The `UIRequiresFullScreen` and `UIRequiresFullScreenIgnoredStartingWithVersion` Info.plist references; `UIWindowScene.requestGeometryUpdate(_:errorHandler:)`; SwiftUI `windowResizability(_:)`.
- *Measurement 1, without the key (iPad13,8, iPadOS 27.2, Debug-Study of the IOS27WIN branch, 2026-11-24).* With the key removed and the iPad orientations still landscape-only, and the app requesting `.landscape` at scene connect, turning the iPad to portrait (`devicectl device orientation set portrait`) **turns the app to portrait**: the landscape-only declaration is not honoured. Xcode 27.2 warns at build ("All interface orientations must be supported unless the app requires full screen"), and UIKit logs at launch "Update the Info.plist: Support for all orientations will soon be required."
- *Measurement 2, with the key (supervisor, 2026-11-25 ~19:05Z, iPad 00008103-000E60311AE8801E, iPadOS 27.3 build 24C5049f, the installed Release-Study build of main `8bb28162`, built with the Xcode 27 SDK: key present, iPad orientations landscape-only).* With the app running in landscape, `xcrun devicectl device orientation set portrait` **left the app in landscape**. A relaunch while the iPad was held in portrait **also came up landscape**. The same instrument did turn the IOS27WIN build to portrait once the key was removed (measurement 1). So TN3192's "from iOS 27 the key no longer opts out of resizing" does not hold on iPadOS 27.3 for this app: the key still keeps it full screen and landscape.
- *For the record, the replaced lock (iPad13,8, iPadOS 27.3, Debug-Study, IOS27WIN's `SceneResizeUITests`, 2026-11-24).* Full screen, landscape: turning the iPad to portrait leaves the session landscape (the lock holds). iPad held in PORTRAIT at launch: the session comes up portrait, because the landscape request is not honoured (also not when re-sent once the scene was active; that attempt was removed again). Turning the iPad to landscape then turns the session, the lock engages, and turning it back to portrait leaves it landscape. So on 27.3 landscape is reached by holding the iPad in landscape once; a portrait session (a portrait launch, or a windowed scene) works throughout, tested end to end. The key does better on both counts (measurement 2): a portrait-held launch comes up landscape, with no turn needed.
- *Decision (ruling A).* (1) `INFOPLIST_KEY_UIRequiresFullScreen = YES` and iPad orientations LandscapeLeft + LandscapeRight only, in both Study configurations, as on main. (2) `StudySceneGeometry` is removed: the scene landscape request, the `prefersInterfaceOrientationLocked` getter added with `class_addMethod`, its attacher in the root view, and the DEBUG unlock / launch-lock seams. (3) `scripts/check_project_invariants.py` and the CI identity scan in `.github/workflows/ios-build.yml` require the key and the landscape-only set again (main's checks, restored). (Items 1–3 are David's ruling. An item 4 written here earlier, "the build warning stays, unsilenced", was a seat's text, not David's ruling; he said so on 2026-11-26. Whether the warning stays is open: see the next bullet.)
- *The build warning, measured (lane FSWARN, 2026-11-26, Xcode 27.2 `27B52`, Debug-Study, `-quiet`).* Exactly one warning from this, emitted by the `ProcessInfoPlistFile` step of the app target: `'UIRequiresFullScreen' has been deprecated starting in iOS 26.0 and will be ignored in a future release.` Its condition, read in Swift Build's `InfoPlistProcessorTaskAction.swift` (swiftlang/swift-build `main`; the shipped `SWBTaskExecution` carries the same strings): the literal key `UIRequiresFullScreen` is present in the processed Info.plist, with ANY value, and the deployment target is 26 or later. It does not matter whether the key comes from `INFOPLIST_KEY_UIRequiresFullScreen` or from `Info.plist`, and `UIRequiresFullScreenIgnoredStartingWithVersion` is not consulted (the string is absent from the build tool). The orientation warning ("All interface orientations must be supported unless the app requires full screen") comes from `ValidateProductTaskAction.swift` and fires only when the key is absent or false and `UISupportedInterfaceOrientations~ipad` is not all four orientations, so it does not fire today. Consequence: no project setting keeps the key and builds without the deprecation warning; the paths are (a) keep the key and the warning, (b) drop the key and declare all four orientations (both warnings gone; measured above, the key-less lock lets a portrait-held launch come up portrait), or (c) hide the key from the check (a `~ipad`-suffixed key, or writing it into the built plist after processing), which leaves the deprecated mechanism in place and only hides the message. Which one is David's decision. **David chose (b), 2026-11-26: "Real fix + turn prompt"** (r30, below).
- *Kept as defence in depth: the resize-safety code.* If a later iPadOS stops honouring the key, the session must still be correct when the canvas changes size mid-letter. In a full-screen landscape session none of it changes anything: a resize never happens, and `glyphFit`'s width cap does not bind (the golden tests `StrokeGeometryGoldenTests` and `ScorerExactGoldenTests` pass unchanged on the iPad: `Test run with 12 tests in 2 suites passed`, INTEG13b, 2026-11-26). What it does if a resize does happen:
  The canvas maps the letter's normalised strokes to its current size, so the letter itself was always re-laid-out correctly; three things around it were not. (a) `StrokeTracker.load` ran on every canvas resize and reset ALL stroke progress: a rotation mid-trace sent the child back to stroke 1. Now a size-only change swaps in the re-mapped checkpoints and keeps the progress (`StrokeTracker.replaceGeometry`, `TracingViewModel.isGeometryOnlyChange`). (b) The ink (`activePath`, the lingering ink, the free-writing recorder's points) is stored in canvas points and stayed where it was while the letter moved and changed size under it, and the free-writing score then compared old-frame points against the new canvas. Now the ink is carried by the similarity that takes the letter's old glyph rect to its new one (`CanvasResizeRemap`), and the recorder's normalised path is rebuilt in the new frame. (c) The letter was scaled by the canvas height only, so in a canvas narrower than about 0.70 x its height (a split-screen window; the widest Druckschrift glyph, W, is 0.701 em, measured with CoreText) a wide letter ran off the edge. Now `PrimaeLetterRenderer.glyphFit` also caps the scale by the width and centres the letter vertically; where the height binds (landscape, square and full-screen portrait, 0.72 to 0.76 on the iPads) the arithmetic is exactly the old one, so their geometry is bit for bit unchanged. The end screen's fixed-size composition shrinks as a whole when the window is smaller than it (`SessionEndLayout`).
- *Not changed.* Stroke geometry (strokes.json), the tolerances, the scorer, every sound, the export schema; nothing child-facing in a landscape full-screen session, so no protocol revision (the revision stays r28).
- *Tested.* `SceneResizeSafetyTests` (unit, on the iPad; IOS27WIN mutation-checked each test RED with a non-zero count). `SceneResizeUITests` is now two regression guards on the iPad: turned to portrait mid-session, the session stays landscape; launched while held portrait, it comes up landscape. The portrait-session and rotation-mid-letter walk-throughs were deleted with their premise.
- *Named risk.* Apple has deprecated the key (TN3192) and says it will be ignored; measurement 2 shows iPadOS 27.3 still honours it. Re-measure on every iPadOS update of the study iPad (the two `SceneResizeUITests` guards are the instrument). If either goes red, the session will turn with the iPad, the resize-safety code above is what keeps it correct, and the rotation question comes back to David.
- *Proctor note.* None needed: the session is landscape whatever way the iPad is held.

## Landscape without UIRequiresFullScreen: runtime lock and turn prompt (protocol r30; David's ruling 2026-11-26, lane FSWARN)

**Ruling.** David chose, 2026-11-26, from the four options in "The build warning, measured" above, option (b), in his words **"Real fix + turn prompt"**: drop `UIRequiresFullScreen`, declare all four iPad orientations, lock landscape at runtime, and show a child-facing "turn the iPad" prompt for a portrait launch or a portrait hold. Ruling A's intent (the session is landscape and full screen) stands; only its mechanism changes. This is a child-facing change, so it is protocol revision 30. r29 is NOT reused: it was IOS27WIN's version of the same idea (previous section), reverted by ruling A before it reached main. It now stands in `StudyProtocol.history` as a never-shipped entry (`neverShipped`), so the history stays contiguous and no build records 29.

- *How this relates to ruling A.* Ruling A (2026-11-25) decided the BEHAVIOUR: the study session is landscape and full screen, whatever way the iPad is held. That stands. What changes is the MECHANISM: a runtime orientation lock and a turn prompt instead of the deprecated key. One visible difference remains, and it is the prompt: with the key, a launch held in portrait came up landscape by itself; without it, the scene comes up portrait and the turn prompt holds the session until the iPad is turned. Once turned, the session is landscape and stays landscape as under ruling A.
- *What made IOS27WIN fail, and what answers it here.* (i) Portrait launch: the landscape request is not honoured for an iPad held in portrait (iPadOS 27.3, measured by IOS27WIN and again here: the scene comes up portrait), so IOS27WIN ran a PORTRAIT session. Here the session does not run in portrait at all: the scene shape is a hold, the prompt covers the screen and the session is suspended until the scene is landscape (measured on the iPad, `SceneResizeUITests` (b), three arms). (ii) F2, "launch-lock release does not rotate" (INTEG, 2026-11-25): that was a DEBUG test seam that locked the scene at launch in whatever orientation it had, which the device test then had to release; no unlocked fallback was ruled. There is no launch lock here and no seam to release: the lock engages only once the scene is landscape (`StudyOrientationGate.locksOrientation`), so a portrait scene is never locked and turns freely with the iPad (measured: turned to landscape, the prompt lifts and the session runs). (iii) The INTEG F2 diagnostics also saw re-layouts during a synthesized trace and a 180° flip: here a trace can only happen while the scene is landscape and locked (no touch is taken under the hold), and the lock holds the current landscape orientation, so a portrait turn does not reach a running letter (`SceneResizeUITests` (a) and (b)'s turn-back step: canvas frame unchanged). A 180° landscape flip under the lock was not measured separately; if one happens the resize-safety code keeps the letter correct.

- *What changed.* (1) Both Study configurations: `INFOPLIST_KEY_UIRequiresFullScreen` removed; `UISupportedInterfaceOrientations~ipad` = Portrait, PortraitUpsideDown, LandscapeLeft, LandscapeRight. `scripts/check_project_invariants.py` fails if the key appears anywhere in the project file or the iPad set is not all four, and the CI identity scan checks the built `Info.plist` the same way. (2) `StudySceneOrientation.swift`: a landscape scene locks its orientation (`prefersInterfaceOrientationLocked`, added to SwiftUI's root controller with `class_addMethod`, true only while the scene is landscape, so a portrait launch is never locked in portrait); a landscape geometry request at connect (best effort). (3) `StudyOrientationGate` (pure, unit-tested) decides the hold: a portrait scene → `turnToLandscape`, a landscape scene that does not fill the physical screen (a window) → `fillScreen`, else none. (4) A hold is a session interruption (`SessionInterruption.orientation`), handled like the parent area: the stroke under the pen is cancelled, sound and voice stop, the active-time clock stops, touches are ignored, an observe restarts from its cue, the final-test pause, intro and glimpse freeze; a letter loaded under the hold starts only when it lifts. (5) `TurnDevicePromptView` covers the whole screen, the rail included, while held: an iPad icon that turns from portrait to landscape beside a turning arrow (Reduce Motion: the landscape icon, still), or pulsing expand arrows for a window. No text, no sound (the study's speech is a fixed recorded set, `RecordedPromptSet`; no TTS added). It takes every touch.
- *Session clock and export during the prompt.* `durationSeconds` (active time, `letterActiveTimeAccumulated`) excludes the time the prompt shows; `wallClockSeconds` includes it. The hold is counted once in the per-phase `interruptions` column (`LifecycleCounters.interruptions`), as the parent area and an inactive scene are. No new column, no schema change; a row does not say WHICH interruption it was.
- *Build warnings (MEASURED, Xcode 27.2 `27B52`, `-quiet`).* Before: one warning per build, `'UIRequiresFullScreen' has been deprecated starting in iOS 26.0 …`, and in device UI runs the runtime issue "Update the Info.plist: 1) `UIRequiresFullScreen` will soon be ignored. 2) Support for all orientations will soon be required." After: zero warnings in Debug-Study (build-for-testing, app and tests) and Release-Study.
- *Device measurements (iPad13,8, iPadOS 27.3, Debug-Study, 2026-11-26).* `SceneResizeUITests` on the physical iPad: (a) turned to portrait mid-session, the session stays landscape (the runtime lock holds, without the key); (b) relaunched while held in portrait: the turn prompt shows, the scene is portrait under it; turned to landscape, the prompt goes and the session runs landscape; turned back to portrait, it stays landscape (canvas frame unchanged); the letter is then traced along its real strokes (`LetterTracer`) through guided. Mutation (gate held nothing, lock inverted, `fills` always true): all 10 unit tests and both device guards RED (12 of 12).
- *Windows (Stage Manager / Windowed Apps), MEASURED.* The study iPad's multitasking mode is **Full Screen Apps** ("Always use apps full screen"; read in Settings › Multitasking & Gestures), in which no app gets a window. With the iPad switched to Windowed Apps for the measurement (and switched back after): a corner drag resized Settings from 1366×1024 to 375×486 (the positive control), and did NOT resize Primae, either with the key (main) or without it (this build; 1366×1024 before and after). There is no iOS API that makes a scene full-screen-only (TN3192 offers only the best-effort `UISceneSizeRestrictions`; `UIWindowScene.isFullScreen` and `UISceneSizeRestrictions.allowsFullScreen` are Mac Catalyst only), so the app cannot forbid a window; one drag not resizing it is one measurement, not a guarantee. What holds the session if a window does happen is the `fillScreen` hold (unit-tested; not reproduced on the device, since no window was obtained). **Proctor setup:** keep the study iPad on Full Screen Apps.
- *Not changed.* Strokes, tolerances, scorer, sounds, recorded prompts, export schema. A landscape full-screen session is identical to r28.
- *The F2 orientation-settle instrument, retired (recorded 2026-11-28).* Branch `t3/f2-scene-resize-orientation-settle` (head `7d9f0c2c`, 2026-11-25) carried the instrument answering the 2026-11-25 F2 diagnostic: a `LetterTracer` check that also fails on an orientation change with an unchanged canvas frame, a `waitForSettledOrientation` wait, a scene-orientation field in the DEBUG geometry hook, and a DEBUG-only `-uiTestFreeWriteQuietSeconds` seam in `TouchDispatcher`. 40 of the branch's 42 commits reached `main` in #155; `7d9f0c2c` and its diagnostics commit `bd50db03` did not. Its premise, a launch lock that a device test releases and re-engages around the free-writing turn, is gone with this section's mechanism: there is no launch lock and no seam to release, and #157 (`6db1682f`) rewrote `SceneResizeUITests` for the runtime lock and the turn prompt (measurements above). So the instrument is retired, not pending. None of its symbols is on `main` (`grep -rn "waitForSettledOrientation\|uiTestFreeWriteQuietSeconds" PrimaeNative PrimaeUITests` is empty, 2026-11-28). One piece had value beyond F2, the orientation check inside `assertGeometryStable` (a 180° flip keeps the frame, so a frame check alone cannot see it); it was not carried over, and the 180° flip under the lock stays unmeasured, as (iii) above says. The branch is the only copy of that code.
- *Named risk.* The lock is a preference the system may decline ("does not guarantee", TN3192; honoured only while the scene is full screen, centred and not occluded). The two `SceneResizeUITests` guards are the instrument; re-run them on every iPadOS update of the study iPad. The resize-safety code (previous section) keeps a resized session correct.

## One arm per child, by construction: `cycleAllConditions` removed (ruled 2026-11-25 by David; no protocol bump)

The researcher switch `StudyComparisonSettings.cycleAllConditions` ("Alle
Konditionen durchlaufen" in the Vergleichsmodus panel) is gone from the
study build: its key, default, configuration field and comparison-stamp
entry, the `TracingDependencies` seam, the view model's per-letter arm step
(`cycleAudioConditionIfConfigured`, `cycleArmLetter`), the parent-area
toggle, and `PilotAudioCondition.nextInCycle`. **Reason:** the study is
between-subjects. Each child runs one audio arm (silence, letter-unrelated
sound, or phoneme), and a switch that stepped one child through all three
arms, one per letter, made a within-subject session possible on a study
device. With the switch removed, "one arm per child" holds by construction
instead of depending on a default.

**Nothing a child hears changes, and the export is unchanged.** The default
was OFF, so every default session already ran the one assigned arm, and the
OFF branch was a guard that returned at once. The comparison stamp listed
`cycleAllConditions=true` only when it differed from the default, so no
default-configuration row ever carried it, and no default row changes now.
The arm still changes in place on one path only: in-place enrolment of the
next child (`reapplyParticipantIdentity` → `applyArm`), which carries the
silent arm's authority (C3-2) as before. `OneArmPerSessionTests` pins that a
letter load never moves the arm, in every arm, and replaces
`CycleAllConditionsTests`.

## Phoneme pitch shift: TDPSOLA2 (protocol r31; bake-off phase 2 evidence 2026-11-25, chosen from measurement 2026-11-26)

From r26 the pen's height pitches both sound arms over ±600 c. David ruled on 2026-11-23 that the phoneme arm stays pitched (arm symmetry is part of the test procedure) and that the *quality* of the shift is what must improve, by the r17 method: research, clean-room candidates behind `SonificationRenderer`, a device bench, a blind MUSHRA test, a winner chosen by the gates plus his ears. Phase 1 (2026-11-23, `primae-pitch-sota/`) rendered ten reference methods offline. This entry records phase 2 and the decision.

- **Candidates** (phase 2, lane PITCH; code on branch `lane/pitch-bakeoff-close`, `0d12c736`; the WorldRT and PitchBank code is not on `main` and survives only on that branch and as `docs/pitch-bakeoff/PITCH-close.patch`; the bench harness and the naive anchor are on `main` since #160, see "Code disposition" below):
  - *C1 TDPSOLA2* — our TD-PSOLA with options from the literature: (1) band-limited resample for the unvoiced F, (2) synthesis window ≤ one source period, (3) pulse-density gain pf^-½ below pf 1, (4) harmonic/noise swap on repeated or skipped periods, (5) pitch marks snapped to glottal closure instants, (6) optional formant co-shift γ, (7) the attack shifted with the note. Own code, from papers only.
  - *C2 WorldRT* — a live WORLD source-filter vocoder (a port of WORLD, modified-BSD).
  - *C3 PitchBank* — 13 WORLD banks over ±600 c rendered at letter load, played by C1 live with a residual of at most ±50 c.
- **Bench** (one run, iPad13,8, iOS 27.3, Release-Study with testability, main `8bb28162` + the candidates; 541.8 s, 0 failures; `docs/pitch-bakeoff/BENCH-2026-11-25.md`, on `main` since 2026-11-28 with the lane reports `BENCH-P.md`, `C1.md`, `C2.md`, `C3.md`). Voiced A I L M, held ±300/±600 c at rates 0.5/1/2 (48 cells), mean / worst:

  | measure | r28 (TDPSOLA) | TDPSOLA2-sa | WorldRT | PitchBank |
  |---|---|---|---|---|
  | spectral-envelope LSD dB | 2.46 / 5.44 | 2.25 / 4.94 | 2.34 / 4.21 | 2.34 / 4.10 |
  | stroke attack pitch error, RMS c (A I L M) | 484 | 16.6 | 448 | 8.5 |
  | F wobble dB (gate rows) | 3.08 | 0.46 | 0.46 | 0.46 |
  | \|level re 0 c\| dB | 0.97 / 2.63 | 0.73 / 1.51 | 0.04 / 0.14 | 0.04 / 0.15 |
  | \|ln jitter ratio\|, \|ln shimmer ratio\| | 0.24, 0.26 | 0.19, 0.13 | 0.37, 0.17 | 0.36, 0.22 |
  | spectral-flux spikes per held cell | 1.31 | 0.42 | 1.81 | 1.38 |
  | worst onset (gate cycle) ms | 20.7 | 21.0 | 20.7 | 35.9 |
  | init per letter (median) | 50 ms | 84 ms | 490 ms | 2.2–2.5 s, 11–12 MB |

  γ 0.3 (partial formant co-shift) moved the envelope as designed but doubled its distance (LSD 5.5 / 9.0 dB) and was rejected.
- **The blind test could not separate the voiced candidates.** David rated the phase-2 MUSHRA pages (`wt-primae-audit-notes/pitch-2026-11-25/blind/`); his report: they were "either all good or all bad". The envelope measure says why: the four voiced columns lie within 0.2 dB of each other in mean LSD. On 2026-11-26 he asked for the choice to come from the measurement data.
- **Decision (supervisor seat, 2026-11-26, from measurement on David's instruction of 2026-11-26).** The phoneme arm's renderer from protocol r31 is TDPSOLA2 with items 1–5, item 7 at the steady F0 (the bench column "TDPSOLA2-sa"), γ 0, plus item 8 below (`TDPSOLA2Options.production`). It is best or tied-best on every measure the ear could plausibly separate: the attack (the r28 renderer plays the first 0.1–0.4 s of every stroke 300–600 c off the note), F (r28 fails every F gate), roughness (jitter, shimmer) and flux spikes, and it ties on the envelope; it costs what r28 costs in CPU and onset, needs no build at letter load and carries no licence. PitchBank is closer on the attack of A (9 c against 54 c) but costs 2.2–2.5 s and 11–12 MB per letter, an 18 ms later onset on I, and a WORLD licence notice. David did not choose TDPSOLA2-sa by ear; the choice is the measurement's.
- **Item 8, the level fix (lane PITCHWIN, 2026-11-26).** TDPSOLA2-sa's one weak measure was level: worst −1.51 dB, I at +600 c, 2 of 48 cells over the ±1.5 dB gate. Measured cause (macOS driver, reproducing the iPad numbers to 0.01 dB): item 3's pf^-½ restores the pulses a downshift drops, but item 2 also narrows a downshifted grain to one source period, so neighbouring grains stop meeting (−0.4 to −1.0 dB at −300/−600 c on every voiced letter), and item 5 centres I's grains on its glottal closures, where a narrow upshift window holds less of the period's energy (I +600: −0.86 dB without item 5, −1.51 dB with it). Fix: a residual gain per grain from a table measured once per source at load (`LevelTable`: 25 points over ±1200 c, the loop's level at each pitch against 0 c, linear between points, exactly 1 at 0 cents), multiplied onto item 3's gain. Same mechanism as item 3 (a per-grain gain from the smoothed pitch), so no new kind of artefact; 0 cents is unchanged bit for bit. Measured on the iPad (`SonificationBakeoffBench`, 2026-11-26T18:07Z, iPad13,8, iOS 27.3, optimised build, 145 cells per candidate): production with item 8 (the bench's r29 column) has worst |level re 0 c| 0.31 dB (A at +600 c) and 0 of 48 voiced held cells over ±1.5 dB, F 0.07 dB worst (0 of 12), against TDPSOLA2-sa's 1.51 dB / 2 of 48 (F 0.91 dB). The other measures move by at most 0.03 (production values: envelope LSD 2.25 / 4.95 dB mean / max, F wobble 0.46 / 0.61 dB, f0 error 2.10 / 4.45 c, trajectory attack 5.61 / 8.39 c RMS against 5.64 / 8.39, onset 15.17 / 21.04 ms); median CPU per voiced buffer 4.06 against 4.07 µs.
- **What the child hears differently (r31, phoneme arm only).** See `StudyProtocol.history` r31 (numbered r29 while drafted; r29 and r30 went to other lanes). The spatial carrier runs the same class with every option off (`.r27`), which is the r28 output bit for bit (`ProductionRendererTests.carrierIsTheR28Renderer`, primary and crossover twin, under the identity drive); the silent arm renders nothing. The export's `soundEngine` reads "TDPSOLA2" on phoneme-arm rows, "TDPSOLA" on the others.
- **Licence.** Own code, written from published descriptions (Charpentier & Moulines 1989/1990, Stylianou 2001, Bailly 1999, Drugman et al. 2009/2019). No notice needed.
- **Code disposition.** TDPSOLA2 (`Core/Sonification/TDPSOLA2/`) and its regression suite (`PrimaeNativeTests/Sonification/TDPSOLA2/`) landed; TDPSOLA (`Core/Sonification/TDPSOLA/`) stays as the reference the identity tests pin TDPSOLA2 against and as the carrier's algorithm. WorldRT and PitchBank stay a patch. That code exists in two places only: branch `lane/pitch-bakeoff-close` (head `0d12c736`, 12 commits on `8bb28162`) and the patch, which was first written to the untracked `wt-primae-audit-notes/pitch-2026-11-25/PITCH-close.patch` and is tracked on `main` since 2026-11-28 as `docs/pitch-bakeoff/PITCH-close.patch` (sha256 `d1dcc11c…f69d`; its 12 patch-ids equal `git format-patch main..lane/pitch-bakeoff-close`, checked 2026-11-28). To rebuild the candidates, `git am` the patch onto `8bb28162`. The bench data the reports cite (`bench/`, `blind/`, `KEY/`) stays in the untracked directory and is not on `main`. **Correction (2026-11-29):** this entry said the bench harness and the naive anchor also stayed a patch. They did until 2026-11-28; #160 (`57679b4a`, lane BENCH-R31) ported the harness to `main` as `PrimaeNativeTests/SonificationBakeoff/` (the r17 time-stretch modes and the r31 pitch bench, opt-in via `PRIMAE_BAKEOFF`, skipped by the `Primae` scheme, run by `Primae-DeviceTests`), with the naive anchor as `NaiveResampleRenderer.swift` there. WorldRT and PitchBank are still not on `main` (no reference in `PrimaeNative/` or `PrimaeNativeTests/` at `a9d1ad11`).
- **Verification (iPad13,8, Debug-Study, lane PITCHWIN 2026-11-26).** Full `PrimaeNativeTests` at `a925f7c8`: 2049 tests in 281 suites, 2 issues — `StudyProtocolTests.swift:41` (r30 not yet merged; clears when FSWARN lands) and the I render hash (stale table since `c534dac2`; re-recorded in `d2973504`, after which `TDPSOLA2RenderHashTests` passes on the iPad, 1 test with 3 cases, A F I). Gates:
  1. *Real time* — `TDPSOLA2RealtimeTests.testRenderAndSettersAllocateNothing`: zero allocations on the render path and the setters for the default, γ 0.3 and production options under a rate + pitch + gate drive.
  2. *CPU* — production per 256 frames (5.8 ms of audio): voiced A I L M median 83–98 µs, p99 ≤ 121.5 µs, max ≤ 138.9 µs (r27 options: median 84 µs); F median 450 µs, p99 687 µs (band-limited resample); gate p99 < 1000 µs (`testCPUPerBuffer`).
  3. *Robustness and soak* — 60 s per source on the renderer production builds, no non-finite or subnormal sample, |y| ≤ 2 (`testSoakIsFiniteAndDenormalFree`); stable under a cutoff jumping 100 Hz ↔ 20 kHz every call.
  4. *Determinism* — two fresh instances under one drive are bit-identical (6 cases); a reset and a gate re-open reproduce the output (4 cases); item 8's table measured at load equals the cached one; a phoneme's crossover twin renders what its primary renders (5 letters).
  5. *Device = macOS* — the 2 s render hash (rate 0.8, +450 c) on the iPad equals the lane's macOS driver for A, F and I. I's entry was re-recorded: `c534dac2` (item 5 keeps the declared attack end) moved I's render, and the driver at that commit and after renders what the iPad renders.
  6. *Mutation* — ten deliberate breaks, each RED on the iPad with a non-zero count (19 tests in 3 suites; 26 tests in 3 suites): item 8 for the voiced letters only (F uncalibrated), the twin built with the default options, the export stamp reading TDPSOLA, item 5's attack-end clamp off, the flat attack grain's increment ×1.001, attack at the steady F0 off, smoothing ×2, the level table's zero point 0.999, the carrier built with production options, voiced mark spacing ×1.006.
  7. *Ownership* — own code from the papers named under Licence; the spatial carrier is the r28 renderer bit for bit (`carrierIsTheR28Renderer`, primary and twin).
- **Item 7 starts at the first periodic mark.** The attack is shifted from the first periodic pitch mark of the recording, not from sample 0, so anything before the voice starts (I's breath) plays as recorded and is not pitched; `PhonemeOnsetTests` pins the played material (I's hand-over starts inside the breath).
- **Stroke start on the iPad (lane PITCHWIN, 2026-11-26).** A stroke started from silence at five held heights (+600, +300, 0, −300, −600 c), captured from the device output, r28 build (2 runs) against r31 build (3 runs); ranges over the heights:

  | letter | time to F0, r28 → r31 (ms) | attack pitch error RMS, r28 → r31 (c) |
  |---|---|---|
  | A | 272–600 → 35–37.5 | 85–525 → 1.8–4.4 |
  | I | 60–92.5 → 37.5–42.5 | 50–366 → 3.1–5.0 |
  | L | 108–130 → 0–5 | 146–492 → 3.1–3.9 |
  | M | 128–152 → 0 | 225–495 → 7.3–9.3 |
  | spatial carrier | 0 → 0 | 0.2–1.2 → unchanged |

  Over all measured cells (letters × heights × measures): 131 better, 195 the same, 10 worse. The 10 worse are trade-offs, not regressions to fix by loosening a test: high-frequency burst at the onset, A 0 c −8.55 → −7.89 dB and I 0 c −3.93 → −2.84 dB (tolerance 0.5); level wobble L −600 c 0.321 → 0.362 dB and M −300 c 0.162 → 0.188 dB (tolerance 0.02); largest single transient A +300 c 3.2 → 4.9 dB, A −600 c 2.7 → 4.8, I +600 c 3.35 → 4.4, I −600 c 2.7 → 3.73, L 0 c 3.9 → 4.7, M +300 c 3.0 → 3.8 dB (tolerance 0.5). They come with item 7 (the attack is now re-synthesised by PSOLA instead of played as recorded); the largest change is +2.1 dB on A's largest transient at −600 c, against an attack pitch error that falls from 85–525 c to under 10 c.

- **Rendering at the output rate (lane PITCHWIN, 2026-11-27).** The iPad's hardware runs at 48 kHz, and the renderer ran at the assets' 44.1 kHz, so the mixer converted its output. That conversion removed F's band above about 19.5 kHz and left a −0.68 dB level residual on F. From r31 the kernel, the renderers and the source node run at the output hardware's rate. The rate is read from the graph at launch and read back from AVAudioSession after the launch activation and after every route change; a different rate rebuilds the voice. The 44.1 kHz assets are resampled once at letter load (AVAudioConverter, mastering algorithm, max quality), and recorded onset frames scale with the rate. Nothing converts after the renderer. A voiced source is analysed at its file rate: pitch marks, item 5's glottal closures and item 7's first periodic mark are found on the recording at 44.1 kHz and scaled to the output rate, and the grains read the resampled buffer. Analysing the resampled 48 kHz buffer instead moved I's attack (bench trajectory 4.35 → 5.68 c, over the 5.0 c gate), so that variant was not kept. Tests keep rendering at `LiveSonificationKernel.referenceSampleRate` (44.1 kHz); `OutputRateTests` pins the rate chain, and `marksAreTheFileRateMarksScaled` pins that the marks at 48 kHz are the 44.1 kHz marks scaled.
- **Recorded prompts stay outside the engine.** The seven study prompts (44.1 kHz mp3s) play through AVAudioPlayer, outside AudioEngine's graph, so the system converts them and r31 does not reach them; the mixer capture rig cannot record them. `AudioEngine.swift` is untouched.
- **Measured on the iPad (iPad13,8, iOS 27.3, 2026-11-26/27).**
  - *Rate:* every renderer runs at 48000 Hz.
  - *F level:* −16.73 / −16.70 / −16.65 / −16.67 / −16.71 dB at the five held heights, residual 0.08 dB. The 48 kHz bench's worst |level re 0 c| is 0.33 dB (A +600 c at rate 2), with 0 of 48 voiced held cells over ±1.5 dB and F's worst at 0.055 dB.
  - *Onset and I/O* (44308110 → r31, mixer / speaker): R17 phoneme 22.5 → 25.0 / 28.3 → 30.8 ms, a shift of one 2.5 ms bin, with the speaker maximum 33.3 ms in both builds; R17 spatial 12.5 → 12.5 / 18.3 → 18.3 ms. R20 with the stage off: phoneme 25.0 → 25.0 / 30.8 → 30.8 ms, spatial 12.5 → 12.5 / 18.3 → 18.3 ms. I/O buffer 5.33 ms and output latency 5.8 ms in every run.
  - *Tests:* the touched suites plus `AudioEngineTests` (`Primae-DeviceTests`, Release-Study with testability) ran 227 tests in 36 suites with no failures, and the render hash is unchanged.
  - *I's attack:* bench trajectory error A 8.38, I 3.60, L 4.29, M 5.20 c, against 8.39 / 4.35 / 4.43 / 5.28 on 44308110. On the device, I at the five heights reads 3.1 / 4.8 / 4.3 / 4.4 / 5.1 c, against 3.1 / 4.9 / 4.2 / 4.4 / 5.0.
  - *Bench aggregates* (mean / max, r31 at 48 kHz against 44308110): envelope LSD 2.23 / 5.06 against 2.25 / 4.95 dB; f0 error 2.04 / 4.44 against 2.10 / 4.45 c; jitter 0.19 / 0.54 against 0.20 / 0.52; shimmer 0.13 / 0.35 against 0.13 / 0.32; F wobble 0.49 / 0.71 against 0.46 / 0.61 dB.
  - *Load:* median init per letter 108.5 ms against 85.7 (max 238.8 against 148.1), from the resample and the file-rate analysis at load, off the render thread.
- **Mutation (rate chain).** Every break was RED on the iPad with a non-zero test count.
  - *Batch 1:* 11 tests in 3 suites.
  - *Batch 2:* `lengthAndTiming`, `reRate` and `sessionRateIsAdopted` went RED. Two mutants survived, and both were dealt with:
    - The equal-rate identity test was removed. Its mutant is equivalent, because the converter is bit-exact at an equal rate.
    - The F level bound was tightened to 0.2 dB.
  - *Batch 3:* `marksAreTheFileRateMarksScaled` went RED on A, I, L and M, and the F level test went RED (F +600 c −0.49 dB). The 48 kHz bench also flags the analysis-off variant (I trajectory 5.68 c, FAIL).
- **The bench gates are single-seed, so edge cells flip on the seed.** TDPSOLA2 seeds its noise from an FNV hash of the played samples, so resampling the assets changes every seed. Measured with a bench-only knob that XORs a constant into that seed (xor 0, 12345 and 987654321, every held render saved):
  - *FAIL counts:* 24 / 21 / 22 on 44308110 (44.1 kHz) and 25 / 26 / 25 on r31 (48 kHz).
  - *Nine cells changed verdict between 44308110 and r31.* Every one is explained:
    - **Seed realisations.** On 44308110's own seed spread these five already cross their threshold:
      - A +300 c @0.5 env_lsd: 1.375–1.425
      - I −300 c @2 jitter ratio: 1.481–1.681
      - M +600 c @0.5 env_lsd: 2.066–2.188
      - M +600 c @2 env_lsd: 2.082–2.114, against ≤ 2.094
      - M −600 c @0.5 env_lsd: 2.250–2.289
    - **Analysis rate, not the render.** `PitchMetrics.envelopeDB` uses nfft 4096 and an order that scales with the rate, so its numbers depend on the analysis rate. These two cells give the same value at every seed:
      - I +600 c @1 env_warp: 44308110's render analysed at 48 kHz gives 1.035, and r31's render analysed at 44.1 kHz gives 1.030.
      - M 0 c @1 env_lsd: 0.608 and 0.580 the same way, against 0.578 on 44308110.
    - **Both seed and analysis rate.** A +300 c @0.5 jitter ratio 0.583 is one r31 seed plus about −0.03 from the analysis rate. Analysed at 44.1 kHz, r31 gives 0.615 / 0.670 / 0.677 and 44308110 gives 0.639–0.675.
    - **Quantised by the warp grid.** I +600 c @2 env_warp moves on the render, but the change is below the gate's step. The gate searches the warp on a 0.005 grid. On a 0.00005 grid, analysed at 44.1 kHz:
      - r31: 1.0329–1.0331
      - 44308110: 1.0319–1.0325

      The +0.001 shift straddles the grid's rounding point at 1.0325, and both renders lie over the 1.03 bound when the warp is measured continuously.
  - *Like-for-like.* With all four metrics over the 60 held cells, the renders analysed at the same rate fail the same cells:
    - At rate 1, the FAIL sets are identical: 5 per run at 44.1 kHz analysis, 7 at 48 kHz.
    - Over every rate, the only always-failing cell of r31 that no 44308110 run fails is I +600 c @2 env_warp, and only at 44.1 kHz analysis.
- **Stroke start at 48 kHz (device, seed spread).** The r31 captures (three seeds) were compared with 44308110's spread (four captures, two of them seeded): 319 cells the same, 5 better, 2 worse.
  - L's largest transient at h1 (4.1–4.5 dB against 3.3–3.9) and L's and F's click steps at h2/h3 lie within the spread.
  - The two worse cells are F's onset click step at h2 (−20.73 against −22.01 to −21.72 dB) and h4 (−18.16 against −19.44 to −18.80). F's output does not depend on the seed, and the largest sample step at F's onset is 0.0626 at every height, against 0.052–0.060 on 44308110.
  - The cause is the recorded attack's band above 19.5 kHz, which the old mixer conversion removed; it is the same band whose loss caused F's −0.68 dB residual. A 48 → 44.1 → 48 kHz round trip of the r31 capture brings the step back to 0.0579 (h4 −18.83 dB, inside the spread; h2 −21.16 dB). F's high-frequency onset burst is unchanged (−40.89 against −40.95 dB).
- **Bench gates still failing on r31** (48 kHz analysis, xor 0, 25 cells). These are for the follow-up bench lane, together with the single-seed note above:
  - *env_lsd_vs_praat:*
    - A −600 c @0.5; 0 c @0.5, @1, @2
    - I +600 c @1, @2; 0 c @0.5, @1, @2
    - L −600 c @0.5, @2; 0 c @0.5, @1, @2
    - M +600 c @2; −300 c @0.5, @1; 0 c @0.5, @1, @2
  - *env_warp:* I +600 c @1, @2
  - *jitter_ratio:* A +300 c @0.5
  - *traj_attack:* A, M

  The other r31 seeds also fail one of A 0 c @0.5 jitter, I +600 c @0.5 env_warp, and M ±600 c @0.5 env_lsd.

## Letter switch and observe start (protocol r32; lanes FOLLOWUP-r31, R072FIX, RENDERFREEZE and RENDERFREEZE2, 2026-11-27/28)

r32 spans three changes. The switch fade below is phoneme-arm only. The observe-sound stop at a switch (R072FIX) and the observe start that waits for the renderer (RENDERFREEZE, last paragraph) apply in BOTH sound arms. The silent arm is unchanged throughout.

**What was wrong.** Under r31, a letter switch while the phoneme was sounding cut the sound in about 20 ms (the kernel's duck). The spatial carrier ended with the standing 0.4 s stop fade. The cause is structural. Each letter's phoneme has its own kernel slot. A switch loads the new letter's sound into another slot, so the stop that follows the switch finds nothing playing on the new slot and takes its no-fade branch, and that branch ducks the old slot. The spatial arm never saw this because every letter shares the carrier's one slot.

**What changed (r32, the switch fade: phoneme arm only).**
1. `LiveSonificationAudio.loadAudioFile`: a load into ANOTHER slot while the voice is playing, running and has a fade closes the kernel with the stop fade (`kernel.close(fadeOutFrames: frames(fadeOutSeconds))`) and marks a switch fade as running.
2. `stop()`: the no-fade branch does not duck while that switch fade runs and the gate is closed. The flag clears on the next play and when the stop finishes.
3. A play right after the switch is unchanged: the open outranks the fade, and the new letter crosses over at once.
4. The second fix is not audible. The first load of each letter used to decode and resample its phoneme on the main thread (75 ms on the iPad, measured by the lane before the change, inside the letter switch). It now takes the source the launch prewarm already decoded (`PrewarmedRenderers.putSource`/`source(forKey:)`). It is the same decode, so the samples are the same. A prewarmed source at another rate (one decoded before a re-rate) is not taken.

This change is phoneme-arm only: the spatial carrier shares one slot and already faded at a switch while the child traces. The silent arm is unchanged. The export schema is unchanged across r32; only the revision number moves.

**The observe sound at a switch (lane R072FIX, 2026-11-28; both sound arms).** The observe sound is started outside the playback machine, so a letter switch during the observe demonstration stopped nothing, and the live voice keeps a same-slot sound going across a reload. The R-072 capture of the FOLLOWUP-r31 tree on the iPad showed the spatial carrier at -16.7 dB straight through four switches and under the next letter's spoken cue. `TracingViewModel.load(letter:)` now ends a playing observe sound with the standing 0.4 s stop fade before the next letter's load, in both sound arms. `LiveSonificationAudio.loadAudioFile` ends the old sound before the new file is resolved and its renderer built. A load that interrupts a running stop fade marks it, so a later `stop()` does not duck it. Pinned by `LetterSwitchObserveSoundStopTests` (phoneme, spatial) and `LiveSonificationAudioTests.switchClosesBeforeTheNewFileResolves` / `stopLoadStopKeepsTheFade`.

**Known limits.**
- A `close(fadeOutFrames: 0)` that lands in the same render callback as the switch's close overrides the 0.4 s fade. No touch reaches that.
- The switch-fade flag stays set until the next play or stop. That is harmless, since it only suppresses a duck when the gate is already closed.

**Evidence (iPad13,8, Debug-Study).**
- *Switch fade.* `letterSwitchFadesLikeTheSharedSlot` and `switchThenPlayStartsTheNewFile` were RED on the r31 code (28 tests in 2 suites) and are GREEN on the fix. `switchThenPlayStartsTheNewFile` also checks WHICH file sounds after the switch, by counting rising zero crossings: the new 150 Hz tone and not the old 200 Hz one. A mutation that keeps the old slot on a switch made it RED with 20 crossings in 0.1 s (23 tests in 1 suite ran), and nothing else failed.
- *Main-thread decode.* `PrewarmLoadDeviceTests.testStudyLetterLoadsAreFastAfterThePrewarm` (a device instrument: the `Primae` scheme skips it and it runs through `Primae-DeviceTests`, because it times main-actor work and waits for the prewarm) loads the study's real assets after the prewarm. On the r31 code: 5 decodes on the main actor, worst load 19.7 ms. On the fix: 0 decodes and 0 renderer builds on the main actor, worst load 0.42 ms, after a 70.2 s wait for the prewarm (2026-11-28). The test waits up to 240 s for the prewarm to be adopted. Under Debug-Study (-Onone) on the iPad the prewarm takes about 63 s (four TDPSOLA2 pairs, measured 2026-11-27), so a 60 s wait measured the bound and not the load.
- *Unit runs.* `LiveSonificationAudioTests`, `PrewarmedRendererTests` and `StudyProtocolTests`: 33 tests in 3 suites, all passed, plus `PrewarmLoadDeviceTests` 1 of 1 (2026-11-28, final tree). `AudioEngineTests` through `Primae-DeviceTests`: 40 of 40 passed.
- *Mutation check.* With the rate check removed from `source(named:)`, `prewarmedSourceAtAnotherRateIsNotTaken` went RED (5 tests in 1 suite ran) and nothing else failed.
- *R-072, measured (lane INTEG-R32B, 2026-11-28, the integrated r32 tree, iPad13,8, Debug-Study).* `PrimaeUITests/LetterSwitchCaptureUITests` (3 of 3 passed), then `scripts/r072_switch.py --expect-fade-ms 400`. Spatial PASS: kernel fades 399 ms at all four switches, no click. Silent PASS: whole-capture peak -240 dBFS. Phoneme: kernel fades 400/400/400/400 ms, but the first capture flagged switch 4 (A to M) as a click, kernel step +1.08 dB against the +1 dB bound (d2 +0.75 dB; the mixer read +0.26 dB, no click). The largest step sat 39 ms into the fade, not at the switch, and the same statistic on steady A with no switch reaches +2.93 dB (p95 +0.87 dB), so it is the statistic's spread on A's rough onset, not a discontinuity. A second phoneme capture passed all four switches (fades 394/399/399/394 ms, A to M step +0.26 dB). Captures and analysis: `.primae-lock-tools/integ32b-r072/`. The by-ear check of the switch is still to come. The +1 dB level-rise bound is retired (lane R072CLICK, 2026-11-28): a switch now clicks when its largest second difference stands more than +24.5 dB above that signal's own second-difference RMS within 5 ms either side (`disc_db`; the clean maximum over 1,320 non-switch windows in 11 captures is +18.5 dB, plus a 6 dB margin). Re-run on every capture, no switch clicks, including this phoneme capture; injected one-sample impulses are caught down to -80 dBFS after the fade, and at the switch sample under full-level sound from -20 to -30 dBFS (I, L, the carrier), while F's fricative noise masks them up to 0 dBFS.

**A1 wall time (test-only, no protocol effect).** `R20StageMeasurementTests.testA1_RenderCostPerBuffer` built a fresh TDPSOLA2 renderer pair for each of its 360 drivers (20 repetitions × 3 sounds × 6 configurations). For a phoneme that build takes seconds, and the test took 1259 s. Each driver now plays twins of one renderer per sound. A twin carries the same analysis, refined marks and first mark, and builds the rest the same way. `TDPSOLA2IdentityTests.twinIsAFreshRenderer` pins that a twin renders what a fresh production renderer renders, bit for bit, under the rate, pitch and gate drive (A_phoneme1 and the carrier). The timed region, one render call, is unchanged. Measured on the iPad (Debug-Study, 2026-11-28): the test passed in 364.9 s (1259 s before), with all 18 sound × configuration cells reported (37,500 calls each). Mean cost per call was 76.6-83.6 µs and p99 at most 89.2 µs, at most 1.67 % of the 5,333 µs call budget. An earlier attempt the same night exited about 20 s in with no crash report and restarted as "hung before establishing connection". It coincided with edits to the package while the test ran (xcodebuild printed "Reload Package"), which is the likely cause but is not proven.

**Renderer build off the main thread; the observe demonstration waits for its renderer (lanes RENDERFREEZE and RENDERFREEZE2, 2026-11-28; both sound arms; measured in Release-Study, the child sees no wait).** A letter loaded before the launch prewarm had built its TDPSOLA2 pair used to build it on the main thread inside `loadAudioFile`, with the UI frozen for the whole build (iPad, Debug-Study: 6.2 s for I at launch, 5.5 s at a chevron). The build now runs off the main thread (`LiveSonificationAudio.requestRenderer`, a detached user-initiated task; never queued behind the prewarm, which skips a key a load has claimed and builds the session's next letter first, `prioritizeRenderer`). Rule: in a sound arm the observe presentation (dot and sound) starts only once the sound's renderer is registered (`AudioControlling.whenRendererReady`, awaited in `startPendingObservePresentation` and `startGuideAnimation`), so the sound tracks the dot from its first frame ("Reversal 2026-10-05"). The letter stays at rest and the UI live meanwhile; the silent arm does not wait. Measured on the iPad: a renderer build takes about 0.1 s in Release-Study with the prewarm running alongside (first letter I ready 98 ms after launch; a chevron to L at that moment ready 97 ms later; `UnprewarmedLoadDeviceTests`), against 5.2-5.4 s in Debug-Study (-Onone). The presentation starts 2.3 s after the load (the observe cue, R-072 events), so in Release-Study the child-facing wait is zero and session start does not wait. In Debug-Study the R-072 capture shows waits of up to 3.8 s (I to L). The main thread held by an un-prewarmed load: 5479 ms before, 0.52 ms after (Debug-Study).

## Debug-Study at -O (decided 2026-11-28, supervisor seat ruling on SUITETIME's cause 2, option a; lane INTEG-R33; no protocol change)

Debug-Study now compiles the PrimaeNative package and the unit-test target with `-O` (`Package.swift` `.unsafeFlags(["-O"], .when(configuration: .debug))` on both package targets; `SWIFT_OPTIMIZATION_LEVEL = -O` on the Xcode `PrimaeNativeTests` target, from SUITETIME). At `-Onone` the full on-device suite exceeded 60 min (Swift Testing half 2419.9 s, the nonisolated TDPSOLA2 render suites starving the main actor) and CI on main was cancelled after 50+ min; at `-O` SUITETIME measured 173.5 s + 95.7 s, all green. Debug-Study keeps `DEBUG` (the frontend gets `-O -D DEBUG`), so its `#if DEBUG` surfaces are unchanged and it stays off a child's iPad. It is now closer to Release-Study's code generation, which is what ships. Cost: `assert()` compiles out; the package's only call site (`StubLetterRecognizer`'s truthfulness check, `#if DEBUG`, a test seam) is now a `precondition`, which no Release-Study binary contains. No test relied on an `assert` firing. The full-suite run under this setting is INTEG-R33's Phase B evidence.

## Phoneme renderer R33 (C3d-C5-M17) (protocol r33; lanes ENVGAP, BENCHWIN2-4, MCELL, BENCHM17, R33 and R33B, 2026-11-28)

**Decision.** From protocol r33 the phoneme arm's TDPSOLA2 production options (`TDPSOLA2Options.production`) are the r31/r32 set (now `TDPSOLA2Options.r32`) plus three items, the bench harness's `M17-r0.25-u450` ("C3d-C5-M17"): item 11 `extremumPhaseAlign` (minimum offset / guard `extremumPhaseMinOffset` 0.025 T), item 15 `repeatedPeriodDonor`, and item 17 `upshiftPowerCoherence` 0.25, which the bench switched on at `upshiftMinCents` 450 and production RAMPS in over +400 .. +500 c (`upshiftMinCents` 400, `upshiftRampCents` 100; lane R33B, below). Item 16 and every other candidate item stay OFF. The spatial carrier keeps `.r27` (every option off), so the spatial arm is unchanged sample for sample; the silent arm is unchanged. **The choice was the seat's (supervisor seat 10, 2026-11-28), from the offline bench numbers, not David's, and no listening check was made or is owed** (the standing rule "measurement over blind listening": the bench separates the candidates, and David's blind ratings could not separate the voiced candidates at r31).

**What each item does.** Item 11: on upshift a grain is cut narrower than a period; r31/r32 centred it slightly off the glottal pulse on I, so the cut removed part of the pulse. Item 11 moves every voiced mark by one constant (the median offset to the waveform extremum the marks already track), so the grain is centred on the pulse and the marks' jitter is unchanged. Item 15: at rate < 1 some periods play twice; r31/r32 spaced the repeat by its own period, so half the consecutive period differences were zero (output jitter about half the source's). Item 15 spaces the repeat by the period of the donor mark item 4 draws for its noise. Item 17: on a voiced upshift the overlap of two consecutive grains is normalised for the power of a partly coherent cross-fade, y x wSum / sqrt(w2 + r (wSum^2 - w2)), r = 0.25, so the between-pulse half of each cycle keeps its share of the energy (21 % in r31/r32 renders at +600 c against the recording's 46 %) and the whole-cycle energy stops following the pulse half. From +450 c only: applied at +300 c it over-brightens the envelope (env_lsd I/L/M +300 c fail).

**Evidence (offline pitch bench, 8 seeds, whole played loop; every gate threshold unchanged; R33 packet `.primae-lock-tools/R33-PACKET-2026-11-28.md`).**

| set | 48 kHz pass / fail | 44.1 kHz pass / fail |
|---|---|---|
| r31/r32 (`.r32`) | 484 / 7 | 485 / 6 |
| C3d-C5 (items 11 + 15) | 490 / 1 | 490 / 1 |
| **C3d-C5-M17 (r33 production)** | **491 / 0, every row 8/8 seeds** | **491 / 0, every row 8/8 seeds** |

The r32 failures it closes (median, seeds passing of 8, 48 kHz): I +600 c @0.5/1/2 env_lsd_vs_praat 5.30-5.37 dB (0/8) -> 4.40-4.43 (8/8); L 0 c @0.5 jitter_ratio 0.557 (0/8) -> 0.743; L +300 c @0.5 0.592 (2/8) -> 0.847; A 0 c @0.5 0.592 (2/8) -> 0.827; M +600 c @2 shimmer_ratio 1.710 (0/8) -> 1.452 (8/8; limit 1.6). Rejected on the same bench: item 9 (wide upshift windows, 470 / 21: it fixes one shimmer cell and fails twenty envelope cells), item 16 (a steeper upshift cross-fade: M +600 c @2 shimmer worse, 1.87-2.06), item 17 on every upshift (482 / 9: env_lsd at +300 c) and at r 0.50 (two rows short of 8/8). Item 14 (ENVGAP-A) is not needed under the whole-played-loop window and stays off. Praat's own shimmer reads the r32 M +600 c renders at 0.92 of the source's, because its amplitude is a pulse-centred window that never sees the between-pulse half; the bench's gate (whole-period energy) is the standing one.

**Device = bench.** `TDPSOLA2R33CandidateTests.listeningCellHashes` pins, on the iPad, that the renderer the app builds for each listening cell (`LiveSonificationAudio.makeRenderer`, 48 kHz file-rate path) renders the offline bench's C3d-C5-M17 bit for bit, and that `.r32` still renders r31/r32 bit for bit (`TDPSOLA2EnvgapFlagTests.r32HashesPinned`, 612128f2 sources). So the 491 / 0 numbers describe the sound the iPad makes.

**Export.** Only the protocol revision moves (33). `soundEngine` stays "TDPSOLA2" on phoneme rows (the renderer class is unchanged); a row tells r32 from r33 by `protocolRevision`. No new column.

**Bench plumbing.** The bench's reference row "r31" is now built from `.r32` explicitly (not `makeRenderer`, which is r33), a new row "r33" is production, and `PRIMAE_BAKEOFF_ASSERT_ZERO_FAILS=1` asserts the r33 row. The ENVGAP harness (`scripts/envgap_harness/`) builds every candidate on `.r32`, so its candidates mean what they meant on the bench.

**Item 17 is ramped, not switched (lane R33B).** The bench switched item 17 on hard at `upshiftMinCents` 450. Item 8's residual level table (`LevelTable`, 100 c grid) is measured with the renderer's own options and interpolated linearly between grid points, so between +400 c (item 17 off) and +500 c (on) it interpolated across a switch at +450 c: the held level dipped below +450 c and stepped up at it. Measured (offline driver, the r33 draft `db3b9e69`, level = `ProductionRendererTests.levelIsFlat`'s measure every 10 c from +300 to +600 c, rates 0.5/1/2): the worst adjacent step was +0.73 dB (I, rate 0.5, 440 -> 450 c); A +0.55, L +0.60, M +0.65 dB, all at 440 -> 450 c; A at rate 2 reached +0.54 dB at +450 c, outside `levelIsFlat`'s 0.5 dB. A pen sweep through that height would hear a level step, and the bench's 300/600 c grid could not see it. Production now ramps item 17's coherence linearly in cents (`upshiftRampCents`): off at and below +400 c, r = 1 + (0.25 - 1) (c - 400) / 100 inside, 0.25 from +500 c. r = 1 is the amplitude sum, i.e. item 17 off: measured bit-identical (maximum difference 0 on A, I, L, M at 150/450/600 c), so the ramp is continuous at its start. After: worst adjacent step 0.024 dB (A, rate 2, 400 -> 410 c); I 0.015, L 0.018, M 0.013, F 0.015 dB; every point within 0.5 dB. Pinned by `TDPSOLA2LevelContinuityTests` (adjacent steps within 0.1 dB, points within 0.5 dB); RED on the hard switch, GREEN on the ramp. The ramp sits inside (300, 600) c, so every bench grid point (0, +-300, +-600 c) renders bit for bit as the bench's set: the offline hash harness (`scripts/envgap_harness/HashMode.swift`) gives identical hashes for every option set against the `db3b9e69` renderer except production's +450 c drive, and the listening-cell hashes are unchanged. `upshiftRampCents` 0 (every other option set) is the hard switch and leaves items 1-17 bit for bit.

**Device verification (lane R33B, iPad13,8, head of the r33 branch):** measured 2026-11-28 on the branch head (Debug-Study unless named). `TDPSOLA2LevelContinuityTests` on the iPad: worst adjacent step A -0.024 dB, L +0.018, I +0.015, M +0.013, F -0.015 dB (the offline numbers to the printed digit); with the ramp width set to 0 it is RED (2 tests in 1 suite, 36 issues; worst I +0.758 dB at 390 -> 400 c), restored GREEN. Touched suites (TDPSOLA2LevelContinuity, R33Candidate, ProductionRenderer, Envgap and EnvgapA flags, StudyProtocol, HarmonicNoise, PitchGate): 39 tests in 8 suites passed; `TDPSOLA2RealtimeTests` 3 of 3 passed, production against `.r32` per 256 frames: voiced median 91.5-108.1 against 91.3-105.8 us, p99 at most 119.4 against 118.5 us, F median 466 against 462 us (within about 2 %). Trajectory goldens re-frozen for A, I, L, M (this drive holds the phonemes at 0 c, so the ramp does not act; items 11 and 15 move the blocks, worst 1.3 %, I; F and the carrier unmoved): `SonificationRegressionTests`, `TDPSOLA2IdentityTests`, `PhonemeOnsetTests` 25 tests in 3 suites passed. `LoopSeamRegressionTests.attackStillPlaysOnce`: under item 11 I's first PSOLA'd grain reaches the last 62 samples of the flat grain (at most 4.4e-6, about -107 dBFS), so the attack is bit for bit up to 96 samples before the flat grain's end and within 1e-5 in that tail; with the tail set to 0 it records the I failure. Seam and output-rate suites: 18 tests in 5 suites passed. `Primae-DeviceTests`: `PitchMetricSelfTests`, `BakeoffMetricSelfTests`, R20 capture (control and all, phoneme and spatial), R20 onset (off), R20 offline listening: 46 tests, 0 failures; R20 onset to -20 dB at the mixer: phoneme median 22.5 ms (4 valid runs of 8), spatial 10.0 ms (8 of 8). UI: `LetterSwitchCaptureUITests` 3 of 3, `RealTracingUITests` in all three arms, `FinalTestSessionUITests` 3 of 3; `scripts/r072_switch.py --expect-fade-ms 400` PASS in every arm (phoneme kernel fades 399/399/394/399 ms, largest disc_db 15.8 dB; spatial 394/394/399/399 ms, 18.3 dB; silent peak -240 dBFS). Release-Study build: 0 warnings, `_primae_build_identity_study`, installed clean-slate on the iPad.

**Item 15 acts on repeated periods only (lane INTEG-R33).** As the bench built it, item 15 also respaced a SKIPPED period (rate > 1) by its noise donor's period. The full suite on the integration build caught it: `TDQPulseTests.noTick`, A at rate 2.0, 5 isolated hf ticks (limit 1; r32 1). The ticks came from item 15 alone (offline, r32 + item 15 = 5, r32 + item 11 = 1) and were the same on the iPad and in the macOS driver. Item 15 is for the time-stretch (rate < 1), where every period plays twice, so it now applies only where the grain's mark is not ahead of the previous grain's (a repeat). With that change, A at rate 2.0 has 0 ticks, and every voiced letter at rates 0.5 / 0.7 / 1.2 / 1.4 / 1.6 / 1.7 / 1.8 / 2.0 has at most 1 (r32: A 2 at 1.7). The offline pitch bench is still 491 / 0 at 48 and 44.1 kHz with every row 8/8 seeds. The rate 0.5 and rate 1 listening cells are unchanged bit for bit. The two rate-2 listening cells (I and M at +600 c) were re-pinned in `TDPSOLA2R33CandidateTests`.

## Media-services reset rebuilds the audio graph (decided 2026-11-29, supervisor ruling, lane MEDIARESET; R-038 media half)

Ruling (supervisor, under David's "nothing is off limits, core changes tested extra thoroughly"): handle
`AVAudioSession.mediaServicesWereResetNotification` so the study audio works again without a relaunch. This
restructures `AudioEngine.swift` under the careful-change procedure.

**1. The graph is rebuilt, not repaired.** After a reset every AVAudio object the process held is dead.
`AudioEngine.rebuildAfterMediaReset()` builds a fresh `AVAudioEngine`, player and time-pitch unit (`engine`,
`player`, `timePitch` are `var`s now), carries rate, pitch, pan and loudness gain over, re-arms the launch-armed
probe tap before any start, and re-runs the launch start-up through `startGate`: its prepare re-applies the
session category and the IO buffer the reset discarded, then activates, then starts. In the background nothing
starts; the next play starts the engine.

**2. Nothing captures an engine.** `EngineStartGate.production(engine:)` takes a provider and reads it at every
call (it captured the launch engine before). Mutation-checked: a gate holding the first engine never started the
rebuilt one, and the next host play crashed the test process.

**3. One observer, one order.** The live voice observes the notification (the study always hosts `AudioEngine`
under it) and does, in order: host rebuild, a fresh `SourceNodeOutput` for the SAME kernel attached to the new
graph (slots, the loaded sound and the controls survive), rate read-back (r31). AudioEngine has no observer of
its own for it; the `nonisolated deinit` observer store is unchanged.

**4. A sounding voice resumes with a 20 ms fade-in; an idle one opens nothing.** Not `fadeInFrames: 0`: the
rebuilt engine can render before the resume continuation runs; that render applies the reset's close as the
kernel's duck, and a zero-fade same-slot re-open inside the duck takes POP2's resume-same-sound path, which
restores the envelope but not the falling duck shape, so the voice dies with the gate open. Measured on the iPad
(the 7-suite run, twice): one -6.0 dB bin, then exact zeros while `isPlaying` read true. The fake-output test
renders between the close and the re-open and pins it (mutation to zero fade: RED).

**5. Dead taps are forgotten, never removed.** Measured on the iPad with a REAL reset (Settings > Developer >
Reset Media Services > Reset Audio Services, driven by `MediaServicesResetUITests`): `removeTapOnBus:` on the
dead mixer raised an NSException and aborted the app (DEBUG capture's tap). `PopCapture.moveTap` and
`AudioSignalProbe.forgetTap` drop the old node without touching it.

Evidence (physical iPad 00008103-000E60311AE8801E, Debug-Study): see TRIAGE R-038 and the lane commit's
Evidence section. Protocol: a session no longer goes silent until relaunch after a media-services reset; the
change is recorded as protocol revision 34 (integration INTEG-R34, with R-041 and the configuration-change half).

## R-041 — the letter recognizer runs on the CPU, and every row names its model (lane MLCU, 2026-11-29; export change)

**Question.** The recognizer loaded `GermanLetterRecognizer` with `.cpuAndNeuralEngine`, and no row said which model or
which compute units produced its recognition columns. Is a recognition value reproducible, and attributable?

**Measurement (M8), on the study iPad.** `RecognizerComputeUnitsDeviceTests` (scheme `Primae-DeviceTests`; it fails on a
simulator) runs the production Vision request on 1662 drawings: every bundled Regular letter on the study canvas in seven
forms (reference, two wobbles, shear, narrow, two seeded jitters) plus 10 seeded scribbles, once per `MLComputeUnits` and
twice per unit for repeatability.

| units | load | median / p95 per request | run-to-run | vs `cpuOnly`: top label / export fields differ |
|---|---|---|---|---|
| `cpuOnly` | 1.5 ms | 0.939 / 1.011 ms | 0 of 1662 | — |
| `cpuAndGPU` | 68.9 ms | 0.931 / 0.979 ms | 0 of 1662 | 0 / 0 (max score diff 0) |
| `cpuAndNeuralEngine` | 158.0 ms | 0.989 / 1.260 ms | 0 of 1662 | 0 / 1474 (max score diff 0.125) |
| `all` | 64.7 ms | 0.966 / 1.050 ms | 0 of 1662 | 0 / 1474 (max score diff 0.125) |

The Neural Engine computes in fp16, so the calibrated confidence and the raw top score the export writes moved on 89 % of
inputs (e.g. `A/wob3` 0.9965/9.1719 on the CPU, 0.9964/9.1328 on the Neural Engine); the predicted letter never did.
Every unit repeats itself exactly, so the problem is not noise on one device but a value that depends on which
silicon ran it. (The first request of the first unit tested, `cpuOnly`, took 76 ms: that is the process's first Vision
request, which the app's recognizer warm-up absorbs, not a property of the CPU path.)

**Decision.** `CoreMLLetterRecognizer.computeUnits = .cpuOnly`. The rule was: accuracy-identical to the CPU and
repeatable, and on a tie the fastest. `cpuOnly` and `cpuAndGPU` tie on outputs and per-request time (0.939 vs 0.931 ms
median, inside one run's noise); `cpuOnly` loads in 1.5 ms against 68.9 ms, is the reference itself rather than equal
to it on this device, and needs no GPU path to stay equal. On the CPU, a recognition value can be recomputed off the
device from the raw trace.

**Data (protocol revision 34, integration INTEG-R34).** Every phase row written while the recognizer was available now carries `recognizerModel` (`sha256:` + 16 hex
over the compiled model's program, weights and ordered class labels; the shipped model reads `sha256:2e745cb70b8752f7`
→ **2026-11-30:** `sha256:7426727563d4448e`, the program now without its compiler `buildInfo` line, see below)
and `recognizerComputeUnits` (`cpuOnly`), the export's last two columns (81). Rows written before carry neither, and
their recognition values came from the Neural Engine path. The child sees and hears nothing different: the predicted
letter did not change on any of the 1662 inputs, and in study mode the recognition is not shown to the child.

**Umlauts.** The model's embedded description claimed "53 classes incl. Ä/Ö/Ü/ß". Its class labels, read from the
model, are A–Z, a–z and ß: 53 classes, no umlaut class, as the code comment and `LetterMatch` (which folds Ä/Ö/Ü onto
the base letter) assume. The description was corrected in `model.mlmodel` (metadata only; the program, weights and
labels are byte-identical and the digest, which excludes the metadata, is unchanged), and
`RecognizerIdentityStampTests.bundledClassLabels` pins the labels, the description and the digest.

→ **2026-11-30 (lane MLDIGEST):** the digest named the compiler, not only the model. Mirror CI on main `01c2901a`
(Xcode 27.1, 27A9275) read `sha256:5ac53d049c2fae37` for the same bundled model that the study build (Xcode 27.2,
27B52) reads as `sha256:2e745cb70b8752f7`. The compiled `model.mil` opens with a `[buildInfo = …]` line carrying
`coremlc-version` and `coremlc-component-MIL`; the weights are byte-identical. Platform is ruled out: a Debug-Study
iphonesimulator build and the Release-Study iphoneos build under 27.2 have byte-identical `model.mil` and
`weights/weight.bin`, both `sha256:2e745cb70b8752f7`. The digest now leaves out that one column-0 line
(`CoreMLLetterRecognizer.milWithoutBuildInfo`) and hashes every other byte as before; the compiler is recorded by the
build stamp (`DTXcodeBuild`). The shipped model now reads `sha256:7426727563d4448e` (measured on the iPad;
`RecognizerIdentityStampTests.digestIgnoresCompilerBuildInfo` pins the rule). Only Xcode 27.2 is installed on this
Mac, so CI's file could not be compiled here; it was reconstructed instead. A sweep over 162,382 single-field
buildInfo variants of the 27.2 `model.mil` found exactly one that reproduces CI's 64-bit digest prefix
`5ac53d049c2fae37`: `"coremlc-component-MIL", "3600.16.1"` in place of `"3605.1.1"`, every other byte unchanged.
So coremlc 27.1 wrote the rest of the program and the weights byte-identically, and that file without the line digests to
`sha256:7426727563d4448e` too (inferred from the prefix match, which a chance collision cannot plausibly explain;
the post-landing CI run is the direct check). An export change: the `recognizerModel` value changes for the same model; no child session has run under r34. Recorded as protocol revision 35 (integration INTEG-R35, with R-082, which changes nothing a child sees or hears or the export writes).

## A same-slot re-open turns a falling shape round (decided 2026-11-29, lane KERNELFIX; follow-up to MEDIARESET item 4)

**Defect.** A zero-fade open of the SAME slot while that slot's voice still sounds takes POP2's resume-same-sound
path (`LiveSonificationKernel.begin()`): the voice is continued, not crossed over to a second copy. The resume
restored the linear envelope but left a FALLING shape falling, so a re-open during the 20 ms duck
(`close(fadeOutFrames: 0)`) or during the ENV3 letter-end fade (`closeRaisedCosine`, 50 ms) let the shape reach 0 and
retire the voice with the gate open: silent while `isPlaying` read true. MEDIARESET worked around it for the reset
path (item 4 above); the kernel itself was still defective.

**Reachable by a child.** In free writing, in both sound arms: the letter's last stroke reaches its end
(`TouchDispatcher`: `letterEndLatched`, `requestLetterEndIdle` → `stop(fadeOutSeconds: 0.05)`), or the lift ends the
letter (`finishTouch` → `requestLetterEndIdle`); the child touches down again inside the 50 ms fade (`beginTouch`
reloads the same file because the machine is idle) and the first move plays (`play()` → `open(slot, 0)`). That
stroke was silent for its whole length. Measured on the iPad with the production voice on the real graph
(`AudioEngineRenderPinTests.testLetterEndThenReTouch_soundsOnTheRealGraph`, re-touch 13 ms into the fade): before,
loudest 20 ms bin -200 dB, 0.06 s audible of 3.0 s, `isPlaying=true`; after, 0.0 dB re before, 1.0 s of 1.0 s.

**Fix.** In the resume branch, a voice whose shape is falling (`shapeDir == -1`) turns round: it rises on a raised
cosine over the crossover length (20 ms) from the level it had reached (`shapePos = acos(1 - 2s) / pi * len`), so
there is no step. A voice under the linear stop fade has no falling shape (`shapeDir == 0`) and is resumed exactly
as before; the cross-over and from-silence paths are untouched. Pinned: an ordinary re-stroke (re-open inside the
0.4 s stop fade, from silence, a letter switch) renders the same 10 ms-window levels as before the fix, recorded
on the iPad at dd4474f8 and matched within 1e-4 relative after it (`SameSlotReopenTests.anOrdinaryReStrokeIsUnchanged`).

MEDIARESET's 20 ms fade-in re-open stays as it is (it is not needed for correctness now, and changing it would move
a measured level). Protocol: a re-touch inside the letter-end fade now sounds; recorded as item 3 of protocol revision 34
(integration INTEG-R34).

## The r16 player path is deleted from AudioEngine (decided 2026-11-30, lane AUDIOPATH; R-037, R-087, R-089, R-095; no protocol change)

Since r17 the arm sound is `LiveSonificationAudio`; `AudioEngine` is only its host (session, engine and main mixer, start gate, interruption/lifecycle engine pause, media-reset rebuild, measurement tap). The r16 player path it still carried (`AVAudioPlayerNode` -> `AVAudioUnitTimePitch` -> mixer; `loadAudioFile`, `play`, `play(fadeInSeconds:)`, `stop`, `restart`, `setAdaptivePlayback`, `setSpatialPitch`/`pitchCents`; the `Task.sleep` fade ramps, the main-queue loop re-schedule, the detached activation per play, `player.volume = loudnessGain`) had no caller in a study session: the only construction site is `SoundEnvelope.makeHostEngine`, wrapped at once by `LiveSonificationAudio.production`, whose host calls were lifecycle, start-up, media reset and probe only. It is deleted, not compiled out (`STUDY_BUILD` is unconditional, so compiled-out code would be dead code; nothing outside the paused casual path ever needed it).

- The voice now holds its host as a `LiveSonificationHost` (new, `Core/Sonification/LiveSonificationHost.swift`), the host role only, and `AudioEngine` conforms to that instead of `AudioControlling`. A voice that drives a host player no longer compiles; `LiveSonificationAudioTests.hostPlayerPathIsNeverDriven` now pins at run time that `AudioEngine` is not an `AudioControlling`, and `AudioEngineTests.testHostGraph_hasNoPlayerOrTimePitch_atLaunchAndAfterReset` that the host graph has no player or time-pitch node.
- `AudioControlling.rebuildAfterMediaReset` (requirement + default) existed only so the voice could reach the host through that existential; it moved to `LiveSonificationHost`.
- Every host branch a study session reached is kept with the outcome it had: with no file ever loaded, `isPlaying`, `shouldResumePlayback`, `currentFile` and `isFadingOut` were constant, and each kept branch is the one those constants selected (interruption began: engine pause 0.2 s later; ended with shouldResume: start the paused engine through the gate; route loss: cancel a pending pause; background: pause; foreground: cancel it; media reset: rebuild and, in the foreground, start). The host's accessibility readout (`debugAudioStateSummary`, probe-only) drops its constant `playing=false file=false` fields.
- The mixer's only input is now the voice's source node; the idle player and time-pitch unit summed zeros into it, so the rendered output is unchanged. Checked on the iPad by the render pins on the real graph (see the lane's evidence).
- `AudioEngine.swift` 857 -> 387 lines. Tests that could only observe the removed path went with it (listed in the AUDIOPATH commit).

## R-100 — touch velocity smoothed in time, not per sample (lane VELSMOOTH, 2026-11-30; child-facing at non-reference sample rates)

**Defect.** `TouchDispatcher` smoothed the touch velocity with a fixed per-SAMPLE factor,
`s += 0.22 * (v - s)`. Every coalesced sample is delivered (#21) and no predicted touches are used, so the
filter's time constant was the sample interval / -ln(0.78): 33.5 ms for a finger at 120 Hz, 16.8 ms for the
Pencil at 240 Hz, 67.1 ms at 60 Hz. The same hand movement gave a different smoothed velocity per input device.

**Consumers.** The smoothed velocity sets the playback rate of both sound arms through
`ArmCoupling.speed(forVelocity:)` (`mapVelocityToSpeed`, 0.8x-1.25x; "Tempo folgt dem Stift" is on by
default), freezes the lift tail's rate (`preFlickVelocity`), and is the second half of the activation test
(`soundGateVelocityFloor`, default 0 pt/s, so vacuous by default). It is not exported: no export column reads
it. The silent arm and the cold probes return before it is used. So the defect reaches what a sound-arm child
hears, and nothing the export writes.

**Measured — what, and where.** The numbers come from `VelocitySmoothingTests`, run on the physical iPad
(iPad Pro 12.9-inch 5th gen, iOS 27.3, Debug-Study, 2026-11-30). They replay SYNTHETIC trajectories sampled at
exactly 60, 120 and 240 Hz, through the filter and through the real `TouchDispatcher` touch path
(`beginTouch`/`updateTouch`); the iPad's own digitizer was not sampled, so the real finger and Pencil sample
rates are the usual 120 Hz / 240 Hz figures, not measured here. The device run printed the same numbers as the
off-device arithmetic. Largest playback-rate difference against 120 Hz on the 1/60 s grid, legacy filter:
minimum-jerk stroke (300 pt in 1.5 s) 5.65 % at 60 Hz and 2.72 % at 240 Hz; a stop-start stroke (150 +- 140 pt/s
at 3 Hz) 12.12 % and 7.85 %. Through the dispatcher, the legacy smoothed velocity differed from 120 Hz by
-12.1 % (60 Hz) / +6.2 % (240 Hz) at 0.4 s and +13.3 % / -7.1 % at 1.2 s (read from the mutation run, which
restores the legacy factor). Rate differences of 3-12 % are at or above the usual tempo JND (about 5 %), so the
effect is not negligible for a Pencil, nor on a 60 Hz digitizer.

**Fix.** The per-sample factor is `1 - exp(-dt / tau)` with tau = -(1/120 s) / ln(1 - 0.22) = 33.54 ms
(`VelocitySmoothing`), so at 120 Hz the factor is 0.22 to 1e-12 and a finger on the study iPad is smoothed as
before. Residual rate dependence, same device run: at most 0.24 % of playback rate (stop-start at 60 Hz; 0.020-0.096 %
elsewhere), and through the dispatcher at most 0.22 % of smoothed velocity. Edge cases: no elapsed time (or non-finite
dt) gives the sample no weight; a long gap forgets the stale value; the first sample still seeds the filter; a
non-finite sample is ignored. The dispatcher still clamps dt to 1 ms when computing the raw velocity.

**Not changed, a finding.** Position noise makes the raw per-sample velocity noisier at a higher sample rate
(the noise in d/dt scales with 1/dt), and the time-constant filter does not remove that: with 0.25 pt of
simulated position jitter the 240 Hz smoothed velocity's mean rises by about 4 % against 120 Hz (under 1 % at
0.1 pt). The real digitizer noise has not been measured, so it is reported, not fixed.

**Protocol.** Child-facing for a Pencil (240 Hz) or any non-120 Hz input in the sound arms: the playback rate now
follows the movement the same way at every sample rate. Unchanged for a finger at 120 Hz. Protocol revision 36
(integration INTEG-R36).

## R-120 — the casual (non-study) code is deleted; restore it from git (lane DEADCODE, 2026-11-30; no protocol change)

**Decision.** Every `#if !STUDY_BUILD` block, every `#if DEBUG && !STUDY_BUILD`
block and every `#else` arm of an `#if STUDY_BUILD` was deleted from
`PrimaeNative/`, `PrimaeNativeTests/` and `Primae/`; the study half stays,
unwrapped. Authority: David, 2026-11-30, "delete the receipts and do the open
triage items in parallel" (relayed in the lane's brief), which supersedes the
earlier hold ("keep until after submission", TRIAGE R-120). `STUDY_BUILD` is
still defined in `Package.swift`, and `Core/StudyBuild.swift` keeps its four
conditionals untouched: they are the flag's own probe (`isActive`, `marker`,
`resolveStudyMode`) and the link-enforced identity guard
(`_primae_build_identity_study` / `_normal`), which must still fail to link if
the flag ever stops arriving.

**Why it changes nothing compiled.** `STUDY_BUILD` has been unconditional since
2026-09-14 (Package.swift), so the removed branches were never compiled into
any build this repo can produce. The resolution was mechanical (each conditional
evaluated with `STUDY_BUILD` true; `#if DEBUG` untouched). The only follow-on
source edits: six now-unused `case … (let x)` bindings in
`SchuleWorldView.queuedModalOverlay` (the removed branches were their only
readers) collapse to one binding-free case, and the vacuous test
`StudyCleanConfigTests.noCelebrationViewInAStudyBuild` (its body became
`#expect(Bool(true))`) is removed.

**What went.** 18 files that were wholly dead are deleted:
`Core/LocalNotificationScheduler.swift`;
`Features/Dashboard/{ParentDashboardView,PhaseRatesView,PracticeTrendChart}.swift`;
`Features/Onboarding/OnboardingView.swift`;
`Features/Tracing/{CompletionCelebrationOverlay,FreeformWritingView,LetterWheelPicker,PaperTransferView,RecognitionFeedbackView,RetrievalPromptView,RewardCelebrationOverlay,StrokeCalibrationOverlay}.swift`;
`Features/Worlds/{FortschritteWorldView,WerkstattWorldView}.swift`; and the tests
`PrimaeNativeTests/{LifecycleReminderTests,LocalNotificationSchedulerTests,StrokeCalibrationOverlayHelpersTests}.swift`
(none of which compiled in any build). `#if …STUDY_BUILD` conditionals:
PrimaeNative 75 → 4, PrimaeNativeTests 13 → 0, Primae/ 1 → 0.

**CI.** `ios-build.yml`'s SURFACES list proved the casual declarations absent
from the study bundle, anchored by "still declared in PrimaeNative/". With the
declarations gone that anchor fails and the bundle scan would be vacuous, so
the list is now `REMOVED_SURFACES` and the check is inverted: none of the 19
names may be DECLARED again under `PrimaeNative/` or `Primae/`. The
`DEBUG_ONLY` presence/absence check and the identity check are unchanged.

**Restoring the casual path.** The last commit that contains it is
**`28748c51`** (r35, PR #169). Restore a file with
`git show 28748c51:<path> > <path>` (or `git checkout 28748c51 -- <paths>`), or
revert this lane's commit. Restoration must also drop the names it brings back
from `REMOVED_SURFACES` and give the casual configuration a way to build
without `STUDY_BUILD` (see CLAUDE.md, "STUDY_BUILD made unconditional").

**Follow-up, COVGAP14 (2026-12-14; no protocol change).** The spaced-retrieval
prompt chain that R-120 left behind its view is DELETED as unreachable: the
parent toggle `enableRetrievalPrompts` (view model, `TracingDependencies`),
`RetrievalScheduler` and its per-participant counter key (and the counter's
removal in `startNewParticipant`/`withdrawCurrentParticipant`/
`restoreParticipant`), `CanvasOverlay.retrievalPrompt`, the view model's
enqueue block, `retrievalDistractors` and `submitRetrievalAnswer`,
`HapticEvent.offPath` (fired only by that answer), `PromptKey.retrievalQuestion`
and `SpeechSynthesizer.retrievalQuestion`. The only enqueue site sat after the
study-mode early return of `loadRecommendedLetter`, and `studyMode` is `true` in
every build (`StudyBuild.resolveStudyMode`). KEPT, because the export writes it:
`LetterProgress.retrievalAttempts`, `ProgressStoring.recordRetrievalAttempt` and
the CSV column `retrievalAccuracy` (always empty in a study session, now with no
app caller of the writer). `PromptPlayer.playEffect` lost its `systemFallback`
parameter, which its only caller passed as `nil`. Last present at `85988e6e`.

**Follow-up, COVGAP15 (2026-12-14; export column removed, nothing a child sees or
hears changes).** Supervisor ruling: the retrieval DATA chain COVGAP14 kept is
DELETED too: `LetterProgress.retrievalAttempts`, `ProgressStoring
.recordRetrievalAttempt` (protocol requirement, default no-op and
`JSONProgressStore` implementation) and the per-letter CSV column
`retrievalAccuracy` with its computation. Nothing wrote the field in any build,
no child session has been run, and no script under `scripts/` or
`research_data/` reads the column. A progress file carrying the old key still
loads (the decoder ignores unknown keys; pinned by `ProgressStoreTests`). The
golden export (`GoldenExportExpected`) changed deliberately; the export has no
format-version line to bump. Deleted with it, as unreachable in a study session:
the `PromptKey` cases without a recorded take (`phaseDirect`, `praise0`-`praise4`,
`paperShow`/`paperWrite`/`paperAssess`), `ChildSpeechLibrary.praise(starsEarned:)`
and the three paper-transfer phrases; `phaseEntryPromptKey(.direct)` is now
`nil` (no session runs the direct phase, D5). And the paper-transfer overlay
chain: `CanvasOverlay.paperTransfer`, its `!studyMode`-gated enqueue, the
`enablePaperTransfer` toggle (view model, `TracingDependencies`; no UI ever set
it) and `submitPaperTransfer`. KEPT: `LetterProgress.paperTransferScore` and
`ProgressStoring.recordPaperTransferScore`, now with no app caller, because the
JSON export encodes `LetterProgress` (the key is written only when non-nil, so
never). Last present at `ab35d20c`.

**Follow-up, COVGAP16 (2026-12-14; protocol r39, record only, nothing a child sees
or hears changes).** Supervisor rulings: COVGAP15's export change is stamped as
protocol revision 39 (`StudyProtocol`), as r35 and r38 were for record-only export
changes; the r39 text covers COVGAP14-16. `LetterProgress.paperTransferScore` and
`ProgressStoring.recordPaperTransferScore` are DELETED (never written in a study
build; a progress file carrying the key still loads, pinned by `ProgressStoreTests`;
the golden export is unchanged because the key was never written). The dead
`!studyMode` branches of `PhaseTransitionCoordinator.celebrateFreeWrite` and
`requestFreeWriteRetry` are deleted (the KP-overlay and recognition-badge enqueues
and the spoken "Gut gemacht!"): the app constructs only `TracingDependencies.live`,
whose `studyMode` is `StudyBuild.resolveStudyMode()`, `true` under the unconditional
`STUDY_BUILD`, and no test reached those branches. With their last app caller gone,
`CanvasOverlay.kpOverlay` and `.recognitionBadge` are deleted with their
`SchuleWorldView` cases, and `ChildSpeechLibrary.recognition(_:expected:)` (no app
caller) with its test. `REMOVED_SURFACES` (`ios-build.yml`) gains the type and
member names COVGAP14-16 deleted. Last present at `8e14d425`.

**Follow-up, INTEG-COVGAP14-16 (2026-12-14; nothing a child sees or hears changes,
nothing the export writes changes).** Supervisor rulings: the rest of the dead
`!studyMode` code COVGAP16 found is DELETED, each confirmed by grep to have no app
caller and no test of live behaviour: the recognizer-forced retry in
`completePostFreeWriteRecognition` (a confident wrong reading; the recognizer's
reading no longer reaches that function, so its `result:` parameter went too); the
per-letter `.celebration` enqueue, success chime and "Super gemacht!" of
`recordSessionCompletion`; the streak/`.rewardCelebration` block of
`commitCompletion`, and with it `OverlayQueueManager.enqueueBeforeCelebration` and
`CanvasOverlay.isBlocking` (read only by it); `SchuleWorldView`'s guided and form
feedback cards (`guidedFeedbackCard`, `formFeedbackCard`, `feedbackCard`); and
`TracingViewModel.freeWritePath` and `LetterCell.freeWritePath` (no reader). The
study's retry cue (r25 attempt check) and end-of-set pause are unchanged.
`FreeWriteFeedback` keeps its tests but has no app caller. `REMOVED_SURFACES` gains
the six names. Last present at `bb6f74fc`.

## Re-rate after an interruption or inside a stop fade; atomic slot count (lane AUDIOFIX, 2026-12-06; audit P-06..P-09; recovery-path fix, no change in normal operation)

Source: the Gemini audit of 2026-12-06 (`PRIMAE-AUDIT.md`), each row confirmed against the code at 73f1ac86 before it
was fixed.

- **P-06 (holds).** `LiveSonificationAudio.handleInterruption(.began)` ran `finishStop` (which clears `loadedKey`,
  `loadedName`, `loadedSlot`) and put back the key and the slot but not the name. `adoptOutputRate` reloads the loaded
  sound BY NAME, so a sample-rate change during an interruption, or at any later point of the same letter, reloaded
  nothing: every later `play()` hit `guard let key = loadedKey` and the sound arm stayed silent until the next letter
  loaded a file. Fix: the name is kept with the key and the slot. Pinned: `OutputRateVoiceTests.reRateDuringInterruption`
  and `reRateAfterInterruption`.
- **P-07 (holds).** A stop keeps `shouldResumePlayback` true until its fade ends (`finishStop`, 0.4 s; 50 ms for the
  ENV3 letter-end fade). `adoptOutputRate` read it inside the fade and reloaded with `autoplay: true`: a stopped sound
  restarted with no pen on the canvas. The interruption and the media reset already read the intent as
  `isPlaying && !isFadingOut` (r16 C2). Fix: a re-rate inside a fade completes the stop first (`finishStop`, the state
  the fade's end would have left: no intent, the sound discarded), then re-rates; nothing is reloaded. Pinned:
  `OutputRateVoiceTests.reRateDuringStopFade` (both fades).
- **P-08 (holds).** `ArmGatedAudio` did not implement `debugAudioStateSummary`, so the protocol extension's `""`
  answered for every view model and the engine state never rode with an `AUDIO-SIGNAL` line (probe-armed launches
  only; nothing child-facing). Fix: forwarded to the live target like `latestAudioSignalSummary`. Pinned:
  `LiveSonificationAudioTests.gateForwardsStateSummary`.
- **P-09 (holds in the language model; no observed failure).** `LiveSonificationKernel.registered` was a plain `var`
  written by `register` on the main thread and read by `begin()` on the render thread. For a slot that `open` names,
  the release/acquire pair on `wantOpen`/`playToken` already ordered the earlier `register`, so no wrong slot could be
  started; but a `register` concurrent with a render (the launch prewarm adopting slots while a voice sounds) was a
  data race. Fix: `Atomic<UInt32>`, stored with release ordering after the slot's table entries, loaded with acquire
  ordering in `begin()`. Real-time safety: the same pattern compiled at `-O` for arm64 / iOS 27.2 lowers the render
  side to one `ldapr` (no call, no lock, no allocation) and the main side to `stlr`; the render path stays under
  `SonificationRealtimeTests.testKernelRenderAllocatesNothing` (malloc hook around `render`, which runs `begin()`).
- **P-13, audio half.** The audit's item 5 (a re-rate after an interruption or inside a stop fade) is the P-06/P-07
  pins above.

What a child hears: unchanged in normal operation (no interruption, no rate change inside a fade; the tests' ordinary
re-rate, `OutputRateVoiceTests.reRate`, is unchanged). In the defective cases the sound arm now sounds after an
interruption + rate change instead of staying silent, and a stopped sound stays stopped across a rate change instead
of restarting.

## Audit 2026-12-06 fixes, P-01..P-16 (lanes DATAFIX, AUDIOFIX, TESTISO, HYGIENE; integration INTEG-R37; protocol r37)

Source: the Gemini audit of 2026-12-06 (`PRIMAE-AUDIT.md`, rows P-01..P-16), an unverified second opinion; every
row was checked against the code at 73f1ac86 before it was fixed. David's instruction (2026-12-06): "Fix all findings
for both primae and thesis in parallel lanes". Protocol revision 37 carries the two child-facing/record texts
(AUDIOFIX recovery fix; DATAFIX record-only fix); everything else changes nothing a child sees or hears and nothing
the export writes.

| Row | Verdict | What was done |
|---|---|---|
| P-01 | holds, fixed (DATAFIX) | `runRecognizerForFreeWrite` no longer calls `recordRecognitionSample`; an accepted production's reading reaches progress once, through `recordCompletion(recognitionResult:)`; a rejected r25 attempt records none. Record change, r37. Pinned at store level (`FreeWriteAttemptCheckTests`) and at export level (`acceptedProductionExportsOneSample`: the letterProgress row reads recognitionSamples 1). |
| P-02 | holds, fixed (DATAFIX) | A present, non-array `phaseSessionRecords` throws, so `StoreFileQuarantine` moves the file aside and lists it (`PhaseRecordsBlockCorruptionTests`). No row content changes. |
| P-03 | holds, fixed (DATAFIX) | The four live stores report `wipeFailure`; a failed wipe stops "Nächstes Kind", the restore and the withdrawal before any identity or record changes (`WipeDurabilityTests`, `NewParticipantResetTests`, `ParticipantErasureTests`). Proctor-facing only. |
| P-04 | holds, fixed (DATAFIX) | A letter left before its free writing completes writes its finished phases first (completed:true, with delivery), each once per letter, then the current phase's completed:false row. Record change, r37. Pinned at store level and at export level (`abandonedLetterExportsFinishedObserve`). |
| P-05 | holds, fixed (INTEG-R37) | r36 stamped `2026-11-30 21:09`, PR 170 (af65961b, the r36 feature merge; #171 was a CI fix on top). `StudyProtocolTests.mergedRevisionsAreDated` no longer exempts the newest entry: every shipped revision needs a PR and a `yyyy-MM-dd HH:mm` merge time, except the CURRENT revision while it carries the marked placeholder `StudyProtocol.pendingMerge`, which the landing seat replaces. |
| P-06 | holds, fixed (AUDIOFIX) | See "Re-rate after an interruption or inside a stop fade" above. Child-audible only after an interruption + sample-rate change; r37. |
| P-07 | holds, fixed (AUDIOFIX) | Same entry. Child-audible only for a rate change inside a stop's fade-out; r37. |
| P-08 | holds, fixed (AUDIOFIX) | Same entry. Diagnostics only. |
| P-09 | holds in the language model, fixed (AUDIOFIX) | Same entry. `Atomic<UInt32>`, release/acquire. |
| P-10 | holds, fixed (HYGIENE) | `docs/APP_DOCUMENTATION.md` brought to the code (deleted files, no study haptics, 81 columns, `LiveSonificationHost`). `freeformCompletionCount` documented as legacy, always blank in study builds (INTEG-R37: its only writer, `enterFreeformMode`, was reachable only from `WerkstattWorldView`, compiled out of every study build; the column stays, no schema change). |
| P-11 | holds, fixed (HYGIENE diff, applied by INTEG-R37) | CLAUDE.md counts and removed UI references. |
| P-12 | holds, wider than reported (TESTISO) | Every PrimaeNativeTests suite carries `.isolatedDefaults` (a per-test `UserDefaults` domain through the test-host-only seam `HostedTestIsolation.scopedDefaults`); exempt by name: `HostedTestIsolationTests`. INTEG-R37 added the trait to DATAFIX's two new suites and a source-scan guard (`scripts/check_isolated_defaults.py`, pinned by `scripts/tests/test_isolated_defaults_guard.py`, CI "Script tests"). **The audit's cache-reset half does not hold:** `LevelTable` is Mutex-guarded and deterministic, and every loudness-cache caller is `@MainActor` and synchronous, so no interleaving is possible. |
| P-13 | holds, fixed (DATAFIX + AUDIOFIX) | Tests for P-01..P-04 and P-06..P-08, each mutation-checked. |
| P-14 | holds, fixed (HYGIENE) | Dead casual code deleted (StickerButton, LetterPickerBar, CalibrationSessionLogger, Freeform*, WritingMode, OnboardingCoordinator, probe UI, the unattached pan recognizer, audio-variant cycling, `recordFreeformCompletion`). |
| P-15 | holds, fixed (HYGIENE) | CI: test-count floor 1600 -> 2000; blocking pytest in the macOS job; `release_study_tests` pre-boots the simulator and uploads results; bake-gates `upload-artifact` v4 -> v6. Takes effect only on CI after landing. |
| P-16 | holds, fixed (HYGIENE) | `check_unwired_guards.sh` prunes `.claude/` and `.git`; self-test CASE 9. |

TRIAGE / ROADMAP: no row in `docs/audit/TRIAGE-2026-11-18.md` or `docs/ROADMAP.md` named any of P-01..P-16 (grep for the
symbols each row names), so none is closed by this entry; the audit's own rows are closed by the table above.

## r40 — letter hold, letter-knowledge task, letter-end fade (David's rulings 2026-12-14; lane R40; protocol r40, PR 192)

**1. Letter hold.** David: "make it selectable from 2-5 seconds in settings". When a training letter completes, the finished
letter stays on screen with the child's ink for `letterHoldSeconds` before the existing advance runs. The setting is in the
Vergleichsmodus panel ("Pause nach einem Buchstaben"): 2.0-5.0 s in 0.5 s steps, 2.0 s by default ("(Vorgabe)"), and it is
stamped as `letterHoldSeconds=<s>` in `comparisonConfiguration` when it is not at the default. The hold is silent in every
arm (no arm sound, prompt or TTS), ignores touches and holds the chevrons. It also follows the LAST training letter, before
the final test's pause; the set is marked complete when that letter finishes, so a relaunch during the hold does not
reopen training. Cold probes are unchanged. An interruption pauses the hold and keeps the remaining time; the advance runs
exactly once (`LetterHoldTests.interruptionKeepsTheRest`, `noDoubleHold`). Timing: `TracingViewModel.beginLetterHold(then:)`
through the injectable `letterHoldSleep` seam.

**2. Letter-knowledge task.** David: "the 5 study letters and I will judge if they said the right letter name. Also this
comes before anything else". Once per enrolled child, before the first letter, the five study letters (I L F A M) are
shown as large tiles drawn by `PrimaeLetterRenderer`. The order is shuffled per child and fixed by participant-UUID bytes
12 and 13 (a Lehmer index over the 120 orders; bytes 0, 9 and 15 carry the assignments, 6 and 8 are fixed by the UUID
version), and the export records it. The app plays no sound and shows no text for the child. The adult reads the script
„Welche Buchstaben kennst du schon? Tippe sie an und sag, wie sie heißen." A tap lifts the tile, with no verdict. Discreet
proctor marks (correct / incorrect / no name; re-marking allowed) judge each tapped tile, and a discreet end control
(long press) finishes the task once every tapped tile is marked; untapped tiles are `notTapped`. Training and probes do
not start until the task ends or the proctor skips it from the research dashboard (recorded as `skipped`). Export: a
per-child section, one row per letter (APP_DOCUMENTATION Appendix B, Section 6), in the combined `primae_progress_ALL_`
file for archived and current children. A child who tapped a tile, or whose task was ended or skipped, counts as having
done something (`participantDidAnything`, R-059 widened), so a task-only child is sealed and exported; a child who was
only shown the task is still not a participant. A child with phase rows or a sealed block (restored, or enrolled before
r40) is exempt and is not sent back to the task. The rail's "new child ready" toast is shown over the task screen too
(it was drawn only over the canvas, so a rail enrolment, which now lands on the task, confirmed nothing; found by
`MeasuredAudioUITests` on the iPad, pinned by `LetterKnowledgeUITests` in every arm).

**3. Letter-end fade.** David: "after I hit the endpoint of a letter the sound cuts off abruptly, give it a short
fadeout otherwise it sounds weird" (relayed by supervisor seat 110). Diagnosed by measurement first: a new device
instrument (`R20CaptureDeviceTests.testCap_6_letterEnd`, `R20LetterEndRig`) traces I's stroke through its end on the
iPad, in both sound arms, with the production voice on the real graph, and records the main mixer. It covers three
endings: the observe demonstration's end, guided completion, and the free-writing letter end. Before (5 ms RMS, re the
level just before):

| Where | Phoneme -3 -> -40 dB | Spatial -3 -> -40 dB | Path |
|---|---|---|---|
| Observe end | 190 ms | 190 ms | the 0.4 s linear stop fade |
| Guided end | 200 ms | 185 ms | the 0.4 s linear stop fade |
| Free-writing letter end | **35 ms** | **30 ms** | the ENV3 letter-end raised cosine, 50 ms (`requestLetterEndIdle`) |

So the cut David heard is the free-writing letter end. The ENV3 sweep (2026-11-05) chose 50 ms as the shortest fade
that kept its splatter within ~2 dB of each sound's own roughness, but in level it plunges from -13 to -41 dB in about
10 ms. `SoundEnvelope.letterEndFadeSeconds` is now **100 ms**, same raised cosine (zero slope at both ends). The sound
still stops "at once" at the endpoint, in a quarter of the stop fade, and long before the r40 hold ends (at least 2 s;
nothing stops the voice during the hold). After, same instrument: free-writing letter end -3 -> -40 dB in **65 ms**
(phoneme) and **60 ms** (spatial); largest sample step in the last 60 ms 0.039 -> 0.021 (phoneme) and 0.0073 -> 0.0052
(spatial). Observe and guided ends are unchanged (195 ms). Identical in both sound arms; the silent arm plays nothing.
`AudioEngine.swift` and the kernel are not touched, only the constant. Pins: `ProtocolMatrixTests.theLastStrokeEndsTheSoundAtOnce`
(== 0.100, mutation-checked RED at 0.050), `StrokeEnvelopeTests.theLetterEndFadeIsShortAndRaisedCosine`. Captures:
`/tmp/claude-501/r40cap/{before,after}/` (removed from the iPad by `R20CaptureCleanupDeviceTests`).

## NOEXCL — no letter-knowledge exclusion; task is the recorded baseline (David's ruling 2026-12-15)

**Ruling.** David was asked "keep excluding children above the threshold, or drop the exclusion and use the task as a
recorded baseline?" and answered: "Actually I was more thinking in the lines of drop the exclusion and use the task as a
recorded baseline. But this has to be discussed with my supervisors". Then: "Make it a decision but I will discuss it with
my supervisors who will most likely agree because we can't afford to discard subjects".

So no child is excluded for letter knowledge. Every enrolled child who starts is a participant. The r40 letter-knowledge
task (APP_DOCUMENTATION 3.0; export Appendix B, Section 6) is the recorded baseline. The provisional "two of five"
eligibility threshold, which existed only in the thesis (ch. 2, ch. 6, THESIS_FRAMING §7 item 11), is withdrawn. David
will discuss the ruling with his supervisors; he expects them to agree.

**Analysis (the seat's choice under David's delegation of the model, 2026-11-26, thesis ledger T4; not David's).**
- One pre-specified covariate of the letter in the primary model: the letter's result at the task, with three levels.
  Named correctly is `correct`. Not named correctly is `incorrect`, `noName` or `notTapped`. Not recorded is a task
  `skipped`, or a tapped tile the skip left unmarked (empty `judgement`). Not recorded is a missing-indicator level, so a
  child whose task was skipped stays in the model. EMA/CHMP/295050/2013 §6.5 says leaving such patients out "is not
  considered acceptable in general" and asks for the handling to be fixed at planning. The guideline names no method;
  the missing-indicator level is the seat's choice.
- Timing, disclosed in ch. 6. The task runs after allocation (the arm is derived at enrolment) but before any
  arm-specific sound, and it is identical in every arm, so the arm cannot yet have affected the child's answers. It is
  not a baseline covariate in the guideline's strict sense (§1: "measured or observed before randomisation"). The
  guideline keeps post-randomisation variables out because they are "potentially affected by the treatment"; that
  ground does not reach the answers. The researcher who judges the names knows the arm, which is a reported limitation.
- The existing sensitivity analysis stays: the primary analysis without the productions of letters named correctly at
  the task. New: a sixth sensitivity analysis, the primary model without the covariate, with any adjusted/unadjusted
  discrepancy discussed (guideline, Executive summary).
- The descriptive baseline by arm uses the number of letters named correctly at the task (in the export from r40).
  Age is still the researcher's note.
- The thesis progression criterion "share of screened children who are eligible" becomes "children whose
  letter-knowledge task is completed, not skipped" (≥ 90 / 75–89 / < 75 %). A skipped task leaves the covariate missing.

**No app change.** Nothing in the app implements an exclusion threshold. The r40 task holds training only until it is
ended or skipped, whatever the marks. The only code that counts `correct` judgements is the research dashboard's status
line (`ResearchDashboardView.letterKnowledgeStatus`). Grep at c48c6b11, for
`eligib|exclusion|floor.?screen|Schwelle|exclude(d)? (the )?child` over `PrimaeNative`, `Primae` and `PrimaeUITests`
(`*.swift`), found only `BackupExclusion` (iCloud backup), the audio-threshold settings labels
(`Rückwärts-Schwelle`, `Bewegungsschwelle`) and `ParentAreaView`'s backup exclusions. The same grep over `docs`,
`research_data` and `CLAUDE.md` found only `research_data/phase2b_gates/g4_design.md:743` ("junction-eligible endpoints",
the bake). No doc described the exclusion (STUDY_DEVICE_DRYRUN 1b and APP_DOCUMENTATION 3.0 already describe the task
without one). So there is no protocol revision and no device run.

**Thesis.** master-thesis branch `t3/noexcl-thesis`: ch. 2 (§2.4 ceiling and covariate paragraphs), ch. 6
(Participants, baseline, model, sensitivity analyses, progression table, allocation, final test), ch. 7 (limits),
THESIS_FRAMING, thesis ledger T4 (amendment), THESIS_STATUS.

## Related separate workstreams (not the Primae freeze)

**Listening study — a SEPARATE app David will build.** Not a Primae mode. Tests non-phoneme sounds; out of scope for the Primae freeze.
- **Apparatus:** smiley scale (liking measure); possibly voiceover questions triggering speech-to-text OR audio recording to capture the child's spoken answer (for association/connection judgments). NB: STT on young children's speech is unreliable (phonology, noise, single-word utterances) — audio-record-for-later-human-coding is likely the safer primary method, STT a nice-to-have.
- **Design:** varies sound-to-letter **association strength** along a continuum (clearly-related → loosely-related) to find how loose a connection children still accept as "belonging" to the letter; **liking** measured orthogonally (not assumed to track association); small letter set; across sound categories (phoneme / nature-environment-animal / machine-city-instrument).
- **Origin:** David's original vision was multiple letter-associable sound categories per letter; deferred from the app because clearly-associable non-phoneme sounds couldn't be reliably sourced. The phoneme remains Primae's (and the pilot's) primary sound; other categories are an **evidence-gated future offering** contingent on this study.
- **Relationship to the pilot:** the liking data feeds the arbitrary-arm (D2) engagement-match selection. Note the control wants high liking-match; association-strength is a separate axis (a strongly letter-associable non-phoneme control would shrink the phoneme contrast — relevant to a future richer study, not this pilot's control).
- **Measurement-design caveat:** graded association judgments by young children are a real validity challenge (acquiescence bias, etc.) — a Seither-Preisler item when that app is built.
- **Status:** own document when built; this is the brief cross-reference.

**Thesis-relevant papers (deliberate §2.1/§2.2 recon + citation-candidate survey, 2026-05-30):**
- **Bara-2018, Zemlock-2018:** CONFIRMED REDUNDANT for Chapter 2 (existing cites cover their points). They remain load-bearing in this ledger only — Bara-2018 → D5 evidence base; Zemlock-2018 → production-helps frame.
- **Coupling-sweep papers (Maslovat, Effenberg & Schmitz 2018, Ghai 2019, Frid):** LOW/VERY-LOW Ch-2-relevance, NOT Ch-2-bound.
- **Seyll & Content 2022:** the survey's ONE find — integrated into §2.2 ¶4 as a single-sentence qualification of the variability prediction (committed separately in the thesis repo, `35a0419`).
- **No remaining Chapter-2 citation work pending.**

---

## Out of scope for the freeze
- Consent/assent UX (governance).
- Listening study (separate app, above).
- Post-thesis features (F1–F10, gated on thesis ship per ROADMAP).
- U5 Pencil squeeze device validation (P3; squeeze wired and study no-op by design since 2026-11-24, see "U5" above), U10 VoiceOver walkthrough (P3) — pre-existing P3, not pilot-blocking.

---

## Sequencing

No human-gated blockers remain (no ethics/committee dependency). Everything is build-David-controls or design-David-decides. The HIGH freeze items (arms H1–H3, arbitrary-sound H4+D2, P6 H5, post-test H6+D3 — all in `docs/ROADMAP.md` → *Pilot study*) are pilot-blocking. The `direct` cut (D5) is a separate scoped change. (D5 executed 2026-09-18; the post-test was removed in r27 in favour of the final test.) The design decisions D2 (arbitrary sound) and D3 (post-test outcomes) gate their respective builds and should be settled well — D2/D6 are the prime Groß-Vogt sanity-checks (sound domain); D3 is the prime Seither-Preisler item. The pitch question (D7) is RESOLVED (pitch IN the pilot, under three conditions); D7-sub (what movement parameter drives pitch) is CLOSED — pen Y, per the row above.
