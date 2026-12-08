// TDPSOLA2SincTests.swift
// PrimaeNativeTests: lane UNTESTED9 (2026-12-07)
//
// The phoneme arm's one interpolation kernel (`TDPSOLA2Sinc`, protocol r31), tested as a function: the table, the
// band-limited read and the two helpers. The renderer's own suites hear it only through a whole render.
// Reference values were computed independently (Python, double precision).
//
// Mutants these cases are written against: centre value 0.5; window 1 instead of 0 past the last zero crossing;
// window beta 6; read position offset 0.01; no interpolation between table entries; drop the `* cut` gain; ignore
// `cut` in the kernel width; read one sample before the documented span; `floorInt` rounding toward zero; Bessel
// term not squared.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct TDPSOLA2SincTests {

    private static let zeros = TDPSOLA2Sinc.zeros
    private static let res = TDPSOLA2Sinc.res

    private func withTable<T>(_ body: (UnsafeMutablePointer<Float>) -> T) -> T {
        let table = TDPSOLA2Sinc.makeTable()
        defer { table.deallocate() }
        return body(table)
    }

    /// `read` of `signal` at each position.
    private func reads(_ signal: [Float], at positions: [Double], cut: Double) -> [Float] {
        withTable { table in
            signal.withUnsafeBufferPointer { s in
                positions.map { TDPSOLA2Sinc.read(s.baseAddress!, table, $0, cut) }
            }
        }
    }

    /// `cycles` per sample.
    private func sine(_ cycles: Double, count: Int = 256) -> [Float] {
        (0..<count).map { Float(sin(2 * Double.pi * cycles * Double($0))) }
    }

    /// Fractional positions well inside a 256-sample signal, for any cut >= 0.5.
    private let positions: [Double] = (0..<97).map { 100 + Double($0) / 97 }

    nonisolated private static let floorCases: [Double] = [
        0.0, -0.0, 1e-9, -1e-9, 0.5, -0.5, 1.0, -1.0, 2.999999, -2.999999, 3.0, -3.0,
        4294967296.25, -4294967296.25, 1000000000000.75, -1000000000000.75,
        1125899906842624.5, -1125899906842624.5,   // 2^50 + 0.5
    ]

    nonisolated private static let spans: [(pos: Double, cut: Double)] = [(100.3, 1.0), (100.0, 1.0), (100.7, 0.5), (100.5, 0.31)]
    nonisolated private static let besselCases: [(x: Double, i0: Double)] = [
        (0.0, 1.0), (1.0, 1.2660658777520082), (8.0, 427.5641157217994),
    ]

    @Test("the table starts at 1, crosses zero at every whole zero crossing and ends at zero")
    func tableShape() {
        #expect(TDPSOLA2Sinc.tableCount == Self.zeros * Self.res + 2)
        withTable { table in
            #expect(table[0] == 1)
            for z in 1...Self.zeros {
                #expect(abs(table[z * Self.res]) < 1e-6, "zero crossing \(z)")
            }
            #expect(abs(table[Self.zeros * Self.res + 1]) < 1e-6, "past the last crossing")
        }
    }

    @Test("the window is Kaiser, beta 8")
    func windowValues() {
        withTable { table in
            #expect(abs(table[Self.res / 2] - 0.627376) < 1e-5)
            #expect(abs(table[3 * Self.res + Self.res / 2] - -0.042913) < 1e-5)
        }
    }

    @Test("reading at a whole position with cut 1 returns that sample")
    func wholePositionReturnsTheSample() {
        let signal: [Float] = (0..<256).map { Float(0.6 * sin(2.1 * Double($0)) + 0.4 * cos(0.37 * Double($0 * $0))) }
        let ns = Array(20..<200)
        let out = reads(signal, at: ns.map(Double.init), cut: 1)
        for (n, v) in zip(ns, out) {
            #expect(abs(v - signal[n]) < 1e-5, "sample \(n): \(v) for \(signal[n])")
        }
    }

    @Test("reading between samples returns the band-limited signal there")
    func betweenSamples() {
        let out = reads(sine(0.2), at: positions, cut: 1)
        let worst = zip(positions, out).map { abs(Double($1) - sin(2 * Double.pi * 0.2 * $0)) }.max()!
        #expect(worst < 5e-4, "worst error \(worst)")
    }

    @Test("a constant stays that constant (unity DC gain), below cut 1 too", arguments: [1.0, 0.75, 0.5])
    func unityDCGain(cut: Double) {
        let out = reads([Float](repeating: 0.7, count: 256), at: positions, cut: cut)
        let worst = out.map { abs($0 - 0.7) }.max()!
        #expect(worst < 1e-4, "cut \(cut): worst error \(worst)")
    }

    @Test("cut low-passes at that fraction of Nyquist")
    func cutLowPasses() {
        let low = reads(sine(0.1), at: positions + positions.map { $0 + 3 }, cut: 0.5).map(abs).max()!
        let high = reads(sine(0.4), at: positions + positions.map { $0 + 3 }, cut: 0.5).map(abs).max()!
        let highOpen = reads(sine(0.4), at: positions + positions.map { $0 + 3 }, cut: 1).map(abs).max()!
        #expect(low > 0.95, "below the cut: \(low)")
        #expect(high < 1e-3, "above the cut: \(high)")
        #expect(highOpen > 0.9, "the same tone with the cut open: \(highOpen)")
    }

    @Test("a read touches nothing outside floor(pos - zeros/cut) ... floor(pos + zeros/cut)",
          arguments: TDPSOLA2SincTests.spans)
    func staysInTheDocumentedSpan(pos: Double, cut: Double) {
        let half = Double(Self.zeros) / cut
        let lo = Int((pos - half).rounded(.down)), hi = Int((pos + half).rounded(.down))
        // NaN everywhere else: one touch outside the span poisons the sum.
        let signal: [Float] = (0..<256).map { (lo...hi).contains($0) ? 1 : .nan }
        let out = reads(signal, at: [pos], cut: cut)[0]
        #expect(out.isFinite, "read outside \(lo)...\(hi)")
    }

    @Test("floorInt is floor", arguments: TDPSOLA2SincTests.floorCases)
    func floorIntIsFloor(v: Double) {
        #expect(TDPSOLA2Sinc.floorInt(v) == Int(v.rounded(.down)))
    }

    @Test("besselI0 matches the modified Bessel function I0",
          arguments: TDPSOLA2SincTests.besselCases)
    func besselValues(x: Double, expected: Double) {
        #expect(abs(TDPSOLA2Sinc.besselI0(x) - expected) <= 1e-9 * expected)
    }
}
