// PrimaeAppearanceTests.swift
//
// The stored-string → `ColorScheme?` map the host app applies outside study mode (lane UNTESTED9, 2026-12-07).
//
// Mutants these cases are written against: "light" → `.dark`; the default → `.light`.

import Testing
import SwiftUI
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct PrimaeAppearanceTests {

    @Test("light and dark are forced", arguments: [("light", ColorScheme.light), ("dark", ColorScheme.dark)])
    func forced(stored: String, scheme: ColorScheme) {
        #expect(PrimaeAppearance.resolve(stored) == scheme)
    }

    @Test("anything else follows the system", arguments: ["system", "", "Light", "unknown"])
    func followsTheSystem(stored: String) {
        #expect(PrimaeAppearance.resolve(stored) == nil)
    }
}
