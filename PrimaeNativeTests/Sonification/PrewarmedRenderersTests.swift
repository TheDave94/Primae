// PrewarmedRenderersTests.swift
//
// COVGAP10 (2026-12-14): the hand-over store between the launch prewarm and
// a load (`PrewarmedRenderers`), and the voice's answer when the kernel's
// renderer table is full (`LiveSonificationAudio.SlotState.unplayable`).
// Until now both were reached only through the voice's end-to-end tests,
// which pass whichever pair of two concurrent builds is kept, and never
// filled the table.
import Testing
import Foundation
@testable import PrimaeNative

/// The `whenReady` callbacks are `@Sendable`; they run on the publishing thread (here: this one).
nonisolated private final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var calls: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

@Suite(.isolatedDefaults) @MainActor struct PrewarmedRenderersTests {

    static func pair(_ key: String) -> (TDPSOLA2, TDPSOLA2) {
        LiveSonificationAudio.makeRendererPair(LiveSonificationAudioTests.tone(key))
    }

    /// Mutation: `put` overwriting a published key → RED.
    @Test("the first pair published for a key is the one taken; a later one for it is dropped")
    func firstPublishedWins() {
        let store = PrewarmedRenderers()
        let first = Self.pair("a"), second = Self.pair("a")
        store.put("a", first)
        store.put("a", second)
        #expect(store.count == 1)
        let taken = store.take("a")
        #expect(taken?.0 === first.0 && taken?.1 === first.1)
        #expect(store.take("a") == nil, "a pair is taken once")
    }

    @Test("claims: the prewarm skips a key already claimed; a load builds unless the pair is published")
    func claims() {
        let store = PrewarmedRenderers()
        #expect(store.claimForPrewarm("a"))
        #expect(!store.claimForPrewarm("a"), "a second prewarm pass rebuilt a key")
        #expect(store.claimForLoad("a"), "a load must not wait for the slow prewarm build")
        #expect(store.claimForLoad("b"))
        #expect(!store.claimForPrewarm("b"), "the prewarm rebuilt a key a load is building")
        store.put("a", Self.pair("a"))
        #expect(!store.claimForLoad("a"), "a load rebuilt a published pair")
    }

    @Test("whenReady runs at once for a published key, else exactly once when it is published, and only for it")
    func whenReady() {
        let store = PrewarmedRenderers()
        let log = CallLog()
        store.whenReady("a") { log.add("a") }
        store.whenReady("b") { log.add("b") }
        #expect(log.calls.isEmpty)
        store.put("a", Self.pair("a"))
        #expect(log.calls == ["a"])
        store.put("a", Self.pair("a"))   // dropped: the waiters are not called again
        #expect(log.calls == ["a"])
        store.whenReady("a") { log.add("a2") }
        #expect(log.calls == ["a", "a2"])
    }

    @Test("the prewarm builds the most recently prioritised pending key first, else the study order")
    func prewarmOrder() {
        let store = PrewarmedRenderers()
        let keys = ["a", "b", "c"]
        #expect(store.nextPrewarmIndex(keys) == 0)
        store.prioritize("c")
        #expect(store.nextPrewarmIndex(keys) == 2)
        store.prioritize("b")
        #expect(store.nextPrewarmIndex(keys) == 1, "the most recent request wins")
        #expect(store.nextPrewarmIndex(["a", "c"]) == 1, "a prioritised key already built is passed over")
        store.prioritize("c")
        #expect(store.nextPrewarmIndex(keys) == 2, "asking again moves a key to the front")
        #expect(store.nextPrewarmIndex(["a"]) == 0)
    }
}

@Suite(.isolatedDefaults) @MainActor struct FullRendererTableTests {

    /// Mutation: `slotState` answering `.building` for a table that is full → RED.
    @Test("with the kernel's renderer table full, a load is refused: nothing is loaded and nothing sounds")
    func fullTableRefusesTheLoad() {
        let rig = LiveSonificationAudioTests.Rig()
        let filler = PrewarmedRenderersTests.pair("filler")
        for _ in 0..<LiveSonificationKernel.capacity {
            #expect(rig.kernel.register(filler.0, twin: filler.1, gain: 1) != nil)
        }
        #expect(rig.kernel.register(filler.0, twin: filler.1, gain: 1) == nil)
        rig.voice.prewarmed.put("a", PrewarmedRenderersTests.pair("a"))
        rig.voice.loadAudioFile(named: "a", autoplay: true)
        #expect(rig.voice.loadedKey == nil)
        #expect(!rig.voice.isPlaying)
        #expect(!rig.voice.hasRegisteredRenderer(forKey: "a"))
        #expect(rig.voice.awaitingRenderers.isEmpty, "a refused load must not request a build")
        #expect(rig.sound() == 0)
        var ready = false
        rig.voice.whenRendererReady(forFile: "a") { ready = true }
        #expect(ready, "a caller waiting for an unplayable renderer must not wait for ever")
    }

    /// COVGAP11: a refused load ends the letter that was sounding, so it must not stay loaded either: a later
    /// `play()` sounded the PREVIOUS letter (`loadedKey` and its slot were kept).
    /// Mutation: the `.unplayable` return keeping `loadedKey`/`loadedSlot` → RED.
    @Test("a load refused by a full table unloads the previous letter: a later play() sounds nothing")
    func refusedLoadDoesNotKeepThePreviousLetter() {
        let rig = LiveSonificationAudioTests.Rig()
        let filler = PrewarmedRenderersTests.pair("filler")
        for _ in 0..<(LiveSonificationKernel.capacity - 1) {
            #expect(rig.kernel.register(filler.0, twin: filler.1, gain: 1) != nil)
        }
        rig.voice.loadAudioFile(named: "m", autoplay: true)   // takes the last slot
        #expect(rig.voice.loadedKey == "m")
        #expect(rig.sound() > 0.01, "the previous letter sounds before the refused load")
        #expect(rig.kernel.register(filler.0, twin: filler.1, gain: 1) == nil, "the table is full")
        rig.voice.prewarmed.put("a", PrewarmedRenderersTests.pair("a"))
        rig.voice.loadAudioFile(named: "a", autoplay: false)
        #expect(!rig.voice.hasRegisteredRenderer(forKey: "a"))
        #expect(rig.voice.loadedKey == nil, "a refused load must not leave the previous letter loaded")
        rig.voice.play()
        #expect(!rig.voice.isPlaying, "play() after a refused load must be a no-op")
        #expect(rig.sound() == 0, "play() after a refused load sounded the previous letter")
    }
}
