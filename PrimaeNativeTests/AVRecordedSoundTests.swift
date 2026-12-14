// AVRecordedSoundTests.swift
//
// COVGAP10 (2026-12-14): `AVRecordedSound` is the production
// `RecordedSounding` every recorded study prompt plays through. Its one
// decision is how the player's two delegate callbacks become the prompt
// player's end report: a take that played to its end reports its own flag,
// a take that failed to decode reports NOT successful, which `PromptPlayer`
// turns into a CANCELLED end (`RecordedPromptPlayerTests`). The player is
// never played here: the callbacks are invoked directly, so no audio
// hardware is touched.
import Testing
import Foundation
import AVFoundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct AVRecordedSoundTests {

    static func take() throws -> URL { try #require(PromptPlayer.locate(.phaseObserve)) }

    /// The reports `fire` produces, read after the delegate's main-actor hop.
    func reports(_ fire: (AVRecordedSound, AVAudioPlayer) -> Void) async throws -> [Bool] {
        let url = try Self.take()
        let sound = try AVRecordedSound(url: url)
        let other = try AVAudioPlayer(contentsOf: url)
        var got: [Bool] = []
        sound.onFinish = { got.append($0) }
        fire(sound, other)
        for _ in 0..<400 where got.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        try? await Task.sleep(for: .milliseconds(20))   // a second report would have landed by now
        return got
    }

    /// Mutation: `audioPlayerDecodeErrorDidOccur` reporting `true` → RED.
    @Test("a take that fails to decode reports its end as not successful, once")
    func decodeErrorReportsFailure() async throws {
        let got = try await reports { sound, p in sound.audioPlayerDecodeErrorDidOccur(p, error: nil) }
        #expect(got == [false])
    }

    @Test("a take that reached its end reports the player's own flag, once")
    func finishPassesTheFlag() async throws {
        #expect(try await reports { s, p in s.audioPlayerDidFinishPlaying(p, successfully: true) } == [true])
        #expect(try await reports { s, p in s.audioPlayerDidFinishPlaying(p, successfully: false) } == [false])
    }

    @Test("the length is the take's own; a file that is not audio throws instead of making a silent sound")
    func durationAndUnreadableFile() throws {
        let url = try Self.take()
        #expect(try AVRecordedSound(url: url).duration == AVAudioPlayer(contentsOf: url).duration)
        #expect(try AVRecordedSound(url: url).duration > 0.3)
        let junk = FileManager.default.temporaryDirectory
            .appendingPathComponent("AVRecordedSound-junk-\(UUID().uuidString).mp3")
        try Data("not audio".utf8).write(to: junk)
        defer { try? FileManager.default.removeItem(at: junk) }
        #expect(throws: (any Error).self) { _ = try AVRecordedSound(url: junk) }
    }
}
