// AssignmentDecisionTests.swift
// PrimaeNativeTests
//
// Direct tests for the arm/subset decisions behind a restore, the research
// dashboard's per-arm tally and the withdrawal picker (lane COVGAP3,
// 2026-12-13): `TracingViewModel.recordedAssignment(for:)`
// (`RecordedAssignment` / `AssignmentConflict`), `assignmentTally`
// (`AssignmentTally`) and `withdrawalCandidates` (`WithdrawalCandidate`).
// `ParticipantHandoverFixTests` already pins the lost-record restore, the
// two-arm refusal and the once-per-child tally; these pin the branches it
// does not reach: the record beating the rows, comparison rows ignored, a
// subset conflict, unusable subsets ignored, the live child's rows, the
// unknown/fallback tally cells, and the picker's order and dates.
//
// Every test runs in its own `UserDefaults.standard` domain
// (`.isolatedDefaults`), so the `ParticipantStore` keys a live child needs
// are set there and never reach another suite.

import Foundation
import Testing
@testable import PrimaeNative

@MainActor
private enum Assign {
    static func row(arm: PilotAudioCondition, subset: String?,
                    comparison: String? = nil) -> PhaseSessionRecord {
        PhaseSessionRecord(letter: "F", phase: "freeWrite", completed: true, score: 0.5,
                           schedulerPriority: 0, audioCondition: arm, trainedSubset: subset,
                           comparisonConfiguration: comparison)
    }

    static func sealed(_ id: UUID, enrolledAt: Date? = Date(), rows: [PhaseSessionRecord]) -> ArchivedParticipant {
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords = rows
        return ArchivedParticipant(participantId: id, enrolledAt: enrolledAt, archivedAt: Date(),
                                   snapshot: snap, progress: [:], rawTraces: [])
    }

    static func record(_ id: UUID, arm: PilotAudioCondition, subset: String,
                       at: Date? = Date()) -> EnrolmentRecord {
        EnrolmentRecord(participantId: id, enrolledAt: at, audioCondition: arm,
                        trainedSubset: subset, protocolRevision: StudyProtocol.revision)
    }

    static func vm(archive: StubParticipantArchive? = nil,
                   log: StubEnrolmentLog? = nil,
                   dashboard: ParentDashboardStoring? = nil,
                   enrolled: Bool = false) -> TracingViewModel {
        var deps = TracingDependencies.stub
            .with(studyMode: true)
            .with(participantArchive: archive ?? StubParticipantArchive())
            .with(participantEnrolled: enrolled)
        if let dashboard { deps = deps.with(dashboardStore: dashboard) }
        deps.enrolmentLog = log ?? StubEnrolmentLog()
        return TracingViewModel(deps)
    }

    static func temp() -> URL {
        let u = FileManager.default.temporaryDirectory
            .appendingPathComponent("COVGAP3-ASSIGN-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

@Suite(.isolatedDefaults) @MainActor struct RecordedAssignmentTests {

    /// Mutation: skip the enrolment-record branch → the rows' phoneme/FIL
    /// win → RED.
    @Test("the enrolment record wins over the child's rows")
    func recordBeatsRows() {
        let x = UUID()
        let archive = StubParticipantArchive(), log = StubEnrolmentLog()
        archive.archive(Assign.sealed(x, rows: [Assign.row(arm: .phoneme, subset: "FIL")]))
        log.append(Assign.record(x, arm: .spatial, subset: "AFI"))
        let result = Assign.vm(archive: archive, log: log).recordedAssignment(for: x)
        #expect(result == .success(.init(arm: .spatial, subset: TrainedLetterSubset(rawValue: "AFI"))),
                "\(result)")
    }

    /// Mutation: drop the `comparisonConfiguration == nil` filter → the
    /// comparison row's silent arm makes two arms → refused → RED.
    @Test("comparison-run rows are not read: their arm cannot conflict with the pilot rows")
    func comparisonRowsIgnored() {
        let x = UUID()
        let archive = StubParticipantArchive()
        archive.archive(Assign.sealed(x, rows: [
            Assign.row(arm: .phoneme, subset: "AFI"),
            Assign.row(arm: .silent, subset: "FIL", comparison: "audioArmCycle"),
        ]))
        let result = Assign.vm(archive: archive).recordedAssignment(for: x)
        #expect(result == .success(.init(arm: .phoneme, subset: TrainedLetterSubset(rawValue: "AFI"))),
                "\(result)")
    }

    /// Mutation: drop `subsets.count <= 1` from the guard → restored with
    /// one of the two subsets → RED.
    @Test("pilot rows in one arm but two subsets are refused, naming both subsets")
    func subsetConflictRefused() {
        let x = UUID()
        let archive = StubParticipantArchive()
        archive.archive(Assign.sealed(x, rows: [Assign.row(arm: .phoneme, subset: "AFI")]))
        archive.archive(Assign.sealed(x, rows: [Assign.row(arm: .phoneme, subset: "FIL")]))
        guard case .failure(let conflict) = Assign.vm(archive: archive).recordedAssignment(for: x) else {
            Issue.record("two subsets restored without a refusal"); return
        }
        #expect(conflict.message.contains("nicht eindeutig"))
        #expect(conflict.message.contains("Buchstaben: AFI, FIL"), "\(conflict.message)")
    }

    /// Mutation: read an unparsable subset as `.allFive` instead of none —
    /// it conflicts with AFI → refused → RED.
    @Test("a row with no subset or an unknown subset string names no subset")
    func unusableSubsetsIgnored() {
        let x = UUID()
        let archive = StubParticipantArchive()
        archive.archive(Assign.sealed(x, rows: [
            Assign.row(arm: .silent, subset: nil),
            Assign.row(arm: .silent, subset: "XYZ"),
            Assign.row(arm: .silent, subset: "AFI"),
        ]))
        let result = Assign.vm(archive: archive).recordedAssignment(for: x)
        #expect(result == .success(.init(arm: .silent, subset: TrainedLetterSubset(rawValue: "AFI"))),
                "\(result)")
    }

    /// Mutation: fall back to `PilotAudioCondition.assign(participantId:)`
    /// when no row names an arm → RED.
    @Test("no record and no rows: nothing recorded on either axis (keep the UUID derivation)")
    func nothingRecorded() {
        #expect(Assign.vm().recordedAssignment(for: UUID()) == .success(.init(arm: nil, subset: nil)))
    }

    /// Mutation: drop the live-rows append → (nil, nil) → RED.
    @Test("the live child's own rows count when the id is the device's enrolled id — and only then")
    func liveRowsCountOnlyForTheLiveId() async throws {
        let dir = Assign.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let dash = JSONParentDashboardStore(fileURL: dir.appendingPathComponent("dash.json"),
                                            failureCenter: PersistenceFailureCenter())
        let live = ParticipantStore.participantId
        dash.recordPhaseSession(letter: "F", phase: "freeWrite", completed: true, score: 0.7, schedulerPriority: 0,
                                condition: .threePhase, audioCondition: .silent, assessment: nil,
                                recognition: nil, trainedSubset: "AIM", probe: nil)
        let vm = Assign.vm(dashboard: dash, enrolled: true)
        #expect(vm.recordedAssignment(for: live)
                    == .success(.init(arm: .silent, subset: TrainedLetterSubset(rawValue: "AIM"))))
        #expect(vm.recordedAssignment(for: UUID()) == .success(.init(arm: nil, subset: nil)),
                "the live store's rows were attributed to another child")
        // Not enrolled: the live store's rows belong to nobody.
        let unenrolled = Assign.vm(dashboard: dash, enrolled: false)
        #expect(unenrolled.recordedAssignment(for: live) == .success(.init(arm: nil, subset: nil)))
        await dash.flush()
    }
}

@Suite(.isolatedDefaults) @MainActor struct AssignmentTallyTests {

    /// Mutation: count an unknown arm under `.phoneme` → RED.
    @Test("a child whose rows conflict counts as unknown on both axes; a sealed child with no rows likewise")
    func conflictAndEmptyAreUnknown() {
        let x = UUID(), y = UUID()
        let archive = StubParticipantArchive()
        archive.archive(Assign.sealed(x, rows: [Assign.row(arm: .phoneme, subset: "AFI")]))
        archive.archive(Assign.sealed(x, rows: [Assign.row(arm: .silent, subset: "AFI")]))
        archive.archive(Assign.sealed(y, rows: []))
        let tally = Assign.vm(archive: archive).assignmentTally
        #expect(tally == TracingViewModel.AssignmentTally(children: 2, arms: [:], subsets: [:],
                                                         unknownArm: 2, unknownSubset: 2), "\(tally)")
    }

    /// Mutation: drop the live-child fallback (`arm ?? audioCondition`) →
    /// unknown → RED.
    @Test("the live child with no record and no rows counts under the assignment applied now")
    func liveChildFallsBackToTheAppliedAssignment() {
        _ = ParticipantStore.participantId
        let vm = Assign.vm(enrolled: true)
        let tally = vm.assignmentTally
        #expect(tally == TracingViewModel.AssignmentTally(children: 1, arms: [vm.audioCondition: 1],
                                                         subsets: [vm.trainedSubset.rawValue: 1],
                                                         unknownArm: 0, unknownSubset: 0), "\(tally)")
    }

    @Test("an enrolment record counts under its own arm and subset, not the device's applied assignment")
    func recordCountsUnderItsOwnAssignment() {
        let log = StubEnrolmentLog()
        let vm = Assign.vm(log: log)
        let other = PilotAudioCondition.allCases.first { $0 != vm.audioCondition }!
        let otherSubset = TrainedLetterSubset.allSubsets.first { $0 != vm.trainedSubset }!
        log.append(Assign.record(UUID(), arm: other, subset: otherSubset.rawValue))
        let tally = vm.assignmentTally
        #expect(tally == TracingViewModel.AssignmentTally(children: 1, arms: [other: 1],
                                                         subsets: [otherSubset.rawValue: 1],
                                                         unknownArm: 0, unknownSubset: 0), "\(tally)")
    }
}

@Suite(.isolatedDefaults) @MainActor struct WithdrawalCandidateTests {

    /// Mutation: read the archive's date before the log's → `a` sorts
    /// first → RED.
    @Test("the picker lists oldest enrolment first, dates from the log before the archive, undated last by id")
    func orderAndDates() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let t1 = t0.addingTimeInterval(3600), t2 = t0.addingTimeInterval(7200)
        let a = UUID(), b = UUID()
        let n1 = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
        let n2 = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!
        let archive = StubParticipantArchive(), log = StubEnrolmentLog()
        archive.archive(Assign.sealed(a, enrolledAt: t0, rows: []))   // log says t2
        log.append(Assign.record(a, arm: .phoneme, subset: "AFI", at: t2))
        archive.archive(Assign.sealed(b, enrolledAt: t1, rows: []))
        archive.archive(Assign.sealed(n2, enrolledAt: nil, rows: []))
        archive.archive(Assign.sealed(n1, enrolledAt: nil, rows: []))
        let list = Assign.vm(archive: archive, log: log).withdrawalCandidates
        #expect(list == [
            .init(id: b, enrolledAt: t1, isLive: false),
            .init(id: a, enrolledAt: t2, isLive: false),
            .init(id: n1, enrolledAt: nil, isLive: false),
            .init(id: n2, enrolledAt: nil, isLive: false),
        ], "\(list)")
    }

    /// Mutation: drop the `ParticipantStore.enrolledAt` fallback → nil → RED.
    @Test("the live child with no record or seal is listed, marked live, with the device's enrolment time")
    func liveChildListed() {
        let live = ParticipantStore.participantId
        ParticipantStore.isEnrolled = true
        let at = ParticipantStore.enrolledAt
        #expect(at != nil, "precondition: enrolling stamps the time")
        let list = Assign.vm(enrolled: true).withdrawalCandidates
        #expect(list == [.init(id: live, enrolledAt: at, isLive: true)], "\(list)")
    }

    /// Mutation: drop `guard participantEnrolled` in
    /// `liveParticipantForErasure` → the un-enrolled id is listed → RED.
    @Test("not enrolled: the device's id is not a candidate")
    func unenrolledDeviceIdNotListed() {
        _ = ParticipantStore.participantId
        #expect(Assign.vm(enrolled: false).withdrawalCandidates.isEmpty)
    }
}
