// BuildIdentityTests.swift
// PrimaeNativeTests
//
// Direct tests for the build stamp written into every enrolment record and
// phase row (`BuildIdentity`, R-020) and for the live environment reader
// (`LiveDeliveryEnvironment`). Lane COVGAP2, 2026-12-13.

import Foundation
import AVFoundation
import MachO
import Testing
import UIKit
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct BuildIdentityTests {

    /// A flat bundle directory with the given Info.plist keys.
    private func bundle(_ info: [String: String]) throws -> (Bundle, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BuildIdentity-\(UUID().uuidString).bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: dir.appendingPathComponent("Info.plist"))
        return (try #require(Bundle(url: dir)), dir)
    }

    @Test("appVersion: short and build → \"short (build)\"; either alone → itself; neither → nil")
    func appVersionCases() throws {
        let cases: [([String: String], String?)] = [
            (["CFBundleShortVersionString": "1.0", "CFBundleVersion": "7"], "1.0 (7)"),
            (["CFBundleShortVersionString": "1.0"], "1.0"),
            (["CFBundleVersion": "7"], "7"),
            ([:], nil),
        ]
        for (info, expected) in cases {
            let (b, dir) = try bundle(info)
            defer { try? FileManager.default.removeItem(at: dir) }
            #expect(BuildIdentity.appVersion(b) == expected, "\(info)")
        }
    }

    @Test("the configuration matches the compile-time DEBUG flag")
    func configuration() {
        #if DEBUG
        #expect(BuildIdentity.configuration == "debug")
        #else
        #expect(BuildIdentity.configuration == "release")
        #endif
    }

    @Test("deviceModel is hw.machine, as uname reports it")
    func deviceModel() throws {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let model = try #require(BuildIdentity.deviceModel())
        #expect(!model.isEmpty)
        #expect(model == machine)
    }

    // MARK: imageUUID over synthetic Mach-O headers

    /// A 64-bit Mach-O header followed by the given load commands (each
    /// `(cmd, payload)`; cmdsize = 8 + payload, padded to 8).
    private func withImage<R>(magic: UInt32 = MH_MAGIC_64, commands: [(UInt32, [UInt8])],
                              _ body: (UnsafeRawPointer) -> R) -> R {
        var bytes: [UInt8] = []
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) } }
        var header = mach_header_64()
        header.magic = magic
        header.ncmds = UInt32(commands.count)
        append(header)
        for (cmd, payload) in commands {
            var padded = payload
            while (8 + padded.count) % 8 != 0 { padded.append(0) }
            append(cmd)
            append(UInt32(8 + padded.count))
            bytes.append(contentsOf: padded)
        }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bytes.count, alignment: 8)
        defer { buffer.deallocate() }
        buffer.copyMemory(from: bytes, byteCount: bytes.count)
        return body(UnsafeRawPointer(buffer))
    }

    private let knownUUID = UUID(uuidString: "0123ABCD-4567-89EF-0123-456789ABCDEF")!

    private var knownUUIDBytes: [UInt8] {
        withUnsafeBytes(of: knownUUID.uuid) { Array($0) }
    }

    @Test("imageUUID finds LC_UUID after other load commands")
    func uuidAfterOtherCommands() {
        let symtab = [UInt8](repeating: 0xAA, count: 16)
        let found = withImage(commands: [(UInt32(LC_SYMTAB), symtab), (UInt32(LC_UUID), knownUUIDBytes)]) {
            BuildIdentity.imageUUID(header: $0)
        }
        #expect(found == knownUUID.uuidString)
    }

    @Test("imageUUID is nil without an LC_UUID command")
    func noUUIDCommand() {
        let found = withImage(commands: [(UInt32(LC_SYMTAB), [UInt8](repeating: 0, count: 16))]) {
            BuildIdentity.imageUUID(header: $0)
        }
        #expect(found == nil)
    }

    @Test("imageUUID is nil for a header that is not 64-bit Mach-O")
    func wrongMagic() {
        let found = withImage(magic: MH_MAGIC, commands: [(UInt32(LC_UUID), knownUUIDBytes)]) {
            BuildIdentity.imageUUID(header: $0)
        }
        #expect(found == nil)
    }

    @Test("the real image this code runs in (the test bundle, via #dsohandle) has a UUID")
    func realImage() throws {
        let uuid = try #require(BuildIdentity.imageUUID())
        #expect(UUID(uuidString: uuid) != nil)
    }

    // MARK: current(sentinel:)

    @Test("current(sentinel:) carries the sentinel's launch and every identity field")
    func currentStamp() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BuildIdentity-sentinel-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        LaunchSentinel(fileURL: url).beginLaunch()   // never suspends: the next launch is abnormal
        let launchId = UUID()
        let sentinel = LaunchSentinel(fileURL: url, launchId: launchId)
        sentinel.beginLaunch()

        let stamp = BuildIdentity.current(sentinel: sentinel)
        #expect(stamp.launchId == launchId.uuidString)
        #expect(stamp.previousRunAbnormal == true)
        #expect(stamp.appVersion == BuildIdentity.appVersion())
        #expect(stamp.buildConfiguration == BuildIdentity.configuration)
        // `#dsohandle` as a default argument is evaluated at the CALL site,
        // so `imageUUID()` called from here names the test bundle. The
        // stamp must name the image that holds PrimaeNative itself (the app
        // executable or its debug dylib): find it from a PrimaeNative class.
        var info = Dl_info()
        let classAddress = unsafeBitCast(LiveDeliveryEnvironment.self as AnyClass, to: UnsafeRawPointer.self)
        #expect(dladdr(classAddress, &info) != 0)
        let appImage = try #require(info.dli_fbase)
        #expect(stamp.buildUUID != nil)
        #expect(stamp.buildUUID == BuildIdentity.imageUUID(header: UnsafeRawPointer(appImage)))
        #expect(stamp.buildUUID != BuildIdentity.imageUUID(), "the stamp names the app image, not the test bundle")
        #expect(stamp.osVersion == ProcessInfo.processInfo.operatingSystemVersionString)
        #expect(stamp.deviceModel == BuildIdentity.deviceModel())
        #expect(stamp.deviceModel != nil)
    }

    @Test("current(sentinel:) after a clean previous launch is not abnormal")
    func currentStampClean() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BuildIdentity-sentinel-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let first = LaunchSentinel(fileURL: url)
        first.beginLaunch()
        first.markCleanSuspend()
        let sentinel = LaunchSentinel(fileURL: url)
        sentinel.beginLaunch()
        #expect(BuildIdentity.current(sentinel: sentinel).previousRunAbnormal == false)
    }
}

@Suite(.isolatedDefaults) @MainActor struct LiveDeliveryEnvironmentTests {

    @Test("thermal states map to their export names")
    func thermalNames() {
        #expect(LiveDeliveryEnvironment.name(.nominal) == "nominal")
        #expect(LiveDeliveryEnvironment.name(.fair) == "fair")
        #expect(LiveDeliveryEnvironment.name(.serious) == "serious")
        #expect(LiveDeliveryEnvironment.name(.critical) == "critical")
    }

    /// The sample reads each field from its documented source. Compared
    /// against the same APIs read right after; values that change between
    /// two reads within microseconds (battery, volume) are allowed a small
    /// tolerance.
    @Test("a sample reads the live device, and switches battery monitoring on")
    func sampleReadsTheDevice() {
        UIDevice.current.isBatteryMonitoringEnabled = false
        let stamp = LiveDeliveryEnvironment().sample()
        // The simulator ignores the battery-monitoring setter (it stays
        // false), so this holds on the device only: CI run 49175472639 went
        // red on it in every simulator job. The iPad run checks it.
        #if !targetEnvironment(simulator)
        #expect(UIDevice.current.isBatteryMonitoringEnabled)
        #endif

        let session = AVAudioSession.sharedInstance()
        #expect(stamp.outputRoute == session.currentRoute.outputs.first?.portType.rawValue)
        #expect(stamp.otherAudioPlaying == session.isOtherAudioPlaying)
        #expect(stamp.secondaryAudioHint == session.secondaryAudioShouldBeSilencedHint)
        #expect(stamp.guidedAccess == UIAccessibility.isGuidedAccessEnabled)
        #expect(stamp.idleTimerDisabled == UIApplication.shared.isIdleTimerDisabled)
        #expect(stamp.lowPowerMode == ProcessInfo.processInfo.isLowPowerModeEnabled)
        #expect(stamp.thermalState == LiveDeliveryEnvironment.name(ProcessInfo.processInfo.thermalState))
        if let latency = stamp.outputLatency {
            #expect(abs(latency - session.outputLatency) < 0.01)
        } else {
            Issue.record("outputLatency is always readable")
        }
        if let volume = stamp.outputVolume {
            #expect(abs(volume - Double(session.outputVolume)) < 0.01)
        } else {
            Issue.record("outputVolume is always readable")
        }
        let level = UIDevice.current.batteryLevel
        if level >= 0 {
            let battery = stamp.batteryLevel
            #expect(battery != nil)
            #expect(abs((battery ?? -1) - Double(level)) < 0.06)
        } else {
            #expect(stamp.batteryLevel == nil, "an unknown level (-1) is recorded as nil")
        }
    }
}

/// COVGAP10 (2026-12-14): `LaunchSentinel.Marker`, the file the NEXT launch
/// reads to tell an unclean exit (R-020). A previous marker still `running`
/// is pinned by `BuildIdentityTests.currentStamp`; these pin the other
/// answers: no marker or an unreadable one is not evidence of a crash, and
/// the launch always leaves its own `running` marker behind.
@Suite(.isolatedDefaults) @MainActor struct LaunchSentinelMarkerTests {

    static func url() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LaunchSentinelMarker-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("launch_sentinel.json")
    }

    static func marker(at url: URL) throws -> LaunchSentinel.Marker {
        try JSONDecoder().decode(LaunchSentinel.Marker.self, from: Data(contentsOf: url))
    }

    /// Mutation: the no-marker branch setting `previousRunAbnormal = true` → RED.
    @Test("a first launch (no marker) and a launch after an unreadable marker are not abnormal")
    func missingOrUnreadableMarker() throws {
        let url = Self.url()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = LaunchSentinel(fileURL: url)
        first.beginLaunch()
        #expect(!first.previousRunAbnormal)

        try Data("{ not a marker".utf8).write(to: url)
        let afterJunk = LaunchSentinel(fileURL: url)
        afterJunk.beginLaunch()
        #expect(!afterJunk.previousRunAbnormal)
    }

    @Test("a launch writes its own running marker; a clean suspend rewrites it, and active again flips it back")
    func launchWritesItsOwnMarker() throws {
        let url = Self.url()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let id = UUID()
        let sentinel = LaunchSentinel(fileURL: url, launchId: id)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        sentinel.beginLaunch(now: t)
        #expect(try Self.marker(at: url) == LaunchSentinel.Marker(launchId: id.uuidString,
                                                                  state: LaunchSentinel.running, updatedAt: t))
        sentinel.markCleanSuspend()
        #expect(try Self.marker(at: url).state == LaunchSentinel.suspended)
        sentinel.markActive()
        #expect(try Self.marker(at: url).state == LaunchSentinel.running)
        #expect(try Self.marker(at: url).launchId == id.uuidString)
    }
}
