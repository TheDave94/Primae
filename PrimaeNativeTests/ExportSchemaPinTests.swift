// ExportSchemaPinTests.swift
// PrimaeNativeTests
//
// Lane COVGAP9 (2026-12-14): direct tests for the export decisions no test
// reached.
//   - `SnapshotWithMetrics`, one participant's JSON object: every other
//     reach read one or two keys (`participantId`, `phaseSessionRecords`,
//     `droppedPreEnrolmentRows`, `rawTraces`), so a dropped or renamed
//     `enrolledAt`, `letterProgress` or `letterStats` stayed green, and no
//     test read a populated `thesisMetrics` from the JSON (only the CSV's
//     metric lines), so a swapped dimension stayed green too.
//   - `ExportError`: neither case was ever thrown by a test.
// The enrolment block's types (`EnrolmentBlockJSON`, `SetAsideJSON`,
// `WithdrawalsByArmJSON`, `CombinedJSONElement`) are pinned by
// R27ExportTests and ParticipantErasureTests (mutation receipts in the lane
// report).

import Foundation
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct ExportParticipantObjectTests {

    private let pid = UUID(uuidString: "00000000-0000-0000-0000-00000000C091")!
    private let t0 = Date(timeIntervalSince1970: 1_793_300_000)

    private func source() -> ParticipantExportSource {
        var snap = DashboardSnapshot()
        snap.letterStats["A"] = LetterAccuracyStat(letter: "A", accuracySamples: [0.8])
        snap.phaseSessionRecords = [
            PhaseSessionRecord(letter: "A", phase: "freeWrite", completed: true, score: 0.5, schedulerPriority: 0.5,
                               condition: .threePhase, audioCondition: .phoneme,
                               recordedAt: t0.addingTimeInterval(60),
                               // Four DIFFERENT values, so a swapped dimension is visible.
                               assessment: WritingAssessment(formAccuracy: 0.125, tempoConsistency: 0.25,
                                                             pressureControl: 0.375, rhythmScore: 0.5),
                               studyMode: true)
        ]
        var progress = LetterProgress()
        progress.completionCount = 3
        return ParticipantExportSource(snapshot: snap, participantId: pid, progress: ["A": progress],
                                       rawTraces: [], enrolledAt: t0)
    }

    private func participantObject() throws -> [String: Any] {
        let data = try ParentDashboardExporter.combinedJSONData(participants: [source()])
        let arr = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(arr.count == 1)
        return try #require(arr.first)
    }

    /// Mutation: rename `letterProgress` (or drop any field) → RED.
    @Test("a participant object carries exactly the nine documented keys")
    func keySet() throws {
        let obj = try participantObject()
        #expect(Set(obj.keys) == ["participantId", "enrolledAt", "letterStats", "sessionDurations",
                                  "phaseSessionRecords", "letterProgress", "rawTraces", "thesisMetrics",
                                  "droppedPreEnrolmentRows"], "\(obj.keys.sorted())")
    }

    /// Mutation: `self.enrolledAt = nil` in `SnapshotWithMetrics.init` → RED.
    @Test("enrolledAt is the enrolment instant the rows were filtered against, as an ISO timestamp")
    func enrolledAtIsWritten() throws {
        let obj = try participantObject()
        #expect(obj["enrolledAt"] as? String == ParentDashboardExporter.isoTimestamp(t0),
                "\(String(describing: obj["enrolledAt"]))")
    }

    /// Mutation: `letterProgress = [:]` → RED.
    @Test("letterProgress and letterStats carry the child's per-letter entries")
    func perLetterEntries() throws {
        let obj = try participantObject()
        let progress = try #require(obj["letterProgress"] as? [String: Any])
        #expect((progress["A"] as? [String: Any])?["completionCount"] as? Int == 3, "\(progress)")
        let stats = try #require(obj["letterStats"] as? [String: Any])
        #expect(Set(stats.keys) == ["A"], "\(stats.keys.sorted())")
    }

    /// Mutation: swap `averageFormAccuracy` and `averageRhythmScore` in
    /// `ThesisMetrics`' init call → RED.
    @Test("thesisMetrics writes each Schreibmotorik dimension under its own key")
    func thesisMetricsKeys() throws {
        let obj = try participantObject()
        let metrics = try #require(obj["thesisMetrics"] as? [String: Double])
        #expect(metrics == ["averageFormAccuracy": 0.125, "averageTempoConsistency": 0.25,
                            "averagePressureControl": 0.375, "averageRhythmScore": 0.5], "\(metrics)")
    }
}

/// A value whose encoding always fails: no export value does.
private struct UnencodableValue: Encodable {
    struct Refused: Error {}
    func encode(to encoder: Encoder) throws { throw Refused() }
}

@Suite(.isolatedDefaults) @MainActor struct ExportErrorTests {

    /// A directory that does not exist, so an atomic write into it fails.
    private func missingDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("COVGAP9-missing-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("nested", isDirectory: true)
    }

    private func isWriteFailed(_ error: ExportError) -> Bool {
        if case .writeFailed(let detail) = error { return !detail.isEmpty }
        return false
    }

    /// Mutation: in `exportFileURL`, `try? data.write(…)` instead of the
    /// do/catch → a URL to a file that does not exist → RED.
    @Test("the per-child export into a directory that does not exist throws writeFailed")
    func perChildWriteFails() {
        do {
            let url = try ParentDashboardExporter.exportFileURL(from: DashboardSnapshot(), format: .json,
                                                                tempDirectory: missingDirectory())
            Issue.record("no error; returned \(url.path), which exists: \(FileManager.default.fileExists(atPath: url.path))")
        } catch {
            #expect(isWriteFailed(error), "\(error)")
        }
    }

    /// Mutation: in `writePrepared`, `try? data.write(…)` → RED.
    @Test("the combined export into a directory that does not exist throws writeFailed, for every format",
          arguments: [DashboardExportFormat.csv, .tsv, .json])
    func combinedWriteFails(format: DashboardExportFormat) {
        do {
            let url = try ParentDashboardExporter.combinedExportFileURL(participants: [], format: format,
                                                                        tempDirectory: missingDirectory())
            Issue.record("no error; returned \(url.path)")
        } catch {
            #expect(isWriteFailed(error), "\(error)")
        }
    }

    /// Mutation: in `encodedJSON`, `throw ExportError.writeFailed(…)` in the
    /// catch → RED.
    @Test("a value the encoder refuses throws encodingFailed")
    func encodingFails() {
        do {
            let data = try ParentDashboardExporter.encodedJSON(UnencodableValue())
            Issue.record("no error; \(data.count) bytes")
        } catch {
            guard case .encodingFailed(let detail) = error else {
                Issue.record("wrong case: \(error)"); return
            }
            #expect(!detail.isEmpty)
        }
    }
}
