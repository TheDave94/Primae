// StoreLoadDecisionTests.swift
// PrimaeNativeTests
//
// Direct tests for the shared store-load decision (lane COVGAP3,
// 2026-12-13): `StoreFileQuarantine.read` (`StoreFileRead`),
// `StoreFileQuarantine.load` (`StoreLoad`, `StoreWriteRefusal`) and
// `LossyDictionary`. The stores' own tests (`PersistenceRobustnessTests`)
// reach `load` through a concrete store; these pin each branch of the table
// in `load`'s doc comment on the helper itself, with a fresh
// `PersistenceFailureCenter` so nothing reaches `.shared`.

import Foundation
import Testing
@testable import PrimaeNative

private struct Versioned: Codable, Equatable {
    var schemaVersion: Int
    var value: String
}

@MainActor private enum LoadRig {
    static func dir() throws -> URL {
        let u = FileManager.default.temporaryDirectory
            .appendingPathComponent("COVGAP3-LOAD-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func cleanUp(_ dir: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    static func load(_ url: URL, center: PersistenceFailureCenter, current: Int? = 2) -> StoreLoad<Versioned> {
        StoreFileQuarantine.load(url, store: "TestStore", center: center,
                                 currentSchemaVersion: current,
                                 schemaVersion: { $0.schemaVersion },
                                 decode: { try JSONDecoder().decode(Versioned.self, from: $0) })
    }

    static func write(_ v: Versioned, to url: URL) throws {
        try JSONEncoder().encode(v).write(to: url)
    }
}

@Suite(.isolatedDefaults) @MainActor struct StoreFileReadTests {

    /// Mutation: the no-such-file case returns `.unreadable` → RED.
    @Test("no file is .missing — the ordinary first launch")
    func missing() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        guard case .missing = StoreFileQuarantine.read(dir.appendingPathComponent("none.json")) else {
            Issue.record("an absent file did not read as missing"); return
        }
    }

    /// Mutation: append a byte to what was read → RED.
    @Test("a readable file is .data with its exact bytes")
    func data() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        let bytes = Data("{\"k\":1}".utf8)
        try bytes.write(to: url)
        guard case .data(let read) = StoreFileQuarantine.read(url) else {
            Issue.record("a readable file did not read as data"); return
        }
        #expect(read == bytes)
    }

    /// Mutation: return `.missing` for every non-noSuchFile error → RED.
    @Test("something that exists but cannot be read as a file is .unreadable, never .missing")
    func existingButUnreadable() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        guard case .unreadable = StoreFileQuarantine.read(url) else {
            Issue.record("a directory at the store path read as a first launch"); return
        }
    }
}

@Suite(.isolatedDefaults) @MainActor struct StoreLoadTests {

    /// Mutation: the no-such-file case returns `.unreadable` → refused → RED.
    @Test("missing file: empty, writes allowed, nothing reported")
    func missingIsAFirstLaunch() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let center = PersistenceFailureCenter()
        let load = LoadRig.load(dir.appendingPathComponent("s.json"), center: center)
        #expect(load.value == nil && load.writeRefusal == nil)
        #expect(center.failures.isEmpty && center.notices.isEmpty)
    }

    /// Mutation: `version >= current` → the current schema is refused → RED.
    @Test("the current and an older schema load with writes allowed")
    func currentAndOlderSchemaLoad() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        for version in [1, 2] {
            let url = dir.appendingPathComponent("v\(version).json")
            try LoadRig.write(Versioned(schemaVersion: version, value: "x"), to: url)
            let center = PersistenceFailureCenter()
            let load = LoadRig.load(url, center: center)
            #expect(load.value == Versioned(schemaVersion: version, value: "x"), "v\(version)")
            #expect(load.writeRefusal == nil, "v\(version)")
            #expect(center.failures.isEmpty, "v\(version)")
        }
    }

    /// Mutation: `StoreWriteRefusal.errorDescription` nil → the reported
    /// failure loses the refusal text → RED.
    @Test("a future schema is refused: empty, writes refused, a failure reported, every byte kept")
    func futureSchemaRefused() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        try LoadRig.write(Versioned(schemaVersion: 3, value: "future"), to: url)
        let before = try Data(contentsOf: url)
        let center = PersistenceFailureCenter()
        let load = LoadRig.load(url, center: center)
        #expect(load.value == nil)
        let refusal = try #require(load.writeRefusal)
        #expect(refusal == "s.json is schema v3 but this build reads v2 — kept on disk; this store will not write until it is resolved")
        #expect(center.failures == ["TestStore: \(refusal)"],
                "the failure must carry the refusal text (StoreWriteRefusal.errorDescription): \(center.failures)")
        #expect(try Data(contentsOf: url) == before)
    }

    /// Mutation: default the current version to 50 → v99 refused → RED.
    @Test("with no current schema version given, any version loads")
    func noCurrentVersionNoCheck() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        try LoadRig.write(Versioned(schemaVersion: 99, value: "x"), to: url)
        let load = LoadRig.load(url, center: PersistenceFailureCenter(), current: nil)
        #expect(load.value?.schemaVersion == 99 && load.writeRefusal == nil)
    }

    /// Mutation: drop the notice → RED.
    @Test("an undecodable file is moved aside byte for byte: empty, writes allowed, a notice and no failure")
    func undecodableIsQuarantined() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        let bytes = Data("{\"schemaVersion\":".utf8)
        try bytes.write(to: url)
        let center = PersistenceFailureCenter()
        let load = LoadRig.load(url, center: center)
        #expect(load.value == nil && load.writeRefusal == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.contains(StoreFileQuarantine.setAsideMarker) }
        #expect(aside.count == 1, "\(aside)")
        if let name = aside.first {
            #expect(try Data(contentsOf: dir.appendingPathComponent(name)) == bytes)
            #expect(center.notices.count == 1 && center.notices.first?.contains(name) == true, "\(center.notices)")
        }
        #expect(center.failures.isEmpty, "a moved-aside file must not block the session: \(center.failures)")
    }

    /// Mutation: return writes-allowed when the move fails → RED.
    @Test("an undecodable file that cannot be moved aside refuses writes and keeps every byte")
    func undecodableThatCannotMoveRefuses() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        let bytes = Data("not json".utf8)
        try bytes.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        let center = PersistenceFailureCenter()
        let load = LoadRig.load(url, center: center)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        #expect(load.value == nil)
        #expect(load.writeRefusal?.hasPrefix("s.json is undecodable and could not be moved aside") == true,
                "\(String(describing: load.writeRefusal))")
        #expect(center.failures.count == 1 && center.notices.isEmpty, "\(center.failures) \(center.notices)")
        #expect(try Data(contentsOf: url) == bytes)
    }

    /// Mutation: `read` returns `.missing` for a path that exists → RED.
    @Test("an unreadable store path refuses writes and is left where it is")
    func unreadableRefuses() throws {
        let dir = try LoadRig.dir(); defer { LoadRig.cleanUp(dir) }
        let url = dir.appendingPathComponent("s.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let center = PersistenceFailureCenter()
        let load = LoadRig.load(url, center: center)
        #expect(load.value == nil)
        #expect(load.writeRefusal?.hasPrefix("s.json exists but could not be read") == true,
                "\(String(describing: load.writeRefusal))")
        #expect(center.failures.count == 1)
        var isDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue)
    }
}

@Suite(.isolatedDefaults) @MainActor struct LossyDictionaryTests {

    private func decode(_ json: String) throws -> LossyDictionary<Int> {
        try JSONDecoder().decode(LossyDictionary<Int>.self, from: Data(json.utf8))
    }

    /// Mutation: store under `key.stringValue.lowercased()` → RED.
    @Test("every good value is kept under its key; nothing dropped")
    func allGood() throws {
        let d = try decode(#"{"A":1,"F":2,"Ä":3}"#)
        #expect(d.elements == ["A": 1, "F": 2, "Ä": 3])
        #expect(d.droppedCount == 0)
    }

    /// Mutation: don't count a dropped value → RED.
    @Test("a bad value costs only its own key, and is counted")
    func oneBadValue() throws {
        let d = try decode(#"{"A":1,"F":"zwei","I":null,"L":4}"#)
        #expect(d.elements == ["A": 1, "L": 4])
        #expect(d.droppedCount == 2)
    }

    /// Mutation: don't count a dropped value → RED.
    @Test("every value bad: empty, all counted")
    func allBad() throws {
        let d = try decode(#"{"A":"x","F":[1]}"#)
        #expect(d.elements.isEmpty && d.droppedCount == 2)
    }

    /// Mutation: count one drop for an empty object → RED.
    @Test("an empty object is empty with nothing dropped")
    func empty() throws {
        let d = try decode("{}")
        #expect(d.elements.isEmpty && d.droppedCount == 0)
    }

    /// Mutation: `try?` the keyed container and return empty → RED.
    @Test("a value that is not an object throws — it must not read as an empty map")
    func notAnObjectThrows() {
        #expect(throws: (any Error).self) { try decode("[1,2]") }
    }

    /// Mutation: lowercase the key / don't count the drop → RED.
    @Test("the archive's progress map drops a bad entry and tallies it under \"progress\"")
    func archiveProgressTally() throws {
        let tally = StoreDecodeTally()
        let id = UUID()
        let good = try JSONEncoder().encode(LetterProgress())
        let json = """
        {"participantId":"\(id.uuidString)","archivedAt":0,"snapshot":\(String(decoding: try JSONEncoder().encode(DashboardSnapshot()), as: UTF8.self)),
         "progress":{"A":\(String(decoding: good, as: UTF8.self)),"F":"broken"},"rawTraces":[]}
        """
        let record = try StoreCoding.decoder(tally: tally).decode(ArchivedParticipant.self, from: Data(json.utf8))
        #expect(record.participantId == id)
        #expect(Set(record.progress.keys) == ["A"])
        #expect(tally.dropped == ["1 × progress"])
    }
}
