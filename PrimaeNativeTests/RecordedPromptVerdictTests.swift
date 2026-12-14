// RecordedPromptVerdictTests.swift
// COVGAP4 (2026-12-14): the `RecordedPromptSet.Verdict` decisions that
// `RecordedPromptSetTests.verdicts` and `FinalTestRulesTests.
// refusalNamesTheNewTakes` do not reach.
//
// Reached there (mutation-checked in this lane): `.ok` for the bundled set,
// `.missing` for a hole, `.corrupt` for changed bytes and for an unreadable
// manifest. Not reached: a take that is present but UNREADABLE (no set id),
// above all when the manifest is unreadable too — two nils that must not
// compare equal and pass as `.ok` — and the proctor text for a `.corrupt`
// with either side unknown. An extra file in Prompts/ is no decision: the
// verdict hashes the seven required keys only.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct RecordedPromptVerdictTests {

    /// Mutation: in `verify`, accept `actual == expected` without unwrapping
    /// `actual` (`if actual == expected { return .ok(actual ?? "") }`) →
    /// nothing readable at all passes as a reviewed set → RED.
    @Test("nothing readable, manifest included, is corrupt — two unknown ids are not a match")
    func unreadableEverythingIsNotOk() {
        let verdict = RecordedPromptSet.verify(read: { _ in nil })
        #expect(verdict == .corrupt(actual: nil, expected: nil), "\(verdict)")
        #expect(RecordedPromptSet.refusal(for: verdict) != nil, "a session must not start on it")
    }

    @Test("a take present but unreadable is corrupt with no actual id, against the manifest's id")
    func unreadableTakeAgainstManifest() throws {
        let expected = try #require(RecordedPromptSet.manifestSetId(), "MANIFEST.json is not bundled")
        let verdict = RecordedPromptSet.verify(read: {
            $0.lastPathComponent == "celebration.mp3" ? nil : try? Data(contentsOf: $0)
        })
        #expect(verdict == .corrupt(actual: nil, expected: expected), "\(verdict)")
    }

    /// Mutation: drop the `?? "unlesbar"` / `?? "unbekannt"` fallbacks in
    /// `dashboardText` (or swap them) → RED.
    @Test("the dashboard and the refusal name an unknown side as unreadable / unknown")
    func corruptTextWithUnknownSides() {
        #expect(RecordedPromptSet.dashboardText(.corrupt(actual: nil, expected: "rec:kiki:abc"))
                == "VERÄNDERT – Satz unlesbar, geprüft rec:kiki:abc")
        #expect(RecordedPromptSet.dashboardText(.corrupt(actual: "rec:kiki:def", expected: nil))
                == "VERÄNDERT – Satz rec:kiki:def, geprüft unbekannt")
        let refusal = RecordedPromptSet.refusal(for: .corrupt(actual: nil, expected: nil)) ?? ""
        #expect(refusal.contains("gefundener Satz unlesbar, erwartet unbekannt"), "\(refusal)")
        #expect(refusal.contains("neu installieren"), "\(refusal)")
    }
}
