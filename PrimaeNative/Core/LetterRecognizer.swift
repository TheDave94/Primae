// LetterRecognizer.swift
// PrimaeNative
//
// CoreML-backed letter recognition service. Takes a freehand path of
// CGPoints and asks `GermanLetterRecognizer.mlpackage` to classify the
// result as one of 53 classes (A–Z, a–z, ß). Used by the freeWrite phase
// feedback and the freeform writing mode.

import CoreGraphics
import CoreML
import CryptoKit
import Foundation
import OSLog
import Synchronization
import Vision

/// Case- and diacritic-insensitive match between a model label and the
/// letter the child was asked to write. The model has 53 classes (A–Z,
/// a–z, ß) and NO umlaut class, so a well-written Ä/Ö/Ü/ä/ö/ü is
/// predicted as its base letter; compared case-only, every umlaut
/// production read as wrong and, outside study mode, triggered the retry
/// cue whenever the model was confident (class two, 2026-09-05). ß is its
/// own class and folds to itself.
enum LetterMatch {
    nonisolated static func matches(predicted: String, expected: String) -> Bool {
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return predicted.compare(expected, options: opts) == .orderedSame
    }
}

// MARK: - Classifier intermediate type

/// Framework-agnostic projection of a Vision
/// `VNClassificationObservation`. Keeps the recognizer pipeline free
/// of Vision deps and lets tests inject a deterministic classifier.
struct LetterClassification: Equatable, Sendable {
    let identifier: String
    let confidence: Float
}

// MARK: - Result type

/// Outcome of a single recognition call.
struct RecognitionResult: Equatable, Sendable {
    /// Top-1 label returned by the model (RAW rank: after calibration
    /// `topThree` is re-sorted by calibrated confidence, so `topThree[0]`
    /// can differ from this label).
    let predictedLetter: String
    /// Calibrated confidence (0–1) for the top label: from r16 the
    /// calibrator is applied to the softmax PROBABILITY of the model's
    /// class scores (`CoreMLLetterRecognizer.softmax`).
    let confidence: CGFloat
    /// The RAW model score of the top label, before softmax and
    /// calibration: an unbounded class score (2-18 on clean letters,
    /// negative possible on scribbles), NOT a probability. Kept raw so
    /// the model's own output stays analysable. Optional so stubbed
    /// results stay unaffected.
    let rawConfidence: CGFloat?
    /// Top-3 labels with calibrated confidences, descending.
    let topThree: [TopCandidate]
    /// True when `predictedLetter` matches `expectedLetter`
    /// case-insensitively. Always `false` in freeform mode.
    let isCorrect: Bool

    /// Nonisolated so the `Task.detached` recognizer path can build
    /// results without bouncing through MainActor.
    nonisolated init(predictedLetter: String, confidence: CGFloat,
                     rawConfidence: CGFloat? = nil,
                     topThree: [TopCandidate], isCorrect: Bool) {
        self.predictedLetter = predictedLetter
        self.confidence = confidence
        self.rawConfidence = rawConfidence
        self.topThree = topThree
        self.isCorrect = isCorrect
    }

    struct TopCandidate: Equatable, Sendable {
        let letter: String
        let confidence: CGFloat
    }
}

// MARK: - Model identity

/// Which model and which compute units produced a row's recognition
/// columns (audit R-041). The model is named by a digest of the compiled
/// `.mlmodelc` the loader loads (`CoreMLLetterRecognizer.modelDigest`),
/// because the binary's Mach-O UUID (`BuildStamp.buildUUID`) does not cover
/// a bundle resource; the units by `CoreMLLetterRecognizer.computeUnits`.
/// The digest names the MODEL, not the Core ML compiler that compiled it:
/// `model.mil`'s `[buildInfo = …]` line, which names the compiler version,
/// is left out (the build stamp's `DTXcodeBuild` records the compiler).
struct RecognizerIdentity: Equatable, Sendable {
    /// "sha256:" + the first 16 hex digits of the compiled model's digest.
    let model: String
    /// `MLComputeUnits` the model was loaded with ("cpuOnly", …).
    let computeUnits: String
}

// MARK: - Protocol

/// Async recognition seam. Swap `StubLetterRecognizer` in tests.
protocol LetterRecognizerProtocol: Sendable {
    /// Recognise the rasterised stroke. `strokeStartIndices` marks
    /// fresh-stroke indices into `points`; the rasterizer breaks the
    /// polyline there so multi-stroke letters aren't drawn with
    /// phantom diagonals between lifts (F → P misclassification).
    /// `historicalFormScores` feeds the calibrator's confidence boost
    /// for letters the child has practised reliably.
    func recognize(points: [CGPoint],
                   strokeStartIndices: [Int],
                   canvasSize: CGSize,
                   expectedLetter: String?,
                   historicalFormScores: [CGFloat]) async -> RecognitionResult?
    /// Whether the backing model is loaded and ready. `false` means
    /// every `recognize` call returns `nil`; the UI uses this to
    /// distinguish "model missing" from "model said no".
    func isModelAvailable() async -> Bool
    /// The model and compute units behind `recognize` (R-041); nil when no
    /// bundled model backs it (a stub, an injected classifier).
    func modelIdentity() async -> RecognizerIdentity?
}

extension LetterRecognizerProtocol {
    func modelIdentity() async -> RecognizerIdentity? { nil }

    /// Convenience overload omitting stroke breaks and
    /// `historicalFormScores` (single-stroke letters, freeform mode).
    func recognize(points: [CGPoint],
                   canvasSize: CGSize,
                   expectedLetter: String?,
                   historicalFormScores: [CGFloat] = []) async -> RecognitionResult? {
        await recognize(points: points,
                        strokeStartIndices: [],
                        canvasSize: canvasSize,
                        expectedLetter: expectedLetter,
                        historicalFormScores: historicalFormScores)
    }
}

// MARK: - CoreML-backed recognizer

private nonisolated let recognizerLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "PrimaeNative",
    category: "LetterRecognizer"
)

/// Production recognizer backed by `GermanLetterRecognizer.mlpackage`.
/// Model loads lazily on first `recognize(…)`; missing/load-failed
/// model logs a warning and subsequent calls return `nil` so the app
/// falls back to Fréchet-only scoring.
///
/// Declared `nonisolated` so the hot path can run inside a detached
/// Task on the cooperative pool, away from the package-level
/// `defaultIsolation(MainActor.self)`.
///
/// Plain `Sendable`, not `@unchecked`: both stored properties are `let`
/// and Sendable (a Sendable struct and a `@Sendable` closure), and the
/// shared cache is a `Mutex` whose protection the type system knows
/// about. The `@unchecked` this carried was load-bearing only for the
/// two `nonisolated(unsafe)` statics it used to have.
nonisolated final class CoreMLLetterRecognizer: LetterRecognizerProtocol, Sendable {

    // MARK: Static model cache

    /// The two pieces of cache state travel together — a handle and
    /// whether loading was attempted — so they live in one value behind
    /// one `Mutex` rather than as two `nonisolated(unsafe)` statics that
    /// a reader has to notice are covered by a third static's lock.
    ///
    /// `Mutex` over `NSLock` for the reason `AudioEngine` already uses it
    /// (AudioEngine.swift:13): the protection is expressed in the type,
    /// so the invariant is checked rather than commented. Vision model
    /// handles are expensive (~50 ms) and safe to share once built; the
    /// mutex covers construction, not use.
    private struct ModelCache {
        var model: VNCoreMLModel?
        /// Load attempts so far. A failed load used to latch for the life
        /// of the process (R-034); `RecognizerLoadPolicy` now allows one
        /// retry, then latches.
        var attempts = 0
    }
    private static let modelCache = Mutex<ModelCache>(ModelCache())

    private let calibrator: ConfidenceCalibrator
    /// False when a test injected the classifier: no bundled model backs
    /// this instance, so it names none (`modelIdentity`).
    private let usesBundledModel: Bool
    /// Classification is the only Vision-touching step — taking it as
    /// an injectable closure lets tests stub it without bundling a
    /// `.mlpackage`, so renderToImage + makeResult become testable.
    typealias Classifier = @Sendable (CGImage) -> [LetterClassification]
    private let classify: Classifier

    // MARK: Init

    init(calibrator: ConfidenceCalibrator = ConfidenceCalibrator(),
         classifier: Classifier? = nil) {
        self.calibrator = calibrator
        self.usesBundledModel = classifier == nil
        self.classify = classifier ?? Self.defaultClassifier
    }

    /// Production classifier: lazy-load the bundled `.mlpackage`,
    /// run a `VNCoreMLRequest`, project observations onto the
    /// framework-agnostic `LetterClassification`. Returns `[]` when
    /// the model can't be loaded.
    /// Spelled with the full closure type because Swift's stored-
    /// property-initializer rules flag a covariant-Self reference
    /// on the `Classifier` typealias here.
    private static let defaultClassifier: @Sendable (CGImage) -> [LetterClassification] = { image in
        guard let model = CoreMLLetterRecognizer.loadModelIfNeeded() else { return [] }
        return CoreMLLetterRecognizer.classify(image, with: model)
    }

    /// One Vision request against `model`, projected onto
    /// `LetterClassification`. `internal` so the compute-units device
    /// instrument (`RecognizerComputeUnitsDeviceTests`, R-041) runs the
    /// production request on models loaded with other units.
    static func classify(_ image: CGImage, with model: VNCoreMLModel) -> [LetterClassification] {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .centerCrop
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results as? [VNClassificationObservation] ?? []
            return observations.map {
                LetterClassification(identifier: $0.identifier, confidence: $0.confidence)
            }
        } catch {
            recognizerLogger.warning("Vision request failed: \(error.localizedDescription)")
            return []
        }
    }

    // MARK: LetterRecognizerProtocol

    /// First access compiles the `.mlpackage` and warms the
    /// VNCoreMLModel — disk + GPU blocking. Run on a detached Task
    /// so the probe never executes on MainActor.
    func isModelAvailable() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            Self.loadModelBlocking()
        }.value
    }

    /// The synchronous body of `isModelAvailable()`: take the cache lock,
    /// load on first use, report whether a model is held. It blocks the
    /// calling thread for the length of a first load (~0.3 s measured),
    /// so production calls it only through the detached Task above.
    ///
    /// `internal` so `RecognizerModelCacheTests` can drive the real lock
    /// from DEDICATED threads. Through the async entry every probe needs a
    /// cooperative-pool thread to start and another to resume, so a
    /// deadline on it measured how busy the pool was, not whether the
    /// lock returned (CI run 45232891651: the load took 0.30 s, the
    /// tests still overran 600 s). The lock and the cache stay private.
    nonisolated static func loadModelBlocking() -> Bool {
        loadModelIfNeeded() != nil
    }

    /// The bundled model's identity (R-041). The digest reads the ~4 MB
    /// compiled model once, so it runs on a detached Task, never on main.
    func modelIdentity() async -> RecognizerIdentity? {
        guard usesBundledModel else { return nil }
        return await Task.detached(priority: .utility) { Self.bundledIdentity }.value
    }

    /// Computed once per process, from the compiled model the loader loads.
    nonisolated static let bundledIdentity: RecognizerIdentity? = {
        guard let url = compiledModelURL(), let digest = modelDigest(at: url) else { return nil }
        return RecognizerIdentity(model: digest, computeUnits: name(of: computeUnits))
    }()

    func recognize(points: [CGPoint],
                   strokeStartIndices: [Int],
                   canvasSize: CGSize,
                   expectedLetter: String?,
                   historicalFormScores: [CGFloat]) async -> RecognitionResult? {
        guard points.count >= 2, canvasSize.width > 0, canvasSize.height > 0 else {
            return nil
        }
        let expected = expectedLetter
        let calibratorCopy = calibrator
        let history = historicalFormScores
        let classifier = classify
        let breaks = strokeStartIndices
        // Hot path (model load, 40×40 rasterization, Vision perform)
        // is CPU-heavy and must run off MainActor. A detached Task
        // doesn't inherit caller isolation, so every sync call inside
        // stays off-main.
        return await Task.detached(priority: .userInitiated) {
            guard let image = Self.renderToImage(points: points,
                                                  strokeStartIndices: breaks,
                                                  canvasSize: canvasSize) else {
                return nil
            }
            let classifications = classifier(image)
            guard !classifications.isEmpty else { return nil }
            return Self.makeResult(
                from: classifications,
                expectedLetter: expected,
                calibrator: calibratorCopy,
                historicalFormScores: history
            )
        }.value
    }

    // MARK: - Model loading

    /// `loadModel()` runs INSIDE the lock, exactly as it did under
    /// NSLock: the point is that the second caller waits for the first
    /// load rather than starting its own. It does not call back into
    /// this function, so holding the lock across it cannot re-enter.
    private static func loadModelIfNeeded() -> VNCoreMLModel? {
        modelCache.withLock { cache in
            guard RecognizerLoadPolicy.shouldAttemptLoad(attempts: cache.attempts,
                                                        modelLoaded: cache.model != nil) else {
                return cache.model
            }
            cache.attempts += 1
            let started = Date()
            cache.model = loadModel()
            // Measured on hosted CI simulators (job logs, 2026-09-04): the
            // first load took ~32 s on the iPad Pro (M5) leg and > 60 s on
            // iPad (A16), with every caller parked on this lock meanwhile.
            // Logged so a slow or failed first load is a console fact, not
            // an inference from a timed-out test.
            let elapsed = Date().timeIntervalSince(started)
            let resolved = resolveModelURL()?.url.lastPathComponent ?? "none"
            // Read the inout cache into locals BEFORE the log call: the
            // os_log interpolation is an escaping autoclosure and may not
            // capture `cache` (CI run 1634, 2026-09-04).
            let outcome = cache.model == nil ? "FAILED" : "ok"
            recognizerLogger.info(
                "GermanLetterRecognizer first load: \(outcome, privacy: .public) after \(elapsed, format: .fixed(precision: 2)) s (resolved: \(resolved, privacy: .public))")
            return cache.model
        }
    }

    /// Every location the model could ship at, in preference order,
    /// filtered to the ones that actually exist.
    ///
    /// Path probes, not `url(forResource:withExtension:)`. Both shipped
    /// forms are DIRECTORIES, and that API does not resolve
    /// directory-shaped resources reliably — which is why this reported
    /// "not found in any bundle" for every session on record while the
    /// letter loader, which enumerates the same bundle, worked.
    ///
    /// Layout order: `.process("MLResources")` places the processed
    /// resource at the bundle ROOT, `.copy("Resources")` preserves the
    /// tree, and an Xcode copy phase flattens toward the root. Compiled
    /// `.mlmodelc` is tried before raw `.mlpackage` at every location, so
    /// a compiled model always wins over one that would need compiling.
    ///
    /// `internal` rather than `private` on purpose: `BundleResolutionTests`
    /// asserts against THIS list. A test carrying its own hard-coded path
    /// is exactly the shape that let the loader fail while coverage stayed
    /// green.
    nonisolated static func modelCandidates() -> [(url: URL, isCompiled: Bool)] {
        let relativePaths = ["", "MLResources", "Resources/ML", "ML", "Resources"]
        var found: [(url: URL, isCompiled: Bool)] = []
        for ext in ["mlmodelc", "mlpackage"] {
            for dir in relativePaths {
                let leaf = dir.isEmpty
                    ? "GermanLetterRecognizer.\(ext)"
                    : "\(dir)/GermanLetterRecognizer.\(ext)"
                if let u = PrimaeBundle.resourceURL(leaf) {
                    found.append((u, ext == "mlmodelc"))
                }
            }
        }
        return found
    }

    /// The winning candidate, or `nil` when the model did not ship at all.
    nonisolated static func resolveModelURL() -> (url: URL, isCompiled: Bool)? {
        modelCandidates().first
    }

    /// The compute units the study's recognizer runs on (R-041). Pinned to the
    /// CPU by the device measurement (`RecognizerComputeUnitsDeviceTests`, iPad,
    /// 2026-11-29, 1662 inputs): `.cpuAndNeuralEngine` (what the app used
    /// until now) and `.all` run fp16 and changed the exported confidence /
    /// raw score on 1474 of 1662 inputs (max class-score difference 0.125, top
    /// label never); `.cpuAndGPU` was bit-identical to the CPU. The CPU is the
    /// reference, repeatable (0 of 1662 differ run to run) and as fast per
    /// request (median 0.939 ms vs 0.931–0.989 ms for the others). See
    /// DECISIONS.md, "R-041".
    static let computeUnits: MLComputeUnits = .cpuOnly

    private static func loadModel() -> VNCoreMLModel? {
        let candidates = modelCandidates()
        guard !candidates.isEmpty else {
            recognizerLogger.warning("GermanLetterRecognizer model not found in any bundle — letter recognition disabled")
            return nil
        }

        // The package ships a COMPILED `.mlmodelc` (`.process("MLResources")`
        // in `Package.swift`), so a raw `.mlpackage` is no longer a shipping
        // form and the former `MLModel.compileModel(at:)` fallback here was
        // unreachable (R-098).
        guard let url = compiledModelURL() else {
            recognizerLogger.warning("GermanLetterRecognizer found but unusable — letter recognition disabled")
            return nil
        }
        return makeVisionModel(at: url, computeUnits: computeUnits)
    }

    /// The compiled `.mlmodelc` the loader loads: the first compiled
    /// candidate, or nil when none shipped.
    nonisolated static func compiledModelURL() -> URL? {
        modelCandidates().first(where: { $0.isCompiled })?.url
    }

    /// "sha256:" + 16 hex digits naming the compiled model at `url`: its
    /// program, its weights and its ordered class labels (`modelDigest(
    /// directory:classLabels:)`). Nil when the model cannot be read.
    nonisolated static func modelDigest(at url: URL) -> String? {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        guard let model = try? MLModel(contentsOf: url, configuration: config),
              let labels = model.modelDescription.classLabels as? [String] else { return nil }
        return modelDigest(directory: url, classLabels: labels)
    }

    /// The digest over `model.mil` (without its `[buildInfo = …]` line,
    /// `milWithoutBuildInfo`), every file under `weights/` (sorted by
    /// relative path, each as path, NUL, bytes, NUL) and the class labels in
    /// model order (newline-joined, after "classLabels" and a NUL). NOT the
    /// whole directory: `coremldata.bin` serialises the model's metadata
    /// map in no fixed order, so two compilations of the same .mlpackage in
    /// one build differed there by 187 bytes (measured 2026-11-29, lane
    /// MLCU) while `model.mil` and the weights were byte-identical; the
    /// labels, which only that file carries, are read through
    /// `MLModelDescription` instead. Nil without `model.mil`.
    nonisolated static func modelDigest(directory url: URL, classLabels: [String]) -> String? {
        let root = url.resolvingSymlinksInPath()
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        var files: [(rel: String, url: URL)] = []
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for case let file as URL in walker {
            let f = file.resolvingSymlinksInPath()
            guard (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  f.path.hasPrefix(prefix) else { continue }
            let rel = String(f.path.dropFirst(prefix.count))
            if rel == "model.mil" || rel.hasPrefix("weights/") { files.append((rel, f)) }
        }
        guard files.contains(where: { $0.rel == "model.mil" }) else { return nil }
        var hasher = SHA256()
        for file in files.sorted(by: { $0.rel < $1.rel }) {
            guard let raw = try? Data(contentsOf: file.url) else { return nil }
            let data = file.rel == "model.mil" ? milWithoutBuildInfo(raw) : raw
            hasher.update(data: Data(file.rel.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: data)
            hasher.update(data: Data([0]))
        }
        hasher.update(data: Data("classLabels".utf8))
        hasher.update(data: Data([0]))
        hasher.update(data: Data(classLabels.joined(separator: "\n").utf8))
        hasher.update(data: Data([0]))
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return "sha256:" + hex.prefix(16)
    }

    /// `model.mil` without its top-level `[buildInfo = …]` line. That line
    /// names the Core ML compiler (`coremlc-version`,
    /// `coremlc-component-MIL`), so the same .mlpackage compiled by Xcode
    /// 27.1 (CI) and 27.2 (the study build) digested differently while the
    /// weights were byte-identical (measured 2026-11-30, lane MLDIGEST).
    /// Only the first line that starts at column 0 with `[buildInfo = ` is
    /// removed, with its newline; every other byte is kept. A program
    /// without such a line comes back unchanged.
    nonisolated static func milWithoutBuildInfo(_ mil: Data) -> Data {
        let bytes = [UInt8](mil)
        let marker = Array("[buildInfo = ".utf8)
        var lineStart = 0
        while lineStart < bytes.count {
            let lineEnd = bytes[lineStart...].firstIndex(of: 0x0A) ?? bytes.count
            if bytes[lineStart..<lineEnd].starts(with: marker) {
                let cut = min(lineEnd + 1, bytes.count)
                return Data(bytes[..<lineStart] + bytes[cut...])
            }
            lineStart = lineEnd + 1
        }
        return mil
    }

    /// The export's name for a compute-units choice.
    nonisolated static func name(of units: MLComputeUnits) -> String {
        switch units {
        case .cpuOnly: return "cpuOnly"
        case .cpuAndGPU: return "cpuAndGPU"
        case .cpuAndNeuralEngine: return "cpuAndNeuralEngine"
        case .all: return "all"
        @unknown default: return "unknown(\(units.rawValue))"
        }
    }

    /// The compiled model at `url`, loaded with `computeUnits`, uncached.
    /// `internal` for the compute-units device instrument (R-041).
    static func makeVisionModel(at url: URL, computeUnits: MLComputeUnits) -> VNCoreMLModel? {
        do {
            let config = MLModelConfiguration()
            config.computeUnits = computeUnits
            let core = try MLModel(contentsOf: url, configuration: config)
            return try VNCoreMLModel(for: core)
        } catch {
            recognizerLogger.warning("Could not initialize VNCoreMLModel: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Result post-processing

    static func makeResult(
        from classifications: [LetterClassification],
        expectedLetter: String?,
        calibrator: ConfidenceCalibrator,
        historicalFormScores: [CGFloat]
    ) -> RecognitionResult? {
        guard let top = classifications.first else { return nil }
        let rawTopLetter = top.identifier
        // The history is the EXPECTED letter's form-accuracy history
        // (`ConfidenceCalibrator.historyBoost`: "a strong history of
        // writing the expected letter"). Passing it for every candidate
        // inflated a WRONG prediction's confidence by the same 10 %
        // (audit 2026-09-06); only the candidate that matches the
        // expected letter has a history to be boosted by.
        func history(for candidate: String) -> [CGFloat] {
            guard let expected = expectedLetter,
                  LetterMatch.matches(predicted: candidate, expected: expected) else { return [] }
            return historicalFormScores
        }
        // The shipped model emits unbounded class SCORES (2-18 on ideal
        // traces, negative on scribbles; round-2 DEV-2), not probabilities,
        // and the calibrator's [0,1] clamp turned every one above 1 into
        // 1.0. A softmax over all the classes the model returned turns them
        // into probabilities first (r16), so the calibrated confidence is a
        // probability. `rawConfidence` stays the RAW model score.
        let probabilities = softmax(classifications)
        let calibratedTopConfidence = calibrator.calibrate(
            rawConfidence: probabilities[0],
            predictedLetter: rawTopLetter,
            historicalFormScores: history(for: rawTopLetter)
        )
        // Descending by CALIBRATED confidence (A17): the calibrator's
        // confusable penalty / history boost can reorder a close pair, and
        // the field is documented as descending. Ties keep model order.
        // `predictedLetter` stays the RAW top-1.
        var ranked: [(index: Int, candidate: RecognitionResult.TopCandidate)] = []
        for (index, obs) in classifications.prefix(3).enumerated() {
            let conf = calibrator.calibrate(
                rawConfidence: probabilities[index],
                predictedLetter: obs.identifier,
                historicalFormScores: history(for: obs.identifier)
            )
            ranked.append((index, RecognitionResult.TopCandidate(letter: obs.identifier, confidence: conf)))
        }
        ranked.sort { (a: (index: Int, candidate: RecognitionResult.TopCandidate),
                       b: (index: Int, candidate: RecognitionResult.TopCandidate)) -> Bool in
            if a.candidate.confidence != b.candidate.confidence {
                return a.candidate.confidence > b.candidate.confidence
            }
            return a.index < b.index
        }
        let topThree: [RecognitionResult.TopCandidate] = ranked.map { $0.candidate }

        let isCorrect: Bool
        if let expected = expectedLetter {
            isCorrect = LetterMatch.matches(predicted: rawTopLetter, expected: expected)
        } else {
            isCorrect = false
        }

        return RecognitionResult(
            predictedLetter: rawTopLetter,
            confidence: calibratedTopConfidence,
            rawConfidence: CGFloat(top.confidence),
            topThree: topThree,
            isCorrect: isCorrect
        )
    }

    /// Softmax over every class score, in the classifications' order
    /// (r16, DEV-2). Max-subtracted so a score of 18 cannot overflow; a
    /// non-finite score counts as impossible (probability 0). If no score
    /// is finite the result is uniform.
    nonisolated static func softmax(_ classifications: [LetterClassification]) -> [CGFloat] {
        let scores = classifications.map { Double($0.confidence) }
        let finite = scores.filter(\.isFinite)
        guard let maxScore = finite.max() else {
            return Array(repeating: 1 / CGFloat(max(scores.count, 1)), count: scores.count)
        }
        let exps = scores.map { $0.isFinite ? exp($0 - maxScore) : 0 }
        let sum = exps.reduce(0, +)
        return exps.map { CGFloat($0 / sum) }
    }

    // MARK: - Image rendering

    /// Rasterize the child's stroke into a 40×40 grayscale CGImage
    /// matching the training distribution (black bg, white strokes,
    /// centred with small padding, line width 2.5).
    static func renderToImage(points: [CGPoint],
                               strokeStartIndices: [Int] = [],
                               canvasSize: CGSize) -> CGImage? {
        guard points.count >= 2 else { return nil }
        let targetSize = CGSize(width: 40, height: 40)

        let minX = points.map(\.x).min() ?? 0
        let maxX = points.map(\.x).max() ?? 0
        let minY = points.map(\.y).min() ?? 0
        let maxY = points.map(\.y).max() ?? 0
        let boxW = max(maxX - minX, 1)
        let boxH = max(maxY - minY, 1)

        // 10% padding on each side → scale to fit 80% of 40×40 = 32 px
        let padding: CGFloat = 4
        let drawSize = targetSize.width - 2 * padding
        let scale = min(drawSize / boxW, drawSize / boxH)
        let offsetX = (targetSize.width  - boxW * scale) / 2
        let offsetY = (targetSize.height - boxH * scale) / 2

        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil,
            width: Int(targetSize.width),
            height: Int(targetSize.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        // Black background (0 in grayscale).
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: targetSize))

        // Flip Y so top-left-origin points draw upright into the
        // bottom-left-origin CGContext; otherwise the letter renders
        // upside down and the model sees mirror glyphs.
        context.translateBy(x: 0, y: targetSize.height)
        context.scaleBy(x: 1, y: -1)

        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(2.5)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Break the polyline at every stroke-start index so multi-
        // stroke letters render as N disjoint polylines, not one
        // zig-zag with phantom diagonals across the lifts.
        let breaks = ([0] + strokeStartIndices.filter { $0 > 0 && $0 < points.count })
            .sorted()
        let path = CGMutablePath()
        for (b, breakIdx) in breaks.enumerated() {
            let endIdx = (b + 1 < breaks.count) ? breaks[b + 1] : points.count
            guard breakIdx < endIdx else { continue }
            let first = points[breakIdx]
            path.move(to: CGPoint(
                x: offsetX + (first.x - minX) * scale,
                y: offsetY + (first.y - minY) * scale
            ))
            for i in (breakIdx + 1)..<endIdx {
                let p = points[i]
                path.addLine(to: CGPoint(
                    x: offsetX + (p.x - minX) * scale,
                    y: offsetY + (p.y - minY) * scale
                ))
            }
        }
        context.addPath(path)
        context.strokePath()

        return context.makeImage()
    }
}

// MARK: - Test stub

/// In-memory recognizer for tests and previews. Returns its
/// pre-configured result regardless of input, or `nil` to simulate
/// a missing model.
struct StubLetterRecognizer: LetterRecognizerProtocol {
    let result: RecognitionResult?
    /// What `modelIdentity()` reports (R-041); nil by default.
    let identity: RecognizerIdentity?

    init(result: RecognitionResult? = nil, identity: RecognizerIdentity? = nil) {
        self.result = result
        self.identity = identity
    }

    /// Convenience: build a recognizer that always reports the given
    /// letter as correct with the given confidence.
    static func alwaysReturn(
        predicted: String,
        confidence: CGFloat,
        isCorrect: Bool = true
    ) -> StubLetterRecognizer {
        StubLetterRecognizer(result: RecognitionResult(
            predictedLetter: predicted,
            confidence: confidence,
            topThree: [.init(letter: predicted, confidence: confidence)],
            isCorrect: isCorrect
        ))
    }

    func recognize(points: [CGPoint],
                   strokeStartIndices: [Int],
                   canvasSize: CGSize,
                   expectedLetter: String?,
                   historicalFormScores: [CGFloat]) async -> RecognitionResult? {
        // Inputs ignored — the stub returns its pre-configured result.
        _ = historicalFormScores
        _ = strokeStartIndices
        // Truthfulness check (DEBUG only): trapping on an inconsistent
        // stub setup keeps tests honest. Stripped from production so
        // the stub stays zero-cost. `precondition`, not `assert`: the
        // package compiles at -O in Debug-Study (INTEG-R33), where
        // `assert` compiles out; inside `#if DEBUG` it never reaches a
        // Release-Study binary.
        #if DEBUG
        if let result, let expected = expectedLetter {
            let actuallyCorrect =
                LetterMatch.matches(predicted: result.predictedLetter, expected: expected)
            precondition(
                result.isCorrect == actuallyCorrect,
                "StubLetterRecognizer: result.isCorrect (\(result.isCorrect)) " +
                "contradicts predicted='\(result.predictedLetter)' vs " +
                "expected='\(expected)'. Either fix the stub setup or use " +
                "alwaysReturn(predicted:confidence:isCorrect:) honestly."
            )
        }
        #endif
        return result
    }

    func isModelAvailable() async -> Bool { result != nil }
    func modelIdentity() async -> RecognizerIdentity? { identity }
}
