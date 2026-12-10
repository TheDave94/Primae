// OffPoolWait.swift
// PrimaeNativeTests: lane POOLHOLD (2026-12-10)
//
// A blocking wait (`DispatchGroup.wait`, `DispatchSemaphore.wait`) taken on the
// test's own thread blocks either the main thread (a `@MainActor` test) or a
// cooperative-pool thread (a `nonisolated` one). The pool is fixed at the CPU
// count (3 threads on the hosted CI runners), so a wait there takes a thread
// from every other suite of the parallel run (HANG74, ENGINEGATE). This helper
// takes the wait on a dedicated OS thread instead and suspends the test until
// it returns: the test holds no thread while it waits. The same shape as
// `RecognizerModelCacheTests.runOffPool`'s watcher thread.

import Foundation

nonisolated enum OffPoolWait {
    /// Runs `wait`, a blocking wait that returns its verdict, on a dedicated
    /// thread, and resumes with that verdict and whether the wait blocked a
    /// test thread, i.e. ran on the main thread or a cooperative-pool thread
    /// (it must not: callers expect `blockedTestThread == false`).
    static func run(_ wait: @escaping @Sendable () -> Bool) async -> (verdict: Bool, blockedTestThread: Bool) {
        await withCheckedContinuation { (c: CheckedContinuation<(verdict: Bool, blockedTestThread: Bool), Never>) in
            let thread = Thread {
                let blocked = Thread.isMainThread || CooperativePool.isCurrentThread
                c.resume(returning: (wait(), blocked))
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }
}
