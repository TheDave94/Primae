//
//  StudyLetterRejectionRefusalTests.swift
//  PrimaeNativeTests
//
//  COVGAP7 (2026-12-14). A study letter (A F I L M) whose bundled
//  strokes.json the scan rejects used to cost only that letter: the rest
//  loaded, `loadBundledLettersOnly` returned success, and the session
//  started on a corpus without it. Now the study load fails as
//  `.studyLettersRejected`, and the session is refused on the
//  "Studie kann nicht starten" screen with a German reason that names the
//  letters. A bundle whose letters all load sees no change.
//

import Testing
import Foundation
@testable import PrimaeNative

/// A throwaway letter tree: valid strokes for `valid`, an unparseable file
/// for `broken`, and `required` as the letters a study load must find.
private final class RejectionFixtureProvider: LetterResourceProviding {
    let bundle: Bundle = .main
    var searchBundles: [Bundle] { [bundle] }
    let root: URL
    let requiredStudyLetters: Set<String>

    init(valid: [String], broken: [String], required: Set<String> = []) {
        requiredStudyLetters = required
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLetterRejection-\(UUID().uuidString)", isDirectory: true)
        for letter in valid {
            let json: [String: Any] = [
                "letter": letter,
                "checkpointRadius": 0.1,
                "strokes": [["id": 1, "checkpoints": [["x": 0.2, "y": 0.5], ["x": 0.8, "y": 0.5]]]]
            ]
            write(try! JSONSerialization.data(withJSONObject: json), to: "Letters/Regular/\(letter)/strokes.json")
        }
        for letter in broken {
            write(Data("{".utf8), to: "Letters/Regular/\(letter)/strokes.json")
        }
    }

    private func write(_ data: Data, to relativePath: String) {
        let url = root.appendingPathComponent(relativePath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    func allResourceURLs() -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) else { return [] }
        return e.compactMap { $0 as? URL }.filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    func resourceURL(for relativePath: String) -> URL? {
        let url = root.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

@Suite(.isolatedDefaults)
@MainActor
struct StudyLetterRejectionRefusalTests {

    private static func studyVM(valid: [String], broken: [String],
                                required: Set<String> = []) -> TracingViewModel {
        studyVM(LetterRepository(resources: RejectionFixtureProvider(valid: valid, broken: broken,
                                                                     required: required),
                                 cache: NullLetterCache(), weight: .regular))
    }

    private static func studyVM(_ repo: LetterRepository) -> TracingViewModel {
        var deps = TracingDependencies.stub
        deps.repo = repo
        deps.studyMode = true
        deps.audioCondition = .silent
        return TracingViewModel(deps)
    }

    @Test("a rejected study letter refuses the session with the proctor's text naming it")
    func rejectedStudyLetterRefusesTheSession() {
        let vm = Self.studyVM(valid: ["A", "I", "L", "M", "B"], broken: ["F"])
        let expected = "Studienbuchstaben nicht ladbar: F. "
            + "Ihre Strichdaten (strokes.json) fehlen im Bundle oder sind nicht lesbar oder ungültig. "
            + "Die Sitzung wird nicht gestartet — ohne diese Buchstaben wäre der eingefrorene Stimulus unvollständig. "
            + "Das geprüfte Studien-Build neu installieren."
        #expect(vm.studyPreconditionFailure == expected,
                "\(String(describing: vm.studyPreconditionFailure))")
        #expect(vm.sessionBlockReason == expected,
                "\(String(describing: vm.sessionBlockReason))")
        #expect(vm.letters.isEmpty, "no partial corpus: \(vm.letters.map(\.name))")
    }

    @Test("several rejected study letters are all named")
    func severalRejectedStudyLettersAreNamed() {
        let vm = Self.studyVM(valid: ["A", "I", "B"], broken: ["M", "F", "L"])
        #expect(vm.studyPreconditionFailure?.hasPrefix("Studienbuchstaben nicht ladbar: F, L, M. ") == true,
                "\(String(describing: vm.studyPreconditionFailure))")
    }

    @Test("the research screen's probe is refused too")
    func probeIsRefused() {
        let vm = Self.studyVM(valid: ["A", "I", "L", "M"], broken: ["F"])
        let refusal = vm.startColdProbe(letter: "A", kind: .posttest)
        #expect(refusal == "Keine Buchstaben aus dem Bundle geladen (Studienbuchstaben nicht ladbar: F)",
                "\(String(describing: refusal))")
    }

    @Test("all study letters loading: no letter refusal, nothing changes")
    func allLettersLoadingIsNotRefused() {
        let vm = Self.studyVM(valid: ["A", "F", "I", "L", "M"], broken: ["B"])
        #expect(vm.letters.map(\.name).sorted() == ["A", "F", "I", "L", "M"])
        #expect(vm.studyPreconditionFailure?.contains("Studienbuchstaben") != true,
                "\(String(describing: vm.studyPreconditionFailure))")
        #expect(vm.studyPreconditionFailure?.contains("Keine Buchstaben") != true,
                "\(String(describing: vm.studyPreconditionFailure))")
    }

    // MARK: A required study letter absent from the bundle (COVGAP8)

    private static let allFive = Set(TrainedLetterSubset.studyLetters)

    @Test("study letters required but absent refuse the session, each named")
    func absentStudyLettersRefuseTheSession() {
        // The stub ships only A.
        let repo = LetterRepository(resources: StubResourceProvider(requiredStudyLetters: Self.allFive),
                                    cache: NullLetterCache(), weight: .regular)
        #expect(repo.loadBundledLettersOnly() == .failure(.studyLettersRejected(["F", "I", "L", "M"])),
                "\(repo.loadBundledLettersOnly())")
        let vm = Self.studyVM(repo)
        let expected = "Studienbuchstaben nicht ladbar: F, I, L, M. "
            + "Ihre Strichdaten (strokes.json) fehlen im Bundle oder sind nicht lesbar oder ungültig. "
            + "Die Sitzung wird nicht gestartet — ohne diese Buchstaben wäre der eingefrorene Stimulus unvollständig. "
            + "Das geprüfte Studien-Build neu installieren."
        #expect(vm.studyPreconditionFailure == expected,
                "\(String(describing: vm.studyPreconditionFailure))")
        #expect(vm.sessionBlockReason == expected,
                "\(String(describing: vm.sessionBlockReason))")
        #expect(vm.letters.isEmpty, "no partial corpus: \(vm.letters.map(\.name))")
        #expect(vm.startColdProbe(letter: "A", kind: .posttest)
                == "Keine Buchstaben aus dem Bundle geladen (Studienbuchstaben nicht ladbar: F, I, L, M)")
    }

    @Test("absent and rejected study letters are named together in one sorted list")
    func absentAndRejectedAreOneSortedList() {
        // M absent, F and L rejected, I absent; B loads but is not required.
        let vm = Self.studyVM(valid: ["A", "B"], broken: ["L", "F"], required: Self.allFive)
        #expect(vm.rejectedStudyLetters == ["F", "I", "L", "M"], "\(vm.rejectedStudyLetters)")
        #expect(vm.studyPreconditionFailure?.hasPrefix("Studienbuchstaben nicht ladbar: F, I, L, M. ") == true,
                "\(String(describing: vm.studyPreconditionFailure))")
    }

    @Test("required letters that are all present: no letter refusal (control)")
    func presentRequiredLettersAreNotRefused() {
        let repo = LetterRepository(resources: StubResourceProvider(requiredStudyLetters: ["A"]),
                                    cache: NullLetterCache(), weight: .regular)
        #expect((try? repo.loadBundledLettersOnly().get())?.map(\.name) == ["A"])
        let vm = Self.studyVM(repo)
        #expect(vm.letters.map(\.name) == ["A"])
        #expect(vm.rejectedStudyLetters.isEmpty)
        #expect(vm.studyPreconditionFailure?.contains("Studienbuchstaben") != true,
                "\(String(describing: vm.studyPreconditionFailure))")
        #expect(vm.studyPreconditionFailure?.contains("Keine Buchstaben") != true,
                "\(String(describing: vm.studyPreconditionFailure))")
    }
}
