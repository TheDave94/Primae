import Foundation
import CryptoKit
import OSLog
import Synchronization

private let repoLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "PrimaeNative",
    category: "LetterRepository"
)

/// Active font weight for stroke loading. Picks the subtree under
/// `Letters/<weight>/` to read polylines from. Letters whose Light
/// strokes.json is missing fall back to Regular at load time so a
/// partial Light bundle is shippable.
public enum FontWeight: String, CaseIterable {
    case regular
    case light

    /// On-disk subfolder name (`Letters/Regular/...`, `Letters/Light/...`).
    var folder: String {
        switch self {
        case .regular: return "Regular"
        case .light:   return "Light"
        }
    }

    /// Bundled font file inside `Resources/Fonts/`.
    var fontFile: String {
        switch self {
        case .regular: return "Primae-Regular.otf"
        case .light:   return "Primae-Light.otf"
        }
    }
}

let fontWeightPreferenceKey = "de.flamingistan.primae.fontWeight"

/// Current weight for stroke loading.
///
/// A STUDY BUILD ALWAYS RETURNS `.regular` (audit R-035). The thesis claim
/// is that every child traces the identical frozen stimulus; the stored
/// preference is a UserDefaults key nothing in the UI writes, but a
/// leftover value or an `NSArgumentDomain` launch argument
/// (`-de.flamingistan.primae.fontWeight light`) can set it, and the weight
/// is stamped in no export row — a Light-geometry session would be
/// indistinguishable from a Regular one in the data. So the stored value
/// is ignored outright, not merely validated.
///
/// Outside a study build (the paused casual path) the stored preference is
/// honoured: defaults to `.regular`, and `.light` is partial — letters
/// whose Light strokes.json is missing fall back at load time.
///
/// `defaults` and `studyBuild` are SEAMS so a test can drive both branches
/// without writing the global default (tests run in parallel).
func currentFontWeight(defaults: UserDefaults = .standard,
                       studyBuild: Bool = StudyBuild.isActive) -> FontWeight {
    if studyBuild { return .regular }
    let raw = defaults.string(forKey: fontWeightPreferenceKey) ?? "regular"
    return FontWeight(rawValue: raw) ?? .regular
}

protocol LetterResourceProviding {
    var bundle: Bundle { get }
    var searchBundles: [Bundle] { get }
    func allResourceURLs() -> [URL]
    func resourceURL(for relativePath: String) -> URL?
    /// The uppercase letters a STUDY load must find (COVGAP8, 2026-12-14).
    /// One absent from the scanned bundle refuses the session like a
    /// rejected one (`LetterRepository.loadBundledLettersOnly`): without this
    /// a study letter whose files were wholly missing cost only that letter.
    var requiredStudyLetters: Set<String> { get }
}

extension LetterResourceProviding {
    /// Test fixtures ship a letter or two and require none. A protocol
    /// default rather than a bare requirement: about twenty test providers
    /// conform, and every one would carry the same `[]` line. The shipped
    /// provider overrides it, pinned by
    /// `ShippedLetterBundleValidationTests.shippedProviderRequiresTheStudyLetters`.
    var requiredStudyLetters: Set<String> { [] }
}

struct BundleLetterResourceProvider: LetterResourceProviding {
    let bundle: Bundle

    /// The five study letters (A F I L M), as the repository names them.
    var requiredStudyLetters: Set<String> { Set(TrainedLetterSubset.studyLetters) }

    /// Called with the relative path each time `resourceURL(for:)` falls
    /// through to its last-resort enumerator pass. A TEST SEAM (audit
    /// R-082): production passes nil. Per instance, not a global counter,
    /// because suites run in parallel.
    let onLastResortLookup: ((String) -> Void)?

    init(bundle: Bundle = BundleLetterResourceProvider.safeModuleBundle(),
         onLastResortLookup: ((String) -> Void)? = nil) {
        self.bundle = bundle
        self.onLastResortLookup = onLastResortLookup
    }

    /// The module's resource bundle, resolved once by `PrimaeBundle`.
    ///
    /// Previously hand-rolled here with three probes, two of which were
    /// dead: `Bundle(identifier: "PrimaeNative_PrimaeNative")` takes a
    /// CFBundleIdentifier (the real one is `primae.PrimaeNative.resources`)
    /// and the `allFrameworks` filter looked for a `.bundle` suffix on
    /// paths that end in `.framework`. Letters resolved anyway, through
    /// the one surviving probe — an accident this removes reliance on.
    private static func safeModuleBundle() -> Bundle { PrimaeBundle.resources }

    var searchBundles: [Bundle] {
        var bundles: [Bundle] = [bundle]
        if bundle != .main { bundles.append(.main) }
        return bundles
    }

    /// MEMOISED 2026-10-16 — this is the fix for the defect measured on the
    /// device that day. `resourceURL(for:)`'s last-resort pass calls this on
    /// EVERY miss, and one letter load issues ~448 of them: the instrumented
    /// run logged **1344 fallbacks at ~0.089 s each**, i.e. ~40 s of a 41.6 s
    /// load, on real hardware. The list is bundle-determined and cannot change
    /// during a run (see the de-duplication note below), so it is computed once
    /// per search-bundle set instead of once per miss. Keyed by the roots so
    /// distinct providers (test fixtures) stay independent.
    ///
    /// LOCKED (2026-10-18, #58 follow-up). This shipped as
    /// `nonisolated(unsafe) private static var resourceURLCache: [String: [URL]] = [:]`
    /// — a shared mutable Dictionary with no lock at all, on the one
    /// declaration whose whole purpose is to be reached from wherever a
    /// letter load happens to run. Nothing may read or write it except
    /// through `withLock`; `BundleResolutionTests.cacheIsNotAnUnlockedStatic`
    /// pins that structurally.
    ///
    /// `Mutex` over `NSLock` for the reason `AudioEngine` and
    /// `CoreMLLetterRecognizer` already use it: the protection is expressed
    /// in the type, so the invariant is checked rather than commented, and
    /// the `nonisolated(unsafe)` escape this carried is gone with it. Its
    /// cost on the hot path is one uncontended `os_unfair_lock` acquire —
    /// against the ~448 filesystem stats per miss it exists to collapse.
    nonisolated private static let resourceURLCache = Mutex<[String: [URL]]>([:])

    func allResourceURLs() -> [URL] {
        let key = searchBundles.compactMap { $0.resourceURL?.path }.joined(separator: "|")
        if let cached = Self.resourceURLCache.withLock({ $0[key] }) { return cached }
        let fm = FileManager.default
        // DE-DUPLICATE BY RESOLVED PATH. `searchBundles` deliberately
        // lists the module bundle AND the app bundle, and the app bundle
        // CONTAINS the module bundle — so enumerating both roots hands
        // back the same files twice, and more than twice once a test
        // bundle is injected alongside them.
        //
        // Measured on device 2026-09-16 (iPad 00008103-000E60311AE8801E,
        // Debug-Study), BEFORE this: the view-model held 295 letter
        // assets where the built app contains 87 `strokes.json` files —
        // a 3.4x over-collection that cost 16.8 s in the repository load
        // and a 230.7 MB resident footprint, paid on every launch of a
        // session the protocol specifies as ten to twenty minutes.
        //
        // Deduplicating here rather than downstream is the point: this is
        // where the repetition is created, so every consumer benefits and
        // none has to defend itself. Distinct files at distinct paths
        // (Regular/ and Light/ subtrees) are unaffected.
        var seen = Set<String>()
        let all = searchBundles.flatMap { b -> [URL] in
            guard let root = b.resourceURL else { return [] }
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { return [] }
            return enumerator.compactMap { $0 as? URL }.filter {
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
        }
        let result = all.filter { url in
            seen.insert(url.resolvingSymlinksInPath().path).inserted
        }
        Self.resourceURLCache.withLock { $0[key] = result }
        return result
    }

    func resourceURL(for relativePath: String) -> URL? {
        // Resources land in one of three layouts depending on how the
        // package is consumed: SPM `.copy("Resources")`, SPM
        // `.process(_:)` (flattened), or Xcode app-target copy. The
        // enumerator suffix match at the end guarantees the right
        // variant file even when the bundling layout shifts.
        let pathCandidates = [relativePath, "Resources/\(relativePath)"]
        for b in searchBundles {
            guard let root = b.resourceURL else { continue }
            for candidate in pathCandidates {
                let url = root.appendingPathComponent(candidate)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        let ns        = relativePath as NSString
        let file      = ns.lastPathComponent
        let directory = ns.deletingLastPathComponent
        let subdirCandidates: [String?] = directory.isEmpty
            ? [nil, "Resources"]
            : [nil, directory, "Resources/\(directory)"]
        for b in searchBundles {
            for subdir in subdirCandidates {
                if let subdir {
                    if let url = b.url(forResource: file, withExtension: nil, subdirectory: subdir) { return url }
                } else {
                    if let url = b.url(forResource: file, withExtension: nil) { return url }
                }
            }
        }
        // Last-resort enumerator pass — slow but exhaustive. Not reached
        // by a study-build load (audit R-082, M11 on the iPad 2026-11-30;
        // pinned by `LetterRepositoryLastResortTests`).
        onLastResortLookup?(relativePath)
        let suffix = "/" + relativePath
        for url in allResourceURLs() {
            if url.path.hasSuffix(suffix) { return url }
        }
        return nil
    }
}

final class LetterRepository {
    struct ValidationIssue: Equatable {
        let letter: String
        let message: String
    }

    private let resources: LetterResourceProviding
    private let cache: LetterCacheStoring
    private let userDefaults: UserDefaults

    /// `weight` is a SEAM, added 2026-09-17 so a test can exercise the
    /// Light→Regular polyline fallback without writing the global
    /// `de.flamingistan.primae.fontWeight` default. It is not a convenience:
    /// tests run in PARALLEL under Swift Testing, so a test that sets that
    /// key makes every concurrently-running test load the wrong weight. The
    /// first version of `LetterWeightFallbackTests` did exactly that and
    /// broke `StrokeGeometryGoldenTests` — the golden read Light geometry
    /// while the fallback suite had the key flipped. `nil` means the stored
    /// preference, which is the production path.
    init(resources: LetterResourceProviding = BundleLetterResourceProvider(),
         cache: LetterCacheStoring = JSONLetterCache(),
         userDefaults: UserDefaults = .standard,
         weight: FontWeight? = nil) {
        self.resources    = resources
        self.cache        = cache
        self.userDefaults = userDefaults
        self.weight       = weight
    }

    /// Injected weight, or nil to read the stored preference.
    private let weight: FontWeight?

    /// Loads letters from bundle with cache fallback. Never empty —
    /// falls back to a hardcoded sample letter.
    func loadLetters() -> [LetterAsset] {
        switch loadWithErrors() {
        case .success(let letters):
            return letters
        case .failure(let error):
            logError(error)
            return [fallbackSampleLetter()]
        }
    }

    /// Bundle-only load for study sessions: NO cache fallback and NO
    /// hardcoded sample letter. `loadLetters()` "never returns empty" —
    /// on a bundle-scan failure it serves whatever the on-disk cache
    /// holds (a previous build's geometry) or a synthetic "A" — which is
    /// the right contract for the casual app and the wrong one for a
    /// study device: the frozen-stimulus claim (D1) rests on the bundle,
    /// and a session on substituted geometry would stamp ordinary rows.
    /// The study seam refuses instead (`studyPreconditionFailure`),
    /// like the missing phonemes and carrier (audit 2026-09-06).
    ///
    /// A STUDY letter's stroke file that the scan rejects refuses too, even
    /// when the other letters load (COVGAP7, 2026-12-14): the session used
    /// to start on a corpus without it. `.studyLettersRejected` names the
    /// letters; the view model turns it into the proctor's refusal text.
    ///
    /// So does a REQUIRED study letter (`requiredStudyLetters`) that is
    /// absent from the scanned bundle altogether (COVGAP8, 2026-12-14):
    /// it raised no issue at all, so the session started without it. Both
    /// kinds go into one sorted list.
    func loadBundledLettersOnly() -> Result<[LetterAsset], LetterRepositoryError> {
        Self.verifyBakeMetadataOnce(resources: resources)
        let stroked = loadBundledStrokeLettersWithValidation()
        if !stroked.letters.isEmpty {
            logValidationIssues(stroked.letters, issues: stroked.issues)
            let absent = resources.requiredStudyLetters.subtracting(stroked.letters.map(\.name))
            let rejected = Set(Self.rejectedStudyLetters(in: stroked.issues)).union(absent).sorted()
            if !rejected.isEmpty {
                return .failure(.studyLettersRejected(rejected))
            }
            return .success(stroked.letters)
        }
        let allIssues = stroked.issues.map { "\($0.letter): \($0.message)" }
        if !allIssues.isEmpty {
            return .failure(.partialLoad(loaded: 0, issues: allIssues))
        }
        return .failure(.noAssetsFound)
    }

    /// The uppercase study letters (A F I L M) whose stroke file the scan
    /// rejected, sorted.
    static func rejectedStudyLetters(in issues: [ValidationIssue]) -> [String] {
        let study = Set(TrainedLetterSubset.studyLetters)
        return Set(issues
            .filter { $0.message.hasPrefix(invalidStrokeJSONMessage) && study.contains($0.letter) }
            .map(\.letter))
            .sorted()
    }

    /// The bundle scan's verdict, every letter it loaded and every issue it
    /// raised, without the logging, the cache or the bake-metadata check.
    /// A TEST SEAM (COVGAP6, 2026-12-14): once one letter loads, the issues
    /// are only logged, so without this a bad file in the shipped bundle
    /// fails nothing (`ShippedLetterBundleValidationTests`).
    func bundleValidation() -> (letters: [LetterAsset], issues: [ValidationIssue]) {
        let scan = loadBundledStrokeLettersWithValidation()
        return (scan.letters, scan.issues)
    }

    /// Typed-error variant for callers that want to surface failures.
    func loadWithErrors() -> Result<[LetterAsset], LetterRepositoryError> {
        Self.verifyBakeMetadataOnce(resources: resources)
        let stroked = loadBundledStrokeLettersWithValidation()
        if !stroked.letters.isEmpty {
            logValidationIssues(stroked.letters, issues: stroked.issues)
            persistToCache(stroked.letters)
            return .success(stroked.letters)
        }

        // Bundle failed — try cache as fallback.
        if let cached = loadFromCache() {
            repoLogger.info("Using cached letters (bundle load failed)")
            return .success(cached)
        }

        let allIssues = stroked.issues.map { "\($0.letter): \($0.message)" }
        if !allIssues.isEmpty {
            return .failure(.partialLoad(loaded: 0, issues: allIssues))
        }
        return .failure(.noAssetsFound)
    }

    /// Warm-launch optimisation: return the cached letters when they
    /// were written by the currently-running build. App-Store builds
    /// bump `CFBundleVersion`, which auto-invalidates the cache.
    /// Falls back to the bundle path on miss / stale / missing sentinel.
    func loadLettersFast() -> [LetterAsset] {
        if let bundleVersion = currentBundleVersion,
           let cachedVersion = userDefaults.string(forKey: Self.cacheBundleVersionKey),
           cachedVersion == bundleVersion,
           let cached = loadFromCache(),
           !cached.isEmpty {
            return cached
        }
        return loadLetters()
    }

    /// Bundle-version sentinel paired with the cache file. The
    /// trailing `.vN` is a manual bust knob — bump when the stroke
    /// generator's output convention changes (dev builds reuse
    /// `CFBundleVersion` between commits, so a JSON-shape refactor
    /// would otherwise keep serving the old cached strokes).
    private static let cacheBundleVersionKey = "PrimaeNative.LetterCache.bundleVersion.v20"

    /// Build identifier — `CFBundleShortVersionString-CFBundleVersion`.
    /// Returns nil in unit-test hosts so the fast path defers to the
    /// slow path rather than serving stale data.
    private var currentBundleVersion: String? {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let parts = [short, build].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "-")
    }

    // MARK: - Private

    private func persistToCache(_ letters: [LetterAsset]) {
        do {
            try cache.save(letters)
        } catch {
            // Skip the version stamp on write failure — never claim a
            // valid cache for a build whose file is missing/corrupt.
            return
        }
        if let version = currentBundleVersion {
            userDefaults.set(version, forKey: Self.cacheBundleVersionKey)
        }
    }

    private func loadFromCache() -> [LetterAsset]? {
        guard let letters = try? cache.load(), !letters.isEmpty else { return nil }
        // Reject caches with any empty-stroke letter — an empty array
        // would skip observe + direct and drop the child straight
        // into Nachspuren. Falling back to the bundle re-reads
        // strokes.json fresh and self-repairs on the next persist.
        guard letters.allSatisfy({ !$0.strokes.strokes.isEmpty }) else { return nil }
        return letters
    }

    private func logError(_ error: LetterRepositoryError) {
        switch error {
        case .noAssetsFound:
            repoLogger.error("No assets found in bundle or cache — using fallback letter")
        case .partialLoad(_, let issues):
            repoLogger.warning("Partial load. Issues: \(issues.joined(separator: "; "))")
        case .cacheCorrupted(let msg):
            repoLogger.error("Cache corrupted: \(msg)")
        case .cacheReadFailed(let path):
            repoLogger.warning("Cache not found at \(path)")
        case .studyLettersRejected(let letters):
            repoLogger.error("Study letters rejected: \(letters.joined(separator: ", "), privacy: .public)")
        }
    }
}

private extension LetterRepository {
    typealias ValidationResult = (letters: [LetterAsset], issues: [ValidationIssue])

    func loadBundledStrokeLettersWithValidation() -> ValidationResult {
        let activeWeight = weight ?? currentFontWeight()
        let fallbackWeight: FontWeight = .regular
        let otherWeightFolders = Set(FontWeight.allCases
            .filter { $0 != activeWeight }
            .map { $0.folder })
        // ENUMERATE THE BUNDLE ONCE FOR THE WHOLE LOAD, not once per
        // letter. This value used to be re-derived inside
        // `findAudioAssets(for:)`, which the letter loop below calls once
        // per letter — so the cost was
        // `letters × files × bundles × 2` FILESYSTEM operations, because
        // `allResourceURLs()` does a `resourceValues(forKeys:)` stat AND a
        // `resolvingSymlinksInPath()` per file, across BOTH search
        // bundles. With 157 files in the shipped resource tree and ~59
        // letters that is on the order of 37,000 filesystem calls per
        // launch, for a value that cannot change during one.
        //
        // Measured symptom, reported from the device 2026-09-18: "the app
        // takes really long to load". The work is pure and
        // bundle-determined, so hoisting it is a pure win — the same URLs
        // reach every consumer, computed once.
        let allResources = resources.allResourceURLs()
        let allJSONURLs = allResources.filter {
            $0.pathExtension.lowercased() == "json"
        }
        // Accept URLs that are either under the active weight's subtree
        // OR have no weight subtree at all (test fixtures, legacy
        // layouts). Reject URLs in any other weight's subtree.
        func isInOtherWeight(_ url: URL) -> Bool {
            url.pathComponents.contains(where: otherWeightFolders.contains)
        }
        var urls = allJSONURLs.filter { !isInOtherWeight($0) }

        // Fallback: for any letter folder under the FALLBACK subtree
        // (Regular) that isn't yet covered by the active weight's
        // subtree, splice in the Regular URL. Lets a partial Light
        // bundle ship — letters whose Light spec isn't tuned fall back
        // silently to the Regular polyline.
        if activeWeight != fallbackWeight {
            let coveredFolderNames = Set(urls.map {
                $0.deletingLastPathComponent().lastPathComponent
            })
            let fallbackURLs = allJSONURLs.filter { url in
                url.pathComponents.contains(fallbackWeight.folder)
                && !coveredFolderNames.contains(
                    url.deletingLastPathComponent().lastPathComponent)
            }
            let fallbackLetters = fallbackURLs.map {
                $0.deletingLastPathComponent().lastPathComponent
            }
            urls.append(contentsOf: fallbackURLs)
            if !fallbackLetters.isEmpty {
                repoLogger.info("FontWeight=\(activeWeight.rawValue, privacy: .public) bundle is partial; \(fallbackLetters.count, privacy: .public) letters fell back to \(fallbackWeight.rawValue, privacy: .public): \(fallbackLetters.joined(separator: ","), privacy: .public)")
            }
        }
        // AUDIT R-082 (M11, 2026-11-30). The variant check below used to ask
        // `resourceURL(for:)` for `Letters/<weight>/<letter>/strokes_variant.json`
        // twice per letter. Only F, H and k ship one, so every other letter
        // missed both direct probes and fell through to the last-resort
        // enumerator pass: MEASURED on the iPad (Release-Study), 112
        // last-resort passes per launch, all resolving nil. The answer is
        // already in `allJSONURLs` (the same enumeration the fallback scans),
        // so read it there: same suffix match, no per-letter probes.
        let variantFileSuffixes = Self.variantFileSuffixes(in: allJSONURLs)
        let decoder = JSONDecoder()
        var issues: [ValidationIssue] = []

        let letters = urls.compactMap { url -> LetterAsset? in
            let filename     = url.lastPathComponent
            let isStrokesFile = filename.hasSuffix("_strokes.json") || filename == "strokes.json"
            guard isStrokesFile else { return nil }

            // Folder name (or `<x>_strokes.json` stem) is the letter.
            // Lowercase folders carry a `_l` suffix to avoid case
            // collisions on case-insensitive APFS/HFS+ (`A` and `a`
            // fold to the same node and would overwrite each other
            // at install time).
            let folderName: String
            if filename.hasSuffix("_strokes.json") {
                folderName = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "_strokes", with: "")
            } else {
                folderName = url.deletingLastPathComponent().lastPathComponent
            }
            let isLowercaseFolder = folderName.hasSuffix("_l") && folderName.count > 1
            let base: String = isLowercaseFolder
                ? String(folderName.dropLast(2))   // strip "_l"
                : folderName

            guard let data   = try? Data(contentsOf: url),
                  let strokes = Self.decodeBundledStrokes(data, with: decoder) else {
                // Names the LETTER (as the picker shows it: `A`, `a`) and
                // keeps the file (COVGAP7: it used to name only
                // `strokes.json`, the same for all 59 letters).
                let letterName = isLowercaseFolder ? base.lowercased() : base
                issues.append(.init(letter: letterName,
                                    message: "\(Self.invalidStrokeJSONMessage) (\(Self.bundleRelativeLetterPath(url)))"))
                return nil
            }
            guard !base.isEmpty, base.count <= 2 else { return nil }

            let imageBase = isLowercaseFolder ? "\(base)_l" : base

            let allAudio = findAudioAssets(for: base, in: allResources)
            // Phoneme recordings: `<base>_phoneme<n>.<ext>`. The
            // parent's "Lautwert wiedergeben" toggle picks which
            // population plays.
            let (audio, phonemeAudio) = partitionPhonemeAudio(allAudio)
            // The one recording the protocol requires: an uppercase STUDY
            // letter's phoneme. Any enrolment can draw the phoneme arm, and
            // `studyPreconditionFailure` refuses that session without it.
            // (COVGAP6, 2026-12-14: this used to flag every letter with no
            // recording of any kind, 37 of the 59 shipped letters, which no
            // arm needs: a valid strokes.json is enough to trace, the
            // spatial arm plays the shared carrier and the silent arm
            // nothing. A real issue was not distinguishable from that.)
            if !isLowercaseFolder, TrainedLetterSubset.studyLetters.contains(base), phonemeAudio.isEmpty {
                issues.append(.init(letter: base, message: "Study letter has no phoneme recording"))
            }

            // displayName preserves picker case (`A` vs `a`);
            // baseLetter keys progress/audio (uppercase or `ß`);
            // letterCase comes from the folder suffix.
            let displayName = isLowercaseFolder ? base.lowercased() : base
            let baseLetter = base == "ß" ? "ß" : base.uppercased()
            let letterCase: LetterAsset.LetterCase = isLowercaseFolder ? .lower : .upper
            // `variants` are alternate stroke *orders* within the same
            // script (e.g. F's two horizontal-bar sequences). Scripts
            // themselves flow through `SchriftArt.bundleVariantID`.
            var variantIDs: [String] = []
            if Self.hasVariantFile(in: variantFileSuffixes, weight: activeWeight, folder: imageBase)
               || Self.hasVariantFile(in: variantFileSuffixes, weight: fallbackWeight, folder: imageBase) {
                variantIDs.append("variant")
            }
            let variants: [String]? = variantIDs.isEmpty ? nil : variantIDs
            return LetterAsset(id: imageBase, name: displayName,
                               baseLetter: baseLetter, letterCase: letterCase,
                               audioFiles: audio, strokes: strokes,
                               variants: variants,
                               phonemeAudioFiles: phonemeAudio)
        }.sorted { $0.name < $1.name }

        return (letters, issues)
    }

    /// The start of a rejected stroke file's `ValidationIssue` message.
    static let invalidStrokeJSONMessage = "Invalid stroke JSON"

    /// `Letters/<weight>/<folder>/strokes.json` (from the `Letters`
    /// component on), or the file name when there is no `Letters` folder.
    static func bundleRelativeLetterPath(_ url: URL) -> String {
        let parts = url.pathComponents
        guard let i = parts.lastIndex(of: "Letters") else { return url.lastPathComponent }
        return parts[i...].joined(separator: "/")
    }

    /// AUDIT R-082. Decode a bundled `strokes.json` for the launch load.
    ///
    /// In a study build the calibrator's baked `skeleton` / `skeletonAdj` /
    /// `bridgeEdges` are never read: their only reader
    /// (`StrokeCalibrationOverlay.makeBakedSkeleton`) was deleted with the
    /// casual code (R-120, 2026-11-30; last at 28748c51), and the
    /// view-model's glyph-relative mapping rebuilds
    /// `LetterStrokes` without them. They are about a third of the shipped
    /// stroke JSON (1.67 MB of 5.0 MB, Regular), so the launch load skips
    /// them: `JSONDecoder` ignores keys the lean type does not name, and
    /// the arrays are never materialised. A non-study build keeps the full
    /// decode, because the calibrator needs them. (The wall-clock effect is
    /// UNMEASURED — it needs the physical iPad.)
    static func decodeBundledStrokes(_ data: Data, with decoder: JSONDecoder) -> LetterStrokes? {
        guard let lean = try? decoder.decode(LeanLetterStrokes.self, from: data) else { return nil }
        return LetterStrokes(letter: lean.letter,
                             checkpointRadius: lean.checkpointRadius,
                             strokes: lean.strokes)
    }

    /// `LetterStrokes` minus the calibrator payload; see `decodeBundledStrokes`.
    private struct LeanLetterStrokes: Decodable {
        let letter: String
        let checkpointRadius: CGFloat
        let strokes: [StrokeDefinition]
    }

    /// Split into letter-name vs phoneme populations.
    /// Phoneme files: `<base>_phoneme<n>.<ext>` (case-insensitive).
    /// Sorted output keeps playback deterministic.
    func partitionPhonemeAudio(_ files: [String]) -> (name: [String], phoneme: [String]) {
        var name: [String] = []
        var phoneme: [String] = []
        for f in files.sorted() {
            let leaf = (f as NSString).lastPathComponent.lowercased()
            if leaf.contains("_phoneme") {
                phoneme.append(f)
            } else {
                name.append(f)
            }
        }
        return (name, phoneme)
    }

    /// The recordings in the letter's OWN folder (`.../<base>/<file>`,
    /// case-insensitive, so `a` shares `A/`'s files), as bundle-relative
    /// paths.
    ///
    /// COVGAP7 (2026-12-14): a file anywhere in the bundle whose NAME began
    /// with the letter used to count too (a `hasPrefix` fallback, reachable
    /// in the only build: STUDY_BUILD has been unconditional since R-120).
    /// MEASURED in the shipped bundle it gave C `celebration.mp3`, P the
    /// three `phase_*.mp3` prompts, R `retry_cue.mp3` and S
    /// `spatial_carrier.wav` (and the same to c, p, r, s) as "letter audio",
    /// and needed a list of known non-letter names (`tap.wav`, ...) to keep
    /// the rest out. Only the folder counts now, so neither is needed.
    ///
    /// - Parameter allResources: the bundle's file list, passed IN rather
    ///   than re-derived here. This function is called once per letter from
    ///   `loadBundledStrokeLettersWithValidation`, and it used to call
    ///   `resources.allResourceURLs()` itself — which enumerates both
    ///   bundles doing a stat and a symlink resolution per file. That made
    ///   the whole load quadratic in files × letters; see the note on
    ///   `allResources` there for the measurement and the symptom.
    func findAudioAssets(for base: String, in allResources: [URL]) -> [String] {
        let supported    = Set(["mp3", "wav", "m4a", "aac", "flac", "ogg"])
        let bundleRoots: [String] = resources.searchBundles.compactMap {
            guard let p = $0.resourceURL?.path else { return nil }
            return p.hasSuffix("/") ? p : p + "/"
        }

        let audio = allResources.compactMap { url -> String? in
            let ext = url.pathExtension.lowercased()
            guard supported.contains(ext) else { return nil }
            let folder = url.deletingLastPathComponent().lastPathComponent
            guard folder.caseInsensitiveCompare(base) == .orderedSame else { return nil }

            let normalizedPath = url.path.replacingOccurrences(of: "\\", with: "/")
            for root in bundleRoots where normalizedPath.hasPrefix(root) {
                return String(normalizedPath.dropFirst(root.count))
            }
            return "\(folder)/\(url.lastPathComponent)"
        }

        return Array(Set(audio)).sorted().filter { !isLikelyStaleAudioReference($0) }
    }

    /// Generator leftovers that must never play as a letter's recording.
    func isLikelyStaleAudioReference(_ path: String) -> Bool {
        let lower = path.lowercased()
        // `M/hmmm.wav` ships in M's own folder and is not a recording of M
        // (COVGAP7 removed the name list that kept it out; the iPad INTEG
        // run caught it in letterRepositoryPrefersCleanCuratedAudioForAtoM).
        if (lower as NSString).lastPathComponent == "hmmm.wav" { return true }
        if lower.contains("elevenlabs_")                { return true }
        if lower.contains("friendly and approachable")  { return true }
        if lower.contains(" (1).")                      { return true }
        return false
    }

    /// `Letters/<weight>/<folder>/strokes_variant.json` for every variant
    /// file in the enumerated bundle: the last four path components, the
    /// tail the old `resourceURL(for:)` suffix match compared against.
    static func variantFileSuffixes(in urls: [URL]) -> Set<String> {
        Set(urls.compactMap { url -> String? in
            guard url.lastPathComponent == "strokes_variant.json" else { return nil }
            let tail = url.pathComponents.suffix(4)
            guard tail.count == 4, tail.first == "Letters" else { return nil }
            return tail.joined(separator: "/")
        })
    }

    static func hasVariantFile(in suffixes: Set<String>, weight: FontWeight, folder: String) -> Bool {
        suffixes.contains("Letters/\(weight.folder)/\(folder)/strokes_variant.json")
    }

    /// Hardcoded stroke definition for the no-assets fallback. Only the
    /// "A" path is reachable; bundle scan covers every other letter.
    func fallbackSampleLetter() -> LetterAsset {
        let strokes = LetterStrokes(letter: "A", checkpointRadius: 0.04, strokes: [
            .init(id: 1, checkpoints: [
                .init(x: 0.58, y: 0.04), .init(x: 0.52, y: 0.13),
                .init(x: 0.42, y: 0.30), .init(x: 0.34, y: 0.44),
                .init(x: 0.25, y: 0.60), .init(x: 0.15, y: 0.78), .init(x: 0.03, y: 0.99)]),
            .init(id: 2, checkpoints: [
                .init(x: 0.58, y: 0.04), .init(x: 0.66, y: 0.17),
                .init(x: 0.73, y: 0.35), .init(x: 0.78, y: 0.48),
                .init(x: 0.82, y: 0.60), .init(x: 0.90, y: 0.79), .init(x: 0.97, y: 0.98)]),
            .init(id: 3, checkpoints: [
                .init(x: 0.26, y: 0.60), .init(x: 0.553, y: 0.60), .init(x: 0.82, y: 0.60)])
        ])
        return LetterAsset(id: "A", name: "A",
                           audioFiles: ["A1.mp3"], strokes: strokes)
    }

    func logValidationIssues(_ letters: [LetterAsset], issues: [ValidationIssue]) {
        // Every issue is a bundle defect now (COVGAP6): a rejected stroke
        // file or a study letter without its phoneme. So each is logged at
        // .error, no longer a summary over expected noise at .info with the
        // detail at .debug. The shipped bundle is pinned clean by
        // `ShippedLetterBundleValidationTests`.
        guard !issues.isEmpty else { return }
        repoLogger.error("Asset validation: \(letters.count) letters loaded, \(issues.count) issue(s).")
        for issue in issues {
            repoLogger.error("Asset validation [\(issue.letter, privacy: .public)]: \(issue.message, privacy: .public)")
        }
    }
}

// MARK: - Bake metadata verification

extension LetterRepository {
    private struct BakeMeta: Codable {
        let fontPath: String
        let fontSha256: String
    }

    nonisolated(unsafe) private static var didVerifyBakeMetadata = false

    /// Verifies that each bundled Primae font matches the SHA-256
    /// recorded in `Letters/<Weight>/_meta.json` at bake time. A
    /// mismatch means the font was updated without re-running
    /// `generate_strokes_auto.py`, so that weight's strokes.json
    /// polylines no longer match the rendered glyph. Runs once per
    /// process; never fatal — logs each weight's status independently.
    static func verifyBakeMetadataOnce(resources: LetterResourceProviding) {
        guard !didVerifyBakeMetadata else { return }
        didVerifyBakeMetadata = true
        verifyBakeMetadata(resources: resources)
    }

    /// The check itself, without the once-per-process guard, so a test can
    /// drive the lookups it makes (audit R-082).
    static func verifyBakeMetadata(resources: LetterResourceProviding) {
        for weight in [FontWeight.regular, .light] {
            verifyWeight(weight, resources: resources)
        }
    }

    private static func verifyWeight(_ weight: FontWeight,
                                     resources: LetterResourceProviding) {
        guard let metaURL = resources.resourceURL(
                for: "Letters/\(weight.folder)/_meta.json"),
              let metaData = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(BakeMeta.self, from: metaData)
        else {
            repoLogger.debug("\(weight.rawValue, privacy: .public) bake metadata absent — skipping font-hash check.")
            return
        }
        let fontFile = (meta.fontPath as NSString).lastPathComponent
        guard let fontURL = resources.resourceURL(for: "Fonts/\(fontFile)"),
              let fontData = try? Data(contentsOf: fontURL)
        else {
            repoLogger.debug("Bundled font \(fontFile, privacy: .public) not found — skipping hash check for \(weight.rawValue, privacy: .public).")
            return
        }
        let digest = SHA256.hash(data: fontData)
            .map { String(format: "%02x", $0) }.joined()
        if digest != meta.fontSha256 {
            repoLogger.warning("Bundled font \(fontFile, privacy: .public) SHA-256 mismatch: bundle=\(digest, privacy: .public) meta=\(meta.fontSha256, privacy: .public). Re-run scripts/generate_strokes_auto.py --weight \(weight.rawValue, privacy: .public).")
        } else {
            repoLogger.debug("\(weight.rawValue, privacy: .public) bake font hash verified.")
        }
    }
}

// MARK: - Variant stroke loading

extension LetterRepository {
    /// Load alternate stroke data from
    /// `Letters/<Weight>/{letter}/strokes_{variantID}.json`. Probes the
    /// active weight first, then Regular as fallback. Probes both the
    /// suffixed (`_l`) and bare folder names for lowercase letters.
    func loadVariantStrokes(for letter: String, variantID: String) -> LetterStrokes? {
        let folderCandidates: [String]
        if letter == letter.uppercased() && letter != letter.lowercased() {
            folderCandidates = [letter]                    // uppercase
        } else if letter == letter.lowercased() && letter != letter.uppercased() {
            folderCandidates = ["\(letter)_l", letter]     // lowercase
        } else {
            folderCandidates = [letter]                    // ß / specials
        }
        let active = currentFontWeight()
        let weightCandidates: [FontWeight] = active == .regular
            ? [.regular] : [active, .regular]
        let paths = weightCandidates.flatMap { w in
            folderCandidates.flatMap { folder in
                [
                    "Letters/\(w.folder)/\(folder)/strokes_\(variantID).json",
                    "\(folder)/strokes_\(variantID).json"
                ]
            }
        }
        let decoder = JSONDecoder()
        for path in paths {
            guard let url = resources.resourceURL(for: path),
                  let data = try? Data(contentsOf: url),
                  let strokes = try? decoder.decode(LetterStrokes.self, from: data)
            else { continue }
            return strokes
        }
        return nil
    }
}
