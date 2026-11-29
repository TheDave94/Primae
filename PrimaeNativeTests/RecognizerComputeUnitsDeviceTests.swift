// RecognizerComputeUnitsDeviceTests.swift
// PrimaeNativeTests: lane MLCU (audit R-041, 2026-11-29)
//
// A DEVICE instrument: it runs the shipped GermanLetterRecognizer through the production Vision request
// (`CoreMLLetterRecognizer.classify`) with every `MLComputeUnits` choice and prints, per unit, whether the
// recognizer's outputs (top label, every class score, the calibrated confidence the export writes) differ from
// the CPU's, whether a unit repeats its own output run to run, and the latency. The Neural Engine exists only on
// the iPad, so a simulator run FAILS (`r20RequireDevice`) instead of passing on a machine without one. It runs in
// the `Primae-DeviceTests` scheme; the `Primae` scheme lists it in its SkippedTests.
//
// Inputs: every bundled Regular letter, mapped onto the study iPad's 1270 x 874 pt free-writing canvas as the
// app maps it (`computeNormalizedGlyphRect` + `StrokeTracker.cellDefinition`), in seven forms (the reference,
// two sideways wobbles, a shear, a narrow scale, two seeded point jitters), plus seeded scribbles.

import XCTest
import CoreGraphics
import CoreML
import Vision
@testable import PrimaeNative

final class RecognizerComputeUnitsDeviceTests: XCTestCase {

    private typealias Drawing = [[CGPoint]]
    private static let canvas = CGSize(width: 1270, height: 874)

    private struct Input { let label: String; let expected: String?; let image: CGImage }

    private static let units: [(name: String, units: MLComputeUnits)] = [
        ("cpuOnly", .cpuOnly), ("cpuAndGPU", .cpuAndGPU),
        ("cpuAndNeuralEngine", .cpuAndNeuralEngine), ("all", .all),
    ]

    // MARK: inputs

    private static func densify(_ s: [CGPoint], step: CGFloat = 4) -> [CGPoint] {
        guard let first = s.first else { return [] }
        var out = [first]
        for i in s.indices.dropFirst() {
            let a = s[i - 1], b = s[i]
            let n = max(1, Int(hypot(b.x - a.x, b.y - a.y) / step))
            for j in 1...n {
                let t = CGFloat(j) / CGFloat(n)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    private static func bounds(_ d: Drawing) -> CGRect {
        let p = d.flatMap { $0 }
        let xs = p.map(\.x), ys = p.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    private static func wobble(_ d: Drawing, amplitude: CGFloat, cycles: CGFloat = 2.5) -> Drawing {
        let h = bounds(d).height
        return d.map { s in
            s.indices.map { i in
                let a = s[max(i - 3, 0)], b = s[min(i + 3, s.count - 1)]
                let dx = b.x - a.x, dy = b.y - a.y, n = max(hypot(dx, dy), 1e-9)
                let off = amplitude * h * sin(cycles * 2 * .pi * CGFloat(i) / CGFloat(max(s.count - 1, 1)))
                return CGPoint(x: s[i].x - dy / n * off, y: s[i].y + dx / n * off)
            }
        }
    }

    /// SplitMix64, so every run draws the same jitter and scribbles.
    private struct Seeded {
        var state: UInt64
        mutating func next() -> CGFloat {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return CGFloat(Double(z >> 11) / Double(1 << 53))
        }
    }

    private static func jitter(_ d: Drawing, sigma: CGFloat, seed: UInt64) -> Drawing {
        var r = Seeded(state: seed)
        let h = bounds(d).height
        return d.map { s in s.map { CGPoint(x: $0.x + (r.next() - 0.5) * 2 * sigma * h,
                                            y: $0.y + (r.next() - 0.5) * 2 * sigma * h) } }
    }

    private static func scribble(seed: UInt64) -> Drawing {
        var r = Seeded(state: seed)
        let box = CGRect(x: 450, y: 200, width: 370, height: 470)
        return [(0..<300).map { _ in CGPoint(x: box.minX + r.next() * box.width, y: box.minY + r.next() * box.height) }]
    }

    private static func image(_ d: Drawing) -> CGImage? {
        var points: [CGPoint] = []
        var starts: [Int] = []
        for s in d where !s.isEmpty { starts.append(points.count); points += s }
        return CoreMLLetterRecognizer.renderToImage(points: points, strokeStartIndices: starts, canvasSize: canvas)
    }

    private static func makeInputs() -> [Input] {
        let letters = LetterRepository(resources: BundleLetterResourceProvider(), cache: NullLetterCache(),
                                       weight: .regular).loadLetters()
        var out: [Input] = []
        for asset in letters.sorted(by: { $0.name < $1.name }) {
            guard let rect = PrimaeLetterRenderer.computeNormalizedGlyphRect(for: asset.name, canvasSize: canvas)
            else { continue }
            let cell = StrokeTracker.cellDefinition(from: asset.strokes, glyphRect: rect)
            let ref: Drawing = cell.strokes.map {
                densify($0.checkpoints.map { CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height) })
            }
            guard !ref.flatMap({ $0 }).isEmpty else { continue }
            let c = CGPoint(x: bounds(ref).midX, y: bounds(ref).midY)
            let forms: [(String, Drawing)] = [
                ("ref", ref),
                ("wob3", wobble(ref, amplitude: 0.03)),
                ("wob8", wobble(ref, amplitude: 0.08)),
                ("shear", ref.map { $0.map { CGPoint(x: $0.x + 0.2 * ($0.y - c.y), y: $0.y) } }),
                ("narrow", ref.map { $0.map { CGPoint(x: c.x + 0.7 * ($0.x - c.x), y: $0.y) } }),
                ("jit2", jitter(ref, sigma: 0.02, seed: 11)),
                ("jit5", jitter(ref, sigma: 0.05, seed: 23)),
            ]
            for (form, d) in forms {
                if let img = image(d) { out.append(Input(label: "\(asset.name)/\(form)", expected: asset.name, image: img)) }
            }
        }
        for seed in UInt64(1)...10 {
            if let img = image(scribble(seed: seed)) { out.append(Input(label: "scribble\(seed)", expected: nil, image: img)) }
        }
        return out
    }

    // MARK: the instrument

    /// The export's recognition columns for one classification (`ParentDashboardExporter`, phase rows):
    /// predicted letter, calibrated confidence (fmt4), raw top score (fmt4), correct.
    private static func exportFields(_ c: [LetterClassification], expected: String?) -> String {
        guard let r = CoreMLLetterRecognizer.makeResult(from: c, expectedLetter: expected,
                                                        calibrator: ConfidenceCalibrator(),
                                                        historicalFormScores: []) else { return "nil" }
        return [r.predictedLetter, ParentDashboardExporter.fmt4(Double(r.confidence)),
                r.rawConfidence.map { ParentDashboardExporter.fmt4(Double($0)) } ?? "",
                String(r.isCorrect)].joined(separator: ",")
    }

    private static func scores(_ c: [LetterClassification]) -> [String: Float] {
        Dictionary(c.map { ($0.identifier, $0.confidence) }, uniquingKeysWith: { a, _ in a })
    }

    func testOutputsAndLatencyPerComputeUnit() throws {
        try r20RequireDevice()
        let url = try XCTUnwrap(CoreMLLetterRecognizer.modelCandidates().first { $0.isCompiled }?.url,
                                "no compiled GermanLetterRecognizer in the bundle")
        let inputs = Self.makeInputs()
        XCTAssertGreaterThan(inputs.count, 300, "inputs: \(inputs.count)")

        var outputs: [String: [[LetterClassification]]] = [:]
        var lines: [String] = []
        lines.append("MLCU inputs \(inputs.count) (letters x 7 forms + 10 scribbles), model \(url.lastPathComponent) \(CoreMLLetterRecognizer.modelDigest(at: url) ?? "no digest")")
        for (name, units) in Self.units {
            let l0 = DispatchTime.now().uptimeNanoseconds
            let model = try XCTUnwrap(CoreMLLetterRecognizer.makeVisionModel(at: url, computeUnits: units),
                                      "\(name): model did not load")
            let loadMs = Double(DispatchTime.now().uptimeNanoseconds - l0) / 1e6
            // Warm-up: the first request on a fresh model pays the device's own preparation.
            let w0 = DispatchTime.now().uptimeNanoseconds
            _ = CoreMLLetterRecognizer.classify(inputs[0].image, with: model)
            let firstMs = Double(DispatchTime.now().uptimeNanoseconds - w0) / 1e6
            var first: [[LetterClassification]] = []
            var times: [Double] = []
            for input in inputs {
                let t0 = DispatchTime.now().uptimeNanoseconds
                let c = CoreMLLetterRecognizer.classify(input.image, with: model)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
                first.append(c)
            }
            var repeatDiffs = 0
            var repeatMax: Float = 0
            for (i, input) in inputs.enumerated() {
                let c = CoreMLLetterRecognizer.classify(input.image, with: model)
                if c != first[i] { repeatDiffs += 1 }
                let a = Self.scores(first[i]), b = Self.scores(c)
                for (k, v) in a { repeatMax = max(repeatMax, abs(v - (b[k] ?? .nan))) }
            }
            XCTAssertFalse(first.contains { $0.isEmpty }, "\(name): a request returned no classes")
            outputs[name] = first
            let sorted = times.sorted()
            lines.append(String(format: "MLCU %@ load %.1f ms, first request %.2f ms, median %.3f ms, p95 %.3f ms, max %.3f ms; run-to-run: %d of %d differ, max |score diff| %.3g",
                                name, loadMs, firstMs, sorted[sorted.count / 2], sorted[sorted.count * 95 / 100],
                                sorted.last ?? 0, repeatDiffs, inputs.count, Double(repeatMax)))
        }

        let base = try XCTUnwrap(outputs["cpuOnly"])
        for (name, _) in Self.units where name != "cpuOnly" {
            let other = try XCTUnwrap(outputs[name])
            var topDiffer = 0, exportDiffer = 0, orderDiffer = 0
            var maxScore: Float = 0
            var examples: [String] = []
            for (i, input) in inputs.enumerated() {
                let a = base[i], b = other[i]
                if a.first?.identifier != b.first?.identifier { topDiffer += 1 }
                if a.map(\.identifier) != b.map(\.identifier) { orderDiffer += 1 }
                let sa = Self.scores(a), sb = Self.scores(b)
                for (k, v) in sa { maxScore = max(maxScore, abs(v - (sb[k] ?? .nan))) }
                let ea = Self.exportFields(a, expected: input.expected), eb = Self.exportFields(b, expected: input.expected)
                if ea != eb {
                    exportDiffer += 1
                    if examples.count < 6 { examples.append("\(input.label): cpuOnly \(ea) | \(name) \(eb)") }
                }
            }
            lines.append(String(format: "MLCU %@ vs cpuOnly: top label differs %d, class order differs %d, export fields differ %d of %d, max |score diff| %.4g",
                                name, topDiffer, orderDiffer, exportDiffer, inputs.count, Double(maxScore)))
            lines += examples.map { "MLCU   e.g. \($0)" }
        }
        var correct = 0, total = 0
        for (i, input) in inputs.enumerated() where input.expected != nil {
            total += 1
            if let top = base[i].first, LetterMatch.matches(predicted: top.identifier, expected: input.expected!) { correct += 1 }
        }
        lines.append("MLCU cpuOnly top-1 matches the letter on \(correct) of \(total) letter inputs")
        for line in lines { print(line) }
    }
}
