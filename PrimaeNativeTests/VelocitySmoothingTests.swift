// VelocitySmoothingTests.swift
// PrimaeNativeTests
//
// R-100: the touch velocity EWMA used a fixed per-SAMPLE factor (0.22), so
// its time constant was the sample interval / -ln(0.78): 33.5 ms for a
// finger at 120 Hz, 16.8 ms for the Pencil at 240 Hz, 67.1 ms at 60 Hz. The
// same movement gave a different smoothed velocity, and so a different
// playback rate in the sound arms, per input device. `VelocitySmoothing`
// puts the constant in time, equal to the old filter at 120 Hz.
//
// The trajectories are a minimum-jerk stroke (300 pt in 1.5 s, the shape of
// a single deliberate stroke) and a stop-start stroke (150 +- 140 pt/s at
// 3 Hz). The legacy filter is written out here, once, as the reference the
// new one must equal at 120 Hz and must beat at 60 and 240 Hz.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct VelocitySmoothingTests {

    // MARK: - Trajectories (arc length in pt at time t in s)

    enum Trajectory: String, CaseIterable, Sendable {
        case minimumJerk
        case stopStart

        var duration: Double { 1.5 }

        func position(_ t: Double) -> Double {
            let t = min(max(t, 0), duration)
            switch self {
            case .minimumJerk:
                let s = t / duration
                return 300 * (10 * pow(s, 3) - 15 * pow(s, 4) + 6 * pow(s, 5))
            case .stopStart:
                let f = 3.0, w = 2 * Double.pi * f
                return 150 * t + 140 * (1 - cos(w * t)) / w
            }
        }
    }

    /// The legacy per-sample filter, for the reference comparisons only.
    private static func legacyNext(_ previous: CGFloat, _ sample: CGFloat) -> CGFloat {
        previous == 0 ? sample : previous + 0.22 * (sample - previous)
    }

    /// Smoothed velocity after every sample of `trajectory` at `rate` Hz,
    /// computed as `TouchDispatcher` does (distance / max(0.001, dt)).
    private static func smoothed(_ trajectory: Trajectory, rate: Double, legacy: Bool) -> [CGFloat] {
        let n = Int((trajectory.duration * rate).rounded())
        var s: CGFloat = 0
        var out: [CGFloat] = [0]
        for i in 1...n {
            let t0 = Double(i - 1) / rate, t1 = Double(i) / rate
            let dt = max(0.001, t1 - t0)
            let v = CGFloat(abs(trajectory.position(t1) - trajectory.position(t0)) / dt)
            s = legacy ? legacyNext(s, v) : VelocitySmoothing.next(previous: s, sample: v, dt: dt)
            out.append(s)
        }
        return out
    }

    /// Largest playback-rate difference (as a fraction of the 120 Hz rate)
    /// between `rate` and 120 Hz, read on the common 1/60 s grid from 50 ms on.
    private static func maxRateDifference(_ trajectory: Trajectory, rate: Double, legacy: Bool) -> Double {
        let ref = smoothed(trajectory, rate: 120, legacy: legacy)
        let other = smoothed(trajectory, rate: rate, legacy: legacy)
        var worst = 0.0
        for k in 3..<Int(trajectory.duration * 60) {
            let t = Double(k) / 60
            let a = TouchDispatcher.mapVelocityToSpeed(ref[Int((t * 120).rounded())])
            let b = TouchDispatcher.mapVelocityToSpeed(other[Int((t * rate).rounded())])
            worst = max(worst, Double(abs(a - b) / a))
        }
        return worst
    }

    // MARK: - The constant

    @Test func timeConstantReproducesTheCalibratedFactorAt120Hz() {
        #expect(abs(VelocitySmoothing.timeConstant - 0.033_539_755_867) < 1e-9)
        let a = VelocitySmoothing.alpha(dt: 1.0 / 120, timeConstant: VelocitySmoothing.timeConstant)
        #expect(abs(a - 0.22) < 1e-12)
        #expect(TouchDispatcher().velocitySmoothingTimeConstant == VelocitySmoothing.timeConstant)
    }

    // MARK: - Equal to the pilot's filter at the reference rate

    @Test(arguments: Trajectory.allCases)
    func equalsTheLegacyFilterAt120Hz(_ trajectory: Trajectory) {
        let new = Self.smoothed(trajectory, rate: 120, legacy: false)
        let old = Self.smoothed(trajectory, rate: 120, legacy: true)
        #expect(new.count == old.count)
        let worst = zip(new, old).map { abs($0 - $1) }.max() ?? .infinity
        #expect(worst < 1e-9, "max |new - old| at 120 Hz = \(worst) pt/s")
    }

    // MARK: - Rate invariance (the defect and its fix)

    /// MEASURED (this test's own numbers): the legacy filter differs from
    /// 120 Hz by up to 5.6 % (60 Hz) and 2.7 % (240 Hz) of playback rate on
    /// the minimum-jerk stroke, 12.1 % and 7.9 % on the stop-start one; the
    /// time-constant filter by at most 0.24 %.
    @Test(arguments: Trajectory.allCases, [60.0, 240.0])
    func playbackRateDoesNotDependOnTheSampleRate(_ trajectory: Trajectory, rate: Double) {
        let new = Self.maxRateDifference(trajectory, rate: rate, legacy: false)
        let old = Self.maxRateDifference(trajectory, rate: rate, legacy: true)
        print("R-100 \(trajectory.rawValue) \(Int(rate)) Hz vs 120 Hz: max playback-rate difference legacy \(String(format: "%.2f", old * 100)) %, time-constant \(String(format: "%.3f", new * 100)) %")
        #expect(new < 0.005, "time-constant filter: \(new * 100) % at \(rate) Hz")
        #expect(old > 0.02, "the legacy filter's rate dependence is what this test exists to catch")
    }

    // MARK: - Edge cases

    @Test func firstSampleSeedsTheFilter() {
        #expect(VelocitySmoothing.next(previous: 0, sample: 240, dt: 1.0 / 240) == 240)
    }

    @Test func noElapsedTimeGivesTheSampleNoWeight() {
        #expect(VelocitySmoothing.next(previous: 100, sample: 900, dt: 0) == 100)
        #expect(VelocitySmoothing.next(previous: 100, sample: 900, dt: -0.01) == 100)
        #expect(VelocitySmoothing.next(previous: 100, sample: 900, dt: .nan) == 100)
        #expect(VelocitySmoothing.next(previous: 100, sample: 900, dt: .infinity) == 100)
    }

    @Test func nonFiniteSampleIsIgnored() {
        #expect(VelocitySmoothing.next(previous: 100, sample: .infinity, dt: 1.0 / 120) == 100)
        #expect(VelocitySmoothing.next(previous: 100, sample: .nan, dt: 1.0 / 120) == 100)
    }

    @Test func longGapForgetsTheStaleValue() {
        let v = VelocitySmoothing.next(previous: 400, sample: 50, dt: 2.0)
        #expect(abs(v - 50) < 1e-9)
        // And a gap is weighted by its length: two 120 Hz steps equal one 60 Hz step.
        let twice = VelocitySmoothing.next(previous: VelocitySmoothing.next(previous: 400, sample: 50, dt: 1.0 / 120),
                                           sample: 50, dt: 1.0 / 120)
        let once = VelocitySmoothing.next(previous: 400, sample: 50, dt: 1.0 / 60)
        #expect(abs(twice - once) < 1e-9)
    }

    @Test func nonPositiveTimeConstantMeansNoSmoothing() {
        #expect(VelocitySmoothing.next(previous: 400, sample: 50, dt: 1.0 / 120, timeConstant: 0) == 50)
    }

    // MARK: - Through the real touch path

    private static let canvas = CGSize(width: 1000, height: 750)

    private func freeWriteVM() -> TracingViewModel {
        var deps = TracingDependencies.stub
        deps.studyMode = true
        let vm = TracingViewModel(deps)
        vm.canvasSize = Self.canvas
        vm.phaseController.resume(at: .freeWrite)
        return vm
    }

    /// The dispatcher's smoothed velocity after driving the minimum-jerk
    /// stroke (a horizontal line at y = 375 from x = 200) at `rate` Hz up to
    /// `readAt` s, through `beginTouch` / `updateTouch`.
    private func dispatcherVelocity(rate: Double, readAt: Double) -> CGFloat {
        let vm = freeWriteVM()
        let t0 = 1000.0
        let traj = Trajectory.minimumJerk
        func point(_ t: Double) -> CGPoint { CGPoint(x: 200 + traj.position(t), y: 375) }
        vm.beginTouch(at: point(0), t: t0)
        let n = Int((readAt * rate).rounded())
        for i in 1...n {
            let t = Double(i) / rate
            vm.updateTouch(at: point(t), t: t0 + t, canvasSize: Self.canvas)
        }
        let v = vm.touchDispatcher.smoothedVelocity
        vm.endTouch()
        return v
    }

    /// Legacy at 0.4 s: 60 Hz -12.1 %, 240 Hz +6.2 % against 120 Hz; at
    /// 1.2 s (decelerating): +13.3 % and -7.1 %. Time-constant: under 0.6 %.
    @Test(arguments: [0.4, 1.2])
    func dispatcherSmoothedVelocityIsRateInvariant(readAt: Double) {
        let ref = dispatcherVelocity(rate: 120, readAt: readAt)
        #expect(ref > 100)
        for rate in [60.0, 240.0] {
            let v = dispatcherVelocity(rate: rate, readAt: readAt)
            let rel = abs(v / ref - 1)
            print("R-100 dispatcher t=\(readAt) s: \(Int(rate)) Hz \(v) pt/s vs 120 Hz \(ref) pt/s (\(String(format: "%.3f", rel * 100)) %)")
            #expect(rel < 0.006, "\(rate) Hz: \(v) vs 120 Hz \(ref)")
        }
    }
}
