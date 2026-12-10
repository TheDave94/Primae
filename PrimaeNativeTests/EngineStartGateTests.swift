// EngineStartGateTests.swift
// PrimaeNativeTests — SDK27 (2026-11-24, seat ruling 1)
//
// The ordering `EngineStartGate` guarantees, with fake operations (the
// simulator cannot run AVAudioEngine): the engine is never started before the
// asynchronous session activation has COMPLETED; requests made during an
// activation join it (one activation, one start) and run in order once the
// engine runs; a running engine runs the request at once (the per-touch hot
// path); a failed configuration or start drops the request. The session
// configuration runs before every activation.
// The device halves (a real cold AudioEngine and a real live voice) are in
// AudioEngineTests.

import Testing
import Foundation
import Synchronization
@testable import PrimaeNative

@MainActor
final class FakeStartOps {
    var running = false
    var prepareThrows = false
    var startThrows = false
    var log: [String] = []
    private var release: CheckedContinuation<Void, Never>?
    private(set) var activationsBegun = 0

    /// Completes the activation in flight.
    func finishActivation() { release?.resume(); release = nil }

    var operations: EngineStartGate.Operations {
        EngineStartGate.Operations(
            prepare: { [unowned self] in
                self.log.append("prepare")
                if self.prepareThrows { throw CocoaError(.featureUnsupported) }
            },
            activate: { [unowned self] in
                self.activationsBegun += 1
                self.log.append("activate.begin")
                await withCheckedContinuation { self.release = $0 }
                self.log.append("activate.end")
            },
            isRunning: { [unowned self] in self.running },
            start: { [unowned self] in
                self.log.append("start")
                if self.startThrows { throw CocoaError(.featureUnsupported) }
                self.running = true
            })
    }
}

@Suite("SDK27: the engine starts only after the asynchronous activation", .isolatedDefaults)
@MainActor struct EngineStartGateTests {

    /// Lets the gate's task reach its `await` (or finish after a release).
    private func yieldMain(_ n: Int = 5) async { for _ in 0..<n { await Task.yield() } }

    /// ENGINEGATE (2026-12-08): session work on a dedicated OS thread. Off the
    /// main thread like the production runner (`detachedSessionWork`), and off
    /// the cooperative pool, so work a test holds on purpose takes no pool
    /// thread from the rest of the parallel run (HANG74: 3 threads on the
    /// hosted CI runners). The awaiting gate task suspends; it holds nothing.
    static let dedicatedThreadSessionWork: EngineStartGate.SessionWorkRunner = { work in
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let thread = Thread { work(); c.resume() }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    @Test("the start waits for the activation to COMPLETE, then the request runs")
    func startFollowsCompletedActivation() async {
        let ops = FakeStartOps()
        let gate = EngineStartGate(operations: ops.operations)
        var ran: [String] = []
        gate.whenRunning { ran.append("play") }
        #expect(!ops.running, "the engine started synchronously, before the activation")
        #expect(ran.isEmpty)
        await yieldMain()
        #expect(ops.log == ["prepare", "activate.begin"], "the start overtook the activation in flight: \(ops.log)")
        #expect(!ops.running)
        ops.finishActivation()
        await gate.settle()
        #expect(ops.log == ["prepare", "activate.begin", "activate.end", "start"])
        #expect(ran == ["play"])
        #expect(gate.startCount == 1)
    }

    @Test("requests during one activation join it: one activation, one start, run in order")
    func requestsJoinOneActivation() async {
        let ops = FakeStartOps()
        let gate = EngineStartGate(operations: ops.operations)
        var ran: [Int] = []
        gate.whenRunning()                 // the launch start
        gate.whenRunning { ran.append(1) } // a load's play
        await yieldMain()
        gate.whenRunning { ran.append(2) } // a play during the activation
        #expect(gate.isStarting)
        ops.finishActivation()
        await gate.settle()
        #expect(ops.activationsBegun == 1)
        #expect(ops.log.filter { $0 == "start" }.count == 1)
        #expect(gate.activationCount == 1)
        #expect(ran == [1, 2])
    }

    @Test("a running engine runs the request at once, with no activation (the per-touch path)")
    func runningEngineRunsNow() async {
        let ops = FakeStartOps()
        ops.running = true
        let gate = EngineStartGate(operations: ops.operations)
        var ran = false
        gate.whenRunning { ran = true }
        #expect(ran)
        #expect(!gate.isStarting)
        #expect(ops.log.isEmpty)
    }

    @Test("a failed configuration reports it, begins no activation and no start, and drops the request")
    func failedPrepareDrops() async {
        let ops = FakeStartOps()
        ops.prepareThrows = true
        let gate = EngineStartGate(operations: ops.operations)
        var failures = 0
        gate.onPrepareFailure = { _ in failures += 1 }
        var ran = false
        gate.whenRunning { ran = true }
        await gate.settle()
        #expect(failures == 1)
        #expect(!gate.isStarting)
        #expect(ops.log == ["prepare"])
        #expect(!ran)
        ops.prepareThrows = false
        gate.whenRunning { ran = true }
        await yieldMain()
        ops.finishActivation()
        await gate.settle()
        #expect(ran, "a later request must configure, activate and start again")
    }

    @Test("a failed start reports it and drops the requests; the next request activates again")
    func failedStartDropsAndRetries() async {
        let ops = FakeStartOps()
        ops.startThrows = true
        let gate = EngineStartGate(operations: ops.operations)
        var failures = 0
        gate.onStartFailure = { _ in failures += 1 }
        var ran = false
        gate.whenRunning { ran = true }
        await yieldMain()
        ops.finishActivation()
        await gate.settle()
        #expect(failures == 1)
        #expect(!ran)
        #expect(gate.startCount == 0)
        ops.startThrows = false
        gate.whenRunning { ran = true }
        await yieldMain()
        ops.finishActivation()
        await gate.settle()
        #expect(ran)
        #expect(gate.activationCount == 2)
    }

    @Test("an engine already started elsewhere during the activation is not started twice")
    func alreadyRunningAfterActivationIsNotRestarted() async {
        let ops = FakeStartOps()
        let gate = EngineStartGate(operations: ops.operations)
        var ran = false
        gate.whenRunning { ran = true }
        await yieldMain()
        ops.running = true
        ops.finishActivation()
        await gate.settle()
        #expect(!ops.log.contains("start"))
        #expect(ran)
    }

    @Test("the production configuration step runs OFF the main thread")
    func productionPrepareRunsOffMain() async throws {
        let onMain = Mutex<Bool?>(nil)
        let prepare = EngineStartGate.offMain(on: EngineStartGate.detachedSessionWork) { onMain.withLock { $0 = Thread.isMainThread } }
        try await prepare()
        #expect(onMain.withLock { $0 } == false, "setCategory on the main thread is a Hang Risk while the session is active")
    }

    /// POOLHOLD (2026-12-10): the prepare runs through a session-work runner, which returns nothing, so a throw in
    /// the configuration is carried back and rethrown: the gate's `onPrepareFailure` (the "Audio nicht verfügbar"
    /// toast) depends on it. Through the dedicated-thread runner, as `AudioEngineRenderPinTests` uses it.
    @Test("a configuration that throws is rethrown by the off-main prepare, on either runner")
    func offMainPrepareRethrows() async {
        let runners: [EngineStartGate.SessionWorkRunner] = [EngineStartGate.detachedSessionWork,
                                                            Self.dedicatedThreadSessionWork]
        for run in runners {
            let prepare = EngineStartGate.offMain(on: run) { throw CocoaError(.featureUnsupported) }
            await #expect(throws: CocoaError.self) { try await prepare() }
        }
    }
    // MARK: Session work outside an activation (the route-change IO buffer)

    @Test("session work (the route-change IO buffer) runs OFF the main thread")
    func sessionWorkRunsOffMain() async {
        let ops = FakeStartOps()
        ops.running = true
        let gate = EngineStartGate(operations: ops.operations)
        let onMain = Mutex<[Bool]>([])
        gate.performSessionWork { onMain.withLock { $0.append(Thread.isMainThread) } }
        await gate.settle()
        #expect(onMain.withLock { $0 } == [false],
                "setPreferredIOBufferDuration on the main thread is a Hang Risk while the session is active")
    }

    @Test("session work waits for an activation in flight, and the start is not reordered behind it")
    func sessionWorkFollowsPendingActivation() async {
        let ops = FakeStartOps()
        let gate = EngineStartGate(operations: ops.operations)
        let ran = Mutex<[String]>([])
        gate.whenRunning { ran.withLock { $0.append("play") } }
        await yieldMain()
        gate.performSessionWork { ran.withLock { $0.append("iobuffer") } }
        await yieldMain()
        #expect(ran.withLock { $0 }.isEmpty, "the session work overtook the activation in flight")
        ops.finishActivation()
        await gate.settle()
        #expect(ran.withLock { $0 } == ["play", "iobuffer"])
        #expect(ops.log == ["prepare", "activate.begin", "activate.end", "start"])
    }

    /// The work is held until main has looked, so it runs through
    /// `dedicatedThreadSessionWork`, never the production runner: held on a
    /// detached task it would sit on a cooperative-pool thread for as long as
    /// main takes to get there, and main's own resumptions go through that
    /// pool (ENGINEGATE, after HANG74). Work that does land on the pool is
    /// recorded and not held, so that fails the test instead of wedging the
    /// run. That the PRODUCTION runner is off main stays pinned by
    /// `sessionWorkRunsOffMain`.
    ///
    /// Mutation check: build this gate without `sessionWorkRunner:` (the
    /// production detached runner). The test goes RED on "held session work
    /// ran on a cooperative-pool thread" and on the activation check, with no
    /// hang.
    @Test("an activation begun after session work waits for it")
    func laterActivationWaitsForSessionWork() async {
        let ops = FakeStartOps()
        let gate = EngineStartGate(operations: ops.operations, sessionWorkRunner: Self.dedicatedThreadSessionWork)
        let release = Mutex<Bool>(false)
        let order = Mutex<[String]>([])
        let ranOnMain = Mutex<Bool>(false)
        let ranOnPool = Mutex<Bool>(false)
        let timedOut = Mutex<Bool>(false)
        let mainBlocked = Mutex<Bool>(false)
        // Set on main the moment both gate calls below have RETURNED. Until
        // then main is, by construction, inside one of them.
        let gateCallsReturned = Mutex<Bool>(false)
        gate.performSessionWork {
            // Work that runs ON the main thread (the mutation that inlines
            // performSessionWork) must not spin: the release below is set on
            // main, so a spin there would deadlock the run instead of
            // reporting RED. It is detected directly and recorded below.
            if Thread.isMainThread { ranOnMain.withLock { $0 = true }; return }
            // Held on a pool thread it would take that thread from every
            // other suite until main gets round to the release: not held.
            if CooperativePool.isCurrentThread { ranOnPool.withLock { $0 = true }; return }
            // Off main, the spin ends when the test sets `release`, which it
            // always does. The bound is a backstop only, NOT a timing
            // assertion: a 2 s bound here failed the full device suite
            // (INTEG 2026-11-25) because the main actor was starved for
            // minutes while the parallel Swift Testing suites queued on it
            // (XCTest had already finished), so `release` arrived late with
            // nothing wrong.
            //
            // The defect this guards against is the GATE blocking main on
            // this work (a synchronous wait inside performSessionWork or
            // whenRunning). That is exactly "main has not returned from the
            // gate calls while this work runs", so the spin gives up early on
            // that condition and on nothing else. An earlier version read
            // main's CPU time instead and gave up when it had not moved for
            // 5 s: that cannot tell a gate wait from main stalled ANYWHERE
            // else, e.g. another @MainActor suite's semaphore wait
            // (AudioSignalProbeTests waits up to 5 s on a worker thread that
            // a saturated -Onone pool delays), and it failed the full
            // SUITETIME device run (INTEG-R33, 2026-11-28).
            let deadline = Date().addingTimeInterval(600)
            let started = Date()
            while !release.withLock({ $0 }) {
                if Date() >= deadline { timedOut.withLock { $0 = true }; return }
                if !gateCallsReturned.withLock({ $0 }), Date().timeIntervalSince(started) >= 5 {
                    mainBlocked.withLock { $0 = true }; return
                }
                usleep(1_000)
            }
            order.withLock { $0.append("iobuffer") }
        }
        gate.whenRunning()
        gateCallsReturned.withLock { $0 = true }
        await yieldMain()
        #expect(ops.log.isEmpty, "the activation began while earlier session work was still running: \(ops.log)")
        release.withLock { $0 = true }
        if ranOnMain.withLock({ $0 }) {
            Issue.record("session work ran on the main thread")
        }
        if ranOnPool.withLock({ $0 }) {
            Issue.record("held session work ran on a cooperative-pool thread")
        }
        if mainBlocked.withLock({ $0 }) {
            Issue.record("the gate blocked the main thread on the session work (its calls had not returned after 5 s)")
        }
        if timedOut.withLock({ $0 }) {
            Issue.record("session work never observed the release (600 s backstop)")
        }
        for _ in 0..<2000 where ops.activationsBegun == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(ops.activationsBegun == 1, "the activation never began after the session work finished")
        #expect(order.withLock { $0 } == ["iobuffer"])
        ops.finishActivation()
        await gate.settle()
        #expect(ops.log == ["prepare", "activate.begin", "activate.end", "start"])
    }
}
