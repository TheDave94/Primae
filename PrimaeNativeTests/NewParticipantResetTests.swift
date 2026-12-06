// Proves the new-participant reset: a fresh enrollee on a shared study
// device gets a NEW UUID (which re-derives BOTH arm axes, decorrelated),
// cleared researcher overrides, a re-stamped enrolment, and wiped
// participant data stores — while device/parent config survives.
//
// Identity logic is exercised directly on ParticipantStore; the
// store-wipe is exercised through TracingViewModel.resetForNewParticipant
// with a temp-file dashboard store.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

@Suite(.serialized, .isolatedDefaults) @MainActor struct NewParticipantResetTests {

    private let studyModeKey   = StudyBuild.studyModeDefaultsKey
    private let schriftArtKey  = SettingsView.defaultsKey   // from the owner, not re-declared
    // Read from the owner, not re-declared: a third copy of the string
    // would make this suite prove only that it agrees with itself.
    private let retrievalKey   = RetrievalScheduler.counterKey

    /// Snapshot the global participant-scoped keys this suite mutates and
    /// restore them after each test so suites stay independent.
    private func withRestoredState(_ body: () -> Void) {
        let pedOverride   = ParticipantStore.conditionOverride
        let audioOverride = ParticipantStore.audioConditionOverride
        let enrolled      = ParticipantStore.isEnrolled
        let studyMode     = UserDefaults.standard.object(forKey: studyModeKey)
        let schriftArt    = UserDefaults.standard.object(forKey: schriftArtKey)
        defer {
            ParticipantStore.conditionOverride = pedOverride
            ParticipantStore.audioConditionOverride = audioOverride
            ParticipantStore.isEnrolled = enrolled
            UserDefaults.standard.set(studyMode, forKey: studyModeKey)
            UserDefaults.standard.set(schriftArt, forKey: schriftArtKey)
        }
        body()
    }

    // MARK: - Identity (ParticipantStore.startNewParticipant)

    @Test("startNewParticipant generates a new UUID")
    func generatesNewUUID() {
        withRestoredState {
            let before = ParticipantStore.participantId
            let new = ParticipantStore.startNewParticipant()
            #expect(new != before)
            #expect(ParticipantStore.participantId == new, "new UUID must be persisted")
        }
    }

    @Test("startNewParticipant clears both arm overrides")
    func clearsBothOverrides() {
        withRestoredState {
            ParticipantStore.conditionOverride = .control
            ParticipantStore.audioConditionOverride = .silent
            _ = ParticipantStore.startNewParticipant()
            #expect(ParticipantStore.conditionOverride == nil)
            #expect(ParticipantStore.audioConditionOverride == nil)
        }
    }

    @Test("startNewParticipant re-enrols with a fresh enrolledAt = now")
    func reEnrolsWithFreshTimestamp() {
        withRestoredState {
            // Simulate a stale enrolment far in the past.
            ParticipantStore.isEnrolled = false
            ParticipantStore.isEnrolled = true            // stamps an enrolledAt
            // Make the stale stamp unmistakably old, so "not re-stamped"
            // cannot pass as "re-stamped within the same instant"
            // (audit 2026-09-04: `fresh >= old` and the optional guard
            // together could not fail).
            UserDefaults.standard.set(Date(timeIntervalSince1970: 1_000_000_000),
                                      forKey: "de.flamingistan.primae.thesisEnrolledAt")
            let old = ParticipantStore.enrolledAt
            #expect(old == Date(timeIntervalSince1970: 1_000_000_000), "precondition: stale stamp in place")
            let before = Date()
            _ = ParticipantStore.startNewParticipant()
            #expect(ParticipantStore.isEnrolled, "must remain enrolled")
            let fresh = ParticipantStore.enrolledAt
            #expect(fresh != nil, "a new participant must carry an enrolment instant")
            #expect((fresh ?? .distantPast) >= before.addingTimeInterval(-1),
                    "enrolledAt must be re-stamped to the reset instant, got \(String(describing: fresh))")
        }
    }

    @Test("startNewParticipant clears the retrieval counter")
    func clearsRetrievalCounter() {
        withRestoredState {
            UserDefaults.standard.set(7, forKey: retrievalKey)
            _ = ParticipantStore.startNewParticipant()
            #expect(UserDefaults.standard.object(forKey: retrievalKey) == nil)
        }
    }

    /// The string-level test above cannot catch the failure that matters.
    /// Both sides now read `RetrievalScheduler.counterKey`, so renaming it
    /// moves them together and stays green — correctly. What no
    /// string-comparison test can see is the reset clearing a DIFFERENT
    /// key than the scheduler actually uses, which is how a fresh
    /// enrollee silently inherits the previous child's cadence.
    ///
    /// So assert the behaviour instead of the string: drive the real
    /// scheduler, reset, and read a fresh scheduler back. This names no
    /// key at all, and goes red for any divergence however introduced.
    @Test("startNewParticipant clears the counter RetrievalScheduler actually uses")
    func clearsTheLiveRetrievalCounter() {
        withRestoredState {
            var progress = LetterProgress()
            progress.completionCount = 3          // clears minimumPriorCompletions
            let scheduler = RetrievalScheduler(initialCounter: 0)
            _ = scheduler.shouldPrompt(for: "A", progress: progress)
            #expect(scheduler.selectionsSinceRetrieval > 0,
                    "precondition: the scheduler must have persisted a non-zero cadence")

            _ = ParticipantStore.startNewParticipant()

            // A fresh scheduler re-reads UserDefaults. Still non-zero here
            // means the reset cleared a key nothing reads.
            let afterReset = RetrievalScheduler()
            #expect(afterReset.selectionsSinceRetrieval == 0,
                    "new participant inherited a cadence of \(afterReset.selectionsSinceRetrieval)")
        }
    }

    @Test("the new UUID re-derives BOTH arms, decorrelated")
    func newUUIDReDerivesBothArms() {
        withRestoredState {
            let new = ParticipantStore.startNewParticipant()   // sets enrolled=true, clears overrides
            // Enrolled + no override → defaultForInstall is the modulo arm.
            #expect(ThesisCondition.defaultForInstall == ThesisCondition.assign(participantId: new))
            #expect(PilotAudioCondition.defaultForInstall == PilotAudioCondition.assign(participantId: new))
            // The two axes key on independent UUID bytes (0 vs 15), so the
            // re-derivation is decorrelated — already proven in the
            // assignment suites; here we just confirm both move off the
            // same new UUID through defaultForInstall.
        }
    }

    @Test("device/parent config is preserved across a reset")
    func deviceConfigPreserved() {
        withRestoredState {
            UserDefaults.standard.set(true, forKey: studyModeKey)
            UserDefaults.standard.set("druckschrift", forKey: schriftArtKey)
            _ = ParticipantStore.startNewParticipant()
            #expect(UserDefaults.standard.bool(forKey: studyModeKey), "studyMode must survive")
            #expect(UserDefaults.standard.string(forKey: schriftArtKey) == "druckschrift",
                    "schriftArt must survive")
        }
    }

    // MARK: - Store wipe (TracingViewModel.resetForNewParticipant)

    @Test("resetForNewParticipant wipes the dashboard store and returns a new UUID")
    func vmResetWipesDataAndRegeneratesIdentity() {
        withRestoredState {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: tmp) }

            let store = JSONParentDashboardStore(fileURL: tmp)
            store.recordPhaseSession(letter: "A", phase: "guided", completed: true,
                                     score: 0.5, schedulerPriority: 0, condition: .threePhase)
            let vm = TracingViewModel(.stub.with(dashboardStore: store))
            #expect(!vm.dashboardSnapshot.phaseSessionRecords.isEmpty, "precondition: data present")

            ParticipantStore.conditionOverride = .control
            let before = ParticipantStore.participantId
            let newID = vm.resetForNewParticipant()

            #expect(vm.dashboardSnapshot.phaseSessionRecords.isEmpty, "records must be wiped")
            #expect(newID != before, "identity must regenerate")
            #expect(ParticipantStore.participantId == newID)
            #expect(ParticipantStore.conditionOverride == nil, "override must clear")
        }
    }

    // MARK: - Persistence across a reset (2026-09-14 data-loss fix)
    //
    // Drives the exact sequence David asked this be proven by: enrol,
    // record, enrol again, and confirm the first child's data is still
    // there and still attributable — not asserted from reading the
    // implementation, run against real JSON-backed stores on temp files/
    // directories, the same pattern `vmResetWipesDataAndRegeneratesIdentity`
    // above already uses to get real (not stubbed) recording behaviour.

    /// Fresh real dashboard store + real participant-archive directory,
    /// both on temp paths removed after the test.
    private func makeRealStores() -> (dashboard: JSONParentDashboardStore,
                                      archiveDir: URL) {
        let dashboardURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).json")
        let archiveDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("archive-\(UUID().uuidString)", isDirectory: true)
        return (JSONParentDashboardStore(fileURL: dashboardURL), archiveDir)
    }

    @Test("resetForNewParticipant seals the outgoing participant before wiping, durably")
    func sealsOutgoingParticipantDurably() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)

            dashboard.recordPhaseSession(letter: "F", phase: "freeWrite", completed: true,
                                         score: 0.73, schedulerPriority: 0, condition: .threePhase)
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(studyMode: true))
            let outgoingID = ParticipantStore.participantId

            _ = vm.resetForNewParticipant()
            await archive.flush()

            // Re-derive from a FRESH store instance pointed at the same
            // directory — proves the seal survived to disk, not just to
            // this one process's memory (the failure mode a relaunch, a
            // crash, or the app being quit before the combined export
            // runs would otherwise expose).
            let reopened = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let sealed = reopened.archivedParticipants.first { $0.participantId == outgoingID }
            #expect(sealed != nil, "the outgoing participant must be durably archived")
            #expect(sealed?.snapshot.phaseSessionRecords.contains { $0.letter == "F" && $0.score == 0.73 } == true,
                    "the archived record must carry the outgoing child's actual row, not an empty snapshot")
        }
    }

    @Test("resetForNewParticipant re-derives the arms in place under studyMode — no relaunch needed")
    func reappliesIdentityWithoutRelaunch() {
        withRestoredState {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(studyMode: true))

            let newID = vm.resetForNewParticipant()

            #expect(vm.participantIdentityChanged == false,
                    "studyMode must clear the relaunch-required flag once the arms are re-derived")
            #expect(vm.audioCondition == PilotAudioCondition.assign(participantId: newID),
                    "the LIVE audioCondition must already reflect the NEW participant, with no relaunch")
            #expect(vm.trainedSubset == TrainedLetterSubset.assign(participantId: newID),
                    "the LIVE trainedSubset must already reflect the NEW participant, with no relaunch")
            #expect(vm.sessionBlockReason == nil,
                    "tracing must not be blocked after an in-place reapply")
        }
    }

    @Test("enrol, record, enrol again: the first child's data is still there and still attributable")
    func firstChildSurvivesASecondEnrolment() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(studyMode: true))

            // Child 1: enrol (fixture already enrolled via `.stub`'s
            // participantEnrolled pin), record a distinctive session.
            let child1 = ParticipantStore.participantId
            dashboard.recordPhaseSession(letter: "I", phase: "freeWrite", completed: true,
                                         score: 0.91, schedulerPriority: 0, condition: .threePhase)

            // Enrol child 2 — the destructive-in-the-old-design step.
            let child2 = vm.resetForNewParticipant()
            #expect(child2 != child1)
            dashboard.recordPhaseSession(letter: "L", phase: "freeWrite", completed: true,
                                         score: 0.42, schedulerPriority: 0, condition: .threePhase)
            await archive.flush()

            // Child 1's row must still exist, attributed to child1's id —
            // not merged into child2's live snapshot, not gone.
            let sources = vm.allParticipantExportSources
            #expect(sources.count == 2, "both children must be present in one export pass")

            let child1Export = sources.first { $0.participantId == child1 }
            #expect(child1Export != nil, "child 1 must still be exportable after child 2 enrolled")
            #expect(child1Export?.snapshot.phaseSessionRecords.contains { $0.letter == "I" && $0.score == 0.91 } == true,
                    "child 1's actual row must survive, not just their id")
            #expect(child1Export?.snapshot.phaseSessionRecords.contains { $0.letter == "L" } == false,
                    "child 2's row must NOT bleed into child 1's attributed record")

            let child2Export = sources.first { $0.participantId == child2 }
            #expect(child2Export != nil)
            #expect(child2Export?.snapshot.phaseSessionRecords.contains { $0.letter == "L" && $0.score == 0.42 } == true,
                    "child 2's row must be attributed to child 2")
            #expect(child2Export?.snapshot.phaseSessionRecords.contains { $0.letter == "I" } == false,
                    "child 1's row must NOT bleed into child 2's attributed record")

            // And the combined export actually produces one file
            // covering both — not two files the proctor has to remember
            // to send separately.
            let combined = ParentDashboardExporter.combinedDelimitedData(participants: sources, separator: ",")
            let combinedText = String(data: combined, encoding: .utf8) ?? ""
            #expect(combinedText.contains(child1.uuidString))
            #expect(combinedText.contains(child2.uuidString))
        }
    }

    /// A participant who did NOTHING must not be sealed — the phantom-N
    /// defect (2026-10-01, F1 in docs/AUDIT_2026-10-01.md).
    ///
    /// WHY THIS IS NOT A NICETY. `allParticipantExportSources` emits every
    /// sealed archive, and the combined export writes each one as a complete
    /// block with a valid `# participantId=` header and its full column set.
    /// An archive with no rows is indistinguishable in the output file from a
    /// child who was enrolled and did nothing — which is exactly the
    /// population an N derived from that file is supposed to exclude. Nothing
    /// errors; the file is well-formed; the only symptom is a denominator that
    /// is too large, in every per-arm breakdown derived from it.
    ///
    /// MEASURED on the study iPad rather than reasoned: 43 sealed archives,
    /// 25 of them carrying zero phase rows (18 with real data). So the
    /// "proctor taps Neuer Teilnehmer twice" path is the COMMON case in a
    /// multi-child session, not the rare edge case it reads like.
    ///
    /// Driven through two consecutive resets with nothing recorded between
    /// them — the shape that produces the phantom — rather than one reset on a
    /// fresh install, so the test would still fail if the guard were widened
    /// to seal only when some OTHER store (progress, traces) had content.
    @Test("a participant who recorded nothing is not sealed — an empty archive would inflate the analysed N")
    func emptyParticipantIsNotSealed() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(studyMode: true))

            // Child 1 does real work, so it MUST be sealed — this is the
            // control that stops the guard from over-reaching into "never seal
            // anyone", which would reintroduce the 2026-09-14 data-loss defect.
            let child1 = ParticipantStore.participantId
            dashboard.recordPhaseSession(letter: "A", phase: "freeWrite", completed: true,
                                         score: 0.8, schedulerPriority: 0, condition: .threePhase)
            _ = vm.resetForNewParticipant()

            // Child 2 is enrolled and immediately superseded WITHOUT recording
            // anything — the phantom-producing sequence.
            let child2 = vm.resetForNewParticipant()
            await archive.flush()

            let sealed = archive.archivedParticipants
            #expect(sealed.contains { $0.participantId == child1 },
                    "the child that DID work must still be sealed — losing this is the 2026-09-14 data-loss defect returning")
            #expect(sealed.contains { $0.snapshot.phaseSessionRecords.contains { $0.letter == "A" } },
                    "the sealed record must carry that child's actual row, not an empty snapshot")
            #expect(!sealed.contains { $0.participantId == child2 },
                    "the child that recorded nothing must NOT be sealed: an empty archive exports as a full block with a valid participantId header and zero rows, inflating N and every per-arm denominator")

            // The property the export's N actually rests on. Since R-059
            // (audit 2026-10-13) the CURRENT participant is an export source
            // only under the same did-anything predicate as the seal, so
            // the zero-row live child is not in the list either: every
            // source must carry rows.
            let sources = vm.allParticipantExportSources
            #expect(!sources.isEmpty)
            #expect(sources.allSatisfy { !$0.snapshot.phaseSessionRecords.isEmpty },
                    "every export source must carry rows; a child who did nothing must not be a participant")
        }
    }

    /// THE COLD-START PATH — the one the suite never had.
    ///
    /// A study iPad is launched with no participant, so `sessionBlockReason`
    /// is non-nil and `SchuleWorldView` renders "Studie kann nicht
    /// starten". The proctor then enrols child #1 — and the gate MUST
    /// clear, or the device is unusable and the proctor is stuck on the
    /// screen that told them what to do. Found on the physical iPad
    /// 2026-10-02: enrolling succeeded (the UUID and `thesisEnrolled`
    /// were written) and the screen stayed, because the VM's
    /// `participantEnrolled` was a `let` captured at init, so
    /// `studyPreconditionFailure` kept reading the launch-time value.
    ///
    /// Every other test in this file builds its VM from `.stub`, which
    /// pins `participantEnrolled: true` — so this transition had no
    /// fixture and no coverage anywhere in the suite, and
    /// `reappliesIdentityWithoutRelaunch` passed throughout because it
    /// never started un-enrolled.
    @Test("enrolling from a cold, un-enrolled device clears the start-gate")
    func enrollingFromColdDeviceClearsTheStartGate() {
        withRestoredState {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)

            // The device as it is the moment a proctor first opens it.
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(participantEnrolled: false)
                .with(studyMode: true))

            #expect(vm.sessionBlockReason != nil,
                    "an un-enrolled study device must refuse to start — this is the gate itself")
            #expect(vm.sessionBlockReason?.contains("Kein Teilnehmer eingeschrieben") == true,
                    "and it must say WHY, in the proctor's language")

            vm.resetForNewParticipant()

            #expect(vm.participantEnrolled,
                    "the VM must learn it is enrolled; a value frozen at init can never clear the gate")
            #expect(vm.sessionBlockReason == nil,
                    "after enrolling child #1 the study must be startable — the proctor did exactly what the screen said")
        }
    }

    /// The same transition, seen from the store rather than the VM: the
    /// claim under test is that the DEVICE is enrolled afterwards, not
    /// merely that a cached flag was flipped.
    @Test("enrolling from a cold device actually persists the enrolment")
    func enrollingFromColdDevicePersistsEnrolment() {
        withRestoredState {
            ParticipantStore.isEnrolled = false
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let vm = TracingViewModel(.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: JSONParticipantArchiveStore(directoryURL: archiveDir))
                .with(participantEnrolled: false)
                .with(studyMode: true))

            let newID = vm.resetForNewParticipant()

            #expect(ParticipantStore.isEnrolled,
                    "the enrolment must reach ParticipantStore, or the next launch blocks again")
            #expect(ParticipantStore.participantId == newID)
        }
    }

    /// T4 (2026-10-04): EVERY enrolment is logged — including a child who
    /// stops before finishing a letter, whom the phantom guard above
    /// deliberately does not seal — and the log never turns them into a
    /// participant. Mutation checks: delete the `enrolmentLog.append(…)` in
    /// `resetForNewParticipant` (the log assertions go RED); make the
    /// archive guard `if true` (the phantom assertions go RED, proving this
    /// test still guards #21).
    @Test("every enrolment is logged, even a child who does nothing, and none becomes a phantom participant")
    func enrolmentIsLoggedApartFromTheArchive() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let log = StubEnrolmentLog()
            var deps = TracingDependencies.stub
                .with(dashboardStore: dashboard)
                .with(participantArchive: archive)
                .with(studyMode: true)
            deps.enrolmentLog = log
            let vm = TracingViewModel(deps)

            let first = vm.resetForNewParticipant()
            // `first` recorded nothing, but was active (a touch, a probe
            // start or an unpark): a dropout, kept. One with no activity at
            // all is dropped since r16 (B2, `inactiveEnrolmentIsDroppedAtNextChild`).
            ParticipantStore.markCurrentParticipantActive()
            let dropout = vm.resetForNewParticipant()
            await archive.flush()

            #expect(log.enrolments.map(\.participantId) == [first, dropout],
                    "an enrolment was not logged: \(log.enrolments.map(\.participantId))")
            let latest = log.enrolments.last
            #expect(latest != nil)
            #expect(latest?.audioCondition == vm.audioCondition,
                    "the logged arm is not the arm the session applied")
            #expect(latest?.trainedSubset == vm.trainedSubset.rawValue)
            #expect(latest?.protocolRevision == StudyProtocol.revision)
            #expect(latest?.enrolledAt == ParticipantStore.enrolledAt)

            #expect(archive.archivedParticipants.isEmpty,
                    "a child who recorded nothing was sealed — the phantom participant is back")
            // Neither child recorded anything, so neither is a participant —
            // including the live one (R-059).
            #expect(vm.allParticipantExportSources.isEmpty,
                    "enrolments must never become participants: \(vm.allParticipantExportSources.count) sources")
        }
    }

    // MARK: - Batch D: what an enrolment records (audit 2026-10-13)

    /// A study VM whose enrolment stamps are all observable: a comparison
    /// switch off its default, a voice, a fixed device state and build.
    private func stampedEnrolmentVM(_ log: StubEnrolmentLog, env: FixedDeliveryEnvironment) -> TracingViewModel {
        var deps = TracingDependencies.stub.with(studyMode: true)
        deps.enrolmentLog = log
        deps.deliveryEnvironment = env
        deps.spokenFeedbackInStudy = true
        deps.speech = VoiceDouble(voice: SpeechVoiceInfo(identifier: "voice.de.Anna", name: "Anna", quality: "Erweitert"))
        deps.soundGateRadiusFactor = StudyComparisonSettings.soundGateRadiusFactorDefault * 2
        return TracingViewModel(deps)
    }

    @Test("R-017: an enrolment records the comparison switches it ran under")
    func enrolmentRecordsTheComparisonStamp() async {
        await withRestoredStateAsync {
            let log = StubEnrolmentLog()
            let vm = stampedEnrolmentVM(log, env: FixedDeliveryEnvironment())
            _ = vm.resetForNewParticipant()
            #expect(vm.comparisonConfigurationStamp != nil, "precondition: a comparison run")
            #expect(log.enrolments.last?.comparisonConfiguration == vm.comparisonConfigurationStamp,
                    "a dropout's configuration is unknown: \(String(describing: log.enrolments.last?.comparisonConfiguration))")
        }
    }

    @Test("R-021 / r9: an enrolment records the recorded prompt set the session plays")
    func enrolmentRecordsTheVoice() async {
        await withRestoredStateAsync {
            let log = StubEnrolmentLog()
            let vm = stampedEnrolmentVM(log, env: FixedDeliveryEnvironment())
            _ = vm.resetForNewParticipant()
            #expect(log.enrolments.last?.voiceId == RecordedPromptSet.setId(),
                    "the enrolment names the device voice, not the recorded set")
            #expect(log.enrolments.last?.voiceId?.hasPrefix("rec:kiki:") == true)
        }
    }

    @Test("R-020 / R-018: an enrolment records the device state and the build at that moment")
    func enrolmentRecordsTheEnvironment() async {
        await withRestoredStateAsync {
            let log = StubEnrolmentLog()
            let env = FixedDeliveryEnvironment()
            env.stamp.otherAudioPlaying = true
            let vm = stampedEnrolmentVM(log, env: env)
            _ = vm.resetForNewParticipant()
            let record = log.enrolments.last
            #expect(record?.environment == env.stamp, "\(String(describing: record?.environment))")
            #expect(record?.environment?.otherAudioPlaying == true, "R-018's flag is missing at enrolment")
            #expect(record?.build == FixedDeliveryEnvironment.build)
        }
    }

    // MARK: - The outgoing child's in-flight letter (R-015, protocol r15)
    //
    // "Nächstes Kind" used to seal first and then discard the letter on
    // screen, so an end-of-session abandonment never got its
    // `completed: false` row and a child who stopped inside letter 1 had
    // no row and was not sealed. Now the letter is recorded under the
    // OUTGOING id, then sealed, then the identity switches.

    private let inFlightCanvas = CGSize(width: 400, height: 400)

    private func inFlightVM(_ dashboard: JSONParentDashboardStore,
                            _ archive: JSONParticipantArchiveStore) -> TracingViewModel {
        let vm = TracingViewModel(.stub
            .with(dashboardStore: dashboard)
            .with(participantArchive: archive)
            .with(studyMode: true))
        vm.canvasSize = inFlightCanvas
        return vm
    }

    /// Traces the first few checkpoints of the guided phase and lifts.
    /// Returns the coverage reached.
    private func traceGuidedPartly(_ vm: TracingViewModel) -> CGFloat {
        vm.phaseController.resume(at: .guided)
        let cps = Array((vm.strokeTracker.definition?.strokes.flatMap(\.checkpoints) ?? []).prefix(5))
        let size = inFlightCanvas
        let px: (Checkpoint) -> CGPoint = { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        var t: CFTimeInterval = 1000
        vm.beginTouch(at: cps.first.map(px) ?? .zero, t: t)
        for cp in cps { t += 0.01; vm.updateTouch(at: px(cp), t: t, canvasSize: size) }
        vm.endTouch()
        return vm.progress
    }

    /// A free-writing production; the pen is left DOWN.
    private func writeFreely(_ vm: TracingViewModel) {
        vm.phaseController.resume(at: .freeWrite)
        var t: CFTimeInterval = 1000
        var p = CGPoint(x: 50, y: 200)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.01; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: inFlightCanvas) }
    }

    /// Mutation: delete the `recordOutgoingInFlightLetter()` call at the top
    /// of `resetForNewParticipant` → no row, no seal → RED.
    @Test("R-015: a partly traced guided letter is sealed as one completed:false row under the outgoing id")
    func inFlightGuidedIsSealedUnderTheOutgoingId() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = inFlightVM(dashboard, archive)
            #expect(vm.sessionBlockReason == nil, "precondition: the session runs")
            let outgoing = ParticipantStore.participantId

            let progress = traceGuidedPartly(vm)
            #expect(progress > 0 && progress < 1, "precondition: partly traced, got \(progress)")
            #expect(dashboard.snapshot.phaseSessionRecords.isEmpty, "precondition: nothing recorded yet")

            let incoming = vm.resetForNewParticipant()
            #expect(incoming != outgoing)
            await archive.flush()

            let reopened = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let rows = reopened.archivedParticipants.filter { $0.participantId == outgoing }
                .flatMap(\.snapshot.phaseSessionRecords)
            #expect(rows.count == 1, "one row for the abandoned letter, got \(rows.map(\.phase))")
            #expect(rows.first?.phase == LearningPhase.guided.rawName && rows.first?.completed == false,
                    "\(String(describing: rows.first))")
            #expect(rows.first.map { abs($0.score - Double(progress)) < 1e-9 } == true,
                    "the row carries the coverage reached")
            // No carry-over, no misattribution.
            #expect(!reopened.archivedParticipants.contains { $0.participantId == incoming })
            #expect(dashboard.snapshot.phaseSessionRecords.isEmpty,
                    "the incoming child must start with no row of the outgoing child")
            #expect(vm.progress == 0)
        }
    }

    /// Mutation: in `recordOutgoingInFlightLetter`, pass
    /// `touchStillActive: true` → the finished production is recorded as an
    /// abandonment (`completed: false`) → RED.
    @Test("R-015: a finished but unscored free-writing (quiet window pending) is sealed as the completed trial")
    func finishedUnscoredFreeWriteIsSealedUnderTheOutgoingId() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = inFlightVM(dashboard, archive)
            let outgoing = ParticipantStore.participantId

            writeFreely(vm)
            vm.endTouch()
            #expect(vm.touchDispatcher.isFreeWriteAdvanceScheduled, "precondition: quiet window pending")
            #expect(dashboard.snapshot.phaseSessionRecords.isEmpty, "precondition: not scored yet")

            let incoming = vm.resetForNewParticipant()
            await archive.flush()

            let reopened = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let sealed = reopened.archivedParticipants.filter { $0.participantId == outgoing }
            let rows = sealed.flatMap(\.snapshot.phaseSessionRecords)
                .filter { $0.phase == LearningPhase.freeWrite.rawName }
            #expect(rows.count == 1, "exactly one free-writing row, got \(rows.count)")
            #expect(rows.first?.completed == true, "a finished production is the completed trial")
            #expect(rows.first?.rawTraceID != nil, "the row links its raw trace")
            #expect(sealed.flatMap(\.rawTraces).contains { $0.id == rows.first?.rawTraceID },
                    "the raw trace is sealed with the child")
            #expect(!vm.touchDispatcher.isFreeWriteAdvanceScheduled, "the quiet window is closed")
            #expect(!reopened.archivedParticipants.contains { $0.participantId == incoming })
            #expect(dashboard.snapshot.phaseSessionRecords.isEmpty)
            #expect(vm.freeWritePoints.isEmpty, "the outgoing ink is not carried over")
        }
    }

    /// The child who stops inside their first letter, pen still down: under
    /// r14 they had no row, `participantDidAnything` was false, and only
    /// the enrolment record survived.
    /// Mutation: delete `if touchDispatcher.isSingleTouchInteractionActive
    /// { endTouch() }` in `recordOutgoingInFlightLetter` → the row is
    /// `completed: false` → RED on the `completed == true` expectation.
    @Test("R-015: a child who stopped inside letter 1 is archived and exported under their id")
    func childWhoStoppedInsideLetterOneIsArchived() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = inFlightVM(dashboard, archive)
            let outgoing = ParticipantStore.participantId

            writeFreely(vm)   // pen still down
            #expect(vm.touchDispatcher.isSingleTouchInteractionActive, "precondition: pen down")
            #expect(!TracingViewModel.participantDidAnything(dashboard.snapshot),
                    "precondition: under r14 this child would not be sealed")

            _ = vm.resetForNewParticipant()
            await archive.flush()

            let reopened = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let sealed = reopened.archivedParticipants.filter { $0.participantId == outgoing }
            #expect(sealed.count == 1, "the child must be archived")
            let rows = sealed.flatMap(\.snapshot.phaseSessionRecords)
            #expect(rows.count == 1 && rows.first?.phase == LearningPhase.freeWrite.rawName)
            #expect(rows.first?.completed == true,
                    "the reset ends the pen and closes the production, as backgrounding does")
            #expect(vm.allParticipantExportSources.contains {
                $0.participantId == outgoing && $0.snapshot.phaseSessionRecords.count == 1
            }, "the child is in the combined export")
            #expect(!vm.touchDispatcher.isSingleTouchInteractionActive)
        }
    }

    /// Mutation: delete the `recordOutgoingInFlightLetter()` call in
    /// `restoreParticipant` → child B is sealed with no row (or not at
    /// all) → RED.
    @Test("R-015: 'Teilnehmer wiederherstellen' records the live child's in-flight letter before the seal")
    func restoreRecordsTheLiveChildsInFlightLetterBeforeTheSeal() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = inFlightVM(dashboard, archive)

            let childA = vm.resetForNewParticipant()
            dashboard.recordPhaseSession(letter: "A", phase: "freeWrite", completed: true,
                                         score: 0.8, schedulerPriority: 0, condition: .threePhase)
            let childB = vm.resetForNewParticipant()
            vm.loadLetter(name: "A")
            #expect(vm.sessionBlockReason == nil, "precondition: B's session runs")
            let progress = traceGuidedPartly(vm)
            #expect(progress > 0 && progress < 1, "precondition: partly traced, got \(progress)")

            #expect(vm.restoreParticipant(uuidString: childA.uuidString) == .restored(childA))
            await archive.flush()

            let reopened = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let rowsB = reopened.archivedParticipants.filter { $0.participantId == childB }
                .flatMap(\.snapshot.phaseSessionRecords)
            #expect(rowsB.count == 1 && rowsB.first?.phase == LearningPhase.guided.rawName
                    && rowsB.first?.completed == false,
                    "B's abandoned letter is sealed under B: \(rowsB.map(\.phase))")
            let rowsA = reopened.archivedParticipants.filter { $0.participantId == childA }
                .flatMap(\.snapshot.phaseSessionRecords)
            #expect(!rowsA.contains { $0.phase == LearningPhase.guided.rawName },
                    "nothing of B may be filed under A")
            #expect(dashboard.snapshot.phaseSessionRecords.isEmpty,
                    "the restored child starts with no row of B")
        }
    }

    /// If the seal fails after `recordOutgoingInFlightLetter` wrote the
    /// abandonment row, nothing is wiped; a retry of `resetForNewParticipant`
    /// or a subsequent `loadLetter` must not write a second `completed: false`
    /// row for that same letter and phase.
    /// Mutation: delete `guard abandonmentRecordedPhase != phase else { return }`
    /// in `PhaseTransitionCoordinator.recordUnloadOfCurrentLetter` → 3 rows → RED.
    @Test("R-015: a failed seal does not duplicate the in-flight abandonment row on retry or next load")
    func sealFailureDoesNotDuplicateAbandonmentRowOnRetryOrNextLoad() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            let blocker = FileManager.default.temporaryDirectory
                .appendingPathComponent("blocker-\(UUID().uuidString)")
            FileManager.default.createFile(atPath: blocker.path, contents: Data("x".utf8))
            let unwritableDir = blocker.appendingPathComponent("ParticipantArchive", isDirectory: true)
            defer {
                try? FileManager.default.removeItem(at: archiveDir)
                try? FileManager.default.removeItem(at: blocker)
            }
            let failingArchive = JSONParticipantArchiveStore(directoryURL: unwritableDir)
            let vm = inFlightVM(dashboard, failingArchive)
            let outgoing = ParticipantStore.participantId

            let progress = traceGuidedPartly(vm)
            #expect(progress > 0 && progress < 1, "precondition: partly traced, got \(progress)")

            // First reset attempt: records the abandonment row, then fails to seal.
            _ = vm.resetForNewParticipant()
            await failingArchive.flush()
            #expect(vm.participantSealFailure != nil, "precondition: seal failed")
            #expect(ParticipantStore.participantId == outgoing, "precondition: not switched")

            // Retry reset, then load another letter: neither may record A's guided phase again.
            _ = vm.resetForNewParticipant()
            vm.loadLetter(name: "F")

            let guidedARows = dashboard.snapshot.phaseSessionRecords.filter {
                $0.letter == "A" && $0.phase == LearningPhase.guided.rawName
            }
            #expect(guidedARows.count == 1,
                    "expected exactly one completed:false row for A after seal failure + retry + load, got \(guidedARows.count)")
            #expect(guidedARows.first?.completed == false)
        }
    }

    // MARK: - P-04 an abandoned letter keeps its finished phases
    //
    // Audit 2026-12-06, P-04: an abandoned letter wrote ONE `completed:
    // false` row for the phase on screen, and the phases it had already
    // finished (observe, guided) — with observe's r11 sound delivery — were
    // dropped. The tests above start at `.guided` via `resume(at:)`, so no
    // phase was ever finished there.

    /// Mutation: delete the finished-phase loop in
    /// `recordUnloadOfCurrentLetter` → only the guided row → RED.
    @Test("P-04: 'Nächstes Kind' after a finished observe seals observe completed:true, then guided completed:false")
    func abandonedLetterKeepsFinishedObserve() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            let vm = inFlightVM(dashboard, archive)
            let outgoing = ParticipantStore.participantId
            let letter = vm.currentLetterName
            #expect(vm.phaseController.currentPhase == .observe, "precondition: the letter starts in observe")
            _ = vm.phaseController.advance(score: 1.0)          // observe finished
            let progress = traceGuidedPartly(vm)
            #expect(progress > 0 && progress < 1, "precondition: partly traced, got \(progress)")

            _ = vm.resetForNewParticipant()
            await archive.flush()

            let rows = JSONParticipantArchiveStore(directoryURL: archiveDir).archivedParticipants
                .filter { $0.participantId == outgoing }
                .flatMap(\.snapshot.phaseSessionRecords)
            #expect(rows.map(\.phase) == [LearningPhase.observe.rawName, LearningPhase.guided.rawName],
                    "\(rows.map(\.phase))")
            #expect(rows.map(\.completed) == [true, false])
            #expect(rows.allSatisfy { $0.letter == letter })
            let observe = rows.first
            #expect(observe?.score == 1.0)
            #expect(observe?.finalizedBy == RowFinalization.navigation.rawValue,
                    "every row of the letter shares what closed it")
            #expect(observe?.rawTraceID == nil && observe?.formAccuracy == nil,
                    "observe carries no free-writing measures")
        }
    }

    /// The export's phase rows of `letter` as (phase, completed) pairs, read
    /// from the CSV itself (INTEG-R37, P-04).
    private func exportedPhaseRows(_ dashboard: JSONParentDashboardStore, letter: String) throws -> [String] {
        let csv = String(decoding: ParentDashboardExporter.csvData(
            from: dashboard.snapshot, participantId: ParticipantStore.participantId,
            progress: [:], enrolledAt: nil), as: UTF8.self)
        let lines = csv.components(separatedBy: "\n")
        let h = try #require(lines.firstIndex { $0.hasPrefix("letter,phase,completed,score") },
                             "no phase-row block in the export")
        return lines[(h + 1)...].prefix { !$0.isEmpty }
            .map { $0.components(separatedBy: ",") }
            .filter { $0.first == letter }
            .map { "\($0[1]):\($0[2])" }
    }

    /// Mutation (INTEG-R37): disable the finished-phase loop in
    /// `recordUnloadOfCurrentLetter` → only `guided:false` is exported → RED.
    @Test("P-04 export: a letter left in guided exports its finished observe row before the guided row")
    func abandonedLetterExportsFinishedObserve() async throws {
        try await withRestoredStateAsyncThrowing {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let vm = inFlightVM(dashboard, JSONParticipantArchiveStore(directoryURL: archiveDir))
            let letter = vm.currentLetterName
            _ = vm.phaseController.advance(score: 1.0)          // observe finished
            _ = traceGuidedPartly(vm)
            vm.phaseTransitions.recordUnloadOfCurrentLetter(touchStillActive: false)
            let rows = try exportedPhaseRows(dashboard, letter: letter)
            print("INTEG37-EXCERPT P-04 phase rows (letter:phase:completed): \(rows.map { letter + ":" + $0 })")
            #expect(rows == ["observe:true", "guided:false"], "\(rows)")
        }
    }

    /// Mutation: delete `!abandonmentRecordedFinishedPhases.contains(finished)`
    /// (and its insert) → observe written twice → RED.
    @Test("P-04: a finished phase is written once per letter, however often the letter is closed")
    func finishedPhaseIsWrittenOnce() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let vm = inFlightVM(dashboard, JSONParticipantArchiveStore(directoryURL: archiveDir))
            let letter = vm.currentLetterName
            _ = vm.phaseController.advance(score: 1.0)          // observe finished
            _ = traceGuidedPartly(vm)
            vm.phaseTransitions.recordUnloadOfCurrentLetter(touchStillActive: false)
            // A failed seal leaves the child writing on (r15): guided is
            // finished, free writing is left with no ink, closed again.
            _ = vm.phaseController.advance(score: 1.0)          // guided finished
            vm.phaseTransitions.recordUnloadOfCurrentLetter(touchStillActive: false)
            vm.phaseTransitions.recordUnloadOfCurrentLetter(touchStillActive: false)

            let rows = dashboard.snapshot.phaseSessionRecords.filter { $0.letter == letter }
            let summary = rows.map { "\($0.phase):\($0.completed)" }
            #expect(summary == ["observe:true", "guided:false", "guided:true", "freeWrite:false"], "\(summary)")
        }
    }

    /// Control: the letter's own completion after an abandonment write does
    /// not write the finished phases a second time.
    /// Mutation: delete the `abandonmentRecordedFinishedPhases` guard in
    /// `recordSessionCompletion` → observe twice → RED.
    @Test("P-04: completing a letter after an abandonment write does not duplicate its finished phases")
    func completionAfterAbandonmentDoesNotDuplicate() async {
        await withRestoredStateAsync {
            let (dashboard, archiveDir) = makeRealStores()
            defer { try? FileManager.default.removeItem(at: archiveDir) }
            let vm = inFlightVM(dashboard, JSONParticipantArchiveStore(directoryURL: archiveDir))
            let letter = vm.currentLetterName
            _ = vm.phaseController.advance(score: 1.0)          // observe finished
            _ = traceGuidedPartly(vm)
            vm.phaseTransitions.recordUnloadOfCurrentLetter(touchStillActive: false)
            _ = vm.phaseController.advance(score: 1.0)          // guided finished
            vm.phaseTransitions.completePostFreeWriteRecognition(score: 0.5, result: nil,
                                                                 finalizedBy: .navigation)
            let observeRows = dashboard.snapshot.phaseSessionRecords
                .filter { $0.letter == letter && $0.phase == LearningPhase.observe.rawName }
            #expect(observeRows.count == 1, "observe written \(observeRows.count) times")
        }
    }

    // MARK: - P-03 a wipe that did not reach disk switches no identity
    //
    // Audit 2026-12-06, P-03: `wipeLiveParticipantState` ignored a refused
    // or failed wipe write, so "Nächstes Kind" enrolled the next child (and
    // a withdrawal un-enrolled the live one) while the outgoing child's
    // files stayed on disk and reloaded under the new id. A dashboard file
    // from a future schema makes the store refuse every write.

    private func refusingDashboard() throws -> (JSONParentDashboardStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("refusing-\(UUID().uuidString).json")
        try Data(#"{"letterStats":{},"sessionDurations":[],"phaseSessionRecords":[],"schemaVersion":99}"#.utf8)
            .write(to: url)
        // Its own center: a refusal on `.shared` would block other suites.
        let store = JSONParentDashboardStore(fileURL: url, failureCenter: PersistenceFailureCenter())
        return (store, url)
    }

    /// Mutation: in `resetForNewParticipant`, call `wipeLiveParticipantState()`
    /// and ignore its result → a new id is enrolled → RED.
    @Test("P-03: 'Nächstes Kind' whose wipe did not reach disk enrols nobody new and tells the proctor")
    func refusedWipeEnrolsNoNewChild() async throws {
        try await withRestoredStateAsyncThrowing {
            let (dashboard, dashboardURL) = try refusingDashboard()
            let archiveDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("archive-\(UUID().uuidString)", isDirectory: true)
            defer {
                try? FileManager.default.removeItem(at: dashboardURL)
                try? FileManager.default.removeItem(at: archiveDir)
            }
            #expect(dashboard.writeRefusal != nil, "precondition: the dashboard refuses writes")
            let archive = JSONParticipantArchiveStore(directoryURL: archiveDir)
            dashboard.recordPhaseSession(letter: "F", phase: "freeWrite", completed: true,
                                         score: 0.7, schedulerPriority: 0, condition: .threePhase)
            let vm = inFlightVM(dashboard, archive)
            let outgoing = ParticipantStore.participantId
            let onDisk = try Data(contentsOf: dashboardURL)

            #expect(vm.resetForNewParticipant() == outgoing, "a wipe that did not land must not switch the child")
            #expect(ParticipantStore.participantId == outgoing)
            let failure = try #require(vm.participantSealFailure, "the proctor must be told")
            #expect(failure.contains("ParentDashboardStore"), "\(failure)")
            #expect(failure.contains("kein neues Kind"), "\(failure)")
            #expect(try Data(contentsOf: dashboardURL) == onDisk)
            #expect(archive.archivedParticipants.filter { $0.participantId == outgoing }.count == 1,
                    "the outgoing child was sealed before the wipe")

            // Retrying while the store still refuses changes nothing and
            // seals nothing twice.
            #expect(vm.resetForNewParticipant() == outgoing)
            #expect(vm.participantSealFailure != nil)
            #expect(archive.archivedParticipants.filter { $0.participantId == outgoing }.count == 1,
                    "a retry must not seal the child again")
        }
    }

    /// Mutation: in `liveParticipantForErasure`, ignore the wipe's result
    /// and return nil → the child is un-enrolled → RED.
    @Test("P-03: withdrawing the live child whose wipe did not reach disk leaves them enrolled and fails")
    func refusedWipeDoesNotWithdrawLiveChild() async throws {
        try await withRestoredStateAsyncThrowing {
            let (dashboard, dashboardURL) = try refusingDashboard()
            defer { try? FileManager.default.removeItem(at: dashboardURL) }
            ParticipantStore.isEnrolled = true
            let vm = TracingViewModel(.stub.with(dashboardStore: dashboard).with(studyMode: true)
                .with(participantEnrolled: true))
            #expect(vm.participantEnrolled, "precondition: a child is enrolled")
            let live = try #require(vm.liveParticipantForErasure)
            let failure = live.wipe()
            #expect(failure?.contains("ParentDashboardStore") == true, "\(failure ?? "nil")")
            #expect(ParticipantStore.isEnrolled, "the child must stay enrolled")
            #expect(vm.participantEnrolled)
            #expect(ParticipantStore.participantId == live.id)
        }
    }

    /// Async throwing counterpart of `withRestoredState`.
    private func withRestoredStateAsyncThrowing(_ body: () async throws -> Void) async throws {
        let pedOverride   = ParticipantStore.conditionOverride
        let audioOverride = ParticipantStore.audioConditionOverride
        let enrolled      = ParticipantStore.isEnrolled
        let studyMode     = UserDefaults.standard.object(forKey: studyModeKey)
        let schriftArt    = UserDefaults.standard.object(forKey: schriftArtKey)
        defer {
            ParticipantStore.conditionOverride = pedOverride
            ParticipantStore.audioConditionOverride = audioOverride
            ParticipantStore.isEnrolled = enrolled
            UserDefaults.standard.set(studyMode, forKey: studyModeKey)
            UserDefaults.standard.set(schriftArt, forKey: schriftArtKey)
        }
        try await body()
    }

    /// Async counterpart of `withRestoredState` for tests that need to
    /// `await` a store flush mid-body.
    private func withRestoredStateAsync(_ body: () async -> Void) async {
        let pedOverride   = ParticipantStore.conditionOverride
        let audioOverride = ParticipantStore.audioConditionOverride
        let enrolled      = ParticipantStore.isEnrolled
        let studyMode     = UserDefaults.standard.object(forKey: studyModeKey)
        let schriftArt    = UserDefaults.standard.object(forKey: schriftArtKey)
        defer {
            ParticipantStore.conditionOverride = pedOverride
            ParticipantStore.audioConditionOverride = audioOverride
            ParticipantStore.isEnrolled = enrolled
            UserDefaults.standard.set(studyMode, forKey: studyModeKey)
            UserDefaults.standard.set(schriftArt, forKey: schriftArtKey)
        }
        await body()
    }
}
