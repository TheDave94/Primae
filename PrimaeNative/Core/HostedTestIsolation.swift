// HostedTestIsolation.swift
// PrimaeNative
//
// R-052 (audit 2026-10-13): keep the hosted unit tests out of the pilot's
// own preferences.
//
// `PrimaeNativeTests` runs INSIDE the app (`TEST_HOST` = Primae.app), and
// Debug-Study and Release-Study share the bundle id
// `com.flamingistan.primae.study` — one install slot. A device test run
// therefore executes ~1000 tests in the study iPad's real container, and
// every test that sets a participant id, an enrolment instant, an arm
// override or a comparison switch through `UserDefaults.standard` wrote it
// into the PILOT's preferences domain. Restores were partial (participantId
// and enrolledAt were never restored by several suites), a run killed at a
// tool timeout skips every `defer`, and the documented recovery
// (uninstall) deletes every un-exported child. Test-side save/restore can
// never be complete, so the fix is at the process boundary instead.
//
// When the process is hosting XCTest — the same `XCTestCase` check
// `MainEntryPoint` already uses to start the empty `TestApp` — the
// `+[NSUserDefaults standardUserDefaults]` class getter is exchanged for
// one that returns a separate suite, wiped at launch. Every read and
// write any test (or code under test) makes through `UserDefaults.standard`
// then lands in that suite; the app's own domain is never touched.
//
// Not reached by the pilot: the shipped app never loads XCTest, and an
// app launched by a UI test does not host it either (the runner is a
// separate process), so `installIfHostingTests()` is a no-op there.
// Application Support is NOT redirected: the study stores are stubbed in
// the test fixture (`TracingDependencies.stub`) and the store tests use
// temporary directories.
//
// P-12 (audit 2026-12-06): one redirected domain is shared by every test in
// the run, and Swift Testing runs suites in PARALLEL (`.serialized` orders
// tests within one suite only). Suites that enrol a child, set an arm
// override or flip a comparison switch therefore raced each other through
// that one domain. `scopedDefaults` is the per-test seam: a task-local that,
// when set, the redirected getter answers instead of the shared suite. The
// test target's `.isolatedDefaults` trait sets it to a fresh, throw-away
// domain around each test, so every `UserDefaults.standard` read and write
// that test makes — its own, `ParticipantStore`'s, `StudyComparisonSettings`'
// and the view model's — lands in a domain no other test can see. Task-locals
// follow the test into its child tasks and `Task {}` (not `Task.detached` or a
// GCD hop). The app never consults it: the getter is only exchanged when the
// process hosts XCTest, so production keeps `UserDefaults.standard`.

import Foundation
import ObjectiveC

nonisolated public enum HostedTestIsolation {
    /// The preferences domain the hosted tests read and write instead of
    /// the app's own.
    public static let suiteName = "de.flamingistan.primae.hosted-tests"

    nonisolated(unsafe) private static var installed = false

    /// Whether `UserDefaults.standard` has been redirected in this process.
    public static var isActive: Bool { installed }

    /// One test's own preferences domain (P-12). A class so the task-local
    /// can hold it: `UserDefaults` is thread-safe but not declared Sendable.
    nonisolated public final class Scope: @unchecked Sendable {
        public let defaults: UserDefaults
        public init(defaults: UserDefaults) { self.defaults = defaults }
    }

    /// The domain `UserDefaults.standard` answers for the CURRENT task, when
    /// set; nil means the shared hosted-test domain. Consulted only after
    /// `installIfHostingTests()` exchanged the getter, i.e. never in the app.
    @TaskLocal public static var scopedDefaults: Scope? = nil

    /// Redirects `UserDefaults.standard` to `suiteName` when this process
    /// hosts XCTest; does nothing otherwise. Call first thing in `main`,
    /// before any code reads a default. Idempotent.
    public static func installIfHostingTests() {
        guard !installed, NSClassFromString("XCTestCase") != nil else { return }
        // A clean domain per run, like a fresh CI simulator.
        UserDefaults().removePersistentDomain(forName: suiteName)
        guard let original = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard)),
              let replacement = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.primaeHostedTestStandard))
        else { return }
        method_exchangeImplementations(original, replacement)
        installed = true
    }
}

extension UserDefaults {
    nonisolated(unsafe) fileprivate static let primaeHostedTestSuite =
        UserDefaults(suiteName: HostedTestIsolation.suiteName) ?? UserDefaults()

    /// After the exchange this body answers `UserDefaults.standard`: the
    /// current test's own domain inside an `.isolatedDefaults` scope (P-12),
    /// the shared hosted-test domain otherwise.
    @objc nonisolated fileprivate class var primaeHostedTestStandard: UserDefaults {
        HostedTestIsolation.scopedDefaults?.defaults ?? primaeHostedTestSuite
    }
}
