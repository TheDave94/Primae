// LetterKnowledgeUITests.swift
// PrimaeUITests
//
// Protocol r40, on the device: a newly enrolled child gets the
// letter-knowledge task before anything else, in every arm; the proctor's
// marks and the end control finish it; and the combined export
// (`primae_progress_ALL_…`, read through the DEBUG geometry hook, which runs
// the real exporter over the real export sources) carries one row per study
// letter for the ARCHIVED child and the CURRENT one.
//
// Screenshots of the task screen, the marks and the end control are attached
// (`lk-<arm>-…`) for the proctor-facing look.

import XCTest

final class LetterKnowledgeUITests: XCTestCase {

    override func setUpWithError() throws { continueAfterFailure = true }

    @MainActor func testTaskAndExportPhoneme() { run(arm: "phoneme") }
    @MainActor func testTaskAndExportSpatial() { run(arm: "spatial") }
    @MainActor func testTaskAndExportSilent()  { run(arm: "silent") }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    static let header = "letterKnowledge,letter,tilePosition,tapped,tapOrder,tapOffsetSeconds,judgement,taskStartedAt,taskEndedAt,skipped,protocolRevision"

    /// The export's task blocks (header + five rows each) for children whose
    /// task started at or after `since` and has ended. The device keeps the
    /// children archived by earlier runs, and the combined export carries
    /// all of them, so this run's children are found by their own start
    /// time (the runner and the app share the iPad's clock).
    static func blocks(_ rows: [String], since: Date) -> [[String]] {
        var all: [[String]] = []
        for r in rows {
            if r == header { all.append([r]) } else if !all.isEmpty { all[all.count - 1].append(r) }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return all.filter { block in
            guard block.count == 6 else { return false }
            let f = block[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 11, let start = iso.date(from: f[7]), !f[8].isEmpty else { return false }
            return start >= since.addingTimeInterval(-1)
        }
    }

    @MainActor private func run(arm: String) {
        let t0 = Date()
        let app = XCUIApplication.primaeUnderTest()
        app.launchArguments += [
            LetterTracer.launchArgument,
            "-de.flamingistan.primae.audioConditionOverride", arm,
        ]
        app.launch()

        // Child 1.
        guard app.enrolNextChildViaRail() else { return XCTFail("[\(arm)] child 1 must be enrolled") }
        // The proctor's "new child ready" toast must show over the task, which
        // is where enrolment now lands (it showed only over the canvas).
        XCTAssertTrue(app.descendants(matching: .any)["newChildReadyToast"].waitForExistence(timeout: 5),
                      "[\(arm)] the ready toast must confirm the enrolment over the task screen")
        let task = app.descendants(matching: .any)["letterKnowledgeTask"]
        XCTAssertTrue(task.waitForExistence(timeout: 10), "[\(arm)] the task must come first")
        let tiles = ["A", "F", "I", "L", "M"].map { app.descendants(matching: .any)["letterKnowledgeTile-\($0)"] }
        XCTAssertTrue(tiles.allSatisfy { $0.waitForExistence(timeout: 5) }, "[\(arm)] all five tiles must be shown")
        XCTAssertFalse(app.descendants(matching: .any)["letterKnowledgeMarkCorrect"].exists,
                       "[\(arm)] the marks must not show before a tap")
        // A child who taps nothing can be ended: the end control is there from the start.
        XCTAssertTrue(app.descendants(matching: .any)["letterKnowledgeEnd"].exists,
                      "[\(arm)] the end control must be there while no tile is tapped")
        shot(app, "lk-\(arm)-1-tiles")
        app.descendants(matching: .any)["letterKnowledgeTile-A"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["letterKnowledgeMarkCorrect"].waitForExistence(timeout: 5),
                      "[\(arm)] the marks must show after a tap")
        XCTAssertFalse(app.descendants(matching: .any)["letterKnowledgeEnd"].exists,
                       "[\(arm)] the end control must wait for the tapped tile's mark")
        shot(app, "lk-\(arm)-2-marks")
        guard LetterKnowledgeFlow.complete(app) else { return }

        var last: TracingHookSnapshot?
        guard let s1 = LetterTracer.waitForSnapshot(app, timeout: 15, last: &last, where: {
            Self.blocks($0.letterKnowledgeRows ?? [], since: t0).count == 1
        }) else {
            return XCTFail("[\(arm)] the export never carried child 1's task: \(last?.letterKnowledgeRows ?? [])")
        }
        XCTAssertTrue(s1.parked, "[\(arm)] the first letter must still wait parked after the task")
        shot(app, "lk-\(arm)-3-after")
        let rows1 = Self.blocks(s1.letterKnowledgeRows ?? [], since: t0)[0]
        XCTAssertEqual(rows1.first, Self.header)
        XCTAssertTrue(rows1.contains { $0.hasPrefix("letterKnowledge,A,") && $0.contains(",true,1,") && $0.contains(",correct,") },
                      "[\(arm)] A: \(rows1)")
        XCTAssertTrue(rows1.contains { $0.hasPrefix("letterKnowledge,M,") && $0.contains(",true,2,") && $0.contains(",noName,") },
                      "[\(arm)] M: \(rows1)")
        for l in ["F", "I", "L"] {
            XCTAssertTrue(rows1.contains { $0.hasPrefix("letterKnowledge,\(l),") && $0.contains(",false,,,notTapped,") },
                          "[\(arm)] \(l) must be notTapped: \(rows1)")
        }
        XCTAssertTrue(rows1.dropFirst().allSatisfy { $0.hasSuffix(",false,40") }, "[\(arm)] skipped/revision: \(rows1)")

        // Child 2: child 1 is sealed by the task alone, and both reach the export.
        guard app.enrolNextChildViaRail() else { return XCTFail("[\(arm)] child 2 must be enrolled") }
        guard LetterKnowledgeFlow.complete(app) else { return }
        guard let s2 = LetterTracer.waitForSnapshot(app, timeout: 15, last: &last, where: {
            Self.blocks($0.letterKnowledgeRows ?? [], since: t0).count == 2
        }) else {
            return XCTFail("[\(arm)] the export must carry the archived and the current child: \(last?.letterKnowledgeRows ?? [])")
        }
        let both = Self.blocks(s2.letterKnowledgeRows ?? [], since: t0)
        XCTAssertEqual(both[0], rows1, "[\(arm)] the archived child 1 must be exported unchanged after child 2 came")
        XCTAssertNotEqual(both[1], rows1, "[\(arm)] child 2 must be a block of its own")
    }
}
