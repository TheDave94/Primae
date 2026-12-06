// RecognizerIdentityStampTests.swift
// Audit R-041 (lane MLCU, 2026-11-29): a row's recognition columns name the
// model that produced them (a digest of the compiled .mlmodelc) and the
// compute units it ran on (`CoreMLLetterRecognizer.computeUnits`), so a
// recognition reading is attributable to one model and one execution path.
// The device measurement behind the pinned units is
// `RecognizerComputeUnitsDeviceTests` (Primae-DeviceTests scheme).

import Testing
import Foundation
import CoreML
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct RecognizerIdentityStampTests {

    private static let identity = RecognizerIdentity(model: "sha256:0123456789abcdef", computeUnits: "cpuOnly")
    private static let reading = RecognitionResult(predictedLetter: "A", confidence: 0.9,
                                                   topThree: [.init(letter: "A", confidence: 0.9)], isCorrect: true)

    private func vm(_ recognizer: LetterRecognizerProtocol) -> TracingViewModel {
        var deps = TracingDependencies.stub
        deps.letterRecognizer = recognizer
        return TracingViewModel(deps)
    }

    @Test("a row written after the warm-up carries the recognizer's model and compute units")
    func rowsCarryTheIdentity() async {
        let v = vm(StubLetterRecognizer(result: Self.reading, identity: Self.identity))
        await v.warmUpRecognizer()
        v.loadLetter(name: "A")
        for phase in [LearningPhase.observe, .guided, .freeWrite] {
            let d = v.phaseRowContext(for: phase, finalizedBy: .child).delivery
            #expect(d?.recognizerModel == "sha256:0123456789abcdef", "\(phase)")
            #expect(d?.recognizerComputeUnits == "cpuOnly", "\(phase)")
        }
    }

    @Test("an unavailable recognizer stamps no model, even if it names one")
    func unavailableStampsNothing() async {
        // result nil: `isModelAvailable` is false, so the identity must not be recorded.
        let v = vm(StubLetterRecognizer(result: nil, identity: Self.identity))
        await v.warmUpRecognizer()
        v.loadLetter(name: "A")
        let d = v.phaseRowContext(for: .freeWrite, finalizedBy: .child).delivery
        #expect(v.recognizerAvailable == false)
        #expect(d?.recognizerModel == nil)
        #expect(d?.recognizerComputeUnits == nil)
    }

    @Test("the two R-041 columns are the newest, last, and carry the stamp")
    func exportColumns() {
        #expect(Array(ParentDashboardExporter.phaseRowAppendedColumns.suffix(2)) == ["recognizerModel", "recognizerComputeUnits"])
        let rec = PhaseSessionRecord(letter: "A", phase: "freeWrite", completed: true, score: 1, schedulerPriority: 0,
                                     context: PhaseRowContext(delivery: PhaseDelivery(
                                        recognizerModel: "sha256:0123456789abcdef", recognizerComputeUnits: "cpuOnly")))
        let f = ParentDashboardExporter.phaseRowAppendedFields(rec, participantId: UUID())
        #expect(f.count == ParentDashboardExporter.phaseRowAppendedColumns.count)
        #expect(Array(f.suffix(2)) == ["sha256:0123456789abcdef", "cpuOnly"])
        let empty = ParentDashboardExporter.phaseRowAppendedFields(
            PhaseSessionRecord(letter: "A", phase: "guided", completed: true, score: 1, schedulerPriority: 0),
            participantId: UUID())
        #expect(Array(empty.suffix(2)) == ["", ""])
    }

    @Test("the stamp survives the store's JSON round trip, and an old row decodes without it")
    func codable() throws {
        let d = PhaseDelivery(recognizerModel: "sha256:0123456789abcdef", recognizerComputeUnits: "cpuOnly")
        let back = try JSONDecoder().decode(PhaseDelivery.self, from: JSONEncoder().encode(d))
        #expect(back == d)
        let old = try JSONDecoder().decode(PhaseDelivery.self, from: Data(#"{"voiceId":"x"}"#.utf8))
        #expect(old.recognizerModel == nil && old.recognizerComputeUnits == nil)
    }

    @Test("the shipped recognizer names the bundled compiled model and the pinned compute units")
    func bundledIdentity() async throws {
        let id = try #require(await CoreMLLetterRecognizer().modelIdentity(), "no compiled model in the bundle")
        #expect(id.model.hasPrefix("sha256:") && id.model.count == 7 + 16, "\(id.model)")
        #expect(id.model.dropFirst(7).allSatisfy { $0.isHexDigit && !$0.isUppercase })
        #expect(id.computeUnits == CoreMLLetterRecognizer.name(of: CoreMLLetterRecognizer.computeUnits))
        #expect(id.computeUnits == "cpuOnly", "R-041 pins the CPU (device measurement, DECISIONS.md)")
        let url = try #require(CoreMLLetterRecognizer.compiledModelURL())
        #expect(CoreMLLetterRecognizer.modelDigest(at: url) == id.model, "the digest is deterministic")
        // A recognizer with an injected classifier has no bundled model behind it.
        #expect(await CoreMLLetterRecognizer(classifier: { _ in [] }).modelIdentity() == nil)
    }

    @Test("the digest covers the program, the weights and the label order, and not coremldata.bin")
    func digestIsContentSensitive() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mlcu-\(UUID().uuidString).mlmodelc")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("weights"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("weights/weight.bin"))
        try Data("mil".utf8).write(to: dir.appendingPathComponent("model.mil"))
        try Data([9]).write(to: dir.appendingPathComponent("coremldata.bin"))
        let labels = ["A", "B", "C"]
        let a = try #require(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels))
        #expect(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels) == a)
        // coremldata.bin serialises its metadata map in no fixed order: it must not move the digest.
        try Data([8, 7]).write(to: dir.appendingPathComponent("coremldata.bin"))
        #expect(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels) == a)
        #expect(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: ["B", "A", "C"]) != a,
                "a permuted label order must change the digest")
        try Data("mil2".utf8).write(to: dir.appendingPathComponent("model.mil"))
        let b = try #require(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels))
        #expect(b != a, "a changed program must change the digest")
        try Data([1, 2, 4]).write(to: dir.appendingPathComponent("weights/weight.bin"))
        let c = try #require(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels))
        #expect(c != b, "a changed weight byte must change the digest")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("model.mil"))
        #expect(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels) == nil, "no program, no digest")
    }

    @Test("the digest names the model, not the compiler: model.mil's buildInfo line is left out, nothing else")
    func digestIgnoresCompilerBuildInfo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mldigest-\(UUID().uuidString).mlmodelc")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("weights"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("weights/weight.bin"))
        let labels = ["A", "B"]
        func digest(_ mil: String) throws -> String {
            try Data(mil.utf8).write(to: dir.appendingPathComponent("model.mil"))
            return try #require(CoreMLLetterRecognizer.modelDigest(directory: dir, classLabels: labels))
        }
        let body = "{\n    func main<ios15>(tensor<fp32, [1]> x) {\n    } -> (x);\n}\n"
        let vShipped = #"[buildInfo = dict<tensor<string, []>, tensor<string, []>>({{"coremlc-component-MIL", "3605.1.1"}, {"coremlc-version", "3600.25.1"}})]"#
        let vOther = #"[buildInfo = dict<tensor<string, []>, tensor<string, []>>({{"coremlc-component-MIL", "3604.0.1"}, {"coremlc-version", "3600.20.0"}})]"#
        let a = try digest("program(1.0)\n" + vShipped + "\n" + body)
        #expect(try digest("program(1.0)\n" + vOther + "\n" + body) == a, "a different compiler must not move the digest")
        #expect(try digest("program(1.0)\n" + body) == a, "the digest is the program without its buildInfo line")
        #expect(try digest("program(1.1)\n" + vShipped + "\n" + body) != a, "a changed program header must change it")
        #expect(try digest("program(1.0)\n" + vShipped + "\n" + body.replacingOccurrences(of: "fp32", with: "fp16")) != a,
                "a changed program line must change it")
        // Only a column-0 buildInfo line is left out: an indented one is program text.
        #expect(try digest("program(1.0)\n" + vShipped + "\n" + "  " + vShipped + "\n" + body) != a)
    }

    @Test("the bundled model has 53 classes, A–Z, a–z and ß, no umlaut class, and its description says so")
    func bundledClassLabels() throws {
        // LetterMatch folds Ä/Ö/Ü onto their base letters BECAUSE the model has no umlaut class. Until
        // 2026-11-29 the model's own metadata claimed "53 classes incl. Ä/Ö/Ü/ß"; its labels never did.
        let url = try #require(CoreMLLetterRecognizer.compiledModelURL())
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: url, configuration: config)
        let labels = try #require(model.modelDescription.classLabels as? [String])
        let expected = (65...90).map { String(UnicodeScalar($0)!) } + (97...122).map { String(UnicodeScalar($0)!) } + ["ß"]
        #expect(labels == expected)
        let text = model.modelDescription.metadata[.description] as? String ?? ""
        #expect(text.contains("53 classes: A–Z, a–z, ß; no umlaut class"), "\(text)")
        #expect(!text.contains("Ä") && !text.contains("Ö") && !text.contains("Ü"), "\(text)")
        // The digest excludes the metadata, so correcting the description did not move it (measured on the iPad).
        // 2026-11-30: it also excludes model.mil's compiler buildInfo line; with that line it read
        // sha256:2e745cb70b8752f7 under Xcode 27.2 and sha256:5ac53d049c2fae37 under CI's 27.1.
        #expect(CoreMLLetterRecognizer.modelDigest(at: url) == "sha256:7426727563d4448e")
    }

    @Test("every compute-units choice has its export name")
    func unitNames() {
        #expect(CoreMLLetterRecognizer.name(of: .cpuOnly) == "cpuOnly")
        #expect(CoreMLLetterRecognizer.name(of: .cpuAndGPU) == "cpuAndGPU")
        #expect(CoreMLLetterRecognizer.name(of: .cpuAndNeuralEngine) == "cpuAndNeuralEngine")
        #expect(CoreMLLetterRecognizer.name(of: .all) == "all")
    }
}
