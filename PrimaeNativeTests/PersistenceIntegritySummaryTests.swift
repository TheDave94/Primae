// PersistenceIntegritySummaryTests.swift
// COVGAP4 (2026-12-14): `PersistenceFailureCenter.integritySummary` and
// `PersistenceIntegritySummary.headline`, the parent area's data-integrity
// block (R-055/R-056). It surfaces in `ResearchDashboardView` only; the
// export does not carry it (no reader of `failures`/`notices` outside the
// parent area).
//
// `PersistenceFailureReplayTests.noticeIsVisibleButNotBlocking` already
// pins nil-while-clean, "1 Datenhinweis" and the joined form with one of
// each. Not pinned until now: a summary with failures and NO notices (the
// presence guard), the plural, and that the summary carries the lines
// themselves, in order, per kind. Every test uses its own center, never
// `.shared`.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct PersistenceIntegritySummaryTests {

    private func error(_ text: String) -> NSError {
        NSError(domain: "t", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }

    /// Mutation: in `integritySummary`, guard on the notices alone → a
    /// write failure with no notice shows no integrity block at all → RED.
    @Test("write failures alone produce a summary, headlined by their count with no notice part")
    func failuresAloneAreSummarised() throws {
        let center = PersistenceFailureCenter()
        center.reportFailure(store: "ProgressStore", error: error("disk full"))
        center.reportFailure(store: "EnrolmentLog", error: error("read-only volume"))
        let summary = try #require(center.integritySummary, "two write failures and no integrity block")
        #expect(summary.headline == "2 Speicherfehler")
        #expect(summary.failures == ["ProgressStore: disk full", "EnrolmentLog: read-only volume"],
                "the lines behind the count, in the order they were reported")
        #expect(summary.notices.isEmpty)
    }

    /// Mutation: drop the plural suffix in `headline` → "3 Datenhinweis" → RED.
    @Test("several notices are counted in the plural; one is singular")
    func noticePlural() throws {
        let center = PersistenceFailureCenter()
        center.reportNotice(store: "ParticipantArchiveStore", message: "a.json was undecodable")
        #expect(center.integritySummary?.headline == "1 Datenhinweis")
        center.reportNotice(store: "ParentDashboardStore", message: "2 rows dropped")
        center.reportNotice(store: "RawTraceStore", message: "cap evicted 1")
        let summary = try #require(center.integritySummary)
        #expect(summary.headline == "3 Datenhinweise")
        #expect(summary.failures.isEmpty)
        #expect(summary.notices == ["ParticipantArchiveStore: a.json was undecodable",
                                    "ParentDashboardStore: 2 rows dropped",
                                    "RawTraceStore: cap evicted 1"])
    }

    @Test("failures come first in the headline whatever order the reports arrived in; equal reports give equal summaries")
    func headlineOrderAndIdentity() throws {
        let a = PersistenceFailureCenter(), b = PersistenceFailureCenter()
        a.reportNotice(store: "S", message: "n1")
        a.reportNotice(store: "S", message: "n2")
        a.reportFailure(store: "F", error: error("e"))
        b.reportNotice(store: "S", message: "n1")
        b.reportNotice(store: "S", message: "n2")
        b.reportFailure(store: "F", error: error("e"))
        let sa = try #require(a.integritySummary)
        #expect(sa.headline == "1 Speicherfehler · 2 Datenhinweise")
        #expect(sa == b.integritySummary)
        b.reportNotice(store: "S", message: "n3")
        #expect(sa != b.integritySummary, "a further notice is a different summary")
    }
}
