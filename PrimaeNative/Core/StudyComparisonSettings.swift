// StudyComparisonSettings.swift
// PrimaeNative
//
// Researcher switches for the questions a supervisor raised on 2026-09-17
// WITHOUT resolving. Each entry below is one of those open questions, and
// each is a two-valued switch rather than a decision, on David's
// instruction: "for everything that has a ? implement it so it can be
// turned on and off in settings to be able to compare both options".
//
// So this file exists to make the comparison possible, not to pick a side.
// Every default is the CURRENT behaviour, so an untouched device behaves
// exactly as it did before this file existed — that is the property that
// makes the switches safe to add to a study device.
//
// WHERE THESE LIVE. Device config, not participant identity: like
// `studyMode`/`schriftArt`/the weights, they are deliberately untouched by
// `startNewParticipant`/`restoreParticipant`, which reset only the
// participant-scoped keys (`ThesisCondition.swift:180`). A comparison run
// is a property of the session being set up, not of the child.
//
// WHAT THEY ARE NOT. None of these is a study arm. The arms are assigned
// from the identifier and overridden through `ParticipantStore`; these
// switches change what the SESSION does, and any row produced under a
// non-default switch is a comparison run rather than pilot data. The
// researcher UI says so at the point of use.
//
// Persistence is `UserDefaults.standard` keyed on the
// `de.flamingistan.primae.` prefix, matching every other device setting.

import Foundation

/// The researcher comparison switches, read once per session at
/// `TracingDependencies` construction like the other device config.
enum StudyComparisonSettings {

    private static let prefix = "de.flamingistan.primae.comparison."

    /// How many times the observe demonstration plays before the phase
    /// advances. The supervisor's "einmal vorzeigen (vielleicht etwas
    /// langsamer)" — 1 is the new behaviour, 2 is what it was. The pass
    /// runs at `AnimationSpeed.slow` either way.
    static let observePassesKey = prefix + "observePasses"
    /// The value an untouched device runs, named so the default the
    /// STAMP compares against cannot drift from the default the getter
    /// falls back to. Same reason `soundGateRadiusFactorDefault` is
    /// named further down.
    static let observePassesDefault: Int = 1
    static var observePasses: Int {
        get { configuration(in: .standard).observePasses }
        set { UserDefaults.standard.set(newValue, forKey: observePassesKey) }
    }

    /// Whether the study session speaks.
    ///
    /// HISTORY, because the default moved and the reason matters. The
    /// thesis removed spoken output in study mode outright ("no spoken
    /// prompts", 03-architecture.typ:73) and this defaulted OFF to match;
    /// the supervisor's "Voiceover??" questioned whether that is right for
    /// 5-6 year-olds, who cannot read the screen the prompts describe.
    ///
    /// DEFAULT IS NOW ON (2026-10-02, David's decision after a proctor run
    /// on the physical iPad: the phase prompts were unreachable in the
    /// pilot artefact, so "Schau genau hin" / "Jetzt du" / "Und jetzt ganz
    /// allein" never reached a child). The switch still exists so the
    /// silent condition can be restored for a comparison run.
    ///
    /// CONSEQUENCE, RECORDED RATHER THAN LEFT IMPLICIT: 03-architecture
    /// .typ:73 no longer describes the shipped artefact, and it must move
    /// with it. Nothing else about the arms changes — this is spoken
    /// feedback only, not the audio manipulation.
    ///
    /// 2026-10-04 (P3): at ON a study session now runs the INSTRUCTION
    /// voiceover in all three arms, the silent arm included
    /// (`StudyVoiceoverPromptPlayer`). And "Schau genau hin" did NOT in fact
    /// reach a child at ON either — its only call was gated on onboarding,
    /// which a study build compiles out — until the study-safe trigger in
    /// `load(letter:)`.
    static let spokenFeedbackKey = prefix + "spokenFeedbackInStudy"
    static let spokenFeedbackInStudyDefault: Bool = true
    static var spokenFeedbackInStudy: Bool {
        get { configuration(in: .standard).spokenFeedbackInStudy }
        set { UserDefaults.standard.set(newValue, forKey: spokenFeedbackKey) }
    }

    /// Whether every child practises all five study letters rather than a
    /// counterbalanced subset of three. The supervisor's "jedes Kind alle
    /// 5 Buchstaben? Aber jeder Buchstabe nur einmal?" — ON is all five,
    /// once each; OFF is the counterbalanced three that
    /// 06-evaluation.typ:15 specifies, with the two untrained letters
    /// reserved for the post-test contrast.
    ///
    /// ON removes the within-child trained/untrained contrast, because
    /// there are then no untrained letters. The researcher UI states this,
    /// and so does the DATA (2026-09-17, was not true before): every row
    /// written under this switch is stamped `trainedSubset == "AFILM"`
    /// (`TracingViewModel.effectiveTrainedSubset`), the all-five case of
    /// `TrainedLetterSubset`, whose `untrainedLetters` is empty. Before
    /// that fix the rows still carried the assigned 3-subset, so an
    /// export of an all-five run asserted the child was untrained on two
    /// letters it had practised — a fabricated contrast, and the post-test
    /// offered those same two letters as the "untrained" probe.
    ///
    /// r27: held OFF in a study build whatever is stored
    /// (`TracingViewModel` reads it as `!StudyBuild.isActive && …`), and
    /// the post-test it refers to left the study build with the probe
    /// buttons.
    static let allFiveLettersKey = prefix + "allFiveLetters"
    static let allFiveLettersDefault: Bool = false
    static var allFiveLetters: Bool {
        get { configuration(in: .standard).allFiveLetters }
        set { UserDefaults.standard.set(newValue, forKey: allFiveLettersKey) }
    }

    /// How many times each letter's full three-phase flow runs before the
    /// proctor advances. The supervisor's "Buchstabe dreimal?".
    /// Default 1, which is what the app does today.
    static let letterRepeatCountKey = prefix + "letterRepeatCount"
    static let letterRepeatCountDefault: Int = 1
    static var letterRepeatCount: Int {
        get { configuration(in: .standard).letterRepeatCount }
        set { UserDefaults.standard.set(max(1, newValue), forKey: letterRepeatCountKey) }
    }

    /// Seconds to pause between one letter's flow and the next letter's
    /// observe entry. The supervisor's "Abstand zwischen Darstellung?".
    /// Default 0 — no pause, as today.
    static let presentationSpacingKey = prefix + "presentationSpacingSeconds"
    static let presentationSpacingSecondsDefault: Double = 0
    static var presentationSpacingSeconds: Double {
        get { configuration(in: .standard).presentationSpacingSeconds }
        set { UserDefaults.standard.set(max(0, newValue), forKey: presentationSpacingKey) }
    }

    /// Whether the trace coupling drives stereo pan. The supervisor's
    /// "auch ohne Panning".
    ///
    /// ON is the current behaviour and the default. OFF holds the bias at
    /// zero for the whole session, which makes the sound arms usable over
    /// a LOUDSPEAKER — the axis the thesis says is meaningless without
    /// headphones ("the pan axis is meaningless over a loudspeaker, the
    /// spatial arm requires headphones", 04-implementation.typ:44), and
    /// which `06-evaluation.typ:56` lists as a per-device precondition
    /// ("headphones are connected, since the pan axis of both sound arms
    /// and the pitch axis of the spatial arm are otherwise degraded or
    /// void"). Turning it off therefore removes a precondition rather than
    /// satisfying one: it is a comparison configuration, and the arms stop
    /// being matched on the axis 04-implementation.typ:66 declares them
    /// matched on.
    ///
    /// The pitch axis is untouched — the spatial arm is still the spatial
    /// arm. Only pan goes.
    static let panningEnabledKey = prefix + "panningEnabled"
    static let panningEnabledDefault: Bool = true
    static var panningEnabled: Bool {
        get { configuration(in: .standard).panningEnabled }
        set { UserDefaults.standard.set(newValue, forKey: panningEnabledKey) }
    }

    /// r18: whether playback rate follows the pen's (and the observe dot's)
    /// speed. ON is the r17 behaviour and the default (M3 map, 0.8-1.25).
    /// OFF holds the rate at 1.0 in both sound arms, pen and dot alike.
    static let rateCouplingKey = prefix + "rateCoupling"
    static let rateCouplingDefault: Bool = true
    static var rateCoupling: Bool {
        get { configuration(in: .standard).rateCoupling }
        set { UserDefaults.standard.set(newValue, forKey: rateCouplingKey) }
    }

    /// R18 slice 4 (Klang-Dimensionen): distance from the reference stroke
    /// darkens and quietens the sound (both sound arms, pen and observe dot).
    /// OFF = protocol r17.
    static let distanceToneEnabledKey = prefix + "distanceToneEnabled"
    static let distanceToneEnabledDefault: Bool = false
    static var distanceToneEnabled: Bool {
        get { configuration(in: .standard).distanceToneEnabled }
        set { UserDefaults.standard.set(newValue, forKey: distanceToneEnabledKey) }
    }

    /// R18 slice 8 try-out strengths; defaults are the lane's r17-neutral-when-off values.
    static let distanceToneFarLevelDBKey = prefix + "distanceToneFarLevelDB"
    static let distanceToneFarLevelDBDefault: Double = Double(StrokeTone.farLevelDB)
    static var distanceToneFarLevelDB: Double {
        get { configuration(in: .standard).distanceToneFarLevelDB }
        set { UserDefaults.standard.set(newValue, forKey: distanceToneFarLevelDBKey) }
    }
    static let distanceToneFarCutoffHzKey = prefix + "distanceToneFarCutoffHz"
    static let distanceToneFarCutoffHzDefault: Double = Double(StrokeTone.farCutoffHz)
    static var distanceToneFarCutoffHz: Double {
        get { configuration(in: .standard).distanceToneFarCutoffHz }
        set { UserDefaults.standard.set(newValue, forKey: distanceToneFarCutoffHzKey) }
    }

    /// R18 slice 5: moving against the stroke's direction mutes the sound.
    /// OFF = protocol r17.
    static let directionMuteEnabledKey = prefix + "directionMuteEnabled"
    static let directionMuteEnabledDefault: Bool = false
    static var directionMuteEnabled: Bool {
        get { configuration(in: .standard).directionMuteEnabled }
        set { UserDefaults.standard.set(newValue, forKey: directionMuteEnabledKey) }
    }

    static let directionMuteBackwardCosineKey = prefix + "directionMuteBackwardCosine"
    static let directionMuteBackwardCosineDefault: Double = Double(StrokeTone.backwardCosine)
    static var directionMuteBackwardCosine: Double {
        get { configuration(in: .standard).directionMuteBackwardCosine }
        set { UserDefaults.standard.set(newValue, forKey: directionMuteBackwardCosineKey) }
    }

    /// Whether the tracing phases draw the stroke start dots at all. The
    /// supervisor's "Punkte rausschmeißen" (throw the dots out) against
    /// "Punkte nur sehen?" (only see them) — the pair is drawn-vs-not,
    /// which is what the two notes actually describe.
    ///
    /// ON is the current behaviour and the default. OFF suppresses the
    /// dots in Observe and Guided; the Direct phase's NUMBERED dots are a
    /// different element with its own behaviour and are not affected —
    /// that phase is "tap the dots in order" and would have nothing left
    /// to tap.
    ///
    /// Note this is a presentation switch, not an interaction one: the
    /// guided dots are inert either way. Touch in Observe is disabled by
    /// the phase controller regardless.
    static let guidedDotsVisibleKey = prefix + "guidedDotsVisible"
    static let guidedDotsVisibleDefault: Bool = true
    static var guidedDotsVisible: Bool {
        get { configuration(in: .standard).guidedDotsVisible }
        set { UserDefaults.standard.set(newValue, forKey: guidedDotsVisibleKey) }
    }

    /// Whether the spatial arm's pre-task demonstration runs the scripted
    /// axis sweep, or holds the carrier steady for the same two-second
    /// window. The supervisor's "Glissando weg" against the axis
    /// demonstration the thesis specifies.
    ///
    /// **RULED 2026-09-18: the sweep is OUT, and OFF is now the RULED
    /// behaviour rather than a divergence.** David: the glissando "was just
    /// distracting not helping", and the study contrasts **silence vs
    /// letter-unrelated sound vs phoneme**.
    ///
    /// UNDER THAT CONTRAST THE SWEEP WAS BREAKING THE SYMMETRY IT WAS
    /// WRITTEN TO SERVE. Its rationale was that a demonstration can INSTALL
    /// a crossmodal mapping rather than reveal one already there. But the
    /// phoneme arm's demonstration is a pure EXPOSURE — here is the sound —
    /// and the sweep made this arm's demonstration a MAPPING LESSON, a
    /// different KIND of event rather than the same event with different
    /// audio. A steady carrier for the same window is the matched
    /// demonstration: each arm presents its own sound, for the same length,
    /// teaching nothing beyond it.
    ///
    /// So `6fb7233`'s removal STANDS, and the machinery below survives only
    /// as a researcher affordance — a way to hear the old behaviour on the
    /// device — not as an open protocol question.
    ///
    /// **(History, 2026-09-18:** the thesis then still described the sweep
    /// and its currency check required the literal `"axis demonstration"`.
    /// Both have since moved: `docs/design-facts.json` in the thesis repo
    /// no longer requires that string, and `04-implementation.typ` describes
    /// the observe sound tracking the guide dot (protocol r5). The steady
    /// window this switch selects is itself only a fallback since r5 — see
    /// `PreTaskDemonstration`'s header.)
    ///
    /// OFF is the default anyway, because the default of every switch here
    /// is the behaviour the device had before the switch existed: that is
    /// what makes adding one safe to an enrolled study device, and it keeps
    /// an untouched device identical to the one the 2026-09-17 review saw.
    /// R18DIM slice 7 (Klang-Dimensionen): dysfluency of the pen (stop-start events, `DysfluencyMeter`) is rendered as amplitude
    /// roughness of the arm sound, in both sound arms and in the observe dot alike. OFF = protocol r17.
    static let dysfluencyRoughnessKey = prefix + "dysfluencyRoughness"
    static let dysfluencyRoughnessDefault: Bool = false
    static var dysfluencyRoughness: Bool {
        get { configuration(in: .standard).dysfluencyRoughness }
        set { UserDefaults.standard.set(newValue, forKey: dysfluencyRoughnessKey) }
    }

    static let dysfluencyRoughnessDepthKey = prefix + "dysfluencyRoughnessDepth"
    static let dysfluencyRoughnessDepthDefault: Double = 0.8
    static var dysfluencyRoughnessDepth: Double {
        get { configuration(in: .standard).dysfluencyRoughnessDepth }
        set { UserDefaults.standard.set(newValue, forKey: dysfluencyRoughnessDepthKey) }
    }
    static let dysfluencyRoughnessRateHzKey = prefix + "dysfluencyRoughnessRateHz"
    static let dysfluencyRoughnessRateHzDefault: Double = RoughnessTuning.frequencyHz
    static var dysfluencyRoughnessRateHz: Double {
        get { configuration(in: .standard).dysfluencyRoughnessRateHz }
        set { UserDefaults.standard.set(newValue, forKey: dysfluencyRoughnessRateHzKey) }
    }

    // MARK: - The final test (protocol r27)

    /// Seconds of the silent bubble pause between the last training letter
    /// and the final test: 30-60, step 5, default 45 (David's design,
    /// 2026-11-23). The clamp is the domain's, so a stored 5 or 500 cannot
    /// run a session of that length.
    static let pauseSecondsKey = prefix + "pauseSeconds"
    static let pauseSecondsDefault: Double = 45
    static let pauseSecondsRange: ClosedRange<Double> = 30...60
    static var pauseSeconds: Double {
        get { configuration(in: .standard).pauseSeconds }
        set { UserDefaults.standard.set(newValue, forKey: pauseSecondsKey) }
    }

    /// Seconds the plain glyph is shown before each final-test letter is
    /// hidden: 1.0-3.0, step 0.5, default 3.0.
    static let glimpseSecondsKey = prefix + "glimpseSeconds"
    static let glimpseSecondsDefault: Double = 3.0
    static let glimpseSecondsRange: ClosedRange<Double> = 1.0...3.0
    static var glimpseSeconds: Double {
        get { configuration(in: .standard).glimpseSeconds }
        set { UserDefaults.standard.set(newValue, forKey: glimpseSecondsKey) }
    }

    // MARK: - The hold after a completed letter (protocol r40)

    /// Seconds the finished training letter, with the child's ink, stays on
    /// screen after free writing completes, silent and touch-free, before the
    /// next letter loads (or, after the last letter, the pause begins): 2.0-5.0,
    /// step 0.5, default 2.0 (David 2026-12-14: "make it selectable from 2-5
    /// seconds in settings"). Every arm identically. Until r39 the next letter
    /// loaded the instant free writing completed. The clamp is the domain's.
    static let letterHoldSecondsKey = prefix + "letterHoldSeconds"
    static let letterHoldSecondsDefault: Double = 2.0
    static let letterHoldSecondsRange: ClosedRange<Double> = 2.0...5.0
    static var letterHoldSeconds: Double {
        get { configuration(in: .standard).letterHoldSeconds }
        set { UserDefaults.standard.set(newValue, forKey: letterHoldSecondsKey) }
    }

    static let spatialAxisDemonstrationKey = prefix + "spatialAxisDemonstration"
    static let spatialAxisDemonstrationDefault: Bool = false
    static var spatialAxisDemonstration: Bool {
        get { configuration(in: .standard).spatialAxisDemonstration }
        set { UserDefaults.standard.set(newValue, forKey: spatialAxisDemonstrationKey) }
    }

    /// How far from the next expected checkpoint the child's finger may be
    /// and still have the arm's sound allowed to play, as a MULTIPLE of the
    /// checkpoint radius — the supervisor's "Trigger boundaries".
    ///
    /// WHY THIS SWITCH EXISTS AND WHY IT IS THE ONE THAT MOVES. The
    /// supervisor's note is a noun phrase: it names the class of boundary
    /// that decides when the app responds to the child, and proposes no
    /// value. Five such boundaries exist and four of them are buried bare
    /// literals in four different files (the checkpoint hit radius,
    /// `StrokeTracker.swift:99`; this sound gate, `:100`; the 1.5 pt
    /// minimum move and the 0.22 EWMA, `TouchDispatcher.swift:31,36`; the
    /// 0.1/0.03/0.12 s playback debounces and the velocity floor,
    /// `TouchDispatcher.swift:33` + `PlaybackController.swift:75-77` — the
    /// floor was a bare 22 pt/s literal here and became
    /// `soundGateVelocityFloorDefault` when its default dropped to 0 pt/s
    /// on 2026-10-04, see that property below).
    /// None was named, none was visible, none was switchable.
    ///
    /// This one and the velocity floor below are the two that are ANDed to
    /// produce the single boundary a child actually experiences — WHEN THE
    /// LETTER'S SOUND STARTS — so they are the pair that makes "are these
    /// boundaries right?" answerable by moving them. They are two switches
    /// and not one because they are ANDed: a run that moved both at once
    /// could not attribute what changed.
    ///
    /// THE MEASUREMENT THAT SET THE DEFAULT'S RANGE, taken 2026-09-17
    /// against the five study letters (`TrainedLetterSubset.studyLetters`
    /// = A F I L M), read from `Resources/Letters/Regular/*/strokes.json`
    /// — the weight `LetterRepository` defaults to. In study mode
    /// difficulty is pinned at `.standard` (`TracingViewModel.swift:1123-1127`,
    /// and the errorless ramp above it is `if !studyMode`), so
    /// `radiusMultiplier` is 1.0, and every study letter's authored
    /// `checkpointRadius` is 0.1. The hit boundary is therefore 0.1 and
    /// this gate is 3 × 0.1 = 0.3 — while the LARGEST gap between two
    /// consecutive checkpoints in any study letter is 0.0278 (A; I 0.0266,
    /// L 0.0242, F 0.0242, M 0.0197). So along the stroke the default gate
    /// is satisfied with a 10.8× margin, and even at the TIGHTEST setting
    /// offered (1×, where the gate IS the hit boundary) it clears the
    /// largest on-stroke gap by 3.6×. No setting in this range can
    /// therefore close the gate on a child who is tracing the stroke —
    /// this factor is live only when the finger is OFF it, which is exactly
    /// when a child would notice the sound stopping. Recorded rather than
    /// glossed, because it is the reason the velocity floor below is the
    /// switch that binds and this one is the switch that bounds.
    ///
    /// SPACE CAVEAT, recorded because the numbers above are not in the same
    /// coordinates the running app compares in: they are the stroke JSON's
    /// glyph-bbox values. The shipped app remaps each checkpoint through the
    /// glyph rect — anisotropically, `x` by the rect's width and `y` by its
    /// height — and scales `checkpointRadius` by the rect's height only
    /// (`StrokeTracker.cellDefinition`, protocol r16, audit B-2; one rule
    /// with `StrokeMapping.map` since R-014), so a gap's `x` part scales
    /// by the width while the radius scales by the height, and the
    /// effective ratio is glyph-dependent rather than the flat
    /// 3.6×..15.2× above. Not
    /// reproduced here because `PrimaeLetterRenderer.normalizedGlyphRect`
    /// refuses to run under test (`guard !isRunningTests`). The conclusion
    /// is unaffected: the correction is an aspect ratio, not an order of
    /// magnitude, and the tightest margin above is 3.6×.
    ///
    /// 1.0 is the floor of the range: at 1× the gate IS the hit boundary,
    /// which is the tightest setting the tracker's own logic has an
    /// interpretation for (below it, a checkpoint could advance while the
    /// sound gate reported "not near"). 6× is a deliberately generous
    /// ceiling. Default 3.0, the hardcoded value this has had since the
    /// tracker was written, so an untouched device is unchanged.
    static let soundGateRadiusFactorKey = prefix + "soundGateRadiusFactor"
    /// The value above that an untouched device runs, named so the
    /// researcher control and the production default cannot drift apart.
    static let soundGateRadiusFactorDefault: Double = 3.0
    static var soundGateRadiusFactor: Double {
        get { configuration(in: .standard).soundGateRadiusFactor }
        set { UserDefaults.standard.set(max(1.0, newValue), forKey: soundGateRadiusFactorKey) }
    }

    /// The smoothed touch velocity (pt/s) below which the letter's sound
    /// is held at `.idle` even with the finger on the letter — the second
    /// half of the same ANDed boundary.
    ///
    /// DEFAULT IS NOW 0.0 (2026-10-04, proctor's instruction: "guided
    /// should be audible too"). It was 22.0 — the hardcoded value since
    /// the dispatcher was written — and it was the gate that BINDS: the
    /// radius gate above is saturated along the stroke (largest
    /// checkpoint gap in a study letter is 0.028 against a 0.3 gate), so
    /// this number alone decided whether a child tracing CORRECTLY heard
    /// the letter. A 5-6 year-old tracing deliberately is slow; 22 pt/s
    /// silenced exactly the children the phase is for.
    ///
    /// Movement-contingency is NOT lost by dropping it: a stationary
    /// pen sends no samples, and every active sample arms the stall
    /// timeout in `PlaybackController.armStallIdle`, so a held finger
    /// still goes quiet after one idle debounce and resumes on the next
    /// movement. The floor was a second, cruder movement test layered on
    /// top of that one — its removal changes WHEN a moving finger is
    /// heard, not WHETHER a stopped one is.
    ///
    /// The switch is KEPT as the re-introduction knob (22/44/66 pt/s in
    /// the parent area), because a comparison run that wants to ask
    /// "does requiring movement change anything?" still needs it. Removing
    /// the floor from the code instead would have orphaned the switch —
    /// the defect `cycleAllConditions` once had (a stored switch that did
    /// nothing; that switch was removed 2026-11-25, `docs/DECISIONS.md`).
    static let soundGateVelocityFloorKey = prefix + "soundGateVelocityFloor"
    /// The default above, named for the same reason as its sibling.
    static let soundGateVelocityFloorDefault: Double = 0.0
    static var soundGateVelocityFloor: Double {
        get { configuration(in: .standard).soundGateVelocityFloor }
        set { UserDefaults.standard.set(max(0, newValue), forKey: soundGateVelocityFloorKey) }
    }

    /// Whether the pre-task sound demonstration is delivered ONCE PER
    /// AUDIO CONDITION per session rather than once per letter. The
    /// supervisor's "Einmal pro Kondition".
    ///
    /// OFF is the default and the behaviour the app has today: the
    /// demonstration is armed on EVERY fresh letter load
    /// (`TracingViewModel.armPreTaskDemonstration`, called from
    /// `load(letter:)`'s observe and direct-to-guided entries), so every
    /// letter's trace is preceded by the same exposure. That per-letter
    /// firing is recorded as intended in `docs/STUDY_DEVICE_DRYRUN.md`
    /// ("The demonstration in 4a plays again on every letter entry —
    /// that's intended (every trace is preceded by the same exposure),
    /// not a repeat-content bug"), and this switch is the note that
    /// questions it.
    ///
    /// WHY THIS READING. The demonstration is the only behaviour in the
    /// app whose content IS the audio condition and which runs once per
    /// letter: the ghost-letter animation repeats per letter too, but it
    /// is identical in all three arms, and the per-touch coupling is the
    /// arm's manipulation rather than a demonstration of it. So "einmal
    /// pro Kondition" has exactly one referent in the code, and this is
    /// it.
    ///
    /// ON — what this switch selects, and it is a COMPARISON
    /// CONFIGURATION rather than a neutral one. The demonstration is
    /// delivered at the FIRST letter loaded in each audio condition and
    /// NOT on any later letter in that condition. With the arm fixed for
    /// the session (the pilot's between-subjects design) that means the
    /// child hears it exactly once, before the first letter, and every
    /// later letter runs its observe phase with no demonstration at all.
    /// The arm is fixed for the session by construction since the
    /// within-subject cycle was removed (2026-11-25, `docs/DECISIONS.md`),
    /// so "per condition" now means "per session" for one child.
    ///
    /// THE CONSEQUENCE, STATED PLAINLY BECAUSE IT IS A PROTOCOL ONE.
    /// `04-implementation.typ:17` and `06-evaluation.typ:62` both rest on
    /// the arms' demonstrations being of the SAME LENGTH, structurally
    /// matched across arms. Suppressing the demonstration for later
    /// letters does not break the arms' match with EACH OTHER — every arm
    /// loses its later-letter demonstration under this switch, so the
    /// arms stay matched to one another — but it does change what the
    /// session IS. For the spatial arm the demonstration is where the
    /// pitch/pan mapping is INSTALLED rather than merely revealed (see
    /// `PreTaskDemonstration`'s header), so a child who hears it once has
    /// had that mapping taught once instead of re-taught per letter; and
    /// the observe window of every letter after the first no longer
    /// carries the exposure the dry-run document describes. Any data
    /// produced under this switch is comparison-run data, like every
    /// other switch in this file.
    ///
    /// The count is per SESSION, and a new participant starts a new
    /// session: `reapplyParticipantIdentity` clears it when the proctor
    /// enrols the next child, so the incoming child is not silently
    /// denied the demonstration the outgoing one already used up.
    ///
    /// OFF is the default anyway, by the rule every switch here follows:
    /// the default is the behaviour the device had before the switch
    /// existed, so an untouched device is byte-identical to today's.
    static let oncePerConditionKey = prefix + "oncePerCondition"
    static let oncePerConditionDefault: Bool = false
    static var oncePerCondition: Bool {
        get { configuration(in: .standard).oncePerCondition }
        set { UserDefaults.standard.set(newValue, forKey: oncePerConditionKey) }
    }

    /// R18DIM slice 2: which sound arms the pen's HEIGHT drives the pitch of.
    /// `.both` is the default from protocol r26 (both sound arms follow the
    /// pen's height, the phoneme through TD-PSOLA); `.spatialOnly` was the
    /// default r17-r25; `.off` plays both arms at their recorded pitch.
    /// Stored as the raw string; an unknown stored value reads as default.
    static let pitchScopeKey = prefix + "pitchScope"
    static let pitchScopeDefault: PitchScope = .both
    static var pitchScope: PitchScope {
        get { configuration(in: .standard).pitchScope }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: pitchScopeKey) }
    }

    /// R18DIM slice 2: the shared pitch span in cents, both arms; clamped
    /// 600...2400. Default 1200 (one octave, +-600 cents) from protocol r26;
    /// r17-r25 used `PitchCoupling.defaultSpanCents` (2400, 220-880 Hz).
    static let pitchRangeCentsKey = prefix + "pitchRangeCents"
    static let pitchRangeCentsDefault: Int = 1200
    static var pitchRangeCents: Int {
        get { configuration(in: .standard).pitchRangeCents }
        set { UserDefaults.standard.set(newValue, forKey: pitchRangeCentsKey) }
    }

    /// R18DIM-S3: whether the sound is gated to the letter at all. ON (the
    /// default, protocol r17) the arm's sound plays only while the pen is
    /// within `soundGateRadiusFactor` x the checkpoint radius of the next
    /// expected checkpoint (and above `soundGateVelocityFloor`) in guided
    /// tracing. OFF the sound follows the pen wherever it moves on the
    /// canvas, in both sound arms alike (the out-of-bounds edge still stops
    /// it); the radius factor then has no effect, the velocity floor still
    /// does. Free-writing is already ungated and the observe demonstration
    /// is animation-driven, so neither changes.
    static let soundGatingEnabledKey = prefix + "soundGatingEnabled"
    static let soundGatingEnabledDefault: Bool = true
    static var soundGatingEnabled: Bool {
        get { configuration(in: .standard).soundGatingEnabled }
        set { UserDefaults.standard.set(newValue, forKey: soundGatingEnabledKey) }
    }

    /// R18 slice 6 (Klang-Dimensionen): Pencil force -> loudness in BOTH sound arms (pen path only; the observe dot
    /// has no force). OFF = r17. A finger reports no force and leaves the level unchanged either way.
    static let pressureLoudnessEnabledKey = prefix + "pressureLoudnessEnabled"
    static let pressureLoudnessEnabledDefault: Bool = false
    static var pressureLoudnessEnabled: Bool {
        get { configuration(in: .standard).pressureLoudnessEnabled }
        set { UserDefaults.standard.set(newValue, forKey: pressureLoudnessEnabledKey) }
    }

    static let pressureLoudnessRangeDBKey = prefix + "pressureLoudnessRangeDB"
    static let pressureLoudnessRangeDBDefault: Double = Double(ArmCoupling.PressureLoudness.rangeDB)
    static var pressureLoudnessRangeDB: Double {
        get { configuration(in: .standard).pressureLoudnessRangeDB }
        set { UserDefaults.standard.set(newValue, forKey: pressureLoudnessRangeDBKey) }
    }

    /// Restore every switch to the behaviour the app had before this file
    /// existed. Used by the researcher UI's reset row, and by tests.
    ///
    /// `defaults` is a seam for tests (a throwaway `UserDefaults(suiteName:)`
    /// instead of the device store); every production caller omits it.
    ///
    /// Returns whether the reset CHANGED the effective configuration (the
    /// resolved values, not the stored keys: a key stored at its default
    /// value changes nothing when removed). The researcher screen marks the
    /// session as changed only when this is true (VERIFY-13, 2026-11-02):
    /// before, tapping the reset on an untouched device blocked the
    /// session until a relaunch, and dropped the trial in flight with it.
    @discardableResult
    static func resetToDefaults(in defaults: UserDefaults = .standard) -> Bool {
        let before = configuration(in: defaults)
        for key in [observePassesKey, spokenFeedbackKey, allFiveLettersKey,
                    letterRepeatCountKey,
                    presentationSpacingKey, guidedDotsVisibleKey,
                    panningEnabledKey, spatialAxisDemonstrationKey,
                    soundGateRadiusFactorKey, soundGateVelocityFloorKey,
                    oncePerConditionKey, rateCouplingKey,
                    pitchScopeKey, pitchRangeCentsKey, soundGatingEnabledKey,
                    distanceToneEnabledKey, directionMuteEnabledKey,
                    distanceToneFarLevelDBKey, distanceToneFarCutoffHzKey, directionMuteBackwardCosineKey,
                    pressureLoudnessEnabledKey, pressureLoudnessRangeDBKey,
                    dysfluencyRoughnessKey, dysfluencyRoughnessDepthKey, dysfluencyRoughnessRateHzKey,
                    pauseSecondsKey, glimpseSecondsKey, letterHoldSecondsKey] {
            defaults.removeObject(forKey: key)
        }
        return configuration(in: defaults) != before
    }

    /// Every stored switch as `defaults` currently holds it, each with its
    /// documented default for an unset key and its clamp for a stored one.
    ///
    /// THE ONE READ. Every getter above delegates here, so the device store
    /// (`.standard`, which is what every production caller reads) and a
    /// test's throwaway suite go through identical code — there is no second
    /// copy of a clamp or a default that could drift from the first.
    /// `TracingDependencies.comparisonDefaults` carries the store a session
    /// reads from; it is `.standard` unless a test injects a suite.
    static func configuration(in defaults: UserDefaults) -> StudyComparisonConfiguration {
        StudyComparisonConfiguration(
            observePasses: intValue(observePassesKey, default: observePassesDefault, in: defaults),
            spokenFeedbackInStudy: boolValue(spokenFeedbackKey, default: spokenFeedbackInStudyDefault, in: defaults),
            allFiveLetters: boolValue(allFiveLettersKey, default: allFiveLettersDefault, in: defaults),
            letterRepeatCount: max(1, intValue(letterRepeatCountKey, default: letterRepeatCountDefault, in: defaults)),
            presentationSpacingSeconds: max(0, doubleValue(presentationSpacingKey,
                                                           default: presentationSpacingSecondsDefault, in: defaults)),
            panningEnabled: boolValue(panningEnabledKey, default: panningEnabledDefault, in: defaults),
            guidedDotsVisible: boolValue(guidedDotsVisibleKey, default: guidedDotsVisibleDefault, in: defaults),
            spatialAxisDemonstration: boolValue(spatialAxisDemonstrationKey,
                                                default: spatialAxisDemonstrationDefault, in: defaults),
            soundGateRadiusFactor: max(1.0, doubleValue(soundGateRadiusFactorKey,
                                                        default: soundGateRadiusFactorDefault, in: defaults)),
            soundGateVelocityFloor: max(0, doubleValue(soundGateVelocityFloorKey,
                                                       default: soundGateVelocityFloorDefault, in: defaults)),
            oncePerCondition: boolValue(oncePerConditionKey, default: oncePerConditionDefault, in: defaults),
            rateCoupling: boolValue(rateCouplingKey, default: rateCouplingDefault, in: defaults),
            pitchScope: defaults.string(forKey: pitchScopeKey).flatMap(PitchScope.init(rawValue:)) ?? pitchScopeDefault,
            pitchRangeCents: PitchCoupling.clampedSpan(intValue(pitchRangeCentsKey, default: pitchRangeCentsDefault, in: defaults)),
            soundGatingEnabled: boolValue(soundGatingEnabledKey, default: soundGatingEnabledDefault, in: defaults),
            distanceToneEnabled: boolValue(distanceToneEnabledKey, default: distanceToneEnabledDefault, in: defaults),
            directionMuteEnabled: boolValue(directionMuteEnabledKey, default: directionMuteEnabledDefault, in: defaults),
            distanceToneFarLevelDB: min(0, max(-60, doubleValue(distanceToneFarLevelDBKey,
                                                                 default: distanceToneFarLevelDBDefault, in: defaults))),
            distanceToneFarCutoffHz: min(Double(StrokeTone.bypassHz), max(100, doubleValue(distanceToneFarCutoffHzKey,
                                                                 default: distanceToneFarCutoffHzDefault, in: defaults))),
            directionMuteBackwardCosine: min(1, max(-1, doubleValue(directionMuteBackwardCosineKey,
                                                                   default: directionMuteBackwardCosineDefault, in: defaults))),
            pressureLoudnessEnabled: boolValue(pressureLoudnessEnabledKey,
                                               default: pressureLoudnessEnabledDefault, in: defaults),
            pressureLoudnessRangeDB: min(60, max(0, doubleValue(pressureLoudnessRangeDBKey,
                                                               default: pressureLoudnessRangeDBDefault, in: defaults))),
            dysfluencyRoughness: boolValue(dysfluencyRoughnessKey, default: dysfluencyRoughnessDefault, in: defaults),
            dysfluencyRoughnessDepth: min(1, max(0, doubleValue(dysfluencyRoughnessDepthKey,
                                                               default: dysfluencyRoughnessDepthDefault, in: defaults))),
            dysfluencyRoughnessRateHz: min(200, max(1, doubleValue(dysfluencyRoughnessRateHzKey,
                                                                  default: dysfluencyRoughnessRateHzDefault, in: defaults))),
            pauseSeconds: min(pauseSecondsRange.upperBound, max(pauseSecondsRange.lowerBound,
                doubleValue(pauseSecondsKey, default: pauseSecondsDefault, in: defaults))),
            glimpseSeconds: min(glimpseSecondsRange.upperBound, max(glimpseSecondsRange.lowerBound,
                doubleValue(glimpseSecondsKey, default: glimpseSecondsDefault, in: defaults))),
            letterHoldSeconds: min(letterHoldSecondsRange.upperBound, max(letterHoldSecondsRange.lowerBound,
                doubleValue(letterHoldSecondsKey, default: letterHoldSecondsDefault, in: defaults)))
        )
    }

    // MARK: - Typed reads

    private static func boolValue(_ key: String, default fallback: Bool, in defaults: UserDefaults) -> Bool {
        // Default-when-unset: a stored
        // value is authoritative once written, and an untouched key takes
        // the current behaviour.
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    private static func intValue(_ key: String, default fallback: Int, in defaults: UserDefaults) -> Int {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.integer(forKey: key)
    }

    private static func doubleValue(_ key: String, default fallback: Double, in defaults: UserDefaults) -> Double {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.double(forKey: key)
    }
}

// MARK: - The configuration a session ran under, ON THE ROW

/// The comparison switches RESOLVED — the values one session
/// actually runs under, as opposed to the device's settings, which may
/// have moved since that session finished.
///
/// WHY THIS TYPE EXISTS (2026-09-18). Every switch in
/// `StudyComparisonSettings` changes what a session IS, and ELEVEN of the
/// twelve left no trace in the exported data: a comparison run's rows
/// carried the same 27 columns, in the same order, with the same names as
/// a pilot run's. The only exception was `allFiveLetters`, which
/// disclosed itself indirectly through `trainedSubset == "AFILM"`. So the
/// claim in the header above — "any row produced under a non-default
/// switch is a comparison run rather than pilot data" — was true of what
/// the session WAS and false of what the row SAID, and an export merged
/// across sessions could not be partitioned into pilot and comparison
/// rows at all.
///
/// THE VALUE IS CARRIED ON THE ROW, AND IT IS FIXED WHEN THE ROW IS
/// WRITTEN. It is deliberately NOT recomputed at export time: an export
/// can happen days after the session, on a device whose switches have
/// since been changed, so a read at export time would stamp yesterday's
/// session with today's configuration. `PhaseSessionRecord
/// .comparisonConfiguration` is the carrier, and
/// `PhaseTransitionCoordinator` is where it is filled in.
///
/// WHAT IT IS NOT. Not a study arm (`audioCondition` and `condition` are
/// the arms, and both already ride on every row), not a participant
/// property, and not a hash — a hash would be compact and useless, since
/// an analyst could neither read it nor check it. A default
/// configuration, i.e. the PILOT, stamps NOTHING AT ALL: `nonDefaultStamp`
/// is nil and the exported column is empty, so every pilot row remains
/// byte-identical in meaning to what it was before this file changed.
struct StudyComparisonConfiguration: Equatable {

    // Declaration order IS the stamp's field order, and is stable: an
    // analyst parsing a stamp can rely on it, and a test pins it. Adding
    // a switch means adding a field here, its default check below, and
    // the name in `nonDefaultStamp` — the compiler cannot yet enforce
    // that, so the list in `nonDefaultStamp` is the one place to keep
    // complete.

    var observePasses: Int = StudyComparisonSettings.observePassesDefault
    var spokenFeedbackInStudy: Bool = StudyComparisonSettings.spokenFeedbackInStudyDefault
    var allFiveLetters: Bool = StudyComparisonSettings.allFiveLettersDefault
    var letterRepeatCount: Int = StudyComparisonSettings.letterRepeatCountDefault
    var presentationSpacingSeconds: Double = StudyComparisonSettings.presentationSpacingSecondsDefault
    var panningEnabled: Bool = StudyComparisonSettings.panningEnabledDefault
    var guidedDotsVisible: Bool = StudyComparisonSettings.guidedDotsVisibleDefault
    var spatialAxisDemonstration: Bool = StudyComparisonSettings.spatialAxisDemonstrationDefault
    var soundGateRadiusFactor: Double = StudyComparisonSettings.soundGateRadiusFactorDefault
    var soundGateVelocityFloor: Double = StudyComparisonSettings.soundGateVelocityFloorDefault
    var oncePerCondition: Bool = StudyComparisonSettings.oncePerConditionDefault
    /// r18; appended last so every earlier stamp keeps its field order.
    var rateCoupling: Bool = StudyComparisonSettings.rateCouplingDefault
    var pitchScope: PitchScope = StudyComparisonSettings.pitchScopeDefault
    var pitchRangeCents: Int = StudyComparisonSettings.pitchRangeCentsDefault
    var soundGatingEnabled: Bool = StudyComparisonSettings.soundGatingEnabledDefault
    var distanceToneEnabled: Bool = StudyComparisonSettings.distanceToneEnabledDefault
    var directionMuteEnabled: Bool = StudyComparisonSettings.directionMuteEnabledDefault
    var distanceToneFarLevelDB: Double = StudyComparisonSettings.distanceToneFarLevelDBDefault
    var distanceToneFarCutoffHz: Double = StudyComparisonSettings.distanceToneFarCutoffHzDefault
    var directionMuteBackwardCosine: Double = StudyComparisonSettings.directionMuteBackwardCosineDefault
    var pressureLoudnessEnabled: Bool = StudyComparisonSettings.pressureLoudnessEnabledDefault
    var pressureLoudnessRangeDB: Double = StudyComparisonSettings.pressureLoudnessRangeDBDefault
    var dysfluencyRoughness: Bool = StudyComparisonSettings.dysfluencyRoughnessDefault
    var dysfluencyRoughnessDepth: Double = StudyComparisonSettings.dysfluencyRoughnessDepthDefault
    var dysfluencyRoughnessRateHz: Double = StudyComparisonSettings.dysfluencyRoughnessRateHzDefault
    /// r27; appended last so every earlier stamp keeps its field order.
    var pauseSeconds: Double = StudyComparisonSettings.pauseSecondsDefault
    var glimpseSeconds: Double = StudyComparisonSettings.glimpseSecondsDefault
    /// r40; appended last so every earlier stamp keeps its field order.
    var letterHoldSeconds: Double = StudyComparisonSettings.letterHoldSecondsDefault

    /// Every field at its production default — the PILOT configuration,
    /// and the value a `PhaseSessionRecord` written before this type
    /// existed decodes as.
    static let defaults = StudyComparisonConfiguration()

    /// The compact stamp written onto every row this session produces:
    /// the NON-DEFAULT switches only, `name=value` pairs in declaration
    /// order joined by `;` — e.g. `observePasses=2;panningEnabled=false`.
    ///
    /// NIL when every switch is at its default, which is the pilot case
    /// and must stay the pilot case: a nil here means the row's column is
    /// empty, so existing pilot analysis is unaffected by this field
    /// existing.
    ///
    /// Readable by a human AND parseable by a machine — the properties'
    /// own names, not the `UserDefaults` key strings, so the stamp can be
    /// read against this file without a key-name lookup. No value can
    /// contain `;` or `=`, so the split is unambiguous; the separator is
    /// not a comma, so the field needs no CSV quoting.
    var nonDefaultStamp: String? {
        var entries: [String] = []
        if observePasses != Self.defaults.observePasses {
            entries.append("observePasses=\(observePasses)")
        }
        if spokenFeedbackInStudy != Self.defaults.spokenFeedbackInStudy {
            entries.append("spokenFeedbackInStudy=\(spokenFeedbackInStudy)")
        }
        if allFiveLetters != Self.defaults.allFiveLetters {
            entries.append("allFiveLetters=\(allFiveLetters)")
        }
        if letterRepeatCount != Self.defaults.letterRepeatCount {
            entries.append("letterRepeatCount=\(letterRepeatCount)")
        }
        if presentationSpacingSeconds != Self.defaults.presentationSpacingSeconds {
            entries.append("presentationSpacingSeconds=\(presentationSpacingSeconds)")
        }
        if panningEnabled != Self.defaults.panningEnabled {
            entries.append("panningEnabled=\(panningEnabled)")
        }
        if guidedDotsVisible != Self.defaults.guidedDotsVisible {
            entries.append("guidedDotsVisible=\(guidedDotsVisible)")
        }
        if spatialAxisDemonstration != Self.defaults.spatialAxisDemonstration {
            entries.append("spatialAxisDemonstration=\(spatialAxisDemonstration)")
        }
        if soundGateRadiusFactor != Self.defaults.soundGateRadiusFactor {
            entries.append("soundGateRadiusFactor=\(soundGateRadiusFactor)")
        }
        if soundGateVelocityFloor != Self.defaults.soundGateVelocityFloor {
            entries.append("soundGateVelocityFloor=\(soundGateVelocityFloor)")
        }
        if oncePerCondition != Self.defaults.oncePerCondition {
            entries.append("oncePerCondition=\(oncePerCondition)")
        }
        if rateCoupling != Self.defaults.rateCoupling {
            entries.append("rateCoupling=\(rateCoupling)")
        }
        if pitchScope != Self.defaults.pitchScope {
            entries.append("pitchScope=\(pitchScope.rawValue)")
        }
        if pitchRangeCents != Self.defaults.pitchRangeCents {
            entries.append("pitchRangeCents=\(pitchRangeCents)")
        }
        if soundGatingEnabled != Self.defaults.soundGatingEnabled {
            entries.append("soundGatingEnabled=\(soundGatingEnabled)")
        }
        if distanceToneEnabled != Self.defaults.distanceToneEnabled {
            entries.append("distanceToneEnabled=\(distanceToneEnabled)")
        }
        if directionMuteEnabled != Self.defaults.directionMuteEnabled {
            entries.append("directionMuteEnabled=\(directionMuteEnabled)")
        }
        if distanceToneFarLevelDB != Self.defaults.distanceToneFarLevelDB {
            entries.append("distanceToneFarLevelDB=\(distanceToneFarLevelDB)")
        }
        if distanceToneFarCutoffHz != Self.defaults.distanceToneFarCutoffHz {
            entries.append("distanceToneFarCutoffHz=\(distanceToneFarCutoffHz)")
        }
        if directionMuteBackwardCosine != Self.defaults.directionMuteBackwardCosine {
            entries.append("directionMuteBackwardCosine=\(directionMuteBackwardCosine)")
        }
        if pressureLoudnessEnabled != Self.defaults.pressureLoudnessEnabled {
            entries.append("pressureLoudnessEnabled=\(pressureLoudnessEnabled)")
        }
        if pressureLoudnessRangeDB != Self.defaults.pressureLoudnessRangeDB {
            entries.append("pressureLoudnessRangeDB=\(pressureLoudnessRangeDB)")
        }
        if dysfluencyRoughness != Self.defaults.dysfluencyRoughness {
            entries.append("dysfluencyRoughness=\(dysfluencyRoughness)")
        }
        if dysfluencyRoughnessDepth != Self.defaults.dysfluencyRoughnessDepth {
            entries.append("dysfluencyRoughnessDepth=\(dysfluencyRoughnessDepth)")
        }
        if dysfluencyRoughnessRateHz != Self.defaults.dysfluencyRoughnessRateHz {
            entries.append("dysfluencyRoughnessRateHz=\(dysfluencyRoughnessRateHz)")
        }
        if pauseSeconds != Self.defaults.pauseSeconds {
            entries.append("pauseSeconds=\(pauseSeconds)")
        }
        if glimpseSeconds != Self.defaults.glimpseSeconds {
            entries.append("glimpseSeconds=\(glimpseSeconds)")
        }
        if letterHoldSeconds != Self.defaults.letterHoldSeconds {
            entries.append("letterHoldSeconds=\(letterHoldSeconds)")
        }
        return entries.isEmpty ? nil : entries.joined(separator: ";")
    }
}
