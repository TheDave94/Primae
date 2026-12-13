// ExportDeliveryRulesTests.swift
// PrimaeNativeTests
//
// Direct tests for three small rules on the export path that had no test
// reference (lane COVGAP2, 2026-12-13): which route changes the export
// counts (`RouteChangeFilter`), how a non-finite double is kept out of the
// export (`DeliveryCoding.finite`), and when the proctor is warned that
// another app's audio would play through every arm (`AudioPreflight`).

import AVFoundation
import Foundation
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct RouteChangeFilterTests {

    /// Every documented reason, by Apple's own enum, with the export's verdict.
    /// Pins the raw values in `countedReasonRawValues` to the reasons the
    /// doc comment names, so a renumbering on Apple's side would show here.
    @Test("every AVAudioSession route-change reason gets the documented verdict")
    func everyReason() {
        let expected: [(AVAudioSession.RouteChangeReason, Bool)] = [
            (.unknown, false),
            (.newDeviceAvailable, true),
            (.oldDeviceUnavailable, true),
            (.categoryChange, false),
            (.override, true),
            (.wakeFromSleep, false),
            (.noSuitableRouteForCategory, true),
            (.routeConfigurationChange, false),
        ]
        for (reason, counted) in expected {
            #expect(RouteChangeFilter.countsAsDeviceChange(reasonRawValue: reason.rawValue) == counted,
                    "reason \(reason.rawValue)")
        }
    }

    @Test("the counted set is exactly 1, 2, 4, 7")
    func countedSet() {
        #expect(RouteChangeFilter.countedReasonRawValues == [1, 2, 4, 7])
    }

    @Test("a missing reason, the unused raw value 5 and out-of-range values are not counted")
    func boundaries() {
        #expect(!RouteChangeFilter.countsAsDeviceChange(reasonRawValue: nil))
        #expect(!RouteChangeFilter.countsAsDeviceChange(reasonRawValue: 5))
        #expect(!RouteChangeFilter.countsAsDeviceChange(reasonRawValue: 9))
        #expect(!RouteChangeFilter.countsAsDeviceChange(reasonRawValue: .max))
    }
}

@Suite(.isolatedDefaults) struct DeliveryCodingTests {

    @Test("NaN, +inf and -inf become nil")
    func nonFinite() {
        #expect(DeliveryCoding.finite(.nan) == nil)
        #expect(DeliveryCoding.finite(.signalingNaN) == nil)
        #expect(DeliveryCoding.finite(.infinity) == nil)
        #expect(DeliveryCoding.finite(-.infinity) == nil)
    }

    @Test("nil stays nil")
    func nilStaysNil() {
        #expect(DeliveryCoding.finite(nil) == nil)
    }

    @Test("finite values pass unchanged, including zero, negatives and the extremes")
    func finitePasses() {
        for v in [0.0, -0.0, 0.5, -3.25, Double.leastNonzeroMagnitude,
                  Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
            #expect(DeliveryCoding.finite(v) == v, "\(v)")
        }
    }

    /// Why it matters: `JSONEncoder` throws on a non-finite double, so one
    /// NaN volume would cost the whole export. Through the stamp's init the
    /// value is dropped and the stamp still encodes.
    @Test("an environment stamp built from non-finite readings still encodes")
    func stampEncodes() throws {
        let stamp = EnvironmentStamp(outputVolume: .nan, outputLatency: .infinity,
                                     batteryLevel: -.infinity)
        #expect(stamp.outputVolume == nil)
        #expect(stamp.outputLatency == nil)
        #expect(stamp.batteryLevel == nil)
        let data = try JSONEncoder().encode(stamp)
        #expect(!data.isEmpty)
    }
}

@Suite(.isolatedDefaults) struct AudioPreflightRuleTests {

    /// The full grid of the two flags, each true / false / unread (nil).
    @Test("a warning exactly when another app plays or the system hints at silencing")
    func grid() {
        let values: [Bool?] = [true, false, nil]
        for other in values {
            for hint in values {
                let stamp = EnvironmentStamp(otherAudioPlaying: other, secondaryAudioHint: hint)
                let warns = AudioPreflight.warning(for: stamp) != nil
                #expect(warns == (other == true || hint == true),
                        "otherAudioPlaying \(String(describing: other)), hint \(String(describing: hint))")
            }
        }
    }

    /// The proctor reads this verbatim; pinned whole so a copy change is a
    /// deliberate edit here too.
    @Test("the warning is the German proctor text, verbatim, for either flag")
    func text() {
        let expected = "Eine andere App spielt gerade Ton ab (z. B. Musik oder ein Video). Er läuft in jedem Arm mit — auch im stillen Arm — und würde die Bedingungen vermischen. Die andere App vor der Sitzung stoppen (Kontrollzentrum)."
        #expect(AudioPreflight.warning(for: EnvironmentStamp(otherAudioPlaying: true)) == expected)
        #expect(AudioPreflight.warning(for: EnvironmentStamp(secondaryAudioHint: true)) == expected)
    }

    @Test("fields other than the two audio flags never raise the warning")
    func otherFieldsIgnored() {
        let stamp = EnvironmentStamp(outputRoute: "Speaker", outputVolume: 1, outputLatency: 0.5,
                                     guidedAccess: false, idleTimerDisabled: false,
                                     lowPowerMode: true, thermalState: "critical", batteryLevel: 0.01)
        #expect(AudioPreflight.warning(for: stamp) == nil)
    }
}
