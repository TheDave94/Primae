// AUDIT R-082 — the study-build letter load never reaches
// `BundleLetterResourceProvider.resourceURL(for:)`'s last-resort enumerator.
//
// M11, measured on the iPad 2026-11-30 (Release-Study, instrumented build):
// before the fix every launch made 112 last-resort passes, all for
// `Letters/Regular/<letter>/strokes_variant.json`, all resolving nil — the
// variant check asked `resourceURL(for:)` twice per letter, and only F, H
// and k ship a variant file. The fix reads the answer from the enumeration
// the load already holds. This suite pins both halves: zero last-resort
// passes, and the same letters carrying a variant as before.
//
// Runs against the REAL provider on the REAL bundle. Under test the app
// bundle also holds the harness's own copies of the letter resources
// (CLAUDE.md, Test Infrastructure finding 3), so nothing here counts files
// or letters; it asserts on presence and on the last-resort hook only.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct LetterRepositoryLastResortTests {

    private final class Recorder {
        var paths: [String] = []
    }

    private static func load(_ recorder: Recorder) throws -> [LetterAsset] {
        let provider = BundleLetterResourceProvider(
            onLastResortLookup: { recorder.paths.append($0) })
        let repo = LetterRepository(resources: provider, weight: .regular)
        let letters = try repo.loadBundledLettersOnly().get()
        // `loadBundledLettersOnly` runs the bake-metadata check once per
        // process, so another test may already have spent it: drive the
        // same lookups directly.
        LetterRepository.verifyBakeMetadata(resources: provider)
        return letters
    }

    @Test("a study-build load makes no last-resort lookup")
    func studyLoadNeverReachesLastResort() throws {
        let recorder = Recorder()
        let letters = try Self.load(recorder)
        for letter in TrainedLetterSubset.studyLetters {
            #expect(letters.contains { $0.name == letter },
                    "study letter \(letter) did not load from the bundle")
        }
        #expect(recorder.paths.isEmpty,
                "\(recorder.paths.count) last-resort enumerator passes: \(Array(Set(recorder.paths)).sorted().prefix(5))")
    }

    @Test("the letters with a variant file are exactly F, H and k")
    func variantLettersUnchanged() throws {
        let letters = try Self.load(Recorder())
        let withVariant = Set(letters.filter { $0.variants == ["variant"] }.map(\.id))
        #expect(withVariant == ["F", "H", "k_l"],
                "letters with a strokes_variant.json: \(withVariant.sorted())")
        let other = letters.filter { $0.variants != nil && $0.variants != ["variant"] }
        #expect(other.isEmpty, "unexpected variants: \(other.map { "\($0.id)=\(String(describing: $0.variants))" })")
    }
}
