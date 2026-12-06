// PulsingDotPulseTests.swift
//
// Audit R-083: `PulsingDot` drew its pulse from a 30 Hz `Timer.publish`
// writing `@State` every tick. It is now a repeat-forever SwiftUI animation,
// and the pulse's decisions are plain values (`PulsingDotPulse`, CLAUDE.md
// Test Infrastructure 3). These tests pin that the new pulse is the OLD one:
// the same 1.2 s period, the same 1.0…1.35 (1.55 emphasised) range, the
// same sinusoidal shape, and the same Reduce Motion choice (ignored: the
// pulse is the functional "tap me next" cue).
//
// The shape test compares the animation's timing curve, evaluated here as
// the cubic Bézier SwiftUI's `timingCurve` is, against the timer's formula
// `1 + a * (sin(πt/0.6) + 1) / 2`, over one whole cycle.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

/// y of the symmetric cubic Bézier (0,0) (cx,0) (1-cx,1) (1,1) at x.
private func bezierY(controlX cx: Double, at x: Double) -> Double {
    func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * cx + 3 * (1 - t) * t * t * (1 - cx) + t * t * t }
    var lo = 0.0, hi = 1.0
    for _ in 0..<60 {
        let t = (lo + hi) / 2
        if bx(t) < x { lo = t } else { hi = t }
    }
    let t = (lo + hi) / 2
    return 3 * (1 - t) * t * t + t * t * t
}

/// The scale the timer drew, with time measured from a trough.
private func timerScale(at t: Double, amplitude: Double) -> Double {
    1 + amplitude * (sin((t - 0.3) * .pi / 0.6) + 1) / 2
}

/// The scale the repeat-forever animation draws at t after it starts at
/// rest: out over one half period, back over the next.
private func animationScale(at t: Double, emphasis: Bool) -> Double {
    let half = PulsingDotPulse.halfPeriod
    let k = (t / half).truncatingRemainder(dividingBy: 2)
    let progress = k < 1 ? k : 2 - k
    let rest = Double(PulsingDotPulse.restScale)
    let peak = Double(PulsingDotPulse.peakScale(emphasis: emphasis))
    return rest + (peak - rest) * bezierY(controlX: PulsingDotPulse.sineControlX, at: progress)
}

@Suite(.isolatedDefaults) struct PulsingDotPulseTests {

    @Test("the pulse cycle is 1.2 s, as the timer's sin(πt/0.6)")
    func periodMatchesTimer() {
        #expect(PulsingDotPulse.halfPeriod == 0.6)
    }

    @Test("rest 1.0, peak 1.35, emphasised peak 1.55")
    func rangeMatchesTimer() {
        #expect(PulsingDotPulse.restScale == 1.0)
        #expect(abs(PulsingDotPulse.peakScale(emphasis: false) - 1.35) < 1e-9)
        #expect(abs(PulsingDotPulse.peakScale(emphasis: true) - 1.55) < 1e-9)
    }

    @Test("the animated curve is the timer's sine to within 0.001 scale, both ranges")
    func shapeMatchesTimer() {
        for emphasis in [false, true] {
            let a = emphasis ? 0.55 : 0.35
            var worst = 0.0
            for i in 0...2400 {
                let t = Double(i) / 2000.0   // 0 … 1.2 s
                worst = max(worst, abs(animationScale(at: t, emphasis: emphasis) - timerScale(at: t, amplitude: a)))
            }
            #expect(worst < 0.001, "max |scale difference| \(worst) over one cycle, emphasis \(emphasis)")
        }
    }

    @Test("Reduce Motion does not stop the cue; only the next dot pulses")
    func reduceMotionIgnoredOnlyNextPulses() {
        #expect(PulsingDotPulse.pulses(isNext: true, reduceMotion: false))
        #expect(PulsingDotPulse.pulses(isNext: true, reduceMotion: true))
        #expect(!PulsingDotPulse.pulses(isNext: false, reduceMotion: false))
        #expect(!PulsingDotPulse.pulses(isNext: false, reduceMotion: true))
    }

    @Test("a dot that does not pulse rests at 1.0")
    func nonPulsingDotRests() {
        for up in [false, true] {
            for emphasis in [false, true] {
                #expect(PulsingDotPulse.scale(pulsing: false, up: up, emphasis: emphasis) == 1.0)
            }
        }
        #expect(PulsingDotPulse.scale(pulsing: true, up: false, emphasis: true) == 1.0)
        #expect(PulsingDotPulse.scale(pulsing: true, up: true, emphasis: false) == PulsingDotPulse.peakScale(emphasis: false))
        #expect(PulsingDotPulse.scale(pulsing: true, up: true, emphasis: true) == PulsingDotPulse.peakScale(emphasis: true))
    }
}
