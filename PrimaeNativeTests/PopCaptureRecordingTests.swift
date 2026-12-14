// PopCaptureRecordingTests.swift
//
// COVGAP10 (2026-12-14): POPCAP's recorder is DEBUG-only (not in the
// Release-Study artefact) but it is live: five UI tests launch with
// `-popCapture` and judge the audio a child heard from its `mixer.wav` and
// TSV logs. Two decisions there make those files trustworthy: a ring that
// cannot take a WHOLE write drops all of it and counts it (an analysis must
// see a hole, not a half record), and the WAV header's sizes are rewritten
// to what was appended.
#if DEBUG
import Testing
import Foundation
import Synchronization
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct PopCaptureRecordingTests {

    static func write(_ ring: PopRing<Int>, _ values: [Int]) {
        values.withUnsafeBufferPointer { ring.write($0.baseAddress!, $0.count) }
    }

    static func drain(_ ring: PopRing<Int>) -> (values: [Int], runs: Int) {
        var out: [Int] = []
        var runs = 0
        ring.drain { p, n in runs += 1; out.append(contentsOf: UnsafeBufferPointer(start: p, count: n)) }
        return (out, runs)
    }

    /// Mutation: the room check `>=` made `>` (an exactly fitting write dropped) → RED.
    @Test("a write that fits exactly is kept; one that does not fit is dropped WHOLE and counted")
    func overflowDropsTheWholeWrite() {
        let ring = PopRing<Int>(capacityPow2: 4, zero: 0)
        Self.write(ring, [1, 2, 3])
        Self.write(ring, [4])
        #expect(ring.dropped.load(ordering: .relaxed) == 0)
        Self.write(ring, [5, 6])
        #expect(ring.dropped.load(ordering: .relaxed) == 2)
        #expect(Self.drain(ring).values == [1, 2, 3, 4], "a partial write would leave half a record")
        #expect(Self.drain(ring).values.isEmpty)
    }

    @Test("a drain across the ring's end hands out two runs in write order")
    func drainWrapsInOrder() {
        let ring = PopRing<Int>(capacityPow2: 4, zero: 0)
        Self.write(ring, [1, 2, 3])
        let first = Self.drain(ring)
        #expect(first.values == [1, 2, 3])
        #expect(first.runs == 1)
        Self.write(ring, [4, 5, 6])
        ring.write(7)
        let d = Self.drain(ring)
        #expect(d.values == [4, 5, 6, 7])
        #expect(d.runs == 2)
    }

    @Test("the WAV header is float32 at the given rate and channels; sync writes the sizes of what was appended")
    func wavHeaderAndSizes() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopWav-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let wav = try #require(PopWav(url: url, channels: 2, rate: 48_000))
        let samples: [Float] = (0..<10).map { Float($0) / 10 }
        samples.withUnsafeBufferPointer { wav.append($0.baseAddress!, $0.count) }
        wav.sync()
        let d = try Data(contentsOf: url)
        func u32(_ o: Int) -> UInt32 { d[o..<o + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * $1.offset) } }
        func u16(_ o: Int) -> UInt16 { UInt16(d[o]) | UInt16(d[o + 1]) << 8 }
        #expect(d.count == 44 + 40)
        #expect(String(decoding: d[0..<4], as: UTF8.self) == "RIFF")
        #expect(u32(4) == 36 + 40)
        #expect(String(decoding: d[8..<16], as: UTF8.self) == "WAVEfmt ")
        #expect(u16(20) == 3, "IEEE float")
        #expect(u16(22) == 2)
        #expect(u32(24) == 48_000)
        #expect(u32(28) == 48_000 * 2 * 4)
        #expect(u16(32) == 8)
        #expect(u16(34) == 32)
        #expect(String(decoding: d[36..<40], as: UTF8.self) == "data")
        #expect(u32(40) == 40)
        let body = d[44...].withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(body == samples)
    }
}
#endif
