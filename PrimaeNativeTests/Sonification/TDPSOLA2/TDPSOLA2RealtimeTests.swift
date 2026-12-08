// TDPSOLA2RealtimeTests.swift
// PrimaeNativeTests — pitch bake-off phase 2, lane C1 "TDPSOLA2" (2026-11-23)
//
// Product gates 1, 2, 5 for the candidate (BAKEOFF.md; BAKEOFF-PITCH.md section 3), pure buffers:
//   - RT safety: zero allocations in `render` and the setters, every study source, default options, gamma 0.3 and
//     the r31 production options, under a rate + pitch + gate drive (the malloc hook of SonificationRealtimeTests);
//   - a soak: 60 s per source, finite, no subnormals, |y| <= 2, on the renderer production builds (r31: the
//     production options for the phonemes, `.r27` for the carrier);
//   - CPU: per-256-frame render time, voiced phonemes, a pitch trajectory at rate 1 and 2 (printed; the meaningful
//     numbers come from the Release-Study device run; bounds on each config's cost floor, the per-block minimum over
//     5 interleaved passes, keep the measurement non-vacuous without failing on runner noise).
// XCTest (the malloc hook is process-global and counts on one thread).

import XCTest
@testable import PrimaeNative

final class TDPSOLA2RealtimeTests: XCTestCase {

    static let sr = LiveSonificationKernel.referenceSampleRate
    static var variants: [(String, TDPSOLA2Options)] {
        // r33: "production" is r32 + items 11, 15, 17; "r32" (the r31/r32 production set) is kept for the before/after.
        [("default", .default), ("gamma0.3", C1Make.with { $0.formantGamma = 0.3 }), ("r32", .r32), ("production", .production)]
    }

    func testRenderAndSettersAllocateNothing() throws {
        let sources = try StudySources.all()
        var renderers: [(String, TDPSOLA2)] = []
        for s in sources { for (v, o) in Self.variants { renderers.append(("\(s.name)/\(v)", C1Make.make(s, o))) } }
        let out = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        defer { out.deallocate() }
        guard RenderThreadAllocationCounter.install() else { return XCTFail("malloc_logger hook unavailable") }
        defer { RenderThreadAllocationCounter.uninstall() }
        for (label, r) in renderers {
            r.reset()
            let before = RenderThreadAllocationCounter.allocations
            for k in 0..<2000 {
                RenderThreadAllocationCounter.arm()
                r.setRate(Float(0.5 + 1.5 * (0.5 + 0.5 * sin(Double(k) * 0.01))))
                r.setPitchCents(Float(900 * sin(Double(k) * 0.013)))
                if k % 300 == 0 { r.setGate(true) }
                if k % 300 == 200 { r.setGate(false) }
                r.render(into: out, frames: k % 5 == 0 ? 512 : 256)
                RenderThreadAllocationCounter.disarm()
            }
            XCTAssertEqual(RenderThreadAllocationCounter.allocations - before, 0, "\(label): allocations on the render path")
        }
    }

    func testSoakIsFiniteAndDenormalFree() throws {
        let block = 256
        let blocks = Int(60 * Self.sr) / block
        let out = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer { out.deallocate() }
        for s in try StudySources.all() {
            let r = SonificationRendererUnderTest.make(s)
            r.reset()
            var nonFinite = 0, subnormal = 0
            var peak: Float = 0
            for k in 0..<blocks {
                let t = Double(k * block) / Self.sr
                r.setRate(Float(1.25 + 0.75 * sin(t * 1.7)))
                r.setPitchCents(Float(600 * sin(t * 0.9)))
                r.setGate(t.truncatingRemainder(dividingBy: 3.0) < 2.4)
                r.render(into: out, frames: block)
                for i in 0..<block {
                    let v = out[i]
                    if !v.isFinite { nonFinite += 1 } else {
                        if SonificationMetrics.isSubnormal(v) { subnormal += 1 }
                        peak = max(peak, abs(v))
                    }
                }
            }
            XCTAssertEqual(nonFinite, 0, "\(s.name): non-finite samples")
            XCTAssertEqual(subnormal, 0, "\(s.name): subnormal samples")
            XCTAssertLessThanOrEqual(peak, 2, "\(s.name): peak \(peak)")
        }
    }

    /// Per-buffer CPU (µs per 256 frames): r27 (the shipped renderer through the candidate's `.r27`), default,
    /// gamma 0.3, r32, production; a +-600 c triangle at 0.75 s per leg, at rate 1 and 2. Printed as `C1CPU ...` lines.
    ///
    /// What is bounded is each config's COST FLOOR: block k's thread CPU time (`CLOCK_THREAD_CPUTIME_ID`) is the
    /// minimum over `passes` renders of the same block, and the floor's p99 and max are asserted.
    ///
    /// Why noise cannot fail it. Thread CPU still inflates on a hosted runner: the simulator runs in a VM, and time
    /// the hypervisor takes the vCPU away while the test thread is "running" is charged to that thread (main
    /// 48047339682: M_phoneme1 gamma0.3 rate 1, median 24.5 us, p99 1024 us, max 5426 us, wall p99 1033 us, while
    /// the same tree passed an hour earlier with its outliers on F, M and L instead). Such a spike lands on whatever
    /// block happens to be rendering, so it has to strike the SAME block in every pass to reach the floor. The passes
    /// are interleaved (pass 1 of every config, then pass 2, ...), so one config's passes are seconds apart and a
    /// contention episode covers at most one of them. With a per-pass outlier rate f per block, a block survives into
    /// the floor with probability about f^5; even at f = 2 % that is 3e-9 per block, against ~1000 blocks x 50 configs.
    ///
    /// Why a slow renderer still fails it. `reset()` restores the renderer's whole state (noise draws included) and
    /// the drive is the same every pass, so each pass does the same work block for block. Work that is slow is slow
    /// in every pass and the minimum keeps it: a renderer that got slower overall moves the floor's p99; one block
    /// that is expensive every time (a pitch-mark boundary, a loop wrap) moves the floor's max, which p99 alone would
    /// hide. Mutation-checked on the iPad (2026-12-08): a 1.1 ms busy-spin in every gamma-0.3 block fails the p99
    /// bound in all 10 gamma-0.3 configs; a 3.5 ms spin in every 150th r32 block (6 blocks, raw p99 <= 32 us) fails
    /// only the max bound, in all 10 r32 configs; a 1.5 ms spin in a random 3 % of `.default` blocks (injected
    /// noise, raw single-pass p99 ~1.5 ms, which the single-pass bound failed) leaves the floor at <= 40.5 us.
    ///
    /// Each line also prints the worst single pass (what a single-pass p99 sees) and the spikes: blocks some pass paid
    /// more than 4x their floor and 100 us over it, and how many of those recur in 2+ passes. Noise rarely recurs
    /// (3 % injected noise: ~1 % of blocks in 2+ passes, none in all 5); a deterministic cost never shows as a spike,
    /// because it is in the floor itself.
    func testCPUPerBuffer() throws {
        let block = 256
        let blocks = Int(6 * Self.sr) / block
        let passes = 5
        // 256 frames = 5805 us of audio; a renderer must stay far from it.
        let floorP99Bound = 1000.0, floorMaxBound = 2000.0
        let out = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer { out.deallocate() }
        var configs: [(label: String, r: TDPSOLA2, rate: Float)] = []
        for name in StudySources.voicedNames + ["F_phoneme1"] {
            let s = try StudySources.load(name)
            for (v, o) in [("r27", TDPSOLA2Options.r27)] + Self.variants {
                let r = C1Make.make(s, o)
                for rate: Float in [1, 2] { configs.append(("\(name) \(v) rate \(Int(rate))", r, rate)) }
            }
        }
        // cpu[c][p][k]: thread CPU (us) of block k of config c in pass p; wallFloor[c][k]: wall clock, min over passes.
        var cpu = [[[Double]]](repeating: [], count: configs.count)
        var wallFloor = [[Double]](repeating: [Double](repeating: .infinity, count: blocks), count: configs.count)
        var t = [Double](repeating: 0, count: blocks), w = [Double](repeating: 0, count: blocks)
        for _ in 0..<passes {
            for (c, cfg) in configs.enumerated() {
                let r = cfg.r
                r.reset(); r.setRate(cfg.rate); r.setGate(true)
                for k in 0..<blocks {
                    let ts = Double(k * block) / Self.sr
                    let ph = ts.truncatingRemainder(dividingBy: 3.0)
                    r.setPitchCents(Float(ph < 0.75 ? 800 * ph : ph < 2.25 ? 600 - 800 * (ph - 0.75) : -600 + 800 * (ph - 2.25)))
                    let w0 = DispatchTime.now().uptimeNanoseconds
                    let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    r.render(into: out, frames: block)
                    let c1 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    w[k] = Double(DispatchTime.now().uptimeNanoseconds - w0) / 1000
                    t[k] = Double(c1 - c0) / 1000
                }
                cpu[c].append(t)
                for k in 0..<blocks { wallFloor[c][k] = min(wallFloor[c][k], w[k]) }
            }
        }
        var totalSpikes = 0, totalRecurring = 0
        for (c, cfg) in configs.enumerated() {
            let floor = (0..<blocks).map { k in cpu[c].map { $0[k] }.min()! }
            let sorted = floor.sorted()
            let med = sorted[blocks / 2], p99 = sorted[blocks * 99 / 100], mx = sorted[blocks - 1]
            let kMax = floor.firstIndex(of: mx)!
            var hits = [Int](repeating: 0, count: blocks)
            var rawP99 = 0.0, rawMax = 0.0
            for p in 0..<passes {
                let raw = cpu[c][p]
                for k in 0..<blocks where raw[k] > 4 * floor[k] && raw[k] - floor[k] > 100 { hits[k] += 1 }
                let rs = raw.sorted()
                rawP99 = max(rawP99, rs[blocks * 99 / 100]); rawMax = max(rawMax, rs[blocks - 1])
            }
            let spikes = hits.filter { $0 > 0 }.count, recurring = hits.filter { $0 > 1 }.count
            totalSpikes += spikes; totalRecurring += recurring
            let wallP99 = wallFloor[c].sorted()[blocks * 99 / 100]
            print(String(format: "C1CPU %@: thread CPU floor (min of %d passes) median %.1f us, p99 %.1f us, max %.1f us at block %d (%.2f s into the 3 s cycle); wall floor p99 %.1f us; worst single pass p99 %.1f us, max %.1f us; spikes %d blocks, %d recurring",
                         cfg.label, passes, med, p99, mx, kMax, (Double(kMax * block) / Self.sr).truncatingRemainder(dividingBy: 3.0),
                         wallP99, rawP99, rawMax, spikes, recurring))
            XCTAssertLessThan(p99, floorP99Bound, "\(cfg.label): thread-CPU floor p99 \(p99) us per 256 frames")
            XCTAssertLessThan(mx, floorMaxBound, "\(cfg.label): thread-CPU floor max \(mx) us per 256 frames at block \(kMax)")
        }
        print("C1CPU spikes: \(totalSpikes) blocks over \(configs.count) configs x \(passes) passes, \(totalRecurring) recurring in 2+ passes")
    }
}
