// AudioRouteObserverTests.swift
// PrimaeNativeTests
//
// Lane COVGAP9 (2026-12-14): `AudioRouteObserver` turns a route-change
// notification into `(reason, outputLost, port, previousPort)` for the view
// model. Every test of the view model's handler (AudioRouteChangeTests,
// RouteRecoveryTests, LifecycleBlockedSessionTests) passes `outputLost`
// itself, so the observer's own decision — only `.oldDeviceUnavailable` is
// a lost output — was reached by nothing. It is read through `decode`, the
// observer's pure half: posting a real `routeChangeNotification` would reach
// every live view model in every parallel suite.

import AVFoundation
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct AudioRouteObserverTests {

    private typealias Reason = AVAudioSession.RouteChangeReason

    private func info(_ reason: Any?) -> [AnyHashable: Any] {
        guard let reason else { return [:] }
        return [AVAudioSessionRouteChangeReasonKey: reason]
    }

    /// Mutation: `reason == .newDeviceAvailable` → RED.
    @Test("only oldDeviceUnavailable is a lost output; the reason's raw value is passed through")
    func onlyOldDeviceUnavailableIsLost() {
        let lost = AudioRouteObserver.decode(info(NSNumber(value: Reason.oldDeviceUnavailable.rawValue)))
        #expect(lost.reasonRawValue == Reason.oldDeviceUnavailable.rawValue)
        #expect(lost.outputLost)
        for reason in [Reason.newDeviceAvailable, .categoryChange, .override, .wakeFromSleep,
                       .noSuitableRouteForCategory, .routeConfigurationChange, .unknown] {
            let change = AudioRouteObserver.decode(info(NSNumber(value: reason.rawValue)))
            #expect(change.reasonRawValue == reason.rawValue, "\(reason.rawValue)")
            #expect(!change.outputLost, "reason \(reason.rawValue) read as a lost output")
        }
    }

    /// Mutation: `outputLost: reason != .newDeviceAvailable` → a missing
    /// reason reads as lost → RED.
    @Test("no reason, or a reason that is not a number: nil and not lost")
    func missingReason() {
        for userInfo in [nil, [:], info("2")] as [[AnyHashable: Any]?] {
            let change = AudioRouteObserver.decode(userInfo)
            #expect(change.reasonRawValue == nil)
            #expect(!change.outputLost)
            #expect(change.previousOutputPortType == nil)
        }
    }

    @Test("a raw value outside the enum is passed through but is not a lost output")
    func unknownRawValue() {
        let change = AudioRouteObserver.decode(info(NSNumber(value: 999)))
        #expect(change.reasonRawValue == 999)
        #expect(!change.outputLost)
    }

    @Test("a previous route that is not a route description names no lost port")
    func previousRouteOfTheWrongType() {
        var userInfo = info(NSNumber(value: Reason.oldDeviceUnavailable.rawValue))
        userInfo[AVAudioSessionRouteChangePreviousRouteKey] = "Speaker"
        #expect(AudioRouteObserver.decode(userInfo).previousOutputPortType == nil)
    }
}
