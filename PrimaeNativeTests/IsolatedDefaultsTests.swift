// IsolatedDefaultsTests.swift
// PrimaeNativeTests
//
// P-12 (audit 2026-12-06): pins the per-test preferences domain that
// `.isolatedDefaults` gives a suite (IsolatedDefaults.swift), and shows the
// cross-suite corruption it removes.
//
// `concurrentWritersCorruptEachOtherInOneDomain` is the "put the global write
// back" demonstration, run every time: two concurrent tasks — standing in for
// two suites — write the same `ParticipantStore` override through ONE shared
// domain, in a forced order, and the first one reads back the other's value.
// `concurrentWritersInOwnDomainsKeepTheirValues` runs the identical exchange
// with each task in its own domain, and each keeps its value.
//
// Mutation checks (read "Test run with N tests" before believing a colour):
//   M1  `HostedTestIsolation.primaeHostedTestStandard` returns
//       `primaeHostedTestSuite` only (ignores `scopedDefaults`) → RED:
//       standardIsTheTestsOwnDomain, concurrentWritersInOwnDomainsKeepTheirValues.
//   M2  `IsolatedDefaultsTrait.provideScope` calls `function()` without
//       `withIsolatedDomain` → RED: standardIsTheTestsOwnDomain.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct IsolatedDefaultsTests {

    @Test("inside .isolatedDefaults, UserDefaults.standard is the test's own fresh domain, not the shared one")
    func standardIsTheTestsOwnDomain() throws {
        let scope = try #require(HostedTestIsolation.scopedDefaults,
                                 "the trait did not open a scope around the test")
        #expect(UserDefaults.standard === scope.defaults,
                "UserDefaults.standard does not answer the test's own domain")
        #expect(TestDefaults.current === scope.defaults)
        // A fresh install: nothing another test wrote is visible.
        #expect(ParticipantStore.isEnrolled == false)
        #expect(ParticipantStore.audioConditionOverride == nil)

        let key = "de.flamingistan.primae.p12-probe-\(UUID().uuidString)"
        UserDefaults.standard.set("probe", forKey: key)
        #expect(scope.defaults.string(forKey: key) == "probe")
        // A separate instance over the SHARED hosted-test domain: the write
        // never reached it, so no other suite can read it.
        #expect(UserDefaults(suiteName: HostedTestIsolation.suiteName)?.object(forKey: key) == nil,
                "an isolated write reached the domain every other suite shares")
    }

    @Test("two concurrent writers sharing ONE domain corrupt each other (the race P-12 removes)")
    func concurrentWritersCorruptEachOtherInOneDomain() async throws {
        let seen = try await Self.exchange(isolated: false)
        #expect(seen == .phoneme,
                "control: through one shared domain the first writer must read the second writer's value")
    }

    @Test("the same two concurrent writers, each in its own domain, keep their own values")
    func concurrentWritersInOwnDomainsKeepTheirValues() async throws {
        let seen = try await Self.exchange(isolated: true)
        #expect(seen == .silent, "a writer in its own domain read another writer's override")
    }

    // MARK: - The exchange

    @MainActor final class Handshake {
        var aWrote = false
        var bWrote = false
    }

    /// A writes `.silent`, waits until B has written `.phoneme`, then reads.
    /// B waits for A's write before its own, so the order is forced. With
    /// `isolated`, each runs in a domain of its own (as two `.isolatedDefaults`
    /// suites do); without, both use the current test's domain (as two suites
    /// sharing `UserDefaults.standard` did). Returns what A reads back.
    static func exchange(isolated: Bool) async throws -> PilotAudioCondition? {
        let h = Handshake()
        async let a = writerA(h, isolated: isolated)
        async let b: Void = writerB(h, isolated: isolated)
        let seen = try await a
        try await b
        #expect(h.aWrote && h.bWrote, "the handshake did not complete")
        return seen
    }

    static func waitFor(_ flag: @MainActor () -> Bool) async {
        var spins = 0
        while !flag(), spins < 10_000 { spins += 1; await Task.yield() }
    }

    static func writerA(_ h: Handshake, isolated: Bool) async throws -> PilotAudioCondition? {
        func body() async -> PilotAudioCondition? {
            ParticipantStore.audioConditionOverride = .silent
            h.aWrote = true
            await waitFor { h.bWrote }
            return ParticipantStore.audioConditionOverride
        }
        return isolated ? try await TestDefaults.withIsolatedDomain { await body() } : await body()
    }

    static func writerB(_ h: Handshake, isolated: Bool) async throws {
        func body() async {
            await waitFor { h.aWrote }
            ParticipantStore.audioConditionOverride = .phoneme
            h.bWrote = true
        }
        if isolated { try await TestDefaults.withIsolatedDomain { await body() } } else { await body() }
    }
}
