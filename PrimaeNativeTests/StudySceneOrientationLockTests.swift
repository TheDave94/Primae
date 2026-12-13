// StudySceneOrientationLockTests.swift
// PrimaeNativeTests
//
// `StudySceneOrientation.installOrientationLockPreference` adds the
// orientation-lock getter to the root controller's class at runtime. Its
// safety rests on one property: it ADDS the method only where the class
// does not implement it, and never replaces a class's own implementation
// (SwiftUI's). These tests pin that on throwaway controller classes. The
// scene-shape decisions are `StudyOrientationGate`, pinned in
// `OrientationHoldTests`. Lane COVGAP2, 2026-12-13.

import Testing
import UIKit
@testable import PrimaeNative

private final class PlainLockProbeController: UIViewController {}

private final class OwnLockProbeController: UIViewController {
    override var prefersInterfaceOrientationLocked: Bool { true }
}

@Suite(.isolatedDefaults) @MainActor struct StudySceneOrientationLockTests {

    @Test("a class without its own getter gets one, once; without a window it does not lock")
    func addsToAPlainClass() {
        let controller = PlainLockProbeController()
        #expect(StudySceneOrientation.installOrientationLockPreference(on: controller))
        #expect(!StudySceneOrientation.installOrientationLockPreference(on: controller),
                "a second install finds the method already there")
        #expect(controller.prefersInterfaceOrientationLocked == false,
                "no window scene: the lock must not engage")
    }

    @Test("a class that implements the getter itself keeps its own implementation")
    func neverReplacesOwnImplementation() {
        let controller = OwnLockProbeController()
        #expect(!StudySceneOrientation.installOrientationLockPreference(on: controller))
        #expect(controller.prefersInterfaceOrientationLocked == true)
    }
}
