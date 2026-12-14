// ParticipantErasureOutcomeTests.swift
// COVGAP4 (2026-12-14): the two `ParticipantErasure.Outcome.failed` paths
// `ParticipantErasureTests` does not reach, and the proctor text the caller
// (`ResearchDashboardView`) records for `.unknownID` and `.failed`.
//
// Already pinned elsewhere (not repeated): `.erased` (archived and live),
// `.unknownID`, `.failed` from the archive delete and from a live wipe that
// did not land (`ParticipantErasureTests`). Not pinned until now: a failed
// EXPORT delete (step 1, before anything else goes) and a failed ENROLMENT
// RECORD delete (after the ledger, before the archive). Each must report
// `.failed`, leave the child listed and uncounted, and let a re-run finish.
//
// Real stores over a scratch directory and a private UserDefaults suite;
// nothing here touches the app's own Application Support or keys.

import Testing
import Foundation
@testable import PrimaeNative

@MainActor
@Suite(.isolatedDefaults) struct ParticipantErasureOutcomeTests {

    private struct Rig {
        let root: URL
        let archiveDir: URL, enrolDir: URL, tmpDir: URL, exportsDir: URL
        let archive: JSONParticipantArchiveStore
        let log: JSONEnrolmentLog
        let ledger: UserDefaultsSetCompletionLedger
        let tally: UserDefaultsWithdrawalTally
        let defaults: UserDefaults
        let suite: String
        let child: UUID
        func erasure(log: EnrolmentLogging? = nil) -> ParticipantErasure {
            ParticipantErasure(archive: archive, enrolmentLog: log ?? self.log, setCompletion: ledger,
                               withdrawals: tally, exportDirectories: [tmpDir, exportsDir])
        }
    }

    /// One archived child (one sealed session, phoneme rows), enrolled in
    /// the SPATIAL arm, its set marked complete, one export copy in tmp/.
    private func makeRig(_ name: String) async throws -> Rig {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("erasure-outcome-\(name)-\(UUID().uuidString)", isDirectory: true)
        let archiveDir = root.appendingPathComponent("ParticipantArchive", isDirectory: true)
        let enrolDir = root.appendingPathComponent("Enrolments", isDirectory: true)
        let tmpDir = root.appendingPathComponent("tmp", isDirectory: true)
        let exportsDir = root.appendingPathComponent("Exports", isDirectory: true)
        for d in [archiveDir, enrolDir, tmpDir, exportsDir] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        let child = UUID()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let center = PersistenceFailureCenter()
        var snapshot = DashboardSnapshot()
        snapshot.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "F", phase: "guided", completed: true, score: 0.5, schedulerPriority: 0,
            audioCondition: .phoneme, recordedAt: t0.addingTimeInterval(30)))
        var progress = LetterProgress(); progress.completionCount = 1
        try JSONParticipantArchiveStore(directoryURL: archiveDir, failureCenter: center)
            .archive(ArchivedParticipant(participantId: child, enrolledAt: t0,
                                         archivedAt: t0.addingTimeInterval(600), snapshot: snapshot,
                                         progress: ["F": progress], rawTraces: []))
        let seedLog = JSONEnrolmentLog(directoryURL: enrolDir, failureCenter: center)
        seedLog.append(EnrolmentRecord(participantId: child, enrolledAt: t0, audioCondition: .spatial,
                                       trainedSubset: TrainedLetterSubset.allSubsets[0].rawValue,
                                       protocolRevision: 1))
        await seedLog.flush()
        try Data("# participantId=\(child.uuidString)\n".utf8)
            .write(to: tmpDir.appendingPathComponent("primae_progress_ALL_a.csv"))
        let suite = "erasure-outcome-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let ledger = UserDefaultsSetCompletionLedger(defaults: defaults)
        ledger.markSetComplete(for: child)
        return Rig(root: root, archiveDir: archiveDir, enrolDir: enrolDir, tmpDir: tmpDir, exportsDir: exportsDir,
                   archive: JSONParticipantArchiveStore(directoryURL: archiveDir, failureCenter: center),
                   log: JSONEnrolmentLog(directoryURL: enrolDir, failureCenter: center),
                   ledger: ledger, tally: UserDefaultsWithdrawalTally(defaults: defaults),
                   defaults: defaults, suite: suite, child: child)
    }

    private func tearDown(_ rig: Rig) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rig.tmpDir.path)
        try? FileManager.default.removeItem(at: rig.root)
        rig.defaults.removePersistentDomain(forName: rig.suite)
    }

    /// Mutation: in `ParticipantErasure.erase`, swallow the export delete's
    /// error (`(try? removeExports(…)) ?? 0`) → the erasure goes on and
    /// reports `.erased` while a copy naming the child is still on disk → RED.
    @Test("a failed export delete is a failed erasure, and nothing else of the child is touched")
    func failedExportDeleteChangesNothingElse() async throws {
        let rig = try await makeRig("export"); defer { tearDown(rig) }
        // A directory the process may read but not delete from.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rig.tmpDir.path)

        let outcome = await rig.erasure().erase(rig.child, live: nil)

        guard case .failed(let message) = outcome else {
            Issue.record("a copy naming the child could not be deleted, yet the erasure reported \(outcome)")
            return
        }
        #expect(message.contains("Export-Datei"), "the proctor is told what failed: \(message)")
        #expect(message.contains("sonst nichts gelöscht"), "and that nothing else went: \(message)")
        #expect(FileManager.default.fileExists(atPath: rig.tmpDir.appendingPathComponent("primae_progress_ALL_a.csv").path))
        #expect(rig.erasure().knownIDs(live: nil).contains(rig.child), "still listed")
        #expect(rig.archive.archivedParticipants.contains { $0.participantId == rig.child }, "archive untouched")
        #expect(rig.log.enrolments.contains { $0.participantId == rig.child }, "enrolment record untouched")
        #expect(rig.ledger.isSetComplete(for: rig.child), "ledger untouched: step 1 failed, nothing after it ran")
        #expect(rig.tally.withdrawalCounts == .none, "not counted")

        // Once the copy can go, a re-run completes and counts once.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rig.tmpDir.path)
        #expect(await rig.erasure().erase(rig.child, live: nil) == .erased(exportsRemoved: 1, wasLive: false))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(spatial: 1))
    }

    /// Mutation: in `ParticipantErasure.erase`, swallow the enrolment
    /// record's error (`try? await enrolmentLog.erase(…)`) → the archive is
    /// erased and the withdrawal counted while the record is still on disk
    /// → RED.
    @Test("a failed enrolment-record delete is a failed erasure; the archive stays, the child stays listed and uncounted")
    func failedEnrolmentDeleteKeepsChildListed() async throws {
        let rig = try await makeRig("enrol"); defer { tearDown(rig) }
        let refusing = RefusingEnrolmentLog(wrapping: rig.log)

        let outcome = await rig.erasure(log: refusing).erase(rig.child, live: nil)

        guard case .failed(let message) = outcome else {
            Issue.record("the enrolment record could not be deleted, yet the erasure reported \(outcome)")
            return
        }
        #expect(refusing.eraseAttempts == 1)
        #expect(message.contains("Einschreibe-Eintrag"), "the proctor is told what failed: \(message)")
        #expect(message.contains("weiter in der Liste"), "and that the child is still listed: \(message)")
        #expect(rig.erasure().knownIDs(live: nil).contains(rig.child), "still listed")
        #expect(rig.log.enrolments.contains { $0.participantId == rig.child }, "the record stays")
        #expect(rig.archive.archivedParticipants.contains { $0.participantId == rig.child },
                "the archive goes after the record, so it must still be there")
        #expect(rig.tally.withdrawalCounts == .none, "not counted")

        // A re-run with the real log completes; the record still names the
        // spatial arm, so the count lands there (R-133).
        #expect(await rig.erasure().erase(rig.child, live: nil) == .erased(exportsRemoved: 0, wasLive: false))
        #expect(!rig.erasure().knownIDs(live: nil).contains(rig.child))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(spatial: 1))
    }

    /// Mutation: in `WithdrawalCopy.message(for:)`, return a fixed text for
    /// `.failed` instead of its message → the proctor loses what failed → RED.
    @Test("the caller shows the failure's own message verbatim, and says nothing was erased for an unknown id")
    func proctorTextPerOutcome() {
        let failure = "Der Einschreibe-Eintrag dieses Kindes konnte nicht gelöscht werden (x)."
        #expect(WithdrawalCopy.message(for: .failed(failure)) == failure)
        let unknown = WithdrawalCopy.message(for: .unknownID)
        #expect(unknown.contains("nicht (mehr) vorhanden"), "\(unknown)")
        #expect(unknown.contains("nichts gelöscht"), "\(unknown)")
        let erased = WithdrawalCopy.message(for: .erased(exportsRemoved: 0, wasLive: false))
        #expect(erased == "Die Daten des Kindes wurden gelöscht.", "no export or live sentence when neither applies: \(erased)")
        #expect(WithdrawalCopy.message(for: .erased(exportsRemoved: 1, wasLive: false)).contains("1 gespeicherte"))
        #expect(!WithdrawalCopy.message(for: .erased(exportsRemoved: 1, wasLive: false)).contains("kein Kind eingeschrieben"))
    }
}

/// The real log, except that `erase` throws: a record delete that failed.
@MainActor
private final class RefusingEnrolmentLog: EnrolmentLogging {
    struct Refused: Error {}
    let inner: JSONEnrolmentLog
    private(set) var eraseAttempts = 0
    init(wrapping inner: JSONEnrolmentLog) { self.inner = inner }
    func append(_ record: EnrolmentRecord) { inner.append(record) }
    func remove(participantId: UUID) { inner.remove(participantId: participantId) }
    func erase(participantId: UUID) async throws { eraseAttempts += 1; throw Refused() }
    var enrolments: [EnrolmentRecord] { inner.enrolments }
    func flush() async { await inner.flush() }
}
