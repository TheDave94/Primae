// LetterRepositoryValidationTests.swift
// PrimaeNativeTests
//
// COVGAP5 (2026-12-14). Three types in `LetterRepository` had no direct test:
//
// - `LeanLetterStrokes` (private): the launch-load decode. It decides which
//   keys a bundled `strokes.json` MUST carry (`letter`, `checkpointRadius`,
//   `strokes`); a file missing one is not a letter.
// - `ValidationIssue`: the verdict a rejected file gets. It reaches the
//   caller only when NO letter loaded, as `.partialLoad(loaded: 0, issues:)`
//   with the text `"<letter>: <message>"` — a study session refuses on that
//   (`loadBundledLettersOnly`, D1). When at least one letter loads, the
//   issues are only logged, EXCEPT a rejected uppercase study letter, which
//   fails the study load as `.studyLettersRejected` (COVGAP7, pinned here).
// - `BakeMeta` (private): the decode of `Letters/<Weight>/_meta.json` for the
//   font-hash check. Its verdict is log-only; what IS observable through the
//   resource seam is whether the meta decoded: only a decoded meta makes the
//   check look up `Fonts/<lastPathComponent of fontPath>`.
//
// Everything goes through `LetterRepository.init(resources:cache:weight:)`
// and a fixture provider; no global is touched.

import Testing
import Foundation
@testable import PrimaeNative

/// A throwaway resource tree; records every `resourceURL(for:)` lookup.
private final class ValidationFixtureProvider: LetterResourceProviding {
    let bundle: Bundle = .main
    var searchBundles: [Bundle] { [bundle] }
    let root: URL
    nonisolated(unsafe) var lookups: [String] = []

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RepoValidation-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func write(_ object: Any, to relativePath: String) {
        let url = root.appendingPathComponent(relativePath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            try? data.write(to: url)
        }
    }

    func writeRaw(_ data: Data, to relativePath: String) {
        let url = root.appendingPathComponent(relativePath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    func allResourceURLs() -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) else { return [] }
        return e.compactMap { $0 as? URL }.filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    func resourceURL(for relativePath: String) -> URL? {
        lookups.append(relativePath)
        let url = root.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

@Suite(.isolatedDefaults) struct LetterRepositoryValidationTests {

    /// A complete, valid stroke file for `name`.
    private static func strokes(_ name: String) -> [String: Any] {
        [
            "letter": name,
            "checkpointRadius": 0.1,
            "strokes": [["id": 1, "checkpoints": [["x": 0.1, "y": 0.5], ["x": 0.9, "y": 0.5]]]]
        ]
    }

    private static func load(_ provider: ValidationFixtureProvider)
        -> Result<[LetterAsset], LetterRepositoryError> {
        LetterRepository(resources: provider, cache: NullLetterCache(), weight: .regular)
            .loadBundledLettersOnly()
    }

    // MARK: LeanLetterStrokes + ValidationIssue

    @Test("the complete fixture loads, so the rejections below are about the missing key alone")
    func completeFileLoads() throws {
        let provider = ValidationFixtureProvider()
        provider.write(Self.strokes("A"), to: "Letters/Regular/A/strokes.json")
        let letters = try Self.load(provider).get()
        #expect(letters.map(\.name) == ["A"])
        #expect(letters.first?.strokes.checkpointRadius == 0.1)
    }

    @Test("a strokes.json missing a required key is rejected as Invalid stroke JSON",
          arguments: ["letter", "checkpointRadius", "strokes"])
    func missingRequiredKeyIsRejected(key: String) {
        let provider = ValidationFixtureProvider()
        var json = Self.strokes("A")
        json.removeValue(forKey: key)
        provider.write(json, to: "Letters/Regular/A/strokes.json")
        #expect(Self.load(provider)
                == .failure(.partialLoad(loaded: 0, issues: [
                    "A: Invalid stroke JSON (Letters/Regular/A/strokes.json)"])),
                "without \(key): \(Self.load(provider))")
    }

    @Test("a strokes.json that is not JSON gets the same verdict, one issue per file, naming its letter")
    func unparseableFilesAreRejectedOneEach() {
        let provider = ValidationFixtureProvider()
        provider.writeRaw(Data("not json".utf8), to: "Letters/Regular/A/strokes.json")
        provider.writeRaw(Data("{".utf8), to: "Letters/Regular/b_l/strokes.json")
        guard case .failure(.partialLoad(let loaded, let issues)) = Self.load(provider) else {
            Issue.record("expected a partial load, got \(Self.load(provider))")
            return
        }
        #expect(loaded == 0)
        // COVGAP7: the issue names the letter as the picker shows it (`b`
        // for the `b_l` folder) and keeps the file; it used to read
        // "strokes.json: Invalid stroke JSON" for every letter.
        #expect(issues.sorted() == ["A: Invalid stroke JSON (Letters/Regular/A/strokes.json)",
                                    "b: Invalid stroke JSON (Letters/Regular/b_l/strokes.json)"],
                "\(issues)")
    }

    @Test("one rejected file does not cost the valid letters beside it")
    func validLettersSurviveARejectedNeighbour() throws {
        let provider = ValidationFixtureProvider()
        provider.write(Self.strokes("A"), to: "Letters/Regular/A/strokes.json")
        var broken = Self.strokes("B")
        broken.removeValue(forKey: "strokes")
        provider.write(broken, to: "Letters/Regular/B/strokes.json")
        #expect(try Self.load(provider).get().map(\.name) == ["A"])
    }

    // MARK: A rejected study letter (COVGAP7)

    @Test("a rejected uppercase study letter fails the study load although the others loaded",
          arguments: TrainedLetterSubset.studyLetters)
    func rejectedStudyLetterFailsTheLoad(letter: String) {
        let provider = ValidationFixtureProvider()
        for other in ["B", "K"] { provider.write(Self.strokes(other), to: "Letters/Regular/\(other)/strokes.json") }
        provider.writeRaw(Data("{".utf8), to: "Letters/Regular/\(letter)/strokes.json")
        #expect(Self.load(provider) == .failure(.studyLettersRejected([letter])),
                "\(Self.load(provider))")
    }

    @Test("every rejected study letter is named, sorted")
    func everyRejectedStudyLetterIsNamed() {
        let provider = ValidationFixtureProvider()
        provider.write(Self.strokes("A"), to: "Letters/Regular/A/strokes.json")
        provider.writeRaw(Data("{".utf8), to: "Letters/Regular/M/strokes.json")
        var broken = Self.strokes("F")
        broken.removeValue(forKey: "checkpointRadius")
        provider.write(broken, to: "Letters/Regular/F/strokes.json")
        #expect(Self.load(provider) == .failure(.studyLettersRejected(["F", "M"])),
                "\(Self.load(provider))")
    }

    @Test("a rejected lowercase form or a letter outside the study set does not fail the load",
          arguments: ["m_l", "a_l", "B", "Ä"])
    func otherRejectionsDoNotFailTheLoad(folder: String) throws {
        let provider = ValidationFixtureProvider()
        provider.write(Self.strokes("A"), to: "Letters/Regular/A/strokes.json")
        provider.writeRaw(Data("{".utf8), to: "Letters/Regular/\(folder)/strokes.json")
        #expect(try Self.load(provider).get().map(\.name) == ["A"])
    }

    @Test("a bundle with no stroke file at all is noAssetsFound, not a partial load")
    func emptyBundleIsNoAssets() {
        let provider = ValidationFixtureProvider()
        #expect(Self.load(provider) == .failure(.noAssetsFound))
    }

    // MARK: BakeMeta

    @Test("a decoded _meta.json makes the check look up the font by its file name")
    func decodedMetaLooksUpTheFont() {
        let provider = ValidationFixtureProvider()
        provider.write(["fontPath": "/build/fonts/Primae-Regular.otf", "fontSha256": "00"],
                       to: "Letters/Regular/_meta.json")
        LetterRepository.verifyBakeMetadata(resources: provider)
        #expect(provider.lookups.contains("Fonts/Primae-Regular.otf"),
                "lookups: \(provider.lookups)")
        #expect(!provider.lookups.contains { $0.hasPrefix("Fonts/") && $0 != "Fonts/Primae-Regular.otf" },
                "lookups: \(provider.lookups)")
    }

    @Test("a _meta.json missing a required key is not decoded, so no font is looked up",
          arguments: ["fontPath", "fontSha256"])
    func incompleteMetaIsSkipped(key: String) {
        let provider = ValidationFixtureProvider()
        var meta = ["fontPath": "/build/fonts/Primae-Regular.otf", "fontSha256": "00"]
        meta.removeValue(forKey: key)
        provider.write(meta, to: "Letters/Regular/_meta.json")
        LetterRepository.verifyBakeMetadata(resources: provider)
        #expect(provider.lookups.contains("Letters/Regular/_meta.json"), "lookups: \(provider.lookups)")
        #expect(!provider.lookups.contains { $0.hasPrefix("Fonts/") },
                "without \(key) the meta still decoded: \(provider.lookups)")
    }
}
