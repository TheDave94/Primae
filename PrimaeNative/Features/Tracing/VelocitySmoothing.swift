import Foundation
import CoreGraphics

/// The touch velocity's exponential smoothing, with its constant in TIME,
/// not per sample (R-100).
///
/// Until this change `TouchDispatcher` applied a fixed per-SAMPLE factor,
/// `s += 0.22 * (v - s)`. Every coalesced sample is delivered (#21), so the
/// filter's time constant was the sample interval divided by
/// `-ln(1 - 0.22)`: 33.5 ms for a finger at 120 Hz, 16.8 ms for the Pencil at
/// 240 Hz, 67.1 ms at 60 Hz. The same hand movement therefore gave a
/// different smoothed velocity, and so a different playback rate in the
/// sound arms (`ArmCoupling.speed(forVelocity:)`), depending on the input
/// device's sample rate.
///
/// Here the per-sample factor is `1 - exp(-dt / timeConstant)`, with the
/// constant chosen so that at the reference interval (1/120 s, the finger
/// the 0.22 was calibrated on) the factor is exactly 0.22. A finger on the
/// study iPad is smoothed as before; only the rate dependence goes.
enum VelocitySmoothing {
    /// The per-sample factor the pilot was calibrated with (finger, 120 Hz).
    static let referenceAlpha: Double = 0.22
    /// The sample interval that factor belongs to: the finger's 120 Hz.
    static let referenceInterval: CFTimeInterval = 1.0 / 120.0
    /// The time constant that reproduces `referenceAlpha` at
    /// `referenceInterval`: `-dt / ln(1 - 0.22)`, about 33.54 ms.
    static let timeConstant: CFTimeInterval = -referenceInterval / log(1 - referenceAlpha)

    /// The weight a sample `dt` seconds after the previous one gets.
    /// 0 for a non-positive or non-finite `dt` (no time passed: the sample
    /// carries no weight); tends to 1 for a long gap (the old value is
    /// stale). A non-positive time constant means no smoothing.
    static func alpha(dt: CFTimeInterval, timeConstant: CFTimeInterval) -> Double {
        guard dt.isFinite, dt > 0 else { return 0 }
        guard timeConstant.isFinite, timeConstant > 0 else { return 1 }
        return -expm1(-dt / timeConstant)
    }

    /// The smoothed velocity after `sample`, which arrived `dt` seconds after
    /// the previous sample. A `previous` of 0 means "not yet seeded" (a new
    /// touch, or a reset) and takes the sample as is, exactly as the
    /// per-sample filter did. A non-finite sample is ignored.
    static func next(previous: CGFloat, sample: CGFloat, dt: CFTimeInterval,
                     timeConstant: CFTimeInterval = VelocitySmoothing.timeConstant) -> CGFloat {
        guard sample.isFinite else { return previous }
        if previous == 0 { return sample }
        let a = CGFloat(alpha(dt: dt, timeConstant: timeConstant))
        return previous + a * (sample - previous)
    }
}
