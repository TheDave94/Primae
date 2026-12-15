// LetterKnowledgeTaskTests.swift
// PrimaeNativeTests
//
// Protocol r40 (David 2026-12-14): "the 5 study letters and I will judge if
// they said the right letter name. Also this comes before anything else".
//
// PINNED: the tile order (fixed per child from UUID bytes 12/13, a true
// permutation of the five study letters, shuffled across children); the
// record's rules (first tap numbers a tile, re-judging, the end needs every
// tapped tile judged, untapped tiles end as notTapped, the skip is kept);
// the gate (training cannot start while the task is due; a child with rows
// or a sealed block is exempt); that a child who did only the task is a
// participant (sealed, exported) and one who was only SHOWN it is not; and
// that the task reaches the combined export for archived AND current
// children, CSV and JSON.
//
// HERMETIC: temp-file stores; `UserDefaults.standard` is the per-test domain
// of `.isolatedDefaults`.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.serialized, .isolatedDefaults) @MainActor struct LetterKnowledgeTaskTests {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Tile order

    @Test("the tile order is a permutation of the five study letters, fixed per child")
    func tileOrderIsAFixedPermutation() {
        for _ in 0..<50 {
            let id = UUID()
            let order = LetterKnowledgeTask.tileOrder(participantId: id)
            #expect(order.sorted() == ["A", "F", "I", "L", "M"], "not a permutation: \(order)")
            #expect(LetterKnowledgeTask.tileOrder(participantId: id) == order, "the order changed for one child")
        }
    }

    @Test("the tile order is read from UUID bytes 12 and 13 and from no byte any assignment uses")
    func tileOrderUsesItsOwnBytes() {
        // Bytes 12/13 = 0x0000 -> index 0 -> the study order itself; = 0x0077
        // (119) -> the last permutation, the study order reversed.
        let zero = UUID(uuid: (0,0,0,0, 0,0,0x40,0, 0x80,0,0,0, 0x00,0x00,0,0))
        #expect(LetterKnowledgeTask.tileOrder(participantId: zero) == ["A", "F", "I", "L", "M"])
        let last = UUID(uuid: (0,0,0,0, 0,0,0x40,0, 0x80,0,0,0, 0x00,0x77,0,0))
        #expect(LetterKnowledgeTask.tileOrder(participantId: last) == ["M", "L", "I", "F", "A"])
        // Moving byte 0, 9 or 15 (the thesis arm, the trained subset, the
        // audio arm) does not move the tiles: the task is independent of them.
        let moved = UUID(uuid: (0xFF,0,0,0, 0,0,0x40,0, 0x80,0xFF,0,0, 0x00,0x77,0,0xFF))
        #expect(LetterKnowledgeTask.tileOrder(participantId: moved) == ["M", "L", "I", "F", "A"])
        #expect(![0, 6, 8, 9, 15].contains(LetterKnowledgeTask.orderBytes.0))
        #expect(![0, 6, 8, 9, 15].contains(LetterKnowledgeTask.orderBytes.1))
    }

    @Test("children get different orders (all 120 reachable)")
    func ordersAreShuffledAcrossChildren() {
        var seen = Set<[String]>()
        for i in 0..<120 {
            let id = UUID(uuid: (0,0,0,0, 0,0,0x40,0, 0x80,0,0,0, 0, UInt8(i),0,0))
            seen.insert(LetterKnowledgeTask.tileOrder(participantId: id))
        }
        #expect(seen.count == 120, "only \(seen.count) of the 120 orders are reachable")
    }

    // MARK: - The record's rules

    private func fresh() -> LetterKnowledgeRecord {
        LetterKnowledgeRecord.start(participantId: UUID(uuid: (0,0,0,0, 0,0,0x40,0, 0x80,0,0,0, 0,0,0,0)),
                                    at: t0, protocolRevision: 40)
    }

    @Test("the first tap numbers a tile with its time; a repeat tap changes nothing")
    func tapNumbering() {
        var r = fresh()
        #expect(r.entries.map(\.tilePosition) == [1, 2, 3, 4, 5])
        r.tap("I", at: t0.addingTimeInterval(2.5))
        r.tap("A", at: t0.addingTimeInterval(4))
        r.tap("I", at: t0.addingTimeInterval(9))
        let i = r.entries.first { $0.letter == "I" }!
        let a = r.entries.first { $0.letter == "A" }!
        #expect(i.tapOrder == 1 && i.tapOffsetSeconds == 2.5)
        #expect(a.tapOrder == 2 && a.tapOffsetSeconds == 4)
        #expect(r.entries.filter(\.tapped).count == 2)
    }

    @Test("only a tapped tile can be judged; a re-judgement replaces; the end needs every tapped tile judged")
    func judgingAndEnding() {
        var r = fresh()
        let judgedUntapped = r.judge("F", .correct)
        #expect(!judgedUntapped, "an untapped tile was judged")
        #expect(r.canEnd, "a child who tapped nothing cannot be ended")
        r.tap("F", at: t0)
        #expect(!r.canEnd, "the task could end with an unjudged tap")
        let endedEarly = r.end(at: t0)
        #expect(!endedEarly, "the task ended with an unjudged tap")
        r.judge("F", .incorrect)
        r.judge("F", .correct)
        #expect(r.entries.first { $0.letter == "F" }?.judgement == .correct)
        let judgedNotTapped = r.judge("F", .notTapped)
        #expect(!judgedNotTapped, "notTapped is the end's value, not a judgement")
        let ended = r.end(at: t0.addingTimeInterval(30))
        #expect(ended)
        #expect(r.isFinished && r.endedAt == t0.addingTimeInterval(30) && !r.skipped)
        #expect(r.entries.filter { $0.letter != "F" }.allSatisfy { $0.judgement == .notTapped },
                "untapped tiles were not recorded as notTapped")
        let judgedAfterEnd = r.judge("F", .noName)
        #expect(!judgedAfterEnd, "a judgement changed after the end")
    }

    @Test("a skip keeps what was done and is recorded")
    func skipIsRecorded() {
        var r = fresh()
        r.tap("L", at: t0)
        r.skip(at: t0.addingTimeInterval(5))
        #expect(r.skipped && r.isFinished)
        #expect(r.entries.first { $0.letter == "L" }?.tapped == true)
        #expect(r.entries.first { $0.letter == "L" }?.judgement == nil)
        #expect(r.entries.filter { $0.letter != "L" }.allSatisfy { $0.judgement == .notTapped })
    }

    @Test("a task only shown is not activity; a tap, an end or a skip is")
    func activity() {
        var r = fresh()
        #expect(!r.isActivity)
        var tapped = r; tapped.tap("A", at: t0); #expect(tapped.isActivity)
        var ended = r; ended.end(at: t0); #expect(ended.isActivity)
        r.skip(at: t0); #expect(r.isActivity)
    }

    // MARK: - The gate (view model)

    private func studyVM(dashboard: ParentDashboardStoring? = nil,
                         archive: ParticipantArchiving? = nil,
                         required: Bool = true) -> TracingViewModel {
        var deps = TracingDependencies.stub.with(studyMode: true)
        deps.requiresLetterKnowledgeTask = required
        if let dashboard { deps = deps.with(dashboardStore: dashboard) }
        if let archive { deps = deps.with(participantArchive: archive) }
        let vm = TracingViewModel(deps)
        vm.letterKnowledgeNow = { [t0] in t0 }
        vm.refreshLetterKnowledgeGate()   // re-start the due task's clock on the pinned time
        return vm
    }

    private func tempDashboard() -> JSONParentDashboardStore {
        JSONParentDashboardStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("lk-\(UUID().uuidString).json"))
    }

    @Test("training cannot start while the task is due; it can once the proctor ends it")
    func gateHoldsTrainingUntilTheEnd() {
        let vm = studyVM(dashboard: tempDashboard())
        #expect(vm.letterKnowledgePending, "the task is not due for a fresh enrolled child")
        #expect(vm.launchParked, "precondition: the first letter waits parked")
        vm.startParkedLetter()
        #expect(vm.launchParked, "the parked letter started before the task ended")
        vm.nextLetter()
        #expect(vm.launchParked, "the chevron started training before the task ended")

        vm.letterKnowledgeTaskAppeared()
        let first = vm.letterKnowledge!.entries[0].letter
        vm.letterKnowledgeTileTapped(first)
        #expect(vm.letterKnowledgeFocus == first)
        vm.letterKnowledgeJudge(.noName)
        vm.endLetterKnowledgeTask()
        #expect(!vm.letterKnowledgePending, "the task is still due after the end")
        vm.startParkedLetter()
        #expect(!vm.launchParked, "training could not start after the task ended")
    }

    @Test("the proctor's skip lets training start and is recorded as skipped")
    func skipOpensTheGate() {
        let dashboard = tempDashboard()
        let vm = studyVM(dashboard: dashboard)
        vm.skipLetterKnowledgeTask()
        #expect(!vm.letterKnowledgePending)
        #expect(dashboard.snapshot.letterKnowledge?.skipped == true, "the skip was not stored")
        vm.startParkedLetter()
        #expect(!vm.launchParked)
    }

    @Test("a child who already has rows (trained before r40) is not sent back to the task")
    func childWithRowsIsExempt() {
        let dashboard = tempDashboard()
        dashboard.recordPhaseSession(letter: "A", phase: "observe", completed: true,
                                     score: 1, schedulerPriority: 0, condition: .threePhase)
        let vm = studyVM(dashboard: dashboard)
        #expect(!vm.letterKnowledgePending, "the task was put after training")
    }

    @Test("a relaunch part-way through the task resumes it with its taps and start time")
    func relaunchResumes() {
        let dashboard = tempDashboard()
        let vm = studyVM(dashboard: dashboard)
        vm.letterKnowledgeTaskAppeared()
        let letter = vm.letterKnowledge!.entries[2].letter
        vm.letterKnowledgeTileTapped(letter)
        let again = studyVM(dashboard: dashboard)
        #expect(again.letterKnowledgePending)
        #expect(again.letterKnowledge?.entries.first { $0.letter == letter }?.tapOrder == 1)
        #expect(again.letterKnowledge?.startedAt == t0)
    }

    @Test("a due task has its tiles without the screen's onAppear, after an enrolment too")
    func dueTaskHasTilesWithoutAppear() async {
        let dashboard = tempDashboard()
        let archiveDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lk-archive-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: archiveDir) }
        ParticipantStore.isEnrolled = true
        let vm = studyVM(dashboard: dashboard, archive: JSONParticipantArchiveStore(directoryURL: archiveDir))
        #expect(vm.letterKnowledge?.entries.count == 5, "a due task has no tiles at launch")
        #expect(dashboard.snapshot.letterKnowledge == nil, "a task only shown was stored")
        _ = vm.resetForNewParticipant()
        #expect(vm.letterKnowledgePending)
        #expect(vm.letterKnowledge?.entries.count == 5, "the next child's task has no tiles")
        #expect(vm.letterKnowledge?.participantId == ParticipantStore.participantId)
    }

    @Test("the unit-test fixture does not require the task (production does)")
    func fixtureOffProductionOn() {
        #expect(!TracingDependencies.stub.requiresLetterKnowledgeTask)
        #expect(!studyVM(required: false).letterKnowledgePending)
    }

    // MARK: - Participant, seal and export

    @Test("a child who did only the task is a participant; one who was only shown it is not")
    func didAnythingCountsTheTask() {
        var snapshot = DashboardSnapshot()
        #expect(!TracingViewModel.participantDidAnything(snapshot))
        var shown = fresh()
        snapshot.letterKnowledge = shown
        #expect(!TracingViewModel.participantDidAnything(snapshot), "a task only shown made a participant")
        shown.tap("A", at: t0)
        snapshot.letterKnowledge = shown
        #expect(TracingViewModel.participantDidAnything(snapshot), "a child who tapped a tile is not a participant")
    }

    @Test("a task-only child is sealed, and the task reaches the combined CSV and JSON for archived and current children")
    func taskReachesTheExportThroughTheSeal() async throws {
        let dashboard = tempDashboard()
        let archiveDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lk-archive-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: archiveDir) }
        let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
        ParticipantStore.isEnrolled = true
        let vm = studyVM(dashboard: dashboard, archive: archive)

        // Child 1: the task only.
        let child1 = ParticipantStore.participantId
        vm.letterKnowledgeTaskAppeared()
        let tapped = vm.letterKnowledge!.entries[1].letter
        vm.letterKnowledgeTileTapped(tapped)
        vm.letterKnowledgeJudge(.correct)
        vm.endLetterKnowledgeTask()
        let child2 = vm.resetForNewParticipant()
        await archive.flush()
        #expect(child2 != child1)
        let sealed = try #require(archive.archivedParticipants.first { $0.participantId == child1 },
                                  "a child who did only the task was not sealed")
        #expect(sealed.snapshot.letterKnowledge?.entries.first { $0.letter == tapped }?.judgement == .correct)
        #expect(vm.letterKnowledgePending, "the next child does not start with the task")

        // Child 2 (current): skipped.
        vm.skipLetterKnowledgeTask()
        let sources = vm.allParticipantExportSources
        #expect(sources.map(\.participantId) == [child1, child2],
                "the export sources are \(sources.map(\.participantId)), not the two children")

        let csv = String(decoding: ParentDashboardExporter.combinedDelimitedData(participants: sources, separator: ","),
                         as: UTF8.self)
        let header = LetterKnowledgeTask.columns.joined(separator: ",")
        #expect(csv.components(separatedBy: header).count - 1 == 2, "the CSV does not carry one task section per child")
        let rows = csv.components(separatedBy: "\n").filter { $0.hasPrefix("letterKnowledge,") && $0 != header }
        #expect(rows.count == 10, "expected five rows per child, got \(rows.count)")
        #expect(rows.contains { $0.hasPrefix("letterKnowledge,\(tapped),2,true,1,0.000,correct,") },
                "child 1's tapped tile is not exported: \(rows)")
        #expect(rows.filter { $0.hasSuffix(",true,40") }.count == 5, "child 2's skip is not exported as skipped")

        let json = try ParentDashboardExporter.combinedJSONData(participants: sources)
        let array = try #require(try JSONSerialization.jsonObject(with: json) as? [[String: Any]])
        #expect(array.count == 2)
        for child in array {
            let task = try #require(child["letterKnowledge"] as? [String: Any], "a JSON participant has no letterKnowledge")
            #expect((task["entries"] as? [Any])?.count == 5)
        }
    }

    @Test("a block without the task exports no task section")
    func noTaskNoSection() {
        var snapshot = DashboardSnapshot()
        snapshot.phaseSessionRecords = []
        let id = UUID()
        let csv = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: [ParticipantExportSource(snapshot: snapshot, participantId: id, progress: [:],
                                                   rawTraces: [], enrolledAt: nil)], separator: ","), as: UTF8.self)
        #expect(!csv.contains("letterKnowledge"))
        // A record that names another child is not written into this block.
        var other = fresh()
        other.tap("A", at: t0)
        snapshot.letterKnowledge = other
        let csv2 = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: [ParticipantExportSource(snapshot: snapshot, participantId: id, progress: [:],
                                                   rawTraces: [], enrolledAt: nil)], separator: ","), as: UTF8.self)
        #expect(!csv2.contains("letterKnowledge"), "another child's task was written into this block")
    }

    @Test("the task survives the store's round trip, and a pre-r40 file loads without one")
    func storeRoundTrip() throws {
        var snapshot = DashboardSnapshot()
        var r = fresh(); r.tap("M", at: t0); r.judge("M", .incorrect)
        snapshot.letterKnowledge = r
        let data = try JSONEncoder().encode(snapshot)
        let back = try JSONDecoder().decode(DashboardSnapshot.self, from: data)
        #expect(back.letterKnowledge == r)
        let legacy = try JSONDecoder().decode(DashboardSnapshot.self,
                                              from: Data(#"{"letterStats":{},"sessionDurations":[],"phaseSessionRecords":[]}"#.utf8))
        #expect(legacy.letterKnowledge == nil)
    }
}
