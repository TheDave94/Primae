// AppWorld.swift
// PrimaeNative
//
// Top-level navigation for the three-world child UI. The world-
// switcher rail flips between cases. Parent / research surfaces live
// behind a parental gate and aren't reachable from this enum.

import Foundation

/// One of the three child-facing worlds.
enum AppWorld: String, CaseIterable, Identifiable, Sendable {
    /// Buchstaben-Schule — guided three-phase letter learning.
    case schule

    var id: String { rawValue }

    /// SF Symbol used by the world-switcher rail and any in-world chrome.
    var icon: String {
        switch self {
        case .schule:       return "book.fill"
        }
    }

    /// Short German label shown underneath the rail icon.
    var label: String {
        switch self {
        case .schule:       return "Schule"
        }
    }

    /// Full VoiceOver-friendly German name.
    var accessibilityLabel: String {
        switch self {
        case .schule:       return "Buchstaben-Schule"
        }
    }
}
