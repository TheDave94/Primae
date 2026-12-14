// ParticipantRestoreResultTests.swift
// PrimaeNativeTests
//
// Lane COVGAP9 (2026-12-14): `TracingViewModel.restoreParticipant` returns
// five outcomes. `.restored`, `.unknownID` and `.assignmentConflict` were
// pinned (ParticipantIdentityDurabilityTests, ParticipantHandoverFixTests);
// `.invalidID`, the input trimming, and both `.sealFailed` branches (the
// seal refused, R-050; the wipe refused, P-03) were not. Each is a refusal
// that must leave the device's identity untouched.
//
// `.isolatedDefaults` gives every test its own `UserDefaults.standard`, so
// the `ParticipantStore` keys these tests read and write are their own.

import Foundation
import Testing
@testable import PrimaeNative

/// An archive whose seal never reaches the disk.
private final class RefusingArchive: ParticipantArchiving {
    struct Refused: Error {}
    private(set) var attempts = 0
    var archivedParticipants: [ArchivedParticipant] { [] }
    func archive(_ record: ArchivedParticipant) throws { attempts += 1; throw Refused() }
    func erase(participantId: UUID) throws {}
}

@Suite(.isolatedDefaults) @MainActor struct ParticipantRestoreResultTests {

    private let known = UUID(uuidString: "00000000-0000-0000-0000-00000000C092")!

    /// An enrolment log that knows `known`, so the restore reaches the seal.
    private func log() -> StubEnrolmentLog {
        let log = StubEnrolmentLog()
        log.append(EnrolmentRecord(participantId: known, enrolledAt: Date(timeIntervalSince1970: 1_793_000_000),
                                   audioCondition: .spatial, trainedSubset: "FIL",
                                   protocolRevision: StudyProtocol.revision))
        return log
    }

    private func vm(dashboard: ParentDashboardStoring? = nil,
                    archive: ParticipantArchiving? = nil) -> TracingViewModel {
        var deps = TracingDependencies.stub.with(studyMode: true)
        deps.dashboardStore = dashboard ?? StubDashboardStore()
        deps.participantArchive = archive ?? StubParticipantArchive()
        deps.enrolmentLog = log()
        return TracingViewModel(deps)
    }

    private func tempURL(_ tag: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("COVGAP9-\(tag)-\(UUID().uuidString).json")
    }

    private func recordRow(_ dashboard: ParentDashboardStoring) {
        dashboard.recordPhaseSession(letter: "F", phase: "freeWrite", completed: true, score: 0.6,
                                     schedulerPriority: 0, condition: .threePhase)
    }

    /// Mutation: return `.unknownID` for an unparseable string → RED.
    @Test("text that is not a UUID is refused as invalidID and changes nothing",
          arguments: ["", "not-a-uuid", "00000000-0000-0000-0000-00000000C09"])
    func invalidText(_ text: String) {
        let vm = vm()
        let before = ParticipantStore.participantId
        #expect(vm.restoreParticipant(uuidString: text) == .invalidID)
        #expect(ParticipantStore.participantId == before)
        #expect(!vm.participantIdentityChanged)
    }

    /// Mutation: drop `.trimmingCharacters(in: .whitespacesAndNewlines)` →
    /// `.invalidID` → RED.
    @Test("a known id pasted with surrounding whitespace and a newline is restored")
    func pastedIdIsTrimmed() {
        let vm = vm()
        #expect(vm.restoreParticipant(uuidString: "  \(known.uuidString)\n") == .restored(known))
        #expect(ParticipantStore.participantId == known)
    }

    /// Mutation: in `restoreParticipant`, ignore `sealOutgoingParticipant()`'s
    /// result → `.restored` → RED.
    @Test("a live child whose seal is refused is not replaced: sealFailed with the proctor text")
    func refusedSeal() throws {
        let url = tempURL("dash")
        defer { try? FileManager.default.removeItem(at: url) }
        let dashboard = JSONParentDashboardStore(fileURL: url, failureCenter: PersistenceFailureCenter())
        recordRow(dashboard)   // the live child did something, so it must be sealed first
        let archive = RefusingArchive()
        let vm = vm(dashboard: dashboard, archive: archive)
        let live = ParticipantStore.participantId

        let result = vm.restoreParticipant(uuidString: known.uuidString)

        #expect(result == .sealFailed(TracingViewModel.participantSealFailureMessage), "\(result)")
        #expect(archive.attempts == 1, "precondition: the seal was attempted")
        #expect(ParticipantStore.participantId == live, "a refused seal switched the identity")
        #expect(dashboard.snapshot.phaseSessionRecords.contains { $0.letter == "F" }, "the live child was wiped")
        #expect(!vm.participantIdentityChanged, "a refused restore blocked the session")
    }

    /// Mutation: in `restoreParticipant`, ignore `wipeLiveParticipantState()`'s
    /// result → `.restored` → RED.
    @Test("a live child whose wipe is refused is not replaced: sealFailed naming the store")
    func refusedWipe() throws {
        let url = tempURL("refusing")
        defer { try? FileManager.default.removeItem(at: url) }
        // A future schema: the store refuses every write (P-03's rig).
        try Data(#"{"letterStats":{},"sessionDurations":[],"phaseSessionRecords":[],"schemaVersion":99}"#.utf8)
            .write(to: url)
        let dashboard = JSONParentDashboardStore(fileURL: url, failureCenter: PersistenceFailureCenter())
        #expect(dashboard.writeRefusal != nil, "precondition: the dashboard refuses writes")
        recordRow(dashboard)
        let archive = StubParticipantArchive()
        let vm = vm(dashboard: dashboard, archive: archive)
        let live = ParticipantStore.participantId

        let result = vm.restoreParticipant(uuidString: known.uuidString)

        guard case .sealFailed(let message) = result else {
            Issue.record("a refused wipe was not reported: \(result)"); return
        }
        #expect(message.contains("ParentDashboardStore"), "\(message)")
        #expect(message.contains("kein neues Kind"), "\(message)")
        #expect(archive.archivedParticipants.contains { $0.participantId == live }, "precondition: sealed first")
        #expect(ParticipantStore.participantId == live, "a refused wipe switched the identity")
        // Not asserted: `participantIdentityChanged`. The wipe has already
        // discarded the in-memory trial state when its disk write is refused,
        // so tracing stays blocked until the relaunch, exactly as after a
        // refused wipe in `resetForNewParticipant` (P-03).
    }
}
