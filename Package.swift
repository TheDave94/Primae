// swift-tools-version: 6.4
//
// TOOLS VERSION IS 6.4, NOT 6.3, AND THAT IS LOAD-BEARING (2026-10-01,
// ROADMAP F11 — the iOS 27 SDK move). `.iOS(.v27)` does not exist in
// PackageDescription 6.3: the compiler rejects the manifest outright with
//
//     error: 'v27' is unavailable
//     note: 'v27' was introduced in PackageDescription 6.4
//
// so a `.v26` manifest cannot express an iOS 27 deployment target at all.
// Lowering this back to 6.3 to "stay compatible" silently reintroduces that
// error. Measured on Xcode 27.2 (Swift 6.4) before the change; the manifest
// now resolves `.v27` to 27.0.
//
// Deployment target 26.0 -> 27.0 DROPS SUPPORT FOR EVERY iOS 26 DEVICE.
// The study iPad runs iOS 27.2 (measured 2026-10-01), so the pilot itself is
// unaffected — but this is a device-support decision, not a free toolchain
// bump: a school iPad still on iOS 26.x cannot install this build. Recorded
// here deliberately rather than left implicit.
import PackageDescription

let package = Package(
    name: "PrimaeNative",
    platforms: [
        .iOS(.v27),
        .macOS(.v15)
    ],
    products: [
        .library(name: "PrimaeNative", targets: ["PrimaeNative"]),
    ],
    targets: [
        .target(
            name: "PrimaeNative",
            path: "PrimaeNative",
            // `Resources` stays `.copy`: it holds 87 identically-named
            // `strokes.json` files in per-letter directories, and
            // `.process` flattens toward the bundle root. Measured, not
            // assumed — SwiftPM rejects the manifest outright with
            // "multiple resources named 'strokes.json'".
            //
            // The CoreML model lives in its own root so it can carry
            // `.process`, which ships the COMPILED `.mlmodelc`. Under
            // `.copy` the model shipped as a raw `.mlpackage` directory
            // and every cold load called `MLModel.compileModel(at:)` at
            // runtime — behaviour Apple does not document as guaranteed,
            // in the one feature that already failed silently across 194
            // records (`cb7291d`).
            resources: [.copy("Resources"), .process("MLResources")],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                // `InferSendableFromCaptures` was enabled here until R-101
                // (audit 2026-10-13): the target builds in Swift 6 language
                // mode, which already enables it, and the compiler warned
                // "already enabled as of the Swift 6 language mode".
                // STUDY_BUILD unconditionally on (2026-09-14): the pilot is
                // the only thing this app runs now (CLAUDE.md, "the casual
                // path is paused"), so there is exactly one configuration
                // worth being able to build, and a flag that can only ever
                // be set one way is not a flag, it is dead weight that also
                // happens to be the reason Xcode's own Run button couldn't
                // build this target. `SWIFT_ACTIVE_COMPILATION_CONDITIONS`
                // set at the PROJECT level never reached this SwiftPM
                // package target (measured, spike ed055db); only an
                // xcodebuild COMMAND-LINE override did, which the Xcode UI
                // has no way to supply. Defining it here, in the manifest
                // itself, is unconditional for every consumer of this
                // package regardless of how it's invoked — Xcode UI
                // included. See CLAUDE.md "Study builds" for what this
                // takes with it (the casual Debug/Release configuration
                // can no longer link at all) and scripts/build_study.sh's
                // header for the mechanics.
                // -O in Debug-Study too (INTEG-R33, 2026-11-28). Xcode maps
                // the Debug-Study configuration to SwiftPM's `.debug`, which
                // compiles this package at -Onone; Xcode's
                // SWIFT_OPTIMIZATION_LEVEL does not reach a package target.
                // At -Onone the nonisolated TDPSOLA2 render suites saturated
                // the cooperative pool and starved the main actor: the
                // on-device Swift Testing half took ~40 min, against ~1.6 min
                // at -O (CLAUDE.md, Test Infrastructure; DECISIONS.md
                // "Debug-Study at -O"). The last optimisation flag wins in
                // swift-frontend, so this overrides Xcode's -Onone. DEBUG
                // stays defined (#if DEBUG surfaces compile in); assert()
                // compiles out, and there is no assert() left in this target.
                .unsafeFlags(["-O"], .when(configuration: .debug)),
                .define("STUDY_BUILD"),
            ]
        ),
        .testTarget(
            name: "PrimaeNativeTests",
            dependencies: ["PrimaeNative"],
            path: "PrimaeNativeTests",
            // Test-bundle resources for the Xcode project's test target (its
            // synchronized group copies them); the package build has no use
            // for them and would otherwise warn they are unhandled.
            exclude: ["SourceFixtures"],
            swiftSettings: [
                // XCTest subclasses with @MainActor members hit a Swift 6 limitation:
                // inherited nonisolated initialisers (init(invocation:) etc.) conflict
                // with the inferred @MainActor isolation. Minimal concurrency checking
                // in the test target avoids this without affecting production code.
                .swiftLanguageMode(.v5),
                // Same default isolation as the PrimaeNative target and as the
                // Xcode project's PrimaeNativeTests target (which sets
                // SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor over these same
                // sources, and is the one CI builds). Without it the
                // package-built test target compiled the same files under a
                // different isolation regime than CI does (G2-10).
                .defaultIsolation(MainActor.self),
                // Must match the PrimaeNative target above: `#if STUDY_BUILD`
                // inside a test file is evaluated against THIS target's own
                // flags, not inherited from the module it imports. Without
                // this, a test referencing a symbol STUDY_BUILD compiles out
                // of PrimaeNative (see the SURFACES list in
                // .github/workflows/ios-build.yml) would fail to resolve it,
                // and a test with its own `#if STUDY_BUILD` branch would take
                // the wrong one relative to the production code it's testing.
                // -O in Debug-Study, matching the PrimaeNative target above
                // and the Xcode project's PrimaeNativeTests target.
                .unsafeFlags(["-O"], .when(configuration: .debug)),
                .define("STUDY_BUILD"),
            ]
        )
    ]
)
