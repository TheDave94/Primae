// RouteRecoveryRuleTests.swift
//
// `RouteRecovery.isReplug` itself, as a value (lane UNTESTED9, 2026-12-07). `RouteRecoveryTests` drives the rule
// through the view model with three of the reasons and an unreported lost port that meets a REPORTED new one; a
// rule that dropped its nil guard (`new == lost`) would pass every case there while counting "no port" for
// "no port" as the output coming back. Every reason, and that pair, are pinned here.
//
// Mutants these cases are written against: constant 1 → 2; drop the reason guard; drop the port comparison;
// compare the two optionals without the nil guard; `return false`.

import Testing
import AVFoundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct RouteRecoveryRuleTests {

    private typealias Reason = AVAudioSession.RouteChangeReason

    /// Every reason but .newDeviceAvailable (1), plus none: .unknown, .oldDeviceUnavailable, .categoryChange,
    /// .override, .wakeFromSleep, .noSuitableRouteForCategory, .routeConfigurationChange.
    nonisolated private static let otherReasons: [UInt?] = [nil, 0, 2, 3, 4, 6, 7, 8]
    nonisolated private static let otherPorts: [String?] = [
        AVAudioSession.Port.bluetoothA2DP.rawValue, AVAudioSession.Port.builtInSpeaker.rawValue, nil,
    ]
    private var replug: UInt { Reason.newDeviceAvailable.rawValue }

    @Test("the hard-coded raw value is the SDK's .newDeviceAvailable")
    func rawValueIsTheSDKs() {
        #expect(RouteRecovery.newDeviceAvailableRawValue == Reason.newDeviceAvailable.rawValue)
    }

    @Test("the lost port class arriving as a new device is a re-plug",
          arguments: [AVAudioSession.Port.headphones, .bluetoothA2DP, .usbAudio])
    func theLostPortArrivingIsAReplug(port: AVAudioSession.Port) {
        #expect(RouteRecovery.isReplug(reasonRawValue: replug, newOutputPortType: port.rawValue,
                                       lostOutputPortType: port.rawValue))
    }

    @Test("the lost port under any other reason, or none, is not a re-plug",
          arguments: RouteRecoveryRuleTests.otherReasons)
    func otherReasonsAreNot(reason: UInt?) {
        let port = AVAudioSession.Port.headphones.rawValue
        #expect(!RouteRecovery.isReplug(reasonRawValue: reason, newOutputPortType: port,
                                        lostOutputPortType: port))
    }

    @Test("a different port class, or no output at all, is not the lost one returning",
          arguments: RouteRecoveryRuleTests.otherPorts)
    func anotherPortIsNot(newPort: String?) {
        #expect(!RouteRecovery.isReplug(reasonRawValue: replug, newOutputPortType: newPort,
                                        lostOutputPortType: AVAudioSession.Port.headphones.rawValue))
    }

    @Test("a loss whose port was not reported never matches, not even a route that reports none",
          arguments: [AVAudioSession.Port.headphones.rawValue, nil])
    func anUnreportedLostPortNeverMatches(newPort: String?) {
        #expect(!RouteRecovery.isReplug(reasonRawValue: replug, newOutputPortType: newPort,
                                        lostOutputPortType: nil))
    }
}
