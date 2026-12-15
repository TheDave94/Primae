// LetterKnowledgeTask.swift
// PrimaeNative
//
// The letter-knowledge task (protocol r40, David 2026-12-14): "the 5 study
// letters and I will judge if they said the right letter name. Also this
// comes before anything else".
//
// Once per enrolled child, BEFORE any training letter, the child sees the
// five study letters as large tiles and taps the ones they know, naming each
// aloud. The ADULT judges the spoken name through a discreet proctor mark
// (correct / incorrect / no name); the child is never shown a verdict. The
// adult gives the instruction aloud (the script is in
// docs/STUDY_DEVICE_DRYRUN.md and APP_DOCUMENTATION); the app plays no sound
// and shows no text the child must read, in every arm alike - the task comes
// before any arm-specific exposure.
//
// The DECISIONS live here as plain values (tile order, what counts as done,
// what the export writes), so the view only replays them.

import Foundation

/// The adult's judgement of one letter. `notTapped` is written for every
/// tile the child did not tap when the task ends.
nonisolated enum LetterKnowledgeJudgement: String, Codable, Equatable, Sendable, CaseIterable {
    case correct
    case incorrect
    case noName
    case notTapped
}

/// One tile of the task.
nonisolated struct LetterKnowledgeEntry: Codable, Equatable, Sendable {
    /// The study letter, uppercase ("A", "F", "I", "L", "M").
    var letter: String
    /// Where the tile stood, 1 = leftmost.
    var tilePosition: Int
    /// The order of the child's FIRST tap on this tile, 1-based; nil when
    /// the tile was never tapped. A second tap does not renumber it.
    var tapOrder: Int?
    /// Seconds from the task's start to that first tap.
    var tapOffsetSeconds: Double?
    /// The adult's judgement; nil while a tapped tile is not judged yet.
    /// Every tile has one once the task has ended (`notTapped` for the
    /// untapped ones).
    var judgement: LetterKnowledgeJudgement?

    var tapped: Bool { tapOrder != nil }
}

/// The task as one child did it. Carried by `DashboardSnapshot`, so it is
/// sealed into the child's archive with their rows and reaches the combined
/// export for archived and current children alike.
nonisolated struct LetterKnowledgeRecord: Codable, Equatable, Sendable {
    /// The child the task belongs to; the export writes it only into that
    /// child's block.
    var participantId: UUID
    /// The tiles, in screen order (left to right).
    var entries: [LetterKnowledgeEntry]
    var startedAt: Date
    var endedAt: Date?
    /// The proctor skipped the task (Research area). Recorded, never
    /// silent: a skipped child's export says so.
    var skipped: Bool = false
    /// `StudyProtocol.revision` when the task started.
    var protocolRevision: Int

    /// The task is over: ended by the proctor, or skipped. Training may
    /// start.
    var isFinished: Bool { endedAt != nil || skipped }

    /// The child did something in it: a tap, an end, or a skip. Such a child
    /// counts as a participant (`TracingViewModel.participantDidAnything`).
    /// A task that was only SHOWN does not count, so an enrolment straight
    /// after an enrolment stays a phantom (#21, R-059).
    var isActivity: Bool { skipped || endedAt != nil || entries.contains(where: \.tapped) }

    /// A fresh task for `participantId`, tiles in its fixed shuffled order.
    static func start(participantId: UUID, at date: Date, protocolRevision: Int) -> LetterKnowledgeRecord {
        let order = LetterKnowledgeTask.tileOrder(participantId: participantId)
        return LetterKnowledgeRecord(
            participantId: participantId,
            entries: order.enumerated().map { LetterKnowledgeEntry(letter: $1, tilePosition: $0 + 1) },
            startedAt: date, endedAt: nil, skipped: false, protocolRevision: protocolRevision)
    }

    /// The child tapped `letter`'s tile at `date`. The first tap numbers it;
    /// a repeat tap changes nothing. Returns whether the tile is known.
    @discardableResult
    mutating func tap(_ letter: String, at date: Date) -> Bool {
        guard !isFinished, let i = entries.firstIndex(where: { $0.letter == letter }) else { return false }
        guard entries[i].tapOrder == nil else { return true }
        entries[i].tapOrder = (entries.compactMap(\.tapOrder).max() ?? 0) + 1
        entries[i].tapOffsetSeconds = max(0, date.timeIntervalSince(startedAt))
        return true
    }

    /// The adult judged `letter`. Only a tapped tile can be judged, and it
    /// can be judged again (the last judgement counts).
    @discardableResult
    mutating func judge(_ letter: String, _ judgement: LetterKnowledgeJudgement) -> Bool {
        guard !isFinished, judgement != .notTapped,
              let i = entries.firstIndex(where: { $0.letter == letter }), entries[i].tapped else { return false }
        entries[i].judgement = judgement
        return true
    }

    /// Every tapped tile has a judgement, so the task can end.
    var canEnd: Bool { !isFinished && entries.allSatisfy { !$0.tapped || $0.judgement != nil } }

    /// The proctor ended the task. Untapped tiles are recorded `notTapped`.
    @discardableResult
    mutating func end(at date: Date) -> Bool {
        guard canEnd else { return false }
        for i in entries.indices where !entries[i].tapped { entries[i].judgement = .notTapped }
        endedAt = date
        return true
    }

    /// The proctor skipped the task. What was tapped and judged is kept;
    /// untapped tiles are `notTapped`, a tapped one left unjudged stays
    /// empty.
    mutating func skip(at date: Date) {
        guard !isFinished else { return }
        for i in entries.indices where !entries[i].tapped { entries[i].judgement = .notTapped }
        skipped = true
        endedAt = date
    }
}

enum LetterKnowledgeTask {

    /// The five study letters, the task's stimuli.
    nonisolated static let letters = TrainedLetterSubset.studyLetters

    /// The UUID bytes the tile order is drawn from. Not 0 (thesis arm), 9
    /// (trained subset) or 15 (audio arm), and not 6 or 8 (a version-4 UUID
    /// fixes bits there). Two bytes, so the 120 orders are drawn with a
    /// bias below 0.03 % (65536 = 546 x 120 + 16).
    nonisolated static let orderBytes: (Int, Int) = (12, 13)

    /// The child's tile order, left to right: a fixed permutation of the
    /// five study letters chosen by the participant id, so it is shuffled
    /// across children, identical on every relaunch for one child, and
    /// reproducible from the exported id.
    nonisolated static func tileOrder(participantId: UUID) -> [String] {
        let u = participantId.uuid
        let index = (Int(u.12) << 8 | Int(u.13)) % 120
        return permutation(index: index, of: letters)
    }

    /// The `index`-th permutation of `items` in lexicographic (Lehmer) order.
    nonisolated static func permutation(index: Int, of items: [String]) -> [String] {
        var pool = items
        var rest = index
        var factorial = (1...max(1, pool.count)).reduce(1, *) / max(1, pool.count)
        var out: [String] = []
        while !pool.isEmpty {
            let pick = rest / factorial
            rest %= factorial
            out.append(pool.remove(at: pick))
            if !pool.isEmpty { factorial /= max(1, pool.count) }
        }
        return out
    }

    /// The task's export section header (CSV/TSV), one row per letter.
    nonisolated static let columns = [
        "letterKnowledge", "letter", "tilePosition", "tapped", "tapOrder", "tapOffsetSeconds",
        "judgement", "taskStartedAt", "taskEndedAt", "skipped", "protocolRevision",
    ]

    /// The adult's instruction, spoken by the proctor (no recording).
    nonisolated static let proctorScript = "Welche Buchstaben kennst du schon? Tippe sie an und sag, wie sie heißen."
}
