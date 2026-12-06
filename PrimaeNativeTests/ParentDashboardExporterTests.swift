import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults)
@MainActor
struct ParentDashboardExporterTests {

    private func makeSnapshot() -> DashboardSnapshot {
        let store = JSONParentDashboardStore(fileURL: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("test_dashboard_\(UUID().uuidString).json"))
        store.recordSession(letter: "A", accuracy: 0.9, durationSeconds: 60, date: date("2026-03-01"), condition: .threePhase)
        store.recordSession(letter: "A", accuracy: 0.8, durationSeconds: 45, date: date("2026-03-02"), condition: .threePhase)
        store.recordSession(letter: "B", accuracy: 0.5, durationSeconds: 30, date: date("2026-03-01"), condition: .threePhase)
        return store.snapshot
    }

    private func date(_ s: String) -> Date {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)!
    }

    // MARK: CSV

    @Test func csvContainsHeader() {
        let csv = String(data: ParentDashboardExporter.csvData(from: makeSnapshot()), encoding: .utf8)!
        // The CSV now starts with a participantId comment line followed by the
        // letter table header. Both must be present for A/B analysis consumers.
        #expect(csv.hasPrefix("# participantId="))
        #expect(csv.contains("letter,sessionCount,trend"))
    }

    // `averageAccuracy` was removed 2026-09-16 (supervisor ruling): it
    // mixed thesis arms and phase types, and carried a mathematical
    // floor of 1/3 under the three-phase flow — see D12 and the
    // removal note in ParentDashboardExporter.swift and
    // docs/APP_DOCUMENTATION.md's export-schema appendix. This guards
    // against the column silently coming back.
    @Test func csvDoesNotContainRemovedAverageAccuracyColumn() {
        let csv = String(data: ParentDashboardExporter.csvData(from: makeSnapshot()), encoding: .utf8)!
        #expect(!csv.contains("averageAccuracy"))
    }

    @Test func csvContainsLetterRows() {
        let csv = String(data: ParentDashboardExporter.csvData(from: makeSnapshot()), encoding: .utf8)!
        #expect(csv.contains("A,2,"), "Expected A row with 2 sessions")
        #expect(csv.contains("B,1,"), "Expected B row with 1 session")
    }

    @Test func csvContainsDurationSection() {
        // Duration rows are filtered on enrolment like the phase rows
        // (review 2026-09-05); pin the fixture to "no enrolment" so the
        // test-device's own enrolledAt cannot hide the 2026-03 rows.
        let csv = String(data: ParentDashboardExporter.csvData(from: makeSnapshot(), enrolledAt: nil), encoding: .utf8)!
        #expect(csv.contains("date,recordedAt,durationSeconds,wallClockSeconds,condition,inputDevice"))
        #expect(csv.contains("2026-03-01"))
    }

    @Test func csvEmptySnapshotIsValid() {
        let csv = String(data: ParentDashboardExporter.csvData(from: DashboardSnapshot()), encoding: .utf8)!
        #expect(csv.hasPrefix("# participantId="))
        #expect(csv.contains("letter,sessionCount,trend"))
    }

    @Test func csvIncludesParticipantIdAndConditionColumns() {
        let csv = String(data: ParentDashboardExporter.csvData(
            from: makeSnapshot(),
            participantId: UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")!
        ), encoding: .utf8)!
        #expect(csv.contains("# participantId=00000000-0000-0000-0000-0000000000AB"))
        #expect(csv.contains("date,recordedAt,durationSeconds,wallClockSeconds,condition,inputDevice"))
        #expect(csv.contains("letter,phase,completed,score,schedulerPriority,condition"))
    }

    // MARK: JSON

    @Test func jsonDecodesBack() throws {
        let snap = makeSnapshot()
        let data = try ParentDashboardExporter.jsonData(from: snap)
        let decoded = try JSONDecoder().decode(DashboardSnapshot.self, from: data)
        #expect(decoded.letterStats.count == snap.letterStats.count)
    }

    @Test func jsonIsPrettyPrinted() throws {
        let data = try ParentDashboardExporter.jsonData(from: makeSnapshot())
        let str = String(data: data, encoding: .utf8)!
        #expect(str.contains("\n"), "Expected pretty-printed JSON with newlines")
    }

    // MARK: File export

    @Test func exportFileURLCSVWritesFile() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let url = try ParentDashboardExporter.exportFileURL(from: makeSnapshot(), format: .csv, tempDirectory: tmp)
        #expect(url.pathExtension == "csv")
        #expect(FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func exportFileURLJSONWritesFile() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let url = try ParentDashboardExporter.exportFileURL(from: makeSnapshot(), format: .json, tempDirectory: tmp)
        #expect(url.pathExtension == "json")
        #expect(FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func exportFilenameContainsDate() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let url = try ParentDashboardExporter.exportFileURL(from: makeSnapshot(), format: .csv, tempDirectory: tmp)
        #expect(url.lastPathComponent.contains("primae_progress_"))
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Phase-row recognition + recordedAt are session-aligned

    /// When the VM passes a `RecognitionSample` to `recordPhaseSession`,
    /// the per-phase row emits the actual session-aligned values —
    /// `PhaseSessionRecord` carries the recognition fields directly.
    @Test func csvPhaseRowEmitsSessionAlignedRecognition() {
        let recordedAt = Date(timeIntervalSince1970: 1_770_000_000)
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "A", phase: "freeWrite", completed: true,
            score: 0.7, schedulerPriority: 0, condition: .threePhase,
            recordedAt: recordedAt,
            recognition: RecognitionSample(
                predictedLetter: "O", confidence: 0.62, isCorrect: false
            )
        ))
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let isoTs = ParentDashboardExporter.isoTimestamp(recordedAt)
        // Phase row format: letter,phase,completed,score,prio,condition,
        // recordedAt,recognition_predicted,recognition_confidence,
        // recognition_confidence_raw,recognition_correct,
        // formAccuracy,tempoConsistency,pressureControl,rhythmScore,
        // inputDevice.
        #expect(csv.contains("A,freeWrite,true,0.7000,0.0000,threePhase,\(isoTs),O,0.6200,,false,,,,,"),
                "Expected session-aligned recognition + timestamp — found:\n\(csv)")
    }

    /// A multi-stroke letter's `strokeOrder` is comma-joined ("0,2,1" for
    /// a crossbar-first A). Unquoted, that field split a CSV row into
    /// extra columns and shifted `reversedStrokeCount`, `studyMode` and
    /// `probe` to the right — every A, F and L freeWrite row in the pilot
    /// (audit 2026-09-04, class one). The row must parse back to exactly
    /// as many fields as the header, with the order intact.
    @Test func csvQuotesCommaJoinedStrokeOrder() throws {
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "A", phase: "freeWrite", completed: true,
            score: 0.7, schedulerPriority: 0, condition: .threePhase,
            recordedAt: Date(timeIntervalSince1970: 1_770_000_000),
            spatialDeviation: 0.05, strokeCount: 3, strokeOrder: "0,2,1",
            reversedStrokeCount: 1, studyMode: true, probe: "posttest"
        ))
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let lines = csv.components(separatedBy: "\n")
        let headerIdx = try #require(lines.firstIndex { $0.hasPrefix("letter,phase,completed,") })
        let header = lines[headerIdx].components(separatedBy: ",")
        let row = try #require(lines.dropFirst(headerIdx + 1).first { $0.hasPrefix("A,freeWrite,") })
        let fields = Self.parseCSVRow(row)
        #expect(fields.count == header.count,
                "row has \(fields.count) fields, header \(header.count):\n\(row)")
        #expect(fields[header.firstIndex(of: "strokeOrder")!] == "0,2,1")
        #expect(fields[header.firstIndex(of: "reversedStrokeCount")!] == "1")
        #expect(fields[header.firstIndex(of: "studyMode")!] == "true")
        #expect(fields[header.firstIndex(of: "probe")!] == "posttest")
        #expect(row.contains("\"0,2,1\""), "the comma-joined field must be quoted, RFC 4180")

        // TSV (r27, audit 2026-11-23): the field has no tab, but a comma is a
        // decimal separator to a German-locale tool, so it is quoted here
        // too; the row still splits on tabs into exactly the header's columns.
        let tsv = String(data: ParentDashboardExporter.tsvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let tsvRow = try #require(tsv.components(separatedBy: "\n").first { $0.hasPrefix("A\tfreeWrite\t") })
        let tsvFields = tsvRow.components(separatedBy: "\t")
        #expect(tsvFields.count == header.count)
        #expect(tsvFields[header.firstIndex(of: "strokeOrder")!] == "\"0,2,1\"")
    }

    /// Minimal RFC 4180 reader for one row: quoted fields may contain the
    /// separator; a doubled quote inside a quoted field is one quote.
    private static func parseCSVRow(_ row: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var it = row.makeIterator()
        var pending: Character? = nil
        func next() -> Character? {
            if let p = pending { pending = nil; return p }
            return it.next()
        }
        while let ch = next() {
            if inQuotes {
                if ch == "\"" {
                    if let n = it.next() {
                        if n == "\"" { current.append("\"") } else { inQuotes = false; pending = n }
                    } else { inQuotes = false }
                } else { current.append(ch) }
            } else if ch == "\"" {
                inQuotes = true
            } else if ch == "," {
                fields.append(current); current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current)
        return fields
    }

    /// Phase rows without a recognition sample (guided / observe / direct,
    /// or freeWrite that fired before the recogniser returned) still emit
    /// blanks for the recognition columns — but `recordedAt` is always
    /// populated for new records.
    @Test func csvPhaseRowBlankRecognitionWhenNoneRecorded() {
        let recordedAt = Date(timeIntervalSince1970: 1_770_000_000)
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "C", phase: "guided", completed: true,
            score: 0.5, schedulerPriority: 0, condition: .threePhase,
            recordedAt: recordedAt
        ))
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let isoTs = ParentDashboardExporter.isoTimestamp(recordedAt)
        #expect(csv.contains("C,guided,true,0.5000,0.0000,threePhase,\(isoTs),,,,,,,,,"),
                "Expected blank recognition columns + populated recordedAt — found:\n\(csv)")
    }

    // MARK: - Pre-enrolment records are filtered

    /// Any phase-session row recorded before `ParticipantStore.enrolledAt`
    /// is dropped at export time so pilot / sandbox activity doesn't get
    /// silently attributed to the assigned thesis arm.
    @Test func csvFiltersPreEnrolmentRows() {
        let enrolledAt = Date(timeIntervalSince1970: 1_770_000_000)
        let earlier   = enrolledAt.addingTimeInterval(-86_400)
        let later     = enrolledAt.addingTimeInterval( 86_400)
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "P", phase: "guided", completed: true,
            score: 0.5, schedulerPriority: 0, condition: .threePhase,
            recordedAt: earlier
        ))
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "Q", phase: "guided", completed: true,
            score: 0.5, schedulerPriority: 0, condition: .threePhase,
            recordedAt: later
        ))
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: enrolledAt), encoding: .utf8)!
        #expect(csv.contains("# enrolledAt="))
        #expect(!csv.contains("P,guided,true"),
                "Pre-enrolment row must be discarded — found:\n\(csv)")
        #expect(csv.contains("Q,guided,true"),
                "Post-enrolment row must survive — found:\n\(csv)")
    }

    /// Legacy rows missing `recordedAt` are filtered when an `enrolledAt`
    /// exists — we can't prove they're post-enrolment, and the decoder
    /// defaulted their condition to `.threePhase`, which would silently
    /// inflate that arm. When no `enrolledAt` is set (study not yet
    /// started), they survive so pre-thesis dev/test data still appears
    /// in dev exports.
    @Test func csvFiltersLegacyRowsWithoutRecordedAtWhenEnrolled() {
        let enrolledAt = Date(timeIntervalSince1970: 1_770_000_000)
        var snap = DashboardSnapshot()
        // Decoding a record from a JSON file without `recordedAt`
        // produces nil there. Construct one manually via JSON to mirror
        // the legacy wire format.
        let legacyJSON = """
        {
          "letter": "L", "phase": "guided", "completed": true,
          "score": 0.5, "schedulerPriority": 0.0, "condition": "threePhase"
        }
        """.data(using: .utf8)!
        let legacy = try! JSONDecoder().decode(PhaseSessionRecord.self, from: legacyJSON)
        snap.phaseSessionRecords.append(legacy)
        // With enrolledAt set: legacy row is dropped.
        let csvEnrolled = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: enrolledAt), encoding: .utf8)!
        #expect(!csvEnrolled.contains("L,guided,true"),
                "Legacy row without recordedAt must be filtered when enrolledAt is set — found:\n\(csvEnrolled)")
        // Without enrolledAt: dev exports still see legacy rows.
        let csvDev = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        #expect(csvDev.contains("L,guided,true"),
                "Legacy row must survive in dev exports (enrolledAt: nil) — found:\n\(csvDev)")
    }

    // MARK: - speedTrend column on letter-aggregate rows

    @Test func csvLetterAggregateContainsSpeedTrend() {
        var snap = DashboardSnapshot()
        snap.letterStats["A"] = LetterAccuracyStat(letter: "A", accuracySamples: [0.8])
        var prog = LetterProgress()
        prog.speedTrend = [1.2, 1.5, 1.8]
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: ["A": prog], enrolledAt: nil), encoding: .utf8)!
        #expect(csv.contains("speedTrend"),
                "Expected speedTrend column header")
        #expect(csv.contains("1.2000;1.5000;1.8000"),
                "Expected semicolon-joined speedTrend values — found:\n\(csv)")
    }

    // MARK: - Retired frechetDistance no longer shares the primary outcome's name

    /// The CSV header must not offer the bare name "frechetDistance" —
    /// that column is retired and always empty, and it is exactly the
    /// name a reader hunting for the primary Fréchet-distance outcome
    /// (which exports as "spatialDeviation") would reach for first.
    @Test func csvRetiredFrechetColumnIsUnambiguous() {
        let csv = String(data: ParentDashboardExporter.csvData(
            from: DashboardSnapshot(), progress: [:], enrolledAt: nil), encoding: .utf8)!
        #expect(!csv.contains(",frechetDistance,"),
                "The bare \"frechetDistance\" column name must not appear — found:\n\(csv)")
        #expect(csv.contains(ParentDashboardExporter.retiredFrechetColumnName),
                "Expected the renamed retired-column header — found:\n\(csv)")
        #expect(csv.contains("spatialDeviation"),
                "The live primary outcome's column must be unaffected")
    }

    /// Same rename, in the JSON export: the key literally named
    /// "frechetDistance" must not appear anywhere in a phase row, even
    /// when the (retired) field carries a non-nil value — proving the
    /// rewrite works on the VALUE, not just on an already-empty field.
    @Test func jsonRetiredFrechetKeyIsRenamed() throws {
        var snap = DashboardSnapshot()
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "A", phase: "freeWrite", completed: true,
            score: 0.7, schedulerPriority: 0, condition: .threePhase,
            recordedAt: Date(timeIntervalSince1970: 1_770_000_000),
            frechetDistance: 0.42, spatialDeviation: 0.05
        ))
        let data = try ParentDashboardExporter.jsonData(from: snap, progress: [:], enrolledAt: nil)
        let json = String(data: data, encoding: .utf8)!
        #expect(!json.contains("\"frechetDistance\""),
                "The retired field's old JSON key must not survive the export — found:\n\(json)")
        #expect(json.contains("\"\(ParentDashboardExporter.retiredFrechetColumnName)\""))
        #expect(json.contains("\"spatialDeviation\""))
        // Decode back rather than substring-match the value: JSON
        // serializes 0.42 with its full binary-double representation
        // (0.41999999999999998...), which "0.42" is not a substring of.
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let records = try #require(root["phaseSessionRecords"] as? [[String: Any]])
        let record = try #require(records.first)
        let renamedValue = try #require(record[ParentDashboardExporter.retiredFrechetColumnName] as? Double)
        #expect(abs(renamedValue - 0.42) < 0.0001,
                "The retired field's value must still be present under the new key")
    }

    // MARK: - Derived post-test tag for a trained letter's final pass

    /// r1-r11 ROWS (explicitly `protocolRevision: 11`): a trained letter's
    /// post-test is the freeWrite phase of its FINAL training pass (thesis
    /// Ch.6) — the live app of those revisions never tagged this row
    /// (`StudyProbe.posttest` refused a trained letter), so the export
    /// derives it: the later of two completed freeWrite rows for a
    /// trained letter gets `probe == "posttest"`; the earlier one does
    /// not, and an untrained letter's live-tagged post-test row is
    /// untouched. From r12 the derivation is off — see
    /// `csvDerivesNoPostTestTagFromR12`.
    @Test func csvDerivesPostTestTagForFinalTrainedPass() {
        var snap = DashboardSnapshot()
        let earlier = Date(timeIntervalSince1970: 1_770_000_000)
        let later   = Date(timeIntervalSince1970: 1_770_000_100)
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "A", phase: "freeWrite", completed: true,
            score: 0.6, schedulerPriority: 0, condition: .threePhase,
            recordedAt: earlier, trainedSubset: "AFI", protocolRevision: 11
        ))
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "A", phase: "freeWrite", completed: true,
            score: 0.7, schedulerPriority: 0, condition: .threePhase,
            recordedAt: later, trainedSubset: "AFI", protocolRevision: 11
        ))
        // Untrained letter's post-test, already tagged live by the app.
        snap.phaseSessionRecords.append(PhaseSessionRecord(
            letter: "L", phase: "freeWrite", completed: true,
            score: 0.5, schedulerPriority: 0, condition: .threePhase,
            recordedAt: later, trainedSubset: "AFI", probe: "posttest", protocolRevision: 11
        ))
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let allLines = csv.components(separatedBy: "\n")

        // COLUMN-AWARE, NOT SUFFIX-BASED. These three assertions used
        // `hasSuffix` as a proxy for "the value of the `probe` column",
        // which was only ever true because `probe` happened to be the
        // LAST column. `comparisonConfiguration` was appended after it
        // (2026-09-18) and broke the proxy — the row now ends
        // `…,posttest,` — without changing anything this test means to
        // check. Deriving the index from the header keeps the assertion
        // honest the next time a column is appended, which is the whole
        // point of asserting a column rather than a row suffix.
        let header = allLines.first { $0.hasPrefix("letter,phase,") } ?? ""
        let headerColumns = header.components(separatedBy: ",")
        guard let probeIndex = headerColumns.firstIndex(of: "probe") else {
            Issue.record("the CSV header has no `probe` column — header was: \(header)")
            return
        }
        func probeValue(of row: String?) -> String? {
            guard let row else { return nil }
            let fields = row.components(separatedBy: ",")
            return fields.indices.contains(probeIndex) ? fields[probeIndex] : nil
        }

        let lines = allLines.filter { $0.hasPrefix("A,freeWrite,") || $0.hasPrefix("L,freeWrite,") }
        #expect(lines.count == 3, "Expected exactly 3 freeWrite rows — found:\n\(lines)")
        let earlierRow = lines.first { $0.contains("0.6000") }
        let laterRow   = lines.first { $0.contains("0.7000") }
        let untrainedRow = lines.first { $0.hasPrefix("L,") }
        #expect(probeValue(of: earlierRow) == "",
                "The earlier (non-final) trained pass must NOT be tagged — found:\n\(earlierRow ?? "<missing>")")
        #expect(probeValue(of: laterRow) == "posttest",
                "The later (final) trained pass must be tagged posttest — found:\n\(laterRow ?? "<missing>")")
        #expect(probeValue(of: untrainedRow) == "posttest",
                "The live-tagged untrained post-test row must be unaffected — found:\n\(untrainedRow ?? "<missing>")")
    }

    /// r12 (David 2026-10-21, "Cold probe for all"): a trained letter has
    /// its own LIVE cold post-test row, and its final training freeWrite
    /// is practice — the export derives NO tag for it. Exactly one
    /// "posttest" row per letter. Also: an r11 earlier pass is not
    /// promoted when the letter's final training freeWrite is r12.
    @Test func csvDerivesNoPostTestTagFromR12() {
        var snap = DashboardSnapshot()
        let t0 = Date(timeIntervalSince1970: 1_770_000_000)
        func row(_ letter: String, _ score: Double, _ dt: Double, rev: Int, probe: String? = nil) -> PhaseSessionRecord {
            PhaseSessionRecord(letter: letter, phase: "freeWrite", completed: true,
                               score: score, schedulerPriority: 0, condition: .threePhase,
                               recordedAt: t0.addingTimeInterval(dt), trainedSubset: "AFI",
                               probe: probe, protocolRevision: rev)
        }
        snap.phaseSessionRecords.append(row("A", 0.6, 0, rev: 12))                     // training
        snap.phaseSessionRecords.append(row("A", 0.7, 100, rev: 12))                   // final training = practice
        snap.phaseSessionRecords.append(row("A", 0.8, 200, rev: 12, probe: "posttest")) // live cold post-test
        snap.phaseSessionRecords.append(row("L", 0.5, 200, rev: 12, probe: "posttest"))
        snap.phaseSessionRecords.append(row("F", 0.3, 0, rev: 11))                     // r11 earlier pass …
        snap.phaseSessionRecords.append(row("F", 0.4, 100, rev: 12))                   // … final pass is r12
        let csv = String(data: ParentDashboardExporter.csvData(
            from: snap, progress: [:], enrolledAt: nil), encoding: .utf8)!
        let allLines = csv.components(separatedBy: "\n")
        let header = allLines.first { $0.hasPrefix("letter,phase,") } ?? ""
        guard let probeIndex = header.components(separatedBy: ",").firstIndex(of: "probe") else {
            Issue.record("the CSV header has no `probe` column — header was: \(header)")
            return
        }
        func probe(_ scoreText: String) -> String? {
            allLines.first { $0.contains(",freeWrite,") && $0.contains(scoreText) }
                .map { $0.components(separatedBy: ",") }
                .flatMap { $0.indices.contains(probeIndex) ? $0[probeIndex] : nil }
        }
        #expect(probe("0.7000") == "", "r12: the final training freeWrite is practice, not a derived post-test")
        #expect(probe("0.6000") == "")
        #expect(probe("0.8000") == "posttest", "the live cold post-test row keeps its tag")
        #expect(probe("0.3000") == "" && probe("0.4000") == "",
                "F's final training freeWrite is r12: no derived tag, and the earlier r11 pass is not promoted")
        let postTestRowsForA = allLines.filter { line in
            line.hasPrefix("A,freeWrite,") && line.components(separatedBy: ",").indices.contains(probeIndex)
                && line.components(separatedBy: ",")[probeIndex] == "posttest"
        }
        #expect(postTestRowsForA.count == 1, "exactly one post-test row for a trained letter from r12, got \(postTestRowsForA)")
    }
}
