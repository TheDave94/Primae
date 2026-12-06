// IsolatedDefaults.swift
// PrimaeNativeTests
//
// P-12 (audit 2026-12-06): a test must not mutate global state (CLAUDE.md,
// Test Infrastructure). Swift Testing runs suites in PARALLEL, and
// `@Suite(.serialized)` orders tests within ONE suite only, so every suite
// that enrols a child, sets an arm override, flips `studyMode` or a
// comparison switch raced every other such suite through the one shared
// `UserDefaults.standard` domain of the hosted test run (R-052).
//
// `.isolatedDefaults` gives each test of a suite its own preferences domain.
// It sets `HostedTestIsolation.scopedDefaults` (the production seam) to a
// fresh `UserDefaults(suiteName:)` for the duration of the test, and removes
// that domain afterwards. Inside the scope `UserDefaults.standard` IS that
// domain — for the test's own code and for the code under test
// (`ParticipantStore`, `StudyComparisonSettings`, the view model's persisted
// toggles) alike — so a suite needs no save/restore of its own, and no
// other suite can observe or overwrite its keys. Tests write through
// `TestDefaults.current`, which names the domain they are in.
//
// Each test starts from an EMPTY domain, i.e. a freshly installed device:
// not enrolled, no participant id, no overrides, every switch at its default.
//
// Limit: the scope is a task-local. It follows the test into child tasks and
// `Task {}`; work hopped to `Task.detached` or a GCD queue reads the shared
// domain instead. None of the isolated suites does either.
//
// Pinned by `IsolatedDefaultsTests`.

import Testing
import Foundation
@testable import PrimaeNative

/// Runs each test of the suite (or the single test) it is attached to in its
/// own, initially empty `UserDefaults` domain.
nonisolated struct IsolatedDefaultsTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    /// One scope per test case; none around the suite as a whole, so tests of
    /// one suite never share a domain either.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> IsolatedDefaultsTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @concurrent @Sendable () async throws -> Void) async throws {
        try await TestDefaults.withIsolatedDomain { try await function() }
    }
}

extension Trait where Self == IsolatedDefaultsTrait {
    /// Each test gets its own throw-away `UserDefaults.standard` (P-12).
    static var isolatedDefaults: Self { Self() }
}

nonisolated enum TestDefaults {
    struct NotHosted: Error, CustomStringConvertible {
        var description: String {
            "UserDefaults.standard is not redirected in this process (HostedTestIsolation inactive) — " +
            "an isolated test would write the app's own domain"
        }
    }

    /// The domain the current test reads and writes. Only meaningful inside
    /// an `.isolatedDefaults` scope; outside one it records an issue.
    static var current: UserDefaults {
        if let scope = HostedTestIsolation.scopedDefaults { return scope.defaults }
        Issue.record("TestDefaults.current used outside an .isolatedDefaults scope")
        return .standard
    }

    /// Runs `body` with `UserDefaults.standard` answering a fresh domain, then
    /// deletes that domain.
    static func withIsolatedDomain<R>(isolation: isolated (any Actor)? = #isolation,
                                      _ body: () async throws -> R) async throws -> R {
        // Without the redirect, `UserDefaults.standard` ignores the scope and
        // the test would write the app's own (on the iPad: the pilot's) domain.
        guard HostedTestIsolation.isActive else { throw NotHosted() }
        let name = "de.flamingistan.primae.test-\(UUID().uuidString)"
        guard let domain = UserDefaults(suiteName: name) else {
            preconditionFailure("UserDefaults(suiteName:) refused \(name)")
        }
        defer { domain.removePersistentDomain(forName: name) }
        return try await HostedTestIsolation.$scopedDefaults.withValue(
            HostedTestIsolation.Scope(defaults: domain)
        ) {
            try await body()
        }
    }
}
