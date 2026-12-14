// ShippedLetterBundleValidationTests.swift
// PrimaeNativeTests
//
// COVGAP6 (2026-12-14). `LetterRepository` reports a `ValidationIssue` for
// every stroke file it rejects and every letter that fails its audio check,
// but once ONE letter loads those issues are only logged. So a corrupt or
// missing letter file in the SHIPPED bundle failed nothing: the study would
// run on a short corpus and no test, build or screen would say so.
//
// This suite closes that from the test side. It loads the real bundle at the
// weight the study loads (Regular) through the production scan
// (`LetterRepository.bundleValidation()`, the seam added for it) and pins:
// zero issues, and exactly the 59 letters the frozen corpus holds (D1).
//
// It scans the module's resource tree ALONE (`PrimaeBundle.resources`, the
// tree the app ships and loads). Under a test host the production provider
// also reaches the copies the harness injects: MEASURED on the iPad
// 2026-12-14, 236 letters (4 x 59) and 148 issues (4 x 37), so a count over
// the whole host measures the rig, not the bundle (CLAUDE.md, Test
// Infrastructure, finding 3). That the app itself loads each letter once is
// pinned elsewhere (`LetterRepositoryTests.loadLetters_noDuplicateIds`).
//
// The audio check is pinned separately on a fixture tree. Until COVGAP6 it
// flagged every letter with no recording of any kind ("No audio files found
// in bundle for letter"), which no part of the current protocol requires:
// the spatial arm plays the shared carrier, the silent arm nothing, and the
// phoneme arm only `<letter>_phoneme<n>` files, for the five study letters.
// It now flags exactly what a study needs: an uppercase study letter with no
// phoneme recording (any enrolment can draw the phoneme arm, and
// `studyPreconditionFailure` refuses that session).

import Testing
import Foundation
@testable import PrimaeNative

/// The production provider, narrowed to the module's own resource tree.
private struct ModuleTreeProvider: LetterResourceProviding {
    private let base = BundleLetterResourceProvider()
    var bundle: Bundle { base.bundle }
    var searchBundles: [Bundle] { [base.bundle] }
    func allResourceURLs() -> [URL] {
        guard let root = base.bundle.resourceURL?.resolvingSymlinksInPath().path else { return [] }
        return base.allResourceURLs().filter {
            $0.resolvingSymlinksInPath().path.hasPrefix(root + "/")
        }
    }
    func resourceURL(for relativePath: String) -> URL? { base.resourceURL(for: relativePath) }
    var requiredStudyLetters: Set<String> { base.requiredStudyLetters }
}

/// A throwaway resource tree for the audio check.
private final class AudioCheckFixtureProvider: LetterResourceProviding {
    let bundle: Bundle = .main
    var searchBundles: [Bundle] { [bundle] }
    let root: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShippedBundleValidation-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// A valid stroke file for the letter folder `folder` (`A`, `a_l`, ...).
    func strokes(_ folder: String) {
        let json: [String: Any] = [
            "letter": folder,
            "checkpointRadius": 0.1,
            "strokes": [["id": 1, "checkpoints": [["x": 0.1, "y": 0.5], ["x": 0.9, "y": 0.5]]]]
        ]
        write(try! JSONSerialization.data(withJSONObject: json), to: "Letters/Regular/\(folder)/strokes.json")
    }

    /// An (empty) audio file; the scan matches names, it never decodes.
    func audio(_ relativePath: String) { write(Data(), to: relativePath) }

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

@Suite(.isolatedDefaults) struct ShippedLetterBundleValidationTests {

    /// The frozen Regular corpus: 26 + 3 uppercase, 26 + 4 lowercase folders.
    static let expectedLetterIDs: Set<String> = {
        let upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) } + ["Ä", "Ö", "Ü"]
        let lower = "abcdefghijklmnopqrstuvwxyz".map { "\($0)_l" } + ["ä_l", "ö_l", "ü_l", "ß_l"]
        return Set(upper + lower)
    }()

    private static func describe(_ issues: [LetterRepository.ValidationIssue]) -> String {
        issues.map { "\($0.letter): \($0.message)" }.joined(separator: "; ")
    }

    // MARK: The shipped bundle

    @Test("the shipped Regular bundle validates clean: no issue, every letter of the corpus loaded once")
    func shippedRegularBundleValidatesClean() {
        let repo = LetterRepository(resources: ModuleTreeProvider(),
                                    cache: NullLetterCache(), weight: .regular)
        let scan = repo.bundleValidation()
        #expect(scan.issues.isEmpty,
                "\(scan.issues.count) issue(s): \(Self.describe(scan.issues))")
        let ids = scan.letters.map(\.id)
        #expect(ids.count == Self.expectedLetterIDs.count,
                "\(ids.count) letters loaded: \(ids.sorted())")
        #expect(Set(ids) == Self.expectedLetterIDs,
                "missing \(Self.expectedLetterIDs.subtracting(ids).sorted()), extra \(Set(ids).subtracting(Self.expectedLetterIDs).sorted())")
    }

    // MARK: The audio check (fixture)

    private static func issues(_ provider: AudioCheckFixtureProvider) -> [String] {
        LetterRepository(resources: provider, cache: NullLetterCache(), weight: .regular)
            .bundleValidation().issues.map { "\($0.letter): \($0.message)" }
    }

    @Test("an uppercase study letter with no phoneme recording is an issue",
          arguments: TrainedLetterSubset.studyLetters)
    func studyLetterWithoutPhonemeIsAnIssue(letter: String) {
        let provider = AudioCheckFixtureProvider()
        provider.strokes(letter)
        #expect(Self.issues(provider) == ["\(letter): Study letter has no phoneme recording"])
    }

    @Test("name and word recordings do not stand in for a study letter's phoneme")
    func nameAudioDoesNotSatisfyTheStudyCheck() {
        let provider = AudioCheckFixtureProvider()
        provider.strokes("M")
        provider.audio("Letters/M/Meer.mp3")
        provider.audio("Letters/M/Mmmmm.mp3")
        #expect(Self.issues(provider) == ["M: Study letter has no phoneme recording"])
    }

    @Test("a study letter with its phoneme recording is clean")
    func studyLetterWithPhonemeIsClean() {
        let provider = AudioCheckFixtureProvider()
        provider.strokes("L")
        provider.audio("Letters/L/L_phoneme1.wav")
        #expect(Self.issues(provider).isEmpty)
    }

    // MARK: The study letters a study load requires (COVGAP8)

    @Test("the shipped provider requires exactly the five study letters")
    func shippedProviderRequiresTheStudyLetters() {
        #expect(BundleLetterResourceProvider().requiredStudyLetters == ["A", "F", "I", "L", "M"])
        #expect(BundleLetterResourceProvider().requiredStudyLetters == Set(TrainedLetterSubset.studyLetters))
    }

    @Test("the shipped bundle's study load finds every required letter: no refusal")
    func shippedBundleStudyLoadIsNotRefused() {
        let repo = LetterRepository(resources: ModuleTreeProvider(),
                                    cache: NullLetterCache(), weight: .regular)
        let result = repo.loadBundledLettersOnly()
        guard case .success(let letters) = result else {
            Issue.record("the shipped study load failed: \(result)")
            return
        }
        let names = Set(letters.map(\.name))
        #expect(ModuleTreeProvider().requiredStudyLetters.isSubset(of: names),
                "missing: \(ModuleTreeProvider().requiredStudyLetters.subtracting(names).sorted())")
    }

    // MARK: Which recordings a letter owns (COVGAP7)

    @Test("in the shipped bundle every letter's recordings lie in its own folder; C P R S own none")
    func shippedRecordingsLieInTheLettersOwnFolder() {
        let repo = LetterRepository(resources: ModuleTreeProvider(),
                                    cache: NullLetterCache(), weight: .regular)
        let letters = repo.bundleValidation().letters
        #expect(!letters.isEmpty)
        for letter in letters {
            for file in letter.audioFiles + letter.phonemeAudioFiles {
                let folder = (file as NSString).deletingLastPathComponent
                let owner = (folder as NSString).lastPathComponent
                #expect(owner.caseInsensitiveCompare(letter.baseLetter) == .orderedSame,
                        "\(letter.id) was given \(file)")
            }
        }
        // MEASURED before the fix: C got celebration.mp3, P the phase_*
        // prompts, R retry_cue.mp3, S spatial_carrier.wav (and c p r s too).
        for id in ["C", "P", "R", "S", "c_l", "p_l", "r_l", "s_l"] {
            let letter = letters.first { $0.id == id }
            #expect(letter != nil, "\(id) not loaded")
            #expect(letter?.audioFiles == [], "\(id): \(letter?.audioFiles ?? [])")
            #expect(letter?.phonemeAudioFiles == [], "\(id): \(letter?.phonemeAudioFiles ?? [])")
        }
    }

    @Test("a file outside the letter's folder is not its recording, whatever its name starts with")
    func filesOutsideTheFolderAreNotTheLettersRecordings() {
        let provider = AudioCheckFixtureProvider()
        provider.strokes("C")
        provider.strokes("S")
        provider.strokes("A")
        provider.audio("Prompts/celebration.mp3")
        provider.audio("Sonification/spatial_carrier.wav")
        provider.audio("A_phoneme9.mp3")
        provider.audio("Letters/A/A_phoneme1.mp3")
        provider.audio("Letters/A/Affe.mp3")
        let letters = LetterRepository(resources: provider, cache: NullLetterCache(), weight: .regular)
            .bundleValidation().letters
        let byID = Dictionary(uniqueKeysWithValues: letters.map { ($0.id, $0) })
        #expect(byID["C"]?.audioFiles == [], "\(byID["C"]?.audioFiles ?? [])")
        #expect(byID["S"]?.audioFiles == [], "\(byID["S"]?.audioFiles ?? [])")
        #expect(byID["A"]?.phonemeAudioFiles == ["A/A_phoneme1.mp3"], "\(byID["A"]?.phonemeAudioFiles ?? [])")
        #expect(byID["A"]?.audioFiles == ["A/Affe.mp3"], "\(byID["A"]?.audioFiles ?? [])")
    }

    @Test("letters outside the study set, and lowercase forms, need no recording at all")
    func nonStudyLettersNeedNoAudio() {
        let provider = AudioCheckFixtureProvider()
        for folder in ["B", "K", "O", "Ä", "a_l", "m_l", "ß_l"] { provider.strokes(folder) }
        #expect(Self.issues(provider).isEmpty)
    }
}
