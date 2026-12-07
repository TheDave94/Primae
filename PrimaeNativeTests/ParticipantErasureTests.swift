// ParticipantErasureTests.swift
// Withdrawal: "Teilnahme widerrufen / Daten löschen" (audit R-060). Every
// test drives the real stores in its own scratch directory or its own
// UserDefaults suite; nothing here reads or writes the app's own files or
// keys.

import Testing
import Foundation
@testable import PrimaeNative

@MainActor
@Suite(.isolatedDefaults) struct ParticipantErasureTests {

    // MARK: Fixtures

    private func scratch(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("erasure-\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func record(_ id: UUID, enrolledAt: Date, archivedAt: Date,
                        arms: [PilotAudioCondition] = [.phoneme]) -> ArchivedParticipant {
        var snapshot = DashboardSnapshot()
        for arm in arms {
            snapshot.phaseSessionRecords.append(PhaseSessionRecord(
                letter: "F", phase: "guided", completed: true, score: 0.5,
                schedulerPriority: 0, audioCondition: arm, recordedAt: enrolledAt.addingTimeInterval(30)))
        }
        var progress = LetterProgress(); progress.completionCount = 1
        return ArchivedParticipant(participantId: id, enrolledAt: enrolledAt, archivedAt: archivedAt,
                                   snapshot: snapshot, progress: ["F": progress], rawTraces: [])
    }

    private func enrolment(_ id: UUID, at date: Date, arm: PilotAudioCondition = .phoneme) -> EnrolmentRecord {
        EnrolmentRecord(participantId: id, enrolledAt: date, audioCondition: arm,
                        trainedSubset: TrainedLetterSubset.allSubsets[0].rawValue, protocolRevision: 1)
    }

    private func names(in dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    /// A device with two children: `gone` (two sealed sessions, a set-aside
    /// copy, a staging leftover, an enrolment record, two export copies) and
    /// `kept` (one seal, one enrolment). Real stores over scratch dirs.
    private struct Rig {
        let root: URL
        let archiveDir: URL, enrolDir: URL, tmpDir: URL, exportsDir: URL
        let archive: JSONParticipantArchiveStore
        let log: JSONEnrolmentLog
        let ledger: UserDefaultsSetCompletionLedger
        let tally: UserDefaultsWithdrawalTally
        let defaults: UserDefaults
        let suite: String
        let gone: UUID, kept: UUID
        var erasure: ParticipantErasure {
            ParticipantErasure(archive: archive, enrolmentLog: log, setCompletion: ledger,
                               withdrawals: tally, exportDirectories: [tmpDir, exportsDir])
        }
    }

    private func makeRig(_ name: String) async throws -> Rig {
        let root = scratch(name)
        let archiveDir = root.appendingPathComponent("ParticipantArchive", isDirectory: true)
        let enrolDir = root.appendingPathComponent("Enrolments", isDirectory: true)
        let tmpDir = root.appendingPathComponent("tmp", isDirectory: true)
        let exportsDir = root.appendingPathComponent("Exports", isDirectory: true)
        for d in [archiveDir, enrolDir, tmpDir, exportsDir] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        let gone = UUID(), kept = UUID()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let center = PersistenceFailureCenter()
        let seeding = JSONParticipantArchiveStore(directoryURL: archiveDir, failureCenter: center)
        try seeding.archive(record(gone, enrolledAt: t0, archivedAt: t0.addingTimeInterval(600)))
        try seeding.archive(record(gone, enrolledAt: t0.addingTimeInterval(86_400),
                                   archivedAt: t0.addingTimeInterval(87_000)))
        try seeding.archive(record(kept, enrolledAt: t0.addingTimeInterval(1_000),
                                   archivedAt: t0.addingTimeInterval(2_000)))
        // A set-aside copy and a staging leftover of the withdrawn child.
        try Data("x".utf8).write(to: archiveDir.appendingPathComponent(
            "\(gone.uuidString)_1.undecodable-2.json"))
        try Data("x".utf8).write(to: archiveDir.appendingPathComponent(
            "\(gone.uuidString)_3.json.sealing"))
        let seedLog = JSONEnrolmentLog(directoryURL: enrolDir, failureCenter: center)
        // The withdrawn child's enrolment names the SPATIAL arm; its sealed
        // rows say phoneme (the fixture's default), so a count that reads
        // the rows instead of the enrolment record shows.
        seedLog.append(enrolment(gone, at: t0, arm: .spatial))
        seedLog.append(enrolment(kept, at: t0.addingTimeInterval(1_000)))
        await seedLog.flush()
        // Exports: two that name the withdrawn child (one id upper-, one
        // lower-case), one that does not, and an unrelated file.
        try Data("# participantId=\(gone.uuidString)\n".utf8)
            .write(to: tmpDir.appendingPathComponent("primae_progress_ALL_a.csv"))
        try Data("{\"participantId\":\"\(gone.uuidString.lowercased())\"}".utf8)
            .write(to: exportsDir.appendingPathComponent("primae_progress_ALL_b.json"))
        try Data("# participantId=\(kept.uuidString)\n".utf8)
            .write(to: exportsDir.appendingPathComponent("primae_progress_ALL_c.csv"))
        try Data(gone.uuidString.utf8).write(to: exportsDir.appendingPathComponent("notes.txt"))
        let suite = "erasure-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let ledger = UserDefaultsSetCompletionLedger(defaults: defaults)
        ledger.markSetComplete(for: gone)
        ledger.markSetComplete(for: kept)
        // Reloaded from disk, as a later launch sees the device.
        return Rig(root: root, archiveDir: archiveDir, enrolDir: enrolDir, tmpDir: tmpDir, exportsDir: exportsDir,
                   archive: JSONParticipantArchiveStore(directoryURL: archiveDir, failureCenter: center),
                   log: JSONEnrolmentLog(directoryURL: enrolDir, failureCenter: center),
                   ledger: ledger, tally: UserDefaultsWithdrawalTally(defaults: defaults),
                   defaults: defaults, suite: suite, gone: gone, kept: kept)
    }

    private func tearDown(_ rig: Rig) {
        try? FileManager.default.removeItem(at: rig.root)
        rig.defaults.removePersistentDomain(forName: rig.suite)
    }

    // MARK: The erasure, end to end over real stores

    @Test("withdrawing an archived child removes every file and record of it, and nothing of another child")
    func erasesArchivedChildCompletely() async throws {
        let rig = try await makeRig("archived"); defer { tearDown(rig) }
        #expect(rig.archive.archivedParticipants.filter { $0.participantId == rig.gone }.count == 2,
                "precondition: two sealed sessions")
        #expect(rig.archive.setAsideArchiveFiles.contains { $0.participantId == rig.gone },
                "precondition: a set-aside copy")

        var wiped = false
        let outcome = await rig.erasure.erase(
            rig.gone, live: ParticipantErasure.LiveParticipant(id: rig.kept) { wiped = true; return nil })

        #expect(outcome == .erased(exportsRemoved: 2, wasLive: false))
        #expect(!wiped, "another child on the device is not wiped")
        // Disk: nothing that names the child is left anywhere.
        let left = (names(in: rig.archiveDir) + names(in: rig.enrolDir))
            .filter { $0.uppercased().hasPrefix(rig.gone.uuidString) }
        #expect(left.isEmpty, "left behind: \(left)")
        #expect(names(in: rig.tmpDir).isEmpty)
        #expect(names(in: rig.exportsDir) == ["notes.txt", "primae_progress_ALL_c.csv"],
                "only exports that name the child go; other files are never touched")
        // Memory: the export's sources no longer hold the child.
        #expect(!rig.archive.archivedParticipants.contains { $0.participantId == rig.gone })
        #expect(!rig.archive.setAsideArchiveFiles.contains { $0.participantId == rig.gone })
        #expect(!rig.log.enrolments.contains { $0.participantId == rig.gone })
        #expect(!rig.ledger.isSetComplete(for: rig.gone))
        // A later launch reads the same.
        let reloaded = JSONParticipantArchiveStore(directoryURL: rig.archiveDir, failureCenter: PersistenceFailureCenter())
        #expect(!reloaded.archivedParticipants.contains { $0.participantId == rig.gone })
        #expect(reloaded.setAsideArchiveFiles.isEmpty)
        #expect(JSONEnrolmentLog(directoryURL: rig.enrolDir, failureCenter: PersistenceFailureCenter())
                    .enrolments.map(\.participantId) == [rig.kept])
        // The other child is intact.
        #expect(rig.archive.archivedParticipants.map(\.participantId) == [rig.kept])
        #expect(rig.log.enrolments.map(\.participantId) == [rig.kept])
        #expect(rig.ledger.isSetComplete(for: rig.kept))
        // The count in the child's arm, and only that (R-133).
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(spatial: 1))
    }

    @Test("the combined export written after a withdrawal does not contain the child and states the count")
    func exportAfterWithdrawalOmitsChild() async throws {
        let rig = try await makeRig("export"); defer { tearDown(rig) }
        let before = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: [], withdrawals: rig.tally.withdrawalCounts, separator: ","), as: UTF8.self)
        _ = await rig.erasure.erase(rig.gone, live: nil)
        let sources = rig.archive.archivedParticipants.map {
            ParticipantExportSource(snapshot: $0.snapshot, participantId: $0.participantId,
                                    progress: $0.progress, rawTraces: $0.rawTraces, enrolledAt: $0.enrolledAt)
        }
        let csv = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: sources, enrolments: rig.log.enrolments,
            setAside: rig.archive.setAsideArchiveFiles, withdrawals: rig.tally.withdrawalCounts,
            separator: ","), as: UTF8.self)
        #expect(!csv.uppercased().contains(rig.gone.uuidString))
        #expect(csv.contains(rig.kept.uuidString))
        #expect(csv.hasPrefix("# withdrawals=1\n# withdrawals.phoneme=0\n# withdrawals.spatial=1\n# withdrawals.silent=0\n\n"),
                "total, then one line per arm, no unattributed line when it is 0: \(csv.prefix(120))")
        print("INTEG38-EXCERPT before withdrawal: \(before.split(separator: "\n").filter { $0.hasPrefix("#") })")
        print("INTEG38-EXCERPT after one withdrawal: \(csv.split(separator: "\n").filter { $0.hasPrefix("# withdrawals") })")
        let json = String(decoding: try ParentDashboardExporter.combinedJSONData(
            participants: sources, enrolments: rig.log.enrolments,
            setAside: rig.archive.setAsideArchiveFiles, withdrawals: rig.tally.withdrawalCounts), as: UTF8.self)
        #expect(!json.uppercased().contains(rig.gone.uuidString))
        #expect(json.contains("\"withdrawals\" : 1"))
        #expect(json.contains("\"withdrawalsByArm\" : {\n      \"phoneme\" : 0,\n      \"silent\" : 0,\n      \"spatial\" : 1\n    }"),
                "per-arm object, no unattributed key when it is 0: \(json.suffix(300))")
    }

    @Test("withdrawing the child on the device wipes the live child through the slot")
    func erasesLiveChild() async throws {
        let rig = try await makeRig("live"); defer { tearDown(rig) }
        var wiped = 0
        let outcome = await rig.erasure.erase(
            rig.gone, live: ParticipantErasure.LiveParticipant(id: rig.gone) { wiped += 1; return nil })
        #expect(outcome == .erased(exportsRemoved: 2, wasLive: true))
        #expect(wiped == 1)
        #expect(!rig.erasure.knownIDs(live: nil).contains(rig.gone))
    }

    @Test("an id the device does not hold changes nothing and counts nothing")
    func unknownIDChangesNothing() async throws {
        let rig = try await makeRig("unknown"); defer { tearDown(rig) }
        let before = names(in: rig.archiveDir) + names(in: rig.enrolDir) + names(in: rig.exportsDir)
        #expect(await rig.erasure.erase(UUID(), live: nil) == .unknownID)
        #expect(names(in: rig.archiveDir) + names(in: rig.enrolDir) + names(in: rig.exportsDir) == before)
        #expect(rig.tally.withdrawalCounts.total == 0)
    }

    @Test("a failed archive delete keeps the child listed and uncounted, so it can be run again")
    func failedStepKeepsChildListed() async throws {
        let rig = try await makeRig("fail"); defer { tearDown(rig) }
        let refusing = RefusingArchive(wrapping: rig.archive)
        let erasure = ParticipantErasure(archive: refusing, enrolmentLog: rig.log, setCompletion: rig.ledger,
                                         withdrawals: rig.tally, exportDirectories: [rig.tmpDir, rig.exportsDir])
        guard case .failed = await erasure.erase(rig.gone, live: nil) else {
            Issue.record("expected .failed"); return
        }
        #expect(erasure.knownIDs(live: nil).contains(rig.gone), "still listed: the archive is still there")
        #expect(rig.tally.withdrawalCounts.total == 0, "counted only once the erasure is complete")
        // Run again with the real store: it completes, counted once. The
        // first run already removed the enrolment record (it goes before
        // the archive), so the re-run reads the arm from the sealed rows the
        // failed step left (R-133). In the app those name the record's arm
        // (one arm per child); this fixture's rows say phoneme on purpose.
        #expect(await rig.erasure.erase(rig.gone, live: nil) == .erased(exportsRemoved: 0, wasLive: false))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(phoneme: 1))
    }

    /// P-03 (audit 2026-12-06): a live wipe whose empty state did not
    /// reach disk used to be ignored, and the erasure reported success.
    /// Mutation: in `ParticipantErasure.erase`, call `live?.wipe()` and
    /// ignore its result → `.erased` → RED.
    @Test("P-03: a live wipe that did not reach disk is a failed erasure; the child stays listed and uncounted")
    func failedLiveWipeKeepsChildListed() async throws {
        let rig = try await makeRig("wipefail"); defer { tearDown(rig) }
        var attempts = 0
        let refusing = ParticipantErasure.LiveParticipant(id: rig.gone) {
            attempts += 1
            return "ParentDashboardStore: write refused (test)"
        }
        guard case .failed(let message) = await rig.erasure.erase(rig.gone, live: refusing) else {
            Issue.record("a wipe that did not reach disk was reported as an erasure"); return
        }
        #expect(attempts == 1)
        #expect(message.contains("ParentDashboardStore"), "the proctor is told what did not land: \(message)")
        #expect(rig.erasure.knownIDs(live: nil).contains(rig.gone), "still listed")
        #expect(rig.log.enrolments.contains { $0.participantId == rig.gone }, "the enrolment record stays")
        #expect(rig.archive.archivedParticipants.contains { $0.participantId == rig.gone }, "the archive stays")
        #expect(rig.ledger.isSetComplete(for: rig.gone), "nothing after the wipe ran")
        #expect(rig.tally.withdrawalCounts.total == 0, "not counted")
        // Run again once the wipe lands: it completes, counted once.
        let landing = ParticipantErasure.LiveParticipant(id: rig.gone) { nil }
        #expect(await rig.erasure.erase(rig.gone, live: landing) == .erased(exportsRemoved: 0, wasLive: true))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(spatial: 1))
    }

    // MARK: The pieces

    @Test("an export with no withdrawals is unchanged: no line, no JSON field")
    func noWithdrawalsNoLine() throws {
        let csv = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: [], enrolments: [enrolment(UUID(), at: Date())], separator: ","), as: UTF8.self)
        #expect(!csv.contains("withdrawals"))
        let json = String(decoding: try ParentDashboardExporter.combinedJSONData(
            participants: [], enrolments: [enrolment(UUID(), at: Date())]), as: UTF8.self)
        #expect(!json.contains("withdrawals"))
        // A withdrawal alone still writes the JSON's last element.
        let only = String(decoding: try ParentDashboardExporter.combinedJSONData(
            participants: [], withdrawals: WithdrawalCounts(unattributed: 2)), as: UTF8.self)
        #expect(only.contains("\"withdrawals\" : 2"))
    }

    // MARK: Per-arm counts (R-133, protocol r38)

    /// Mutation: in `ParticipantErasure.arm(of:live:)`, skip the enrolment
    /// record → the rows' phoneme wins over the record's spatial → RED in
    /// `erasesArchivedChildCompletely` and here.
    @Test("R-133: a withdrawal is counted in the arm the child's enrolment record names")
    func countsTheEnrolledArm() async throws {
        let rig = try await makeRig("arm"); defer { tearDown(rig) }
        #expect(rig.erasure.arm(of: rig.gone, live: nil) == .spatial)
        #expect(await rig.erasure.erase(rig.gone, live: nil) == .erased(exportsRemoved: 2, wasLive: false))
        #expect(await rig.erasure.erase(rig.kept, live: nil) == .erased(exportsRemoved: 1, wasLive: false))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(phoneme: 1, spatial: 1))
        // Persisted under the per-arm keys, read back by a fresh tally.
        #expect(UserDefaultsWithdrawalTally(defaults: rig.defaults).withdrawalCounts
                    == WithdrawalCounts(phoneme: 1, spatial: 1))
        #expect(rig.defaults.integer(forKey: UserDefaultsWithdrawalTally.key(for: .spatial)) == 1)
        #expect(rig.defaults.object(forKey: UserDefaultsWithdrawalTally.legacyKey) == nil,
                "a withdrawal with a known arm never writes the unattributed (legacy) key")
    }

    /// Mutation: drop the `live.arm` step from `arm(of:live:)` → the live
    /// child without an enrolment record counts as unattributed → RED.
    @Test("R-133: without an enrolment record the live child's assigned arm is used, then unanimous sealed rows, else unattributed")
    func armFallbacks() async throws {
        let rig = try await makeRig("fallback"); defer { tearDown(rig) }
        // Live child, no record anywhere but the live slot.
        let live = UUID()
        let slot = ParticipantErasure.LiveParticipant(id: live, arm: .silent) { nil }
        #expect(await rig.erasure.erase(live, live: slot) == .erased(exportsRemoved: 0, wasLive: true))
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(silent: 1))
        // Sealed rows only, all in one arm.
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        let rowsOnly = UUID(), mixed = UUID()
        try rig.archive.archive(record(rowsOnly, enrolledAt: t0, archivedAt: t0, arms: [.silent, .silent]))
        try rig.archive.archive(record(mixed, enrolledAt: t0, archivedAt: t0, arms: [.silent, .spatial]))
        #expect(rig.erasure.arm(of: rowsOnly, live: nil) == .silent)
        // Rows that disagree say nothing about the arm.
        #expect(rig.erasure.arm(of: mixed, live: nil) == nil)
        _ = await rig.erasure.erase(rowsOnly, live: nil)
        _ = await rig.erasure.erase(mixed, live: nil)
        #expect(rig.tally.withdrawalCounts == WithdrawalCounts(silent: 2, unattributed: 1))
    }

    /// Mutation: read the legacy key as 0 in `withdrawalCounts` (or write
    /// the per-arm keys over it at init) → the pooled r34-r37 count is lost
    /// → RED.
    @Test("R-133: the pooled r34-r37 count is carried over as the unattributed bucket, never lost or attributed")
    func pooledCountMigratesAsUnattributed() throws {
        let suite = "withdrawal-migration-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // What an r34-r37 build left on the device: one pooled integer.
        defaults.set(3, forKey: "de.flamingistan.primae.withdrawalCount")
        let tally = UserDefaultsWithdrawalTally(defaults: defaults)
        #expect(tally.withdrawalCounts == WithdrawalCounts(unattributed: 3))
        tally.recordWithdrawal(arm: .phoneme)
        tally.recordWithdrawal(arm: nil)
        let reread = UserDefaultsWithdrawalTally(defaults: defaults).withdrawalCounts
        #expect(reread == WithdrawalCounts(phoneme: 1, unattributed: 4))
        #expect(reread.total == 5)
        let lines = ParentDashboardExporter.withdrawalsLines(reread)
        #expect(lines == ["# withdrawals=5", "# withdrawals.phoneme=1", "# withdrawals.spatial=0",
                          "# withdrawals.silent=0", "# withdrawals.unattributed=4"])
    }

    /// Mutation: write the unattributed line when it is 0, or leave a zero
    /// arm out → RED.
    @Test("R-133: the export writes the total, every arm (0 included) and unattributed only when non-zero; nothing when none")
    func exportLinesPerArm() throws {
        #expect(ParentDashboardExporter.withdrawalsLines(.none).isEmpty)
        #expect(ParentDashboardExporter.withdrawalsLines(WithdrawalCounts(phoneme: 2, silent: 1))
                    == ["# withdrawals=3", "# withdrawals.phoneme=2", "# withdrawals.spatial=0",
                        "# withdrawals.silent=1"])
        let csv = String(decoding: ParentDashboardExporter.combinedDelimitedData(
            participants: [], withdrawals: WithdrawalCounts(spatial: 1, unattributed: 2),
            separator: "\t"), as: UTF8.self)
        #expect(csv.hasPrefix("# withdrawals=3\n# withdrawals.phoneme=0\n# withdrawals.spatial=1\n"
                              + "# withdrawals.silent=0\n# withdrawals.unattributed=2\n\n"))
        let json = String(decoding: try ParentDashboardExporter.combinedJSONData(
            participants: [], withdrawals: WithdrawalCounts(spatial: 1, unattributed: 2)), as: UTF8.self)
        #expect(json.contains("\"unattributed\" : 2"))
        #expect(json.contains("\"withdrawals\" : 3"))
        let noUnattributed = String(decoding: try ParentDashboardExporter.combinedJSONData(
            participants: [], withdrawals: WithdrawalCounts(silent: 1)), as: UTF8.self)
        #expect(noUnattributed.contains("\"withdrawalsByArm\""))
        #expect(!noUnattributed.contains("unattributed"))
    }

    @Test("withdrawing the device's participant removes its identity keys and nothing else")
    func withdrawCurrentParticipantClearsIdentity() throws {
        let suite = "erasure-identity-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let identityKeys = ["de.flamingistan.primae.participantId",
                            "de.flamingistan.primae.thesisEnrolled",
                            "de.flamingistan.primae.thesisEnrolledAt",
                            "de.flamingistan.primae.thesisConditionOverride",
                            "de.flamingistan.primae.audioConditionOverride",
                            "de.flamingistan.primae.trainedSubsetOverride",
                            "de.flamingistan.primae.participantActivity",
                            RetrievalScheduler.counterKey]
        for k in identityKeys { defaults.set("v", forKey: k) }
        defaults.set(true, forKey: StudyBuild.studyModeDefaultsKey)
        ParticipantStore.withdrawCurrentParticipant(defaults: defaults)
        for k in identityKeys { #expect(defaults.object(forKey: k) == nil, "\(k) left behind") }
        #expect(defaults.bool(forKey: StudyBuild.studyModeDefaultsKey), "device config is untouched")
    }

    @Test("the proctor is told what was erased")
    func copyNamesWhatHappened() {
        let text = WithdrawalCopy.message(for: .erased(exportsRemoved: 2, wasLive: true))
        #expect(text.contains("2 gespeicherte"))
        #expect(text.contains("kein Kind eingeschrieben"))
        #expect(!WithdrawalCopy.message(for: .erased(exportsRemoved: 0, wasLive: false)).contains("Export"))
    }
}

/// The real archive, except that `erase` refuses: a delete that failed.
@MainActor
private final class RefusingArchive: ParticipantArchiving {
    let inner: JSONParticipantArchiveStore
    init(wrapping inner: JSONParticipantArchiveStore) { self.inner = inner }
    var archivedParticipants: [ArchivedParticipant] { inner.archivedParticipants }
    var setAsideArchiveFiles: [ArchiveSetAside] { inner.setAsideArchiveFiles }
    func archive(_ record: ArchivedParticipant) throws { try inner.archive(record) }
    func erase(participantId: UUID) throws { throw ParticipantArchiveError.eraseIncomplete }
}
