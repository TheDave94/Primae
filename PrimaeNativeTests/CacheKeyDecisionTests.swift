// CacheKeyDecisionTests.swift
// PrimaeNativeTests
//
// Lane COVGAP9 (2026-12-14): cache keys whose equality decides what is
// drawn. A key that leaves out one input serves the entry built for another
// value of it — a stale layout, glyph rect or font. Each test asks for two
// inputs that differ ONLY in the field under test, back to back, and checks
// the second is not the first's cache entry.
//   - `GridLayoutCalculator.CacheKey`: no existing test asked for two
//     layouts of the same canvas size that differ in cell count, spacing or
//     inset, nor for a sub-point resize (the Int key this replaced returned
//     stale frames, class two 2026-09-05).
//   - `PrimaeLetterRenderer`'s keys: GlyphPathCacheTests separates letter
//     and size in `PathCacheKey` and size in `FontCacheKey`; the script
//     (`schriftArt`), the font name, the OpenType features and the rect's
//     padding were not separated anywhere.
// Every body is synchronous on the main actor, so no other suite (or its
// `clearCache()`) runs between two calls of one test.

import CoreText
import SwiftUI
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct GridLayoutCacheKeyTests {

    // Each test uses its own canvas size, one no other suite uses, so a key
    // mutated in one field confounds no other test's entries.

    /// Mutation: drop `cellCount` from `CacheKey` → RED.
    @Test("the same canvas with a different cell count is laid out anew")
    func cellCountIsInTheKey() {
        let canvas = CGSize(width: 801, height: 601)
        let one = GridLayoutCalculator.cellFrames(canvasSize: canvas, preset: .finger)
        let three = GridLayoutCalculator.cellFrames(canvasSize: canvas,
                                                    preset: .finger.resolved(forSequenceLength: 3))
        #expect(one.count == 1 && three.count == 3, "\(one.count) then \(three.count)")
    }

    /// Mutation: drop `cellSpacing` (or `horizontalInset`) from `CacheKey` → RED.
    @Test("the same canvas and cell count with a different spacing or inset is laid out anew")
    func spacingAndInsetAreInTheKey() throws {
        let canvas = CGSize(width: 802, height: 602)
        func preset(spacing: CGFloat, inset: CGFloat) -> InputPreset {
            InputPreset(kind: .pencil, cellCount: 2, cellSpacing: spacing, lineaturStyle: .none,
                        horizontalInset: inset)
        }
        let base = GridLayoutCalculator.cellFrames(canvasSize: canvas, preset: preset(spacing: 10, inset: 0))
        let wider = GridLayoutCalculator.cellFrames(canvasSize: canvas, preset: preset(spacing: 30, inset: 0))
        let inset = GridLayoutCalculator.cellFrames(canvasSize: canvas, preset: preset(spacing: 10, inset: 20))
        try #require(base.count == 2 && wider.count == 2 && inset.count == 2)
        #expect(base[1].minX - base[0].maxX == 10)
        #expect(wider[1].minX - wider[0].maxX == 30, "\(wider)")
        #expect(inset[0].minX == 20 && inset[1].maxX == 782, "\(inset)")
    }

    /// Mutation: `let width: Int` with `Int(canvasSize.width)` → RED.
    @Test("a sub-point resize is laid out anew, not served the previous size's frames")
    func subPointResizeIsInTheKey() {
        let a = GridLayoutCalculator.cellFrames(canvasSize: CGSize(width: 803, height: 603), preset: .finger)
        let b = GridLayoutCalculator.cellFrames(canvasSize: CGSize(width: 803.5, height: 603.5), preset: .finger)
        #expect(a == [CGRect(x: 0, y: 0, width: 803, height: 603)])
        #expect(b == [CGRect(x: 0, y: 0, width: 803.5, height: 603.5)], "\(b)")
    }
}

@Suite(.isolatedDefaults) @MainActor struct RendererCacheKeyTests {

    private let size = CGSize(width: 300, height: 400)

    /// Mutation: build `PathCacheKey` with `schriftArt: .druckschrift` → RED.
    @Test("the glyph path of another script is not the cached Druckschrift path")
    func pathKeyHasTheScript() throws {
        PrimaeLetterRenderer.clearCache()
        let druck = try #require(PrimaeLetterRenderer.renderGlyphPath(letter: "A", size: size,
                                                                      schriftArt: .druckschrift))
        let schreib = try #require(PrimaeLetterRenderer.renderGlyphPath(letter: "A", size: size,
                                                                        schriftArt: .schreibschrift))
        #expect(schreib != druck, "the Schreibschrift A was served the Druckschrift A's path")
        PrimaeLetterRenderer.clearCache()
        #expect(PrimaeLetterRenderer.renderGlyphPath(letter: "A", size: size, schriftArt: .schreibschrift) == schreib)
    }

    /// Mutation: build `RectCacheKey` with `padBp: 100` → RED.
    @Test("the glyph rect for another padding is not the cached one")
    func rectKeyHasThePadding() throws {
        PrimaeLetterRenderer.clearCache()
        let narrow = try #require(PrimaeLetterRenderer.computeNormalizedGlyphRect(
            for: "A", canvasSize: size, pad: 0.10))
        let wide = try #require(PrimaeLetterRenderer.computeNormalizedGlyphRect(
            for: "A", canvasSize: size, pad: 0.25))
        #expect(wide.width < narrow.width, "pad 0.25 was served pad 0.10's rect: \(wide) vs \(narrow)")
        PrimaeLetterRenderer.clearCache()
        #expect(PrimaeLetterRenderer.computeNormalizedGlyphRect(for: "A", canvasSize: size, pad: 0.25) == wide)
    }

    /// Mutation: build `RectCacheKey` with `schriftArt: .druckschrift` → RED.
    @Test("the glyph rect of another script is not the cached Druckschrift rect")
    func rectKeyHasTheScript() throws {
        PrimaeLetterRenderer.clearCache()
        let druck = try #require(PrimaeLetterRenderer.computeNormalizedGlyphRect(
            for: "A", canvasSize: size, schriftArt: .druckschrift))
        let schreib = try #require(PrimaeLetterRenderer.computeNormalizedGlyphRect(
            for: "A", canvasSize: size, schriftArt: .schreibschrift))
        #expect(schreib != druck, "the Schreibschrift A was served the Druckschrift A's rect")
        PrimaeLetterRenderer.clearCache()
        #expect(PrimaeLetterRenderer.computeNormalizedGlyphRect(
            for: "A", canvasSize: size, schriftArt: .schreibschrift) == schreib)
    }

    private func postScriptName(_ font: CTFont) -> String {
        CTFontCopyPostScriptName(font) as String
    }

    /// Mutation: build `FontCacheKey` with `fontName: "Primae-Regular"` → RED.
    @Test("another font name is loaded, not served the cached Primae face")
    func fontKeyHasTheName() throws {
        PrimaeLetterRenderer.clearCache()
        let primae = try #require(PrimaeLetterRenderer.makeFont(size: 800, fontName: "Primae-Regular"))
        let playwrite = try #require(PrimaeLetterRenderer.makeFont(size: 800, fontName: "PlaywriteAT-Regular"))
        #expect(postScriptName(playwrite) != postScriptName(primae),
                "both are \(postScriptName(primae))")
    }

    /// Mutation: build `FontCacheKey` with `features: []` → RED.
    @Test("a font with OpenType features is its own entry, not the cached plain font")
    func fontKeyHasTheFeatures() throws {
        PrimaeLetterRenderer.clearCache()
        let before = PrimaeLetterRenderer.fontLoadCount
        let plain = try #require(PrimaeLetterRenderer.makeFont(size: 800))
        let ss02 = try #require(PrimaeLetterRenderer.makeFont(size: 800, openTypeFeatures: ["ss02"]))
        #expect(plain !== ss02, "the ss02 font was served the plain font")
        #expect(PrimaeLetterRenderer.fontLoadCount == before + 2, "the ss02 font was not loaded")
        #expect(PrimaeLetterRenderer.makeFont(size: 800, openTypeFeatures: ["ss02"]) === ss02,
                "precondition: the ss02 entry is cached")
    }
}
