// ExportHelperDecisionTests.swift
// PrimaeNativeTests
//
// Direct tests for export helpers no test reached on the branch that
// decides (lane COVGAP3, 2026-12-13):
//   - `StrokeTempoMedian`, which writes the `strokeGapMedianSeconds`
//     column: the only existing reach (`StrokeEnvelopeTests`) fed it three
//     already-sorted gaps, so neither the sort nor the even-count branch
//     was observed;
//   - `PreparedCombinedExport` (`prepareCombinedExport` / `encodedBytes`):
//     the off-main test compares two exports built by the SAME preparation,
//     so a wrong separator or extension would agree with itself;
//   - the combined JSON's omissions: `ThesisMetrics` writes no key (not
//     `null`) for a dimension without data, and an `EnrolmentJSON` without
//     a build stamp writes `"build": {}`.
// The other combined-JSON helper types are reached elsewhere — see the
// lane report (R27ExportTests, ParticipantErasureTests).

import Foundation
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct StrokeTempoMedianTests {

    /// Mutation: return 0 for a single gap → RED.
    @Test("one gap is its own median")
    func one() { #expect(StrokeTempoMedian.of([0.7]) == 0.7) }

    /// Mutation: drop `.sorted()` → 0.3 → RED.
    @Test("an odd count, unsorted: the middle value after sorting")
    func oddUnsorted() { #expect(StrokeTempoMedian.of([1.3, 0.3, 0.9]) == 0.9) }

    /// Mutation: even branch returns `s[n / 2]` → 1.0 → RED.
    @Test("an even count, unsorted: the mean of the two middle values")
    func evenUnsorted() {
        #expect(StrokeTempoMedian.of([1.0, 0.25, 2.0, 0.75]) == 0.875)
        #expect(StrokeTempoMedian.of([0.5, 0.25]) == 0.375)
    }

    @Test("ties are values like any other")
    func ties() { #expect(StrokeTempoMedian.of([0.4, 1.0, 0.4]) == 0.4) }

    /// The tracker never asks for the median of nothing: an empty phase
    /// writes an empty cell (nil), not 0. Mutation: `openGaps.isEmpty ? 0`
    /// → RED. (Dropping the guard would trap on the empty array.)
    @Test("a phase with no stroke gaps exports no median")
    func emptyPhaseHasNoMedian() {
        var tr = PhaseDeliveryTracker()
        tr.beginLetter(in: .guided, counters: LifecycleCounters(), environment: EnvironmentStamp())
        let d = tr.delivery(for: .guided, counters: LifecycleCounters(), outputRouteNow: nil)
        #expect(d?.strokeGaps == 0)
        #expect(d?.strokeGapMedianSeconds == nil)
    }

    @Test("the tracker passes an even, unsorted set of gaps through the median")
    func trackerEvenGaps() {
        var tr = PhaseDeliveryTracker()
        tr.beginLetter(in: .guided, counters: LifecycleCounters(), environment: EnvironmentStamp())
        for g in [1.5, 0.5, 1.0, 0.75] { tr.noteGap(g) }
        let d = tr.delivery(for: .guided, counters: LifecycleCounters(), outputRouteNow: nil)
        #expect(d?.strokeGaps == 4)
        #expect(d?.strokeGapMedianSeconds == 0.875)
    }
}

@Suite(.isolatedDefaults) @MainActor struct PreparedCombinedExportTests {

    private let a = UUID(), b = UUID()

    private var sources: [ParticipantExportSource] {
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords = [PhaseSessionRecord(letter: "F", phase: "freeWrite", completed: true,
                                                       score: 0.5, schedulerPriority: 0)]
        // `a` twice (a restored child's two blocks): still two children.
        return [a, b, a].map {
            ParticipantExportSource(snapshot: snap, participantId: $0, progress: [:], rawTraces: [], enrolledAt: nil)
        }
    }

    /// Mutation: swap the TSV separator for "," → RED. (The filename
    /// asserts also pin the extension and the distinct-child count.)
    @Test("each format: the ALL filename with its own extension and the distinct-child count, and that format's bytes")
    func eachFormat() throws {
        let src = sources
        let expected: [(DashboardExportFormat, String, Data)] = [
            (.csv, "csv", ParentDashboardExporter.combinedDelimitedData(participants: src, separator: ",")),
            (.tsv, "tsv", ParentDashboardExporter.combinedDelimitedData(participants: src, separator: "\t")),
            (.json, "json", try ParentDashboardExporter.combinedJSONData(participants: src)),
        ]
        for (format, ext, bytes) in expected {
            let prepared = ParentDashboardExporter.prepareCombinedExport(participants: src, format: format)
            #expect(prepared.filename.hasPrefix("primae_progress_ALL_"), "\(prepared.filename)")
            #expect(prepared.filename.hasSuffix("_all2.\(ext)"), "\(format): \(prepared.filename)")
            #expect(try ParentDashboardExporter.encodedBytes(prepared) == bytes, "\(format): bytes differ")
        }
    }

    /// Mutation: write under a different name than `prepared.filename` → RED.
    @Test("writePrepared writes the prepared bytes under the prepared filename")
    func writePrepared() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("COVGAP3-PREP-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let prepared = ParentDashboardExporter.prepareCombinedExport(participants: sources, format: .tsv)
        let url = try ParentDashboardExporter.writePrepared(prepared, to: dir)
        #expect(url.lastPathComponent == prepared.filename)
        #expect(try Data(contentsOf: url) == ParentDashboardExporter.encodedBytes(prepared))
    }
}

@Suite(.isolatedDefaults) @MainActor struct CombinedJSONOmissionTests {

    /// Mutation: `encode` instead of `encodeIfPresent` in `ThesisMetrics`
    /// → four `null` keys → RED.
    @Test("a child with no assessed freeWrite: thesisMetrics is an empty object, no null keys")
    func thesisMetricsOmitsAbsentDimensions() throws {
        let src = ParticipantExportSource(snapshot: DashboardSnapshot(), participantId: UUID(),
                                          progress: [:], rawTraces: [], enrolledAt: nil)
        let data = try ParentDashboardExporter.combinedJSONData(participants: [src])
        let arr = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let metrics = try #require(arr.first?["thesisMetrics"] as? [String: Any])
        #expect(metrics.isEmpty, "\(metrics)")
        #expect(!String(decoding: data, as: UTF8.self).contains("null"))
    }

    /// Mutation: always zip `buildFields(e.build)` → a map of empty cells → RED.
    @Test("an enrolment record without a build stamp exports \"build\": {}")
    func enrolmentWithoutBuildHasEmptyBuild() throws {
        let rec = EnrolmentRecord(participantId: UUID(), enrolledAt: nil, audioCondition: .silent,
                                  trainedSubset: "AIM", protocolRevision: StudyProtocol.revision)
        let data = try ParentDashboardExporter.combinedJSONData(participants: [], enrolments: [rec])
        let arr = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let row = try #require((arr.last?["enrolments"] as? [[String: Any]])?.first)
        #expect((row["build"] as? [String: String])?.isEmpty == true, "\(String(describing: row["build"]))")
        #expect((row["environment"] as? [String: String])?.isEmpty == true)
        #expect(row["enrolledAt"] == nil, "a nil enrolment time writes no key")
    }
}
