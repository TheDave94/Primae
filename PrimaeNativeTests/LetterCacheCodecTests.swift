// LetterCacheCodecTests.swift
// PrimaeNativeTests
//
// The letter cache's codec (`CodableLetterAsset`, private to
// LetterCache.swift) and the failure paths of `JSONLetterCache` that
// `JSONLetterCacheTests` does not reach: every field survives a save → load,
// a cache written before a field existed decodes to its documented default,
// and a corrupt or unwritable file throws the matching typed error. Lane
// COVGAP2, 2026-12-13.

import Foundation
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct LetterCacheCodecTests {

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LetterCacheCodec-\(UUID().uuidString).json")
    }

    private let strokes = LetterStrokes(letter: "Ä", checkpointRadius: 0.05,
        strokes: [StrokeDefinition(id: 1, checkpoints: [Checkpoint(x: 0.25, y: 0.75)])])

    @Test("every LetterAsset field survives save → load")
    func everyFieldRoundTrips() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = JSONLetterCache(fileURL: url)
        let lower = LetterAsset(id: "ä", name: "ä", baseLetter: "Ä", letterCase: .lower,
                                audioFiles: ["Ä/a1.mp3"], strokes: strokes,
                                variants: ["schulschrift1995"],
                                phonemeAudioFiles: ["Ä/Ä_phoneme1.mp3"])
        let upper = LetterAsset(id: "B", name: "B", audioFiles: ["B.mp3"], strokes: strokes)
        try cache.save([lower, upper])
        let loaded = try cache.load()
        #expect(loaded == [lower, upper])
    }

    /// A cache file written before `baseLetter`, `letterCase`,
    /// `phonemeAudioFiles` and `variants` existed, and carrying the dropped
    /// `arbitraryAudioFiles` key, still decodes to the documented defaults.
    @Test("an old cache without the newer fields decodes to the defaults")
    func legacyFileDecodes() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let strokesJSON = String(decoding: try JSONEncoder().encode(strokes), as: UTF8.self)
        let legacy = """
            [{"id":"m","name":"m","audioFiles":["M.mp3"],"arbitraryAudioFiles":["x.wav"],
              "strokes":\(strokesJSON)}]
            """
        try Data(legacy.utf8).write(to: url)
        let loaded = try JSONLetterCache(fileURL: url).load()
        #expect(loaded.count == 1)
        let asset = try #require(loaded.first)
        #expect(asset.id == "m")
        #expect(asset.baseLetter == "M", "baseLetter defaults to the uppercased name")
        #expect(asset.letterCase == .upper)
        #expect(asset.phonemeAudioFiles == [])
        #expect(asset.variants == nil)
        #expect(asset.audioFiles == ["M.mp3"])
        #expect(asset.strokes == strokes)
    }

    @Test("a corrupt cache file throws cacheCorrupted, not cacheReadFailed")
    func corruptFile() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{ not json".utf8).write(to: url)
        do {
            _ = try JSONLetterCache(fileURL: url).load()
            Issue.record("a corrupt file must not load")
        } catch {
            guard case LetterRepositoryError.cacheCorrupted = error else {
                Issue.record("expected cacheCorrupted, got \(error)")
                return
            }
        }
    }

    @Test("a file of the wrong shape throws cacheCorrupted")
    func wrongShape() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"[{"id":"A"}]"#.utf8).write(to: url)
        do {
            _ = try JSONLetterCache(fileURL: url).load()
            Issue.record("a file missing required fields must not load")
        } catch {
            guard case LetterRepositoryError.cacheCorrupted = error else {
                Issue.record("expected cacheCorrupted, got \(error)")
                return
            }
        }
    }

    @Test("a save that cannot write throws cacheCorrupted")
    func unwritable() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LetterCacheCodec-missing-\(UUID().uuidString)", isDirectory: true)
        let url = dir.appendingPathComponent("letter-cache.json")   // parent never created
        do {
            try JSONLetterCache(fileURL: url).save([LetterAsset(id: "A", name: "A", audioFiles: [], strokes: strokes)])
            Issue.record("a save into a missing directory must throw")
        } catch {
            guard case LetterRepositoryError.cacheCorrupted = error else {
                Issue.record("expected cacheCorrupted, got \(error)")
                return
            }
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
