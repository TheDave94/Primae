// TDPSOLA2LevelContinuityTests.swift
// PrimaeNativeTests — protocol r33, lane R33B (2026-11-28)
//
// A held phoneme's level is CONTINUOUS in pitch through the upshift band where item 17 (upshift power normalisation)
// takes over, not only flat at the bench's grid points. Item 17 used to switch on hard at `upshiftMinCents` 450 while
// item 8's residual level table (`LevelTable`, 100 c grid) interpolates between 400 (item 17 off) and 500 (on), so the
// level dipped below 450 and jumped about 0.8 dB at it (MEASURED, r33 head db3b9e69, every voiced letter; the probe
// R33ProbeTests on 1327dcf7). A pen sweep through +450 c heard that step as a click risk, and the 300 / 600 c bench
// grid could not see it. From r33 item 17 ramps its coherence linearly across `upshiftRampCents` above
// `upshiftMinCents` (production 400 .. 500 c), so the level table's linear interpolation follows it.
//
// Measure: `ProductionRendererTests.levelIsFlat`'s (RMS of the steady 0.6-2.4 s of a 2.5 s held render, dB re the
// 0-cent render at the same rate), every 10 c from 300 to 600 c, for every voiced letter and F, at rates 0.5 / 1 / 2.
// Gate: every adjacent-step difference within 0.1 dB, and every point within levelIsFlat's 0.5 dB.

import Testing
import Foundation
@testable import PrimaeNative

@Suite("r33: the phoneme level is continuous in pitch through item 17's upshift band", .isolatedDefaults)
nonisolated struct TDPSOLA2LevelContinuityTests {

    static let sr = LiveSonificationKernel.referenceSampleRate
    static let rates: [Float] = [0.5, 1, 2]
    static let grid: [Float] = stride(from: 300, through: 600, by: 10).map(Float.init)
    static let maxStepDB = 0.1
    static let maxLevelDB = 0.5

    /// As production builds a phoneme renderer (`LiveSonificationAudio.makeRenderer`), with `o` for the options.
    static func make(_ s: StudySource, _ o: TDPSOLA2Options) -> TDPSOLA2 {
        let ss = s.sonificationSource
        return TDPSOLA2(source: ss.samples, sampleRate: ss.sampleRate, kind: ss.kind,
                        maxFramesPerRender: LiveSonificationKernel.chunkFrames, tuning: .default,
                        options: o, onset: ss.onset, outputGain: ss.gain, file: ss.fileSource)
    }

    static func level(_ r: TDPSOLA2, rate: Float, cents: Float) -> Double {
        let y = SonificationDriver.steady(r, seconds: 2.5, rate: rate, cents: cents)
        return SonificationMetrics.rms(y[Int(0.6 * sr)..<Int(2.4 * sr)])
    }

    /// The level curve (dB re 0 c) over `grid` at `rate`.
    static func curve(_ r: TDPSOLA2, rate: Float) -> [Double] {
        let l0 = level(r, rate: rate, cents: 0)
        return grid.map { SonificationMetrics.dB(level(r, rate: rate, cents: $0), l0) }
    }

    @Test("level every 10 c from +300 to +600 c: adjacent steps within 0.1 dB, every point within 0.5 dB",
          arguments: StudySources.voicedNames + ["F_phoneme1"])
    func levelIsContinuous(name: String) throws {
        let s = try StudySources.load(name)
        let r = SonificationRendererUnderTest.make(s)
        var worst = (step: 0.0, at: "")
        for rate in Self.rates {
            let d = Self.curve(r, rate: rate)
            for (k, v) in d.enumerated() {
                #expect(abs(v) <= Self.maxLevelDB, "\(name) rate \(rate) \(Self.grid[k]) c: level \(v) dB re 0 cents")
                guard k > 0 else { continue }
                let step = v - d[k - 1]
                if abs(step) > abs(worst.step) { worst = (step, "rate \(rate) \(Self.grid[k - 1])->\(Self.grid[k]) c") }
                #expect(abs(step) <= Self.maxStepDB,
                        "\(name) rate \(rate) \(Self.grid[k - 1]) -> \(Self.grid[k]) c: level step \(step) dB")
            }
        }
        print(String(format: "R33B-LEVEL-STEP %@ worst %+.3f dB at %@", name, worst.step, worst.at))
    }

    @Test("the ramp leaves 0, -300, +300 and +600 c bit for bit against the hard switch at +450 c (the bench grid)",
          arguments: StudySources.voicedNames + ["F_phoneme1"])
    func rampLeavesTheGridPoints(name: String) throws {
        let s = try StudySources.load(name)
        let prod = SonificationRendererUnderTest.make(s)
        // The pre-ramp production (r33 as first drafted, db3b9e69): item 17 hard on from +450 c.
        var hard = TDPSOLA2Options.production
        hard.upshiftMinCents = 450; hard.upshiftRampCents = 0
        let h = Self.make(s, hard)
        for rate in Self.rates {
            for c: Float in [0, -300, 300, 600] {
                let x = SonificationDriver.steady(prod, seconds: 2, rate: rate, cents: c)
                let y = SonificationDriver.steady(h, seconds: 2, rate: rate, cents: c)
                #expect(x.elementsEqual(y) { $0.bitPattern == $1.bitPattern }, "\(name) rate \(rate) \(c) c")
            }
        }
    }
}
