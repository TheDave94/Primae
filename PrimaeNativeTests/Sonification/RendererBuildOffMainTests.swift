// RendererBuildOffMainTests.swift
// PrimaeNativeTests: lane RENDERFREEZE (2026-11-28)
//
// Up to r32 a letter loaded before the launch prewarm had built its renderer built the TDPSOLA2 pair ON THE MAIN
// THREAD: 2.2-6.2 s on the iPad (Debug-Study), the child-facing UI frozen for all of it. A load now has its pair
// built through the voice's `buildRenderers` (production: off the main thread) and binds it, sounding if it is
// meant to, once it is published. These cases run the PRODUCTION runner with a slow builder seam.
//
// Mutation check: make `requestRenderer` build inline (`make(source)` then `store.put` with no `buildRenderers`
// hop), i.e. the r32 main-thread build. `loadReturnsBeforeTheBuildAndTheBuildIsOffMain` goes RED.

import Testing
import Foundation
@testable import PrimaeNative

/// HANG74: whether the calling thread is one of Swift concurrency's cooperative-pool threads. Their number is fixed
/// at the CPU count (3 on the hosted CI runners), so a test's blocking wait there takes a thread from every other
/// suite in the parallel run. A job running on the pool is on the cooperative root queue
/// (`com.apple.root.<qos>-qos.cooperative`); the main thread and a plain `Thread` are not.
nonisolated enum CooperativePool {
    static var isCurrentThread: Bool {
        String(cString: __dispatch_queue_get_label(nil)).hasSuffix(".cooperative")
    }
}

@Suite("RENDERFREEZE: a load's renderer build never runs on the main thread", .isolatedDefaults)
@MainActor struct RendererBuildOffMainTests {

    /// A builder that takes time: it waits for `release()` (bounded at 1 s, so a build that runs on the main
    /// thread stalls the test, it does not hang it) and records the thread it ran on.
    ///
    /// HANG74 (2026-12-08): a held build never waits on a cooperative-pool thread for longer than
    /// `poolHoldLimit`. The test that releases it is @MainActor, and each `Task.sleep` it takes on the way there
    /// resumes through the pool. The hosted CI runners have 3 CPUs (`-j3`), so the simulator's pool has 3 threads,
    /// and a few waits like this one wedge the whole parallel Swift Testing run until the hold times out:
    /// `ObserveWaitsForRendererTests` held a 900 s build on the pool, and jobs 147551575535 (M5, 2026-12-08) and
    /// 146492244326, 146523320640, 146552688077 (Release-Study, 2026-12-07) went silent mid-run until the job
    /// timeout. Past the limit a build on the pool does not wait at all: it is recorded (`onPool`) and the test
    /// fails instead of hanging the run. These cases keep the production runner (the pool) at the 1 s default.
    nonisolated final class SlowBuilder: @unchecked Sendable {
        static let poolHoldLimit: TimeInterval = 1
        private let lock = NSLock()
        private let gate = DispatchSemaphore(value: 0)
        private let timeout: TimeInterval
        init(timeout: TimeInterval = 1) { self.timeout = timeout }
        private var records: [(key: String, onMain: Bool, onPool: Bool)] = []
        var calls: [(key: String, onMain: Bool, onPool: Bool)] { lock.lock(); defer { lock.unlock() }; return records }
        func release(_ n: Int = 1) { for _ in 0..<n { gate.signal() } }
        func make(_ s: SonificationSource) -> (TDPSOLA2, TDPSOLA2) {
            let onPool = CooperativePool.isCurrentThread
            lock.lock(); records.append((s.key, Thread.isMainThread, onPool)); lock.unlock()
            if !onPool || timeout <= Self.poolHoldLimit {
                _ = gate.wait(timeout: .now() + timeout)
            }
            return LiveSonificationAudio.makeRendererPair(s)
        }
    }

    /// A build runner on a dedicated OS thread: off the main thread like the production runner
    /// (`LiveSonificationAudio.offMainRendererBuild`), and off the cooperative pool, so a build a test holds for
    /// long takes no pool thread from the rest of the parallel run (HANG74).
    nonisolated static let dedicatedThreadBuild: LiveSonificationAudio.RendererBuildRunner = { work in
        let thread = Thread { work() }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    static func voice(_ b: SlowBuilder) -> LiveSonificationAudio {
        let sources = ["a": LiveSonificationAudioTests.tone("a"), "m": LiveSonificationAudioTests.tone("m", hz: 150)]
        return LiveSonificationAudio(host: HostSpy(), output: FakeLiveOutput(), kernel: LiveSonificationKernel(),
                                     fadeOutSeconds: 0.05, observeSession: false,
                                     buildRenderers: LiveSonificationAudio.offMainRendererBuild,
                                     makePair: { b.make($0) },
                                     resolve: { name, _ in sources[name] })
    }

    /// Lets the main actor run (the hop that registers a published pair) until `done`, at most 5 s.
    static func settle(_ done: @MainActor () -> Bool) async {
        for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("an un-prewarmed load returns before its renderer is built, the build runs off the main thread, and the observe sound starts when it is ready")
    func loadReturnsBeforeTheBuildAndTheBuildIsOffMain() async {
        let b = SlowBuilder()
        let v = Self.voice(b)
        v.loadAudioFile(named: "a", autoplay: true)
        #expect(!v.isPlaying, "the load waited for the renderer build (r32: built on the main thread)")
        #expect(v.loadedKey == "a", "the load is recorded at once")
        b.release()
        await Self.settle { v.isPlaying }
        #expect(b.calls.count == 1)
        #expect(b.calls.first?.onMain == false, "the renderer was built on the main thread")
        #expect(v.mainActorBuilds == 0)
        #expect(v.isPlaying && v.kernel.gateRequested, "the observe sound did not start once the renderer was ready")
    }

    @Test("HANG74: the pool check tells a cooperative-pool thread from the main thread and from a dedicated thread")
    func cooperativePoolCheck() async {
        #expect(!CooperativePool.isCurrentThread, "the main thread read as a cooperative-pool thread")
        let detached = await Task.detached(priority: .userInitiated) { CooperativePool.isCurrentThread }.value
        #expect(detached, "a detached task's thread did not read as a cooperative-pool thread")
        let dedicated = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            Thread { c.resume(returning: CooperativePool.isCurrentThread) }.start()
        }
        #expect(!dedicated, "a dedicated thread read as a cooperative-pool thread")
    }

    @Test("a stop before the renderer is ready: nothing sounds when it arrives")
    func stopBeforeReadyStaysSilent() async {
        let b = SlowBuilder()
        let v = Self.voice(b)
        v.loadAudioFile(named: "a", autoplay: true)
        v.stop()
        b.release()
        await Self.settle { v.awaitingRenderers.isEmpty }
        #expect(v.awaitingRenderers.isEmpty, "the published pair was never registered")
        #expect(!v.isPlaying && !v.kernel.gateRequested, "a stopped load sounded when its renderer arrived")
        #expect(v.loadedKey == nil)
    }

    @Test("a switch while the first letter's renderer is building: only the second letter sounds, once its own is ready")
    func switchWhileBuildingPlaysOnlyTheNewLetter() async {
        let b = SlowBuilder()
        let v = Self.voice(b)
        v.loadAudioFile(named: "a", autoplay: true)
        v.loadAudioFile(named: "m", autoplay: true)
        b.release(2)
        await Self.settle { v.awaitingRenderers.isEmpty && v.isPlaying }
        #expect(Set(b.calls.map(\.key)) == ["a", "m"])
        #expect(b.calls.allSatisfy { !$0.onMain })
        #expect(v.loadedKey == "m" && v.isPlaying)
        // The late "a" pair is registered (cached for the next load of a) but does not take the load over.
        v.loadAudioFile(named: "a", autoplay: false)
        #expect(b.calls.count == 2, "a's pair was built again instead of reused")
    }

    @Test("a play while the renderer is building sounds once it is ready (the load without autoplay, then play)")
    func playWhileBuildingSoundsWhenReady() async {
        let b = SlowBuilder()
        let v = Self.voice(b)
        v.loadAudioFile(named: "a", autoplay: false)
        v.play()
        #expect(!v.isPlaying)
        b.release()
        await Self.settle { v.isPlaying }
        #expect(v.isPlaying && v.kernel.gateRequested)
    }
}
