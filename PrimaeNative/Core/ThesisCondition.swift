// ThesisCondition.swift
// PrimaeNative
//
// A/B test infrastructure for thesis evaluation.
// Controls which pedagogical features are active so learning outcomes
// can be compared across conditions.

import Foundation

/// Pedagogical condition for thesis A/B evaluation.
///
/// Non-enrolled installs always get `.threePhase`. The case name
/// predates the `direct` phase; rawValues are preserved for backward-
/// compatible decode of historical dashboard JSON.
enum ThesisCondition: String, Codable, CaseIterable, Sendable {
    /// Full three-phase flow: observe → guided → freeWrite.
    /// Case stays named `threePhase` to keep the Codable rawValue stable.
    case threePhase

    /// Guided tracing only — skips observe, direct, and freeWrite phases.
    case guidedOnly

    /// Guided tracing with fixed difficulty — no adaptive checkpoint radius.
    case control

    /// German display label for the parent dashboard and thesis reports.
    ///
    /// `.threePhase` read **"Vier Phasen"** until 2026-09-18. That was
    /// defensible while four phases ran — D12 documented the name as
    /// historical rather than a count — but `direct` left the flow that day
    /// (D5), so it became a plain mislabel in the proctor's arm picker and
    /// the research dashboard. The CASE NAME is unchanged: it is a
    /// `Codable` raw value and renaming it would break stored rows.
    var displayName: String {
        switch self {
        case .threePhase: return "Drei Phasen"
        case .guidedOnly: return "Nur Nachspuren"
        case .control:    return "Kontrollgruppe"
        }
    }

    /// The default condition for this install. Non-enrolled installs
    /// get `.threePhase`; enrolled installs get the stable UUID-derived
    /// arm. A researcher-set override wins over modulo derivation.
    static var defaultForInstall: ThesisCondition {
        // Manual override beats byte-modulo so small cohorts (n < 30)
        // can hit exact balance instead of expectation imbalance.
        if let manual = ParticipantStore.conditionOverride {
            return manual
        }
        return ParticipantStore.isEnrolled
            ? .assign(participantId: ParticipantStore.participantId)
            : .threePhase
    }

    /// Deterministically assign a participant to a condition from a
    /// stable UUID. Same UUID → same condition, so assignment can't
    /// drift mid-study. Invoked only when `isEnrolled == true`.
    static func assign(participantId: UUID) -> ThesisCondition {
        // First UUID byte is uniformly distributed for v4 UUIDs.
        let byte = participantId.uuid.0
        switch Int(byte) % ThesisCondition.allCases.count {
        case 0:  return .threePhase
        case 1:  return .guidedOnly
        default: return .control
        }
    }
}

/// Persists a per-install participant UUID for stable A/B cohort
/// assignment. Survives app updates via UserDefaults; a clean reinstall
/// resets the assignment (acceptable for thesis pilots — no iCloud
/// entitlement is configured).
enum ParticipantStore {
    private static let key = "de.flamingistan.primae.participantId"
    private static let enrolledKey = "de.flamingistan.primae.thesisEnrolled"
    /// Timestamp captured when `isEnrolled` flips on. The CSV exporter
    /// filters phase-session rows older than this date so pre-enrollment
    /// activity doesn't pollute the `.threePhase` arm.
    private static let enrolledAtKey = "de.flamingistan.primae.thesisEnrolledAt"
    private static let conditionOverrideKey = "de.flamingistan.primae.thesisConditionOverride"
    private static let audioConditionOverrideKey = "de.flamingistan.primae.audioConditionOverride"
    private static let trainedSubsetOverrideKey = "de.flamingistan.primae.trainedSubsetOverride"

    /// Researcher-set thesis arm. When non-nil, `defaultForInstall`
    /// returns this verbatim, bypassing the byte-modulo assignment.
    static var conditionOverride: ThesisCondition? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: conditionOverrideKey) else { return nil }
            return ThesisCondition(rawValue: raw)
        }
        set {
            if let value = newValue {
                UserDefaults.standard.set(value.rawValue, forKey: conditionOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: conditionOverrideKey)
            }
        }
    }

    /// Researcher-set pilot audio arm. When non-nil,
    /// `PilotAudioCondition.defaultForInstall` returns this verbatim,
    /// bypassing the byte-modulo assignment. Independent of
    /// `conditionOverride` (the pedagogical axis) — the two override keys
    /// can be set separately.
    static var audioConditionOverride: PilotAudioCondition? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: audioConditionOverrideKey) else { return nil }
            return PilotAudioCondition(rawValue: raw)
        }
        set {
            if let value = newValue {
                UserDefaults.standard.set(value.rawValue, forKey: audioConditionOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: audioConditionOverrideKey)
            }
        }
    }

    /// Researcher-set trained 3-of-5 letter subset. When non-nil,
    /// `TrainedLetterSubset.defaultForInstall` returns this verbatim,
    /// bypassing the byte-modulo assignment. Independent of both arm
    /// overrides — the three axes have separate keys.
    static var trainedSubsetOverride: TrainedLetterSubset? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: trainedSubsetOverrideKey) else { return nil }
            return TrainedLetterSubset(rawValue: raw)
        }
        set {
            if let value = newValue {
                UserDefaults.standard.set(value.rawValue, forKey: trainedSubsetOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: trainedSubsetOverrideKey)
            }
        }
    }

    /// The participant's UUID, generated on first call and persisted.
    static var participantId: UUID {
        if let raw = UserDefaults.standard.string(forKey: key),
           let uuid = UUID(uuidString: raw) {
            return uuid
        }
        let new = UUID()
        UserDefaults.standard.set(new.uuidString, forKey: key)
        return new
    }

    /// Whether this install participates in the thesis A/B study.
    /// When `false`, `TracingDependencies.live` pins the condition to
    /// `.threePhase`.
    static var isEnrolled: Bool {
        get {
            #if DEBUG
            // UI-test instrument only (`StartGateAuditHook`): shows the
            // blocked-start gate on an enrolled device WITHOUT wiping its
            // participant. Compiled out of Release-Study.
            if StartGateAuditHook.isArmed { return false }
            #endif
            return UserDefaults.standard.bool(forKey: enrolledKey)
        }
        set {
            let wasEnrolled = UserDefaults.standard.bool(forKey: enrolledKey)
            UserDefaults.standard.set(newValue, forKey: enrolledKey)
            // Stamp the enrolment timestamp the first time enrolment
            // flips on. Don't overwrite on toggle-off-then-on or
            // legitimate study data would be filtered as pre-enrolment.
            if newValue, !wasEnrolled, enrolledAt == nil {
                UserDefaults.standard.set(Date(), forKey: enrolledAtKey)
            }
        }
    }

    /// Wall-clock time the install joined the study. `nil` for never-
    /// enrolled installs. The CSV exporter discards phase-session rows
    /// older than this date.
    static var enrolledAt: Date? {
        UserDefaults.standard.object(forKey: enrolledAtKey) as? Date
    }

    /// The participant id that has shown any activity on this device: a
    /// touch, a probe start or an unpark (fix 2026-11-02, B2, protocol
    /// r16). Stored as the id rather than a flag, so a new or restored id
    /// starts with none without anything having to clear it, and it
    /// survives a relaunch between enrolment and the next "Nächstes Kind".
    private static let activityKey = "de.flamingistan.primae.participantActivity"

    /// Whether the CURRENT participant has shown activity (see `activityKey`).
    static var currentParticipantHadActivity: Bool {
        UserDefaults.standard.string(forKey: activityKey) == participantId.uuidString
    }

    /// Marks the current participant as active. Idempotent.
    static func markCurrentParticipantActive() {
        let id = participantId.uuidString
        guard UserDefaults.standard.string(forKey: activityKey) != id else { return }
        UserDefaults.standard.set(id, forKey: activityKey)
    }

    /// Spaced-retrieval counter key (per participant), READ FROM its
    /// owner rather than mirrored. Reset for a new participant so the
    /// retrieval cadence restarts; a divergence here would leave a fresh
    /// enrollee inheriting the previous child's cadence, silently.
    private static let retrievalCounterKey = RetrievalScheduler.counterKey

    /// Resets participant IDENTITY for a fresh enrollee on a shared study
    /// device, returning the new UUID. Generates a new `participantId`
    /// (which re-derives BOTH arm axes via their independent UUID-modulo
    /// bytes — `ThesisCondition` on byte 0, `PilotAudioCondition` on byte
    /// 15), clears both researcher overrides (so the new UUID isn't
    /// pinned to a forced arm), re-enrols with a fresh `enrolledAt` = now,
    /// and clears the per-participant retrieval counter.
    ///
    /// Device/parent config (studyMode, schriftArt, weights, toggles) is
    /// deliberately untouched — only participant-scoped identity resets.
    /// Data stores are wiped separately by the caller
    /// (`TracingViewModel.resetForNewParticipant`).
    ///
    /// `enrolledAt` is stamped at this instant, after the outgoing
    /// child's stores have been sealed and wiped and before the new
    /// participant's arms are re-derived in place
    /// (`reapplyParticipantIdentity`), so no new-participant row can
    /// fall before it and the exporter's pre-enrolment filter never
    /// drops a legitimate row.
    @discardableResult
    static func startNewParticipant() -> UUID {
        let new = UUID()
        UserDefaults.standard.set(new.uuidString, forKey: key)
        // Clear all axis pins so the fresh UUID re-randomises every
        // axis (both arms + the trained letter subset).
        UserDefaults.standard.removeObject(forKey: conditionOverrideKey)
        UserDefaults.standard.removeObject(forKey: audioConditionOverrideKey)
        UserDefaults.standard.removeObject(forKey: trainedSubsetOverrideKey)
        // Re-enrol with a fresh timestamp at the reset instant.
        UserDefaults.standard.set(true, forKey: enrolledKey)
        UserDefaults.standard.set(Date(), forKey: enrolledAtKey)
        // Restart the spaced-retrieval cadence for the new participant.
        UserDefaults.standard.removeObject(forKey: retrievalCounterKey)
        return new
    }

    /// Withdrawal of the child on the device (R-060): removes the
    /// participant IDENTITY, so the device stands as a fresh install does —
    /// not enrolled, no id, no enrolment instant, no assignment overrides,
    /// no activity mark, no retrieval counter. The next "Nächstes Kind"
    /// enrols a new child from there (`startNewParticipant`). The data
    /// stores are wiped by the caller first. `defaults` is injectable so a
    /// test never touches the app's own keys.
    static func withdrawCurrentParticipant(defaults: UserDefaults = .standard) {
        for k in [key, enrolledKey, enrolledAtKey, conditionOverrideKey, audioConditionOverrideKey,
                  trainedSubsetOverrideKey, activityKey, retrievalCounterKey] {
            defaults.removeObject(forKey: k)
        }
    }

    /// Restores an EXISTING participant's identity on this device for a
    /// later session — the delayed retention test (thesis Ch.6) some
    /// weeks after training (2026-09-04). Until this existed the only
    /// identity operation was `startNewParticipant`, so a delayed session
    /// minted a new UUID and its rows could not be linked to the child's
    /// training rows except by a hand-kept log.
    ///
    /// The UUID comes from the first session's export header
    /// (`# participantId=…`). Both arm axes and the trained subset
    /// re-derive from it deterministically; the three researcher
    /// overrides are CLEARED, because an override the first session used
    /// is recorded on that session's rows, not on the device, and the
    /// proctor must re-apply it from the export before the session.
    /// Enrolment is stamped anew at this instant (rows of the delayed
    /// session are later than it; the training rows live in the earlier
    /// export). Takes effect on the next launch, like every identity
    /// change. Returns nil, and changes nothing, for a malformed id.
    @discardableResult
    static func restoreParticipant(uuidString: String) -> UUID? {
        guard let restored = UUID(uuidString: uuidString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        // Restoring the id this device ALREADY carries (same child, same
        // iPad) keeps the original enrolment instant: the export filters
        // rows before `enrolledAt`, and re-stamping now would silently
        // drop that child's existing rows (audit 2026-09-04). A different
        // id re-stamps, so another child's rows stay out of the export.
        // Same id, stamp or no stamp: an unstamped device with this id has
        // rows that an export currently includes (no filter); stamping now
        // would drop them (review 2026-09-05).
        let sameParticipant = UserDefaults.standard.string(forKey: key) == restored.uuidString
        UserDefaults.standard.set(restored.uuidString, forKey: key)
        UserDefaults.standard.removeObject(forKey: conditionOverrideKey)
        UserDefaults.standard.removeObject(forKey: audioConditionOverrideKey)
        UserDefaults.standard.removeObject(forKey: trainedSubsetOverrideKey)
        UserDefaults.standard.set(true, forKey: enrolledKey)
        if !sameParticipant {
            UserDefaults.standard.set(Date(), forKey: enrolledAtKey)
        }
        UserDefaults.standard.removeObject(forKey: retrievalCounterKey)
        return restored
    }
}
