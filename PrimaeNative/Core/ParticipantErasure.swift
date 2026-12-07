// ParticipantErasure.swift
// PrimaeNative
//
// Withdrawal: "Teilnahme widerrufen / Daten löschen" (audit R-060,
// 2026-11-29). A parent may withdraw a child from the study; the proctor
// must then be able to remove that child's data from the iPad before the
// one combined export. Until this existed only uninstalling the app did
// that, and it took every other child with it.
//
// What goes, for one participant id:
// - every export copy that names the child (`Exports/` and tmp/): a
//   combined export holds every child, so the file goes whole and the next
//   export writes the others again;
// - the live stores, when the child is the one on the device now (the
//   device then stands as a fresh install does: nobody enrolled);
// - the set-completion ledger entry;
// - the enrolment record;
// - every sealed archive file (each session, a set-aside copy).
// The order is chosen so a failure part-way leaves the child still listed
// (the archive and the enrolment record go last) and the action can simply
// be run again.
//
// What stays is a COUNT PER ARM and nothing else (`WithdrawalCounting`): no
// id, no time, no subset. See docs/DECISIONS.md, "Withdrawal and erasure
// (R-060)" and, for the per-arm counts (protocol r38), "R-133".

import Foundation

/// How many children were withdrawn and erased on this device, per arm
/// (R-133, protocol r38; until r37 one pooled count). Counts only: the
/// export states how many withdrawals happened in each arm, so a gap
/// between the children enrolled and the children exported is not read as
/// a dropout or as lost data, and attrition can be reported by arm
/// (CONSORT 13b). No id, no time, no subset.
struct WithdrawalCounts: Equatable, Sendable {
    var phoneme = 0
    var spatial = 0
    var silent = 0
    /// Withdrawals whose arm is not known: every withdrawal counted before
    /// r38 (the pooled r34-r37 count, carried over unchanged), and one
    /// whose arm could not be read from the device before the erasure.
    var unattributed = 0

    static let none = WithdrawalCounts()

    var total: Int { phoneme + spatial + silent + unattributed }

    func count(for arm: PilotAudioCondition) -> Int {
        switch arm {
        case .phoneme: return phoneme
        case .spatial: return spatial
        case .silent:  return silent
        }
    }

    /// One more withdrawal in `arm`; nil counts as unattributed.
    mutating func add(_ arm: PilotAudioCondition?) {
        switch arm {
        case .phoneme?: phoneme += 1
        case .spatial?: spatial += 1
        case .silent?:  silent += 1
        case nil:       unattributed += 1
        }
    }
}

@MainActor
protocol WithdrawalCounting {
    var withdrawalCounts: WithdrawalCounts { get }
    /// Counts one completed erasure in `arm` (nil: arm unknown).
    func recordWithdrawal(arm: PilotAudioCondition?)
}

/// UserDefaults-backed, like `UserDefaultsSetCompletionLedger`: one
/// integer per arm, written synchronously.
///
/// Migration from r34-r37 (R-133): the pooled count lived under
/// `legacyKey`, with no arm. That key is read, unchanged, as the
/// `unattributed` bucket, and a withdrawal whose arm is unknown still adds
/// to it, so nothing is rewritten at upgrade and a pooled count cannot be
/// lost or misattributed. Withdrawals with a known arm go to the per-arm
/// keys.
final class UserDefaultsWithdrawalTally: WithdrawalCounting {
    /// The r34-r37 pooled count; from r38 the unattributed bucket.
    static let legacyKey = "de.flamingistan.primae.withdrawalCount"

    static func key(for arm: PilotAudioCondition) -> String {
        "de.flamingistan.primae.withdrawalCount.\(arm.rawValue)"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var withdrawalCounts: WithdrawalCounts {
        WithdrawalCounts(phoneme: defaults.integer(forKey: Self.key(for: .phoneme)),
                         spatial: defaults.integer(forKey: Self.key(for: .spatial)),
                         silent: defaults.integer(forKey: Self.key(for: .silent)),
                         unattributed: defaults.integer(forKey: Self.legacyKey))
    }

    func recordWithdrawal(arm: PilotAudioCondition?) {
        let key = arm.map(Self.key(for:)) ?? Self.legacyKey
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
    }
}

/// The erasure itself, over injected stores and directories, so a test
/// drives the real composition in scratch directories.
@MainActor
struct ParticipantErasure {
    /// The child on the device now, when there is one enrolled, and how to
    /// wipe them: the live stores emptied and the device un-enrolled.
    /// `wipe` returns nil when the empty state is on disk, else what did
    /// not land (P-03, audit 2026-12-06) — the child then stays enrolled.
    struct LiveParticipant {
        let id: UUID
        /// The live child's assigned arm, used for the withdrawal count
        /// only when no enrolment record names it (R-133).
        var arm: PilotAudioCondition? = nil
        let wipe: () -> String?
    }

    enum Outcome: Equatable {
        /// Everything of the child is gone; `exportsRemoved` export files
        /// were deleted, `wasLive` says whether it was the child on the
        /// device.
        case erased(exportsRemoved: Int, wasLive: Bool)
        /// Not a participant this device has a record of; nothing changed.
        case unknownID
        /// A step failed; what is named in the message is still on the
        /// device and the child is still listed, so it can be run again.
        case failed(String)
    }

    let archive: ParticipantArchiving
    let enrolmentLog: EnrolmentLogging
    let setCompletion: SetCompletionRecording
    let withdrawals: WithdrawalCounting
    /// Where export copies are looked for (tmp/ and `Exports/`).
    let exportDirectories: [URL]

    /// Every participant this device holds anything of.
    func knownIDs(live: LiveParticipant?) -> Set<UUID> {
        var ids = Set(archive.archivedParticipants.map(\.participantId))
        ids.formUnion(archive.setAsideArchiveFiles.compactMap(\.participantId))
        ids.formUnion(enrolmentLog.enrolments.map(\.participantId))
        if let live { ids.insert(live.id) }
        return ids
    }

    /// The arm `id` was assigned, for the withdrawal count (R-133), read
    /// BEFORE anything of the child is erased: the child's last enrolment
    /// record (written from the assignment at enrolment), else the live
    /// child's assigned arm, else the arm every one of the child's sealed
    /// phase rows names when they all name the same one. Nil, counted as
    /// unattributed, when none of these says.
    func arm(of id: UUID, live: LiveParticipant?) -> PilotAudioCondition? {
        if let record = enrolmentLog.enrolments.last(where: { $0.participantId == id }) {
            return record.audioCondition
        }
        if let live, live.id == id, let arm = live.arm { return arm }
        let rowArms = Set(archive.archivedParticipants
            .filter { $0.participantId == id }
            .flatMap { $0.snapshot.phaseSessionRecords.map(\.audioCondition) })
        return rowArms.count == 1 ? rowArms.first : nil
    }

    func erase(_ id: UUID, live: LiveParticipant?) async -> Outcome {
        guard knownIDs(live: live).contains(id) else { return .unknownID }
        let withdrawnArm = arm(of: id, live: live)
        let exportsRemoved: Int
        do {
            exportsRemoved = try ExportFileRetention.removeExports(naming: id, in: exportDirectories)
        } catch {
            return .failed("Eine Export-Datei mit diesem Kind konnte nicht gelöscht werden (\(error.localizedDescription)). Es wurde sonst nichts gelöscht; bitte erneut versuchen.")
        }
        let wasLive = live?.id == id
        // P-03 (audit 2026-12-06): a wipe that did not reach disk is a
        // failed erasure. It used to be ignored, and the erasure reported
        // success while the child's live rows stayed and reloaded at the
        // next launch. Stops BEFORE the enrolment record and the archive
        // go, so the child is still listed and the action can be re-run.
        if wasLive, let failure = live?.wipe() {
            return .failed("Die laufenden Daten dieses Kindes konnten nicht vom Gerät gelöscht werden (\(failure)). Das Kind steht weiter in der Liste; bitte Speicherplatz prüfen und erneut versuchen.")
        }
        setCompletion.forget(participantId: id)
        do {
            try await enrolmentLog.erase(participantId: id)
        } catch {
            return .failed("Der Einschreibe-Eintrag dieses Kindes konnte nicht gelöscht werden (\(error.localizedDescription)). Das Kind steht weiter in der Liste; bitte erneut versuchen.")
        }
        do {
            try archive.erase(participantId: id)
        } catch {
            return .failed("Das Archiv dieses Kindes konnte nicht vollständig gelöscht werden (\(error.localizedDescription)). Das Kind steht weiter in der Liste; bitte erneut versuchen.")
        }
        withdrawals.recordWithdrawal(arm: withdrawnArm)
        return .erased(exportsRemoved: exportsRemoved, wasLive: wasLive)
    }
}

/// The proctor's text for a withdrawal (parent area, German). Kept out of
/// the view so a test can read it.
enum WithdrawalCopy {
    static let title = "Teilnahme widerrufen / Daten löschen"

    static let explanation = "Wenn die Eltern die Einwilligung widerrufen: das Kind über seine Teilnehmer-ID auswählen und löschen. Gelöscht werden sein Archiv, sein Einschreibe-Eintrag und, beim aktuellen Kind, seine laufenden Daten. Gespeicherte Sammel-Exporte, die das Kind enthalten, werden ebenfalls gelöscht — danach einen neuen Sammel-Export ziehen. Exporte, die das Gerät schon verlassen haben, kann die App nicht löschen. Übrig bleibt nur die Anzahl der Widerrufe je Klanggruppe, ohne ID, Zeitpunkt oder Buchstaben."

    static let confirmTitle = "Daten dieses Kindes endgültig löschen?"

    static func confirmMessage(for candidate: TracingViewModel.WithdrawalCandidate) -> String {
        var text = "Teilnehmer-ID \(candidate.id.uuidString)"
        if candidate.isLive {
            text += " ist das Kind, das gerade auf dem Gerät eingeschrieben ist. Danach ist niemand eingeschrieben; für das nächste Kind „Nächstes Kind“ wählen."
        } else {
            text += "."
        }
        return text + " Alle Daten dieses Kindes werden vom Gerät gelöscht. Das lässt sich nicht rückgängig machen."
    }

    static func message(for outcome: ParticipantErasure.Outcome) -> String {
        switch outcome {
        case .erased(let exportsRemoved, let wasLive):
            var text = "Die Daten des Kindes wurden gelöscht."
            if exportsRemoved > 0 {
                text += " \(exportsRemoved) gespeicherte(r) Export(e) mit diesem Kind wurde(n) ebenfalls gelöscht — bitte einen neuen Sammel-Export ziehen."
            }
            if wasLive {
                text += " Es ist jetzt kein Kind eingeschrieben."
            }
            return text
        case .unknownID:
            return "Diese ID ist auf diesem Gerät nicht (mehr) vorhanden. Es wurde nichts gelöscht."
        case .failed(let message):
            return message
        }
    }
}
