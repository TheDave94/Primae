// ResearchDashboardView.swift
// PrimaeNative
//
// Researcher-only dashboard behind the parental gate. Surfaces every
// numeric metric the data model captures: Schreibmotorik dimensions,
// recognition predictions, condition assignments, scheduler proxy.

import SwiftUI
import AVFoundation

struct ResearchDashboardView: View {
    @Environment(TracingViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    @State private var showClearCalibrationConfirm = false
    @State private var showRepinVoiceConfirm = false
    /// Live headphone-route check for the spatial arm (read-only session
    /// query — never touches AudioEngine). Refreshed on route changes.
    @State private var headphonesConnected = ResearchDashboardView.headphoneRouteActive()
    /// Another app's audio (R-018); refreshed on appear and on every
    /// route / secondary-audio notification.
    @State private var otherAudioWarning: String?
    /// Only the delayed-retention-test RESTORE still needs a relaunch —
    /// it re-derives identity from a typed UUID. The "next child" flow
    /// re-derives in place and is owned by `NextParticipantControl`,
    /// which also carries its own confirm + ready alert.
    @State private var showRelaunchAlert = false
    /// Proctor-facing studyMode as STORED, which is not necessarily what
    /// this session is running. See `studyDeviceSection`.
    @State private var studyModePending = StudyBuild.resolveStudyMode()
    /// "Teilnehmer wiederherstellen" (delayed retention test): the UUID
    /// typed from the first session's export header, and the inline
    /// error for a malformed one.
    @State private var restoreIDText = ""
    @State private var restoreError: String?
    /// "Teilnahme widerrufen / Daten löschen" (R-060): the child picked by
    /// participant id, the one awaiting the confirm, and the outcome text.
    @State private var withdrawalSelection: UUID?
    @State private var pendingWithdrawal: TracingViewModel.WithdrawalCandidate?
    @State private var withdrawalMessage: String?
    /// Proctor-facing refusal reason from a cold-probe button
    /// (`startColdProbe`/`startPostTest` return non-nil on refusal).
    /// Surfaced via `.alert` so a silent VM refusal is never
    /// indistinguishable from the dismissal itself doing nothing
    /// (2026-09-15).
    @State private var probeError: String?
    /// A probe the proctor must confirm first (R-032): a repeat, or a
    /// post-test before training is complete. Warned, never blocked.
    @State private var pendingProbe: PendingProbe?
    struct PendingProbe: Identifiable {
        let letter: String
        let kind: StudyProbe
        let warning: String
        var id: String { "\(kind.rawValue)-\(letter)" }
    }
    /// Closes the WHOLE parent area (its own root `NavigationSplitView`
    /// dismiss), not just this detail column. Defaults to a no-op so any
    /// other construction site keeps compiling. `dismiss()` from a
    /// `NavigationSplitView` detail column is not guaranteed to dismiss
    /// the enclosing `.fullScreenCover` — this is the belt to that
    /// braces (2026-09-15).
    var onLeaveParentArea: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                participantHeader
                // Headphone guard, in EVERY arm (B6, 2026-11-02, r16): the
                // session gate requires headphones in the silent arm too
                // (same transducer for every child), so a silent-arm child
                // stopped by it must get the same proctor banner. Until
                // r16 this showed for the sound arms only (stereo pan is
                // void on the iPad speakers). Researcher-facing only.
                if Self.showsHeadphoneWarning(arm: vm.audioCondition,
                                              panningEnabled: vm.panningEnabled,
                                              headphonesConnected: headphonesConnected) {
                    headphoneWarning
                }
                // Another app's audio, in EVERY arm (R-018) — beside the
                // headphone banner. A warning; nothing is blocked (D7).
                if let otherAudioWarning {
                    preflightWarning(otherAudioWarning)
                }
                // Load-time quarantines, dropped rows, unreadable archived
                // children, cap evictions and write failures (R-055/R-056).
                // Parent area only — never a child-facing screen.
                if let integrity = PersistenceFailureCenter.shared.integritySummary {
                    dataIntegritySection(integrity)
                }
                // An arm/subset override refused at launch because the
                // child already had rows (VERIFY-2/3). Parent area only.
                if let refusal = vm.assignmentOverrideRefusal {
                    statusLabel(refusal, systemImage: "exclamationmark.triangle.fill", tint: .orange)
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                schreibmotorikSection
                recognitionSection
                conditionSection
                // The proctor's probe buttons (pretest, post-test, delayed) are
                // gone from the study build (protocol r27): the final test
                // runs by itself at the end of the session, so the study
                // build shows one read-only description of it.
                #if STUDY_BUILD
                finalTestSection
                #else
                if vm.studyMode {
                    postTestSection
                }
                #endif
                schedulerSection
                phaseRecordsSection
                letterTableSection
                phonemeCoverageSection
                studyDeviceSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .navigationTitle("Forschungs-Daten")
        .onReceive(NotificationCenter.default
            .publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            headphonesConnected = Self.headphoneRouteActive()
            otherAudioWarning = vm.audioPreflightWarning
        }
        .onReceive(NotificationCenter.default
            .publisher(for: AVAudioSession.silenceSecondaryAudioHintNotification)
            .receive(on: RunLoop.main)) { _ in
            otherAudioWarning = vm.audioPreflightWarning
        }
        .onAppear { otherAudioWarning = vm.audioPreflightWarning }
    }

    // MARK: - Headphone route (spatial arm)

    /// Whether the active output route is headphone-class (wired,
    /// Bluetooth, USB). The spatial arm's stereo-pan axis requires it.
    private static func headphoneRouteActive() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs
            .contains { HeadphoneRequirement.isHeadphones($0.portType.rawValue) }
    }

    private func preflightWarning(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            statusLabel("Andere Audio-Wiedergabe aktiv", systemImage: "speaker.wave.2.circle.fill", tint: .red)
                .font(.body(FontSize.md, weight: .semibold))
            Text(text)
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Whether the "Keine Kopfhörer verbunden" banner shows: with panning
    /// on and no headphone-class route, in every arm (B6, r16), matching
    /// the session gate. `arm` is kept so the rule is stated in one place.
    static func showsHeadphoneWarning(arm: PilotAudioCondition, panningEnabled: Bool,
                                      headphonesConnected: Bool) -> Bool {
        panningEnabled && !headphonesConnected
    }

    /// The banner's body text. The pan sentence applies to the sound arms
    /// only; the silent arm is told why it needs headphones as well.
    static func headphoneWarningText(arm: PilotAudioCondition, requiresHeadphones: Bool) -> String {
        let armLine: String
        switch arm {
        case .spatial:
            armLine = "Dieses Gerät ist dem Raumklang-Arm zugeordnet. Ohne Kopfhörer ist das Stereo-Panning (horizontale Stiftposition → links/rechts) über die iPad-Lautsprecher wirkungslos. "
        case .phoneme:
            armLine = "Dieses Gerät ist dem Phonem-Arm zugeordnet. Ohne Kopfhörer ist das Stereo-Panning (horizontale Stiftposition → links/rechts) über die iPad-Lautsprecher wirkungslos. "
        case .silent:
            armLine = "Dieses Gerät ist dem stillen Arm zugeordnet. Kopfhörer sind auch hier Pflicht, damit jedes Kind unter denselben Bedingungen (Kopfhörer auf) arbeitet. "
        }
        return armLine + (requiresHeadphones
            ? "Die Sitzung läuft in diesem Arm erst, wenn Kopfhörer verbunden sind."
            : "Testlauf: die Kopfhörerpflicht ist per Startargument aufgehoben, diese Daten sind keine Studiendaten.")
    }

    private var headphoneWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            statusLabel("Keine Kopfhörer verbunden", systemImage: "exclamationmark.triangle.fill", tint: .red)
                .font(.body(FontSize.md, weight: .semibold))
            Text(Self.headphoneWarningText(arm: vm.audioCondition,
                                           requiresHeadphones: vm.requiresHeadphones))
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Data integrity (R-055)

    private func dataIntegritySection(_ summary: PersistenceIntegritySummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            statusLabel("Datenintegrität: \(summary.headline)", systemImage: "exclamationmark.octagon.fill", tint: .red)
                .font(.body(FontSize.md, weight: .semibold))
            Text("Vor dem Export prüfen. Beiseitegelegte Dateien (\u{201E}.undecodable-\u{201C}) liegen im App-Container unter Application Support/PrimaeNative und sind NICHT im Export enthalten — vor jeder Neuinstallation mit devicectl sichern.")
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
            ForEach(Array((summary.failures + summary.notices).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Color.inkSoft)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Participant header

    private var participantHeader: some View {
        // Short ID + the ACTIVE session arms (read live from the VM, not
        // the last record) so a proctor glancing at the device during
        // handoff can confirm which participant is enrolled — the
        // anti-data-merge safeguard. Research-tab only (parent-gated);
        // never surfaced child-facing. After a "Neuer Teilnehmer" reset
        // the arms reflect the running session until the app is
        // relaunched (see the relaunch prompt).
        let shortID = ParticipantStore.participantId.uuidString.prefix(8)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Aktiver Teilnehmer")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.inkSoft)
            Text("Teilnehmer \(String(shortID))")
                .font(.system(.title2, design: .monospaced).weight(.bold))
                .textSelection(.enabled)
            // Read-only status (r27): the protocol revision this build writes,
            // whether a child is enrolled, and a pending relaunch.
            Text(ResearchStatus.protocolLine())
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.inkSoft)
            Text(ResearchStatus.enrolmentLine(enrolled: vm.participantEnrolled,
                                              participantId: ParticipantStore.participantId))
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
            if let relaunch = ResearchStatus.relaunchLine(pending: vm.relaunchPending) {
                statusLabel(relaunch, systemImage: "arrow.clockwise.circle.fill", tint: .orange)
                    .font(.callout.weight(.bold))
            }
            // Comparison switches persist across children (R-017): say so
            // on the card the proctor checks at every handoff.
            if let banner = vm.comparisonRunBanner {
                statusLabel(banner, systemImage: "exclamationmark.triangle.fill", tint: .red)
                    .font(.callout.weight(.bold))
                    .textSelection(.enabled)
            }
            Text("\(vm.audioCondition.displayName) · \(vm.thesisCondition.displayName)")
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.inkSoft)
            // Third axis, for proctor handoff checks: which of the 5
            // study letters this SESSION trains. Normally the assigned
            // 3-subset; all five under the `allFiveLetters` comparison
            // switch, in which case the assignment axis is shown
            // alongside so the proctor can still read it off — the
            // assignment still decides the counterbalancing, it just is
            // no longer what the child practised.
            Text("Trainiert: \(vm.effectiveTrainedSubset.displayName)")
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.inkSoft)
            if vm.effectiveTrainedSubset.isAllFive {
                Text("Zuweisung (Zähler-Achse, nicht der Übungsumfang): \(vm.trainedSubset.displayName)")
                    .font(.caption)
                    .foregroundStyle(Color.inkSoft)
            }
            Text(ParticipantStore.participantId.uuidString)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.inkSoft)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Study device prep

    /// Researcher control to wipe on-device stroke calibrations before a
    /// pilot session. Pilot iPads are used devices that may carry
    /// Druckschrift overrides; clearing them (together with `studyMode`)
    /// makes every child trace the identical frozen bundle stimulus.
    /// Surfaces `clearAllCalibrations()` — previously reachable only via
    /// the debug calibrator overlay — and mirrors that overlay's
    /// destructive-confirm pattern. Scoped, like the overlay, to the
    /// active `SchriftArt` (the pilot runs Druckschrift).
    private var studyDeviceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Studien-Gerät vorbereiten",
                          subtitle: "Studienmodus, Stimme und Teilnehmer — damit jedes Kind exakt das gebündelte Stimulus-Set nachspurt")
            // Writes the STORED value only — never `vm.studyMode` on the
            // live session. Most of what studyMode means is captured at
            // `TracingViewModel.init`: the null haptic/speech/prompt
            // engines, the fixed adaptation policy, the pinned SchriftArt
            // and letter ordering. Only the rest (stimulus resolution,
            // practice pool, retry and post-trial feedback suppression)
            // reads the live property. Binding the toggle straight to it
            // therefore produced a session that filtered letters and
            // stripped feedback while still firing haptics and TTS with
            // an unpinned SchriftArt — invalid study data that looked
            // correct from the toggle. The three sibling research
            // controls in SettingsView already say "wirksam beim
            // nächsten App-Start"; this one now behaves that way too.
            #if STUDY_BUILD
            // Ruling Q1 (2026-09-04): the study binary IS the instrument
            // and cannot be configured out of it — no toggle here, and
            // `StudyBuild.resolveStudyMode` ignores any stored value.
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").foregroundStyle(Color.inkSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Studienmodus: An (Studien-Build)")
                        .font(.body(FontSize.md, weight: .semibold))
                    Text("In diesem Build fest eingeschaltet und nicht abschaltbar — das Gerät spurt exakt das gebündelte Stimulus-Set nach, sämtliches Nicht-Arm-Feedback ist stumm.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))
            #else
            Toggle(isOn: Binding(
                get: { studyModePending },
                set: {
                    studyModePending = $0
                    UserDefaults.standard.set($0, forKey: StudyBuild.studyModeDefaultsKey)
                })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Studienmodus")
                        .font(.body(FontSize.md, weight: .semibold))
                    Text(studyModePending
                         ? "An — dieses Gerät spurt exakt das gebündelte Stimulus-Set nach; gespeicherte Kalibrierungs-Overrides werden umgangen."
                         : "Aus — normale Kalibrierung; gespeicherte Overrides gewinnen.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                    if studyModePending != vm.studyMode {
                        Label(
                            "Wirksam beim nächsten App-Start. Diese Sitzung läuft weiter mit Studienmodus \(vm.studyMode ? "An" : "Aus") — App vor der Session vollständig schließen und neu starten.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }
            }
            .accessibilityHint("Nur für Studienleitung. Legt fest, ob dieses Gerät exakt das gebündelte Stimulus-Set nachspurt und sämtliches Feedback stummgeschaltet wird. Änderung wird beim nächsten App-Start wirksam.")
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))
            #endif

            // Read-only: which German voice this iPad's synthesiser
            // resolved, and the rate it speaks at. Since batch D (R-021)
            // the voice is PINNED at first launch and stamped on every row
            // and enrolment (`voiceId`); a missing pinned voice refuses the
            // session.
            //
            // Protocol r9: a study session speaks RECORDED phrases (voice
            // Kiki), so the line below names the recorded set that is
            // stamped as `voiceId`, and the system-voice readout, its
            // fault line and the re-pin control show only for a session in
            // which a live system voice can still be heard
            // (`liveSpeechReachable`). The machinery is kept, not deleted.
            VStack(alignment: .leading, spacing: 2) {
                if vm.playsRecordedPrompts {
                    Text("Aufgenommene Ansagen (in jeder Zeile als voiceId exportiert)")
                        .font(.body(FontSize.md, weight: .semibold))
                    if (vm.recordedPromptsDashboardText ?? "").hasPrefix("Kiki") {
                        Text(vm.recordedPromptsDashboardText ?? "")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.inkSoft)
                            .textSelection(.enabled)
                    } else {
                        statusLabel(vm.recordedPromptsDashboardText ?? "",
                                    systemImage: "exclamationmark.triangle.fill", tint: .red)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                } else if vm.liveSpeechReachable {
                    Text("Sprachausgabe (festgelegt, in jeder Zeile exportiert)")
                        .font(.body(FontSize.md, weight: .semibold))
                    Text(SpeechVoiceInfo.dashboardText(vm.speechVoice))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    // Recovery from a voice refusal without an uninstall (which
                    // would wipe the participant archive). Proctor area only.
                    if let fault = vm.speechVoiceFault {
                        statusLabel(fault, systemImage: "exclamationmark.triangle.fill", tint: .red)
                            .font(.caption)
                    }
                    Button("Stimme neu festlegen") { showRepinVoiceConfirm = true }
                        .buttonStyle(.bordered)
                        .disabled(!vm.canRepinSpeechVoice)
                        .accessibilityHint("Nur für Studienleitung. Verwirft die gespeicherte Stimme und legt die erste erweiterte deutsche Stimme (sonst die erste deutsche Stimme) neu fest. Die neue Stimme steht ab dann in jeder Zeile.")
                        .confirmationDialog("Stimme neu festlegen?",
                                            isPresented: $showRepinVoiceConfirm,
                                            titleVisibility: .visible) {
                            Button("Neu festlegen", role: .destructive) { vm.repinSpeechVoice() }
                            Button("Abbrechen", role: .cancel) {}
                        } message: {
                            Text("Die Kinder davor haben die bisherige Stimme gehört. Die neue Stimme wird in jeder weiteren Zeile als voiceId gespeichert.")
                        }
                    Text("Sprechtempo: \(String(format: "%.2f", SpeechRate.effective()))")
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                } else {
                    Text("Keine Sprachausgabe in dieser Sitzung")
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                }
                // R-034: warmed at launch and at every enrolment.
                if vm.recognizerAvailable == false {
                    statusLabel(vm.recognizerStatusText, systemImage: "exclamationmark.triangle.fill", tint: .red)
                        .font(.caption)
                } else {
                    Text(vm.recognizerStatusText)
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))

            Divider().padding(.vertical, 2)
            Text("Neuen Teilnehmer beginnen")
                .font(.body(FontSize.md, weight: .semibold))
            Text("Legt einen neuen Teilnehmer mit neuer ID und neuer Studienarm-Zuordnung an. Die Daten des aktuellen Kindes bleiben im Archiv und damit im Sammel-Export enthalten; ein Neustart ist nicht nötig. Für eine Strecke von Kindern am Stück: hier starten und den Sammel-Export ganz am Ende einmal ziehen.")
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
            NextParticipantControl(presentation: .alert) {
                Label("Neuer Teilnehmer", systemImage: "person.crop.circle.badge.plus")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)

            Divider().padding(.vertical, 2)
            Text("Teilnehmer wiederherstellen")
                .font(.body(FontSize.md, weight: .semibold))
            Text("Ordnet das Gerät wieder einem bereits eingeschriebenen Kind zu: die Teilnehmer-ID DIESES Kindes eingeben — aus der Zeile `# participantId=…` über seinem eigenen Block im Sammel-Export oder aus dem Einschreibungs-Block am Ende. Nicht einfach die erste Zeile der Datei: die gehört zum ältesten Kind. Nur IDs, die auf diesem Gerät archiviert oder eingeschrieben sind, werden angenommen. Das aktuelle Kind wird vorher archiviert. Studienarm und geübte Buchstaben werden so übernommen, wie sie bei der Einschreibung angewendet wurden — ein damals gesetzter Override eingeschlossen. Wirksam nach Neustart.")
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
            TextField("Teilnehmer-ID (UUID)", text: $restoreIDText)
                .textFieldStyle(.roundedBorder)
                .font(.body(FontSize.sm))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
            if let restoreError {
                statusLabel(restoreError, systemImage: "exclamationmark.triangle.fill", tint: .orange)
                    .font(.caption)
            }
            Button {
                switch vm.restoreParticipant(uuidString: restoreIDText) {
                case .restored:
                    restoreError = nil
                    showRelaunchAlert = true
                case .invalidID:
                    restoreError = "Keine gültige UUID — die ID steht in der Zeile `# participantId=…` über dem Block des Kindes im Sammel-Export."
                case .unknownID:
                    restoreError = "Diese ID ist auf diesem Gerät weder archiviert noch eingeschrieben — bitte die ID des Kindes im Sammel-Export prüfen. Es wurde nichts geändert."
                case .sealFailed(let message):
                    restoreError = message
                case .assignmentConflict(let message):
                    restoreError = message
                }
            } label: {
                Label("Teilnehmer wiederherstellen", systemImage: "person.crop.circle.badge.clock")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            .disabled(restoreIDText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            withdrawalControls

            // Absent in the study build (r27, audit 2026-11-23): stored
            // calibrations are ignored there, and "Nächstes Kind" wipes them.
            if ProctorControls.isShown(.calibrationWipe) {
            Divider().padding(.vertical, 2)
            Button(role: .destructive) {
                showClearCalibrationConfirm = true
            } label: {
                Label("Kalibrierungs-Overrides löschen", systemImage: "trash")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .confirmationDialog("Kalibrierungs-Overrides löschen?",
                                isPresented: $showClearCalibrationConfirm,
                                titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { vm.clearAllCalibrations() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Entfernt jede auf diesem Gerät gespeicherte Stroke-Kalibrierung für die aktive Schriftart. Das gebündelte Set übernimmt anschließend. Für Studien-Geräte vor dem Piloten empfohlen.")
            }
            }
        }
        // "Neuer Teilnehmer" lives in `NextParticipantControl`: it seals,
        // wipes and re-derives in place, so there is no export sheet to
        // block on and no relaunch to ask for (2026-10-01). The relaunch
        // alert below now belongs to RESTORE alone.
        .alert("Neustart erforderlich", isPresented: $showRelaunchAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            // Reached ONLY from "Teilnehmer wiederherstellen" now. That
            // path calls `markParticipantRestored()`, which blocks tracing
            // until a relaunch — unlike the "next child" path, which
            // re-derives in place. Wording corrected to match the only
            // caller; it still said "Neuer Teilnehmer angelegt".
            Text("Teilnehmer wiederhergestellt. Bitte die App jetzt vollständig schließen und neu starten, damit die wiederhergestellte Studienarm-Zuordnung aktiv wird.")
        }
        .alert("Test kann nicht starten", isPresented: Binding(
            get: { probeError != nil },
            set: { if !$0 { probeError = nil } }
        ), presenting: probeError) { _ in
            Button("OK", role: .cancel) {}
        } message: { reason in
            Text(reason)
        }
        .alert("Test trotzdem starten?", isPresented: Binding(
            get: { pendingProbe != nil },
            set: { if !$0 { pendingProbe = nil } }
        ), presenting: pendingProbe) { probe in
            Button("Trotzdem starten", role: .destructive) {
                startProbe(letter: probe.letter, kind: probe.kind)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { probe in
            Text(probe.warning)
        }
    }

    // MARK: - Withdrawal (R-060)

    /// "Teilnahme widerrufen / Daten löschen": pick one child by id, confirm,
    /// erase every record of them (`TracingViewModel.withdrawParticipant`).
    @ViewBuilder
    private var withdrawalControls: some View {
        let candidates = vm.withdrawalCandidates
        Divider().padding(.vertical, 2)
        Text(WithdrawalCopy.title)
            .font(.body(FontSize.md, weight: .semibold))
        Text(WithdrawalCopy.explanation)
            .font(.caption)
            .foregroundStyle(Color.inkSoft)
        Picker("Teilnehmer-ID", selection: $withdrawalSelection) {
            Text("Kind auswählen …").tag(UUID?.none)
            ForEach(candidates) { c in
                Text(withdrawalLabel(c)).tag(UUID?.some(c.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("withdrawalPicker")
        if let withdrawalMessage {
            statusLabel(withdrawalMessage, systemImage: "info.circle.fill", tint: .orange)
                .font(.caption)
        }
        Button(role: .destructive) {
            pendingWithdrawal = candidates.first { $0.id == withdrawalSelection }
        } label: {
            Label(WithdrawalCopy.title, systemImage: "person.crop.circle.badge.xmark")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .disabled(!candidates.contains { $0.id == withdrawalSelection })
        .accessibilityIdentifier("withdrawalButton")
        .confirmationDialog(WithdrawalCopy.confirmTitle,
                            isPresented: Binding(get: { pendingWithdrawal != nil },
                                                 set: { if !$0 { pendingWithdrawal = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingWithdrawal) { candidate in
            Button("Endgültig löschen", role: .destructive) {
                Task {
                    let outcome = await vm.withdrawParticipant(candidate.id)
                    withdrawalMessage = WithdrawalCopy.message(for: outcome)
                    if case .erased = outcome { withdrawalSelection = nil }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { candidate in
            Text(WithdrawalCopy.confirmMessage(for: candidate))
        }
    }

    private func withdrawalLabel(_ c: TracingViewModel.WithdrawalCandidate) -> String {
        var label = c.id.uuidString
        if let at = c.enrolledAt {
            label += " · " + at.formatted(date: .numeric, time: .shortened)
        }
        if c.isLive { label += " · aktuelles Kind" }
        return label
    }

    // MARK: - Phoneme coverage (phoneme-arm pilot-readiness check)

    /// Before-the-fact surface for the H5/P6 gap: which loaded letters
    /// will degrade to name audio in the phoneme arm because they carry
    /// no phoneme recording. The gap is static (a property of the bundle),
    /// so this is computed on-demand from the already-loaded assets —
    /// `vm.letters`, exactly what `activeAudioFiles` resolves — when the
    /// dashboard renders. No repo re-read, no audio-path or per-tick cost.
    /// Per-asset (case variants list separately) since routing is
    /// per-asset. Lets the researcher decide BEFORE the pilot whether the
    /// phoneme arm is valid to run.
    private var phonemeCoverageSection: some View {
        let assets    = vm.letters.sorted { $0.name < $1.name }
        let total     = assets.count
        let degrading = assets.filter { $0.phonemeAudioFiles.isEmpty }
        let covered   = total - degrading.count
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Phonem-Abdeckung (Phonem-Arm)",
                          subtitle: "Pilot-Prüfung vor dem Start: welche Buchstaben im Phonem-Arm auf Name-Audio zurückfallen")
            HStack {
                Text("Phonem-Aufnahmen vorhanden")
                Spacer()
                statusLabel("\(covered) von \(total)",
                            systemImage: degrading.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                            tint: degrading.isEmpty ? .green : .orange)
                    .font(.callout.monospacedDigit().weight(.semibold))
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

            if total == 0 {
                emptyHint("Noch keine Buchstaben geladen.")
            } else if degrading.isEmpty {
                Text("Alle geladenen Buchstaben haben Phonem-Aufnahmen — der Phonem-Arm ist vollständig.")
                    .font(.caption)
                    .foregroundStyle(Color.inkSoft)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    statusLabel("Fallen im Phonem-Arm auf Name-Audio zurück (keine Phonem-Aufnahme):",
                                systemImage: "exclamationmark.triangle.fill", tint: .orange)
                        .font(.caption.weight(.semibold))
                    Text(degrading.map(\.name).joined(separator: ", "))
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Vor dem Piloten entscheiden: Phoneme aufnehmen (H5) · Buchstaben-Set einschränken · oder als Limitation dokumentieren. Im Phonem-Arm verfälscht jeder zurückfallende Buchstabe die UV — auf Studien-Geräten still zu Name-Audio, nur im Log sichtbar.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSoft)
                }
                .padding(12)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // MARK: - Schreibmotorik

    private var schreibmotorikSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Schreibmotorik (Marquardt & Söhl, 2016)",
                          subtitle: "Mittel über alle abgeschlossenen Übungs-freeWrite-Sessions (ohne Abschlusstest)")
            if let dims = vm.dashboardSnapshot.averageWritingDimensions {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    metricTile(label: "Form (Fréchet)",
                               value: dims.form, weight: 0.40)
                    metricTile(label: "Tempo (CV²)",
                               value: dims.tempo, weight: 0.25)
                    metricTile(label: "Druck (Force-σ)",
                               value: dims.pressure, weight: 0.15)
                    metricTile(label: "Rhythmus",
                               value: dims.rhythm, weight: 0.20)
                }
                if let last = vm.lastWritingAssessment {
                    Text("Zuletzt: Form \(pct(last.formAccuracy)), Tempo \(pct(last.tempoConsistency)), Druck \(pct(last.pressureControl)), Rhythmus \(pct(last.rhythmScore)) — Gewichtetes Gesamt \(pct(last.overallScore))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.inkSoft)
                }
            } else {
                emptyHint("Noch keine freeWrite-Session abgeschlossen.")
            }
        }
    }

    // MARK: - Recognition

    private var recognitionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "KI-Erkennung",
                          subtitle: "Prediction vs. Expected je Buchstabe (letzte Stichprobe)")
            let entries = vm.allProgress
                .compactMap { (letter, p) -> (String, RecognitionSample)? in
                    guard let s = p.recognitionSamples?.last else { return nil }
                    return (letter, s)
                }
                .sorted { $0.0 < $1.0 }
            if entries.isEmpty {
                emptyHint("Noch keine Erkennungs-Daten gesammelt.")
            } else {
                VStack(spacing: 0) {
                    headerRow(["Buchstabe", "Vorhergesagt", "Konfidenz", "Korrekt"])
                    ForEach(entries, id: \.0) { letter, sample in
                        dataRow([
                            letter,
                            sample.predictedLetter,
                            String(format: "%.3f", sample.confidence),
                            sample.isCorrect ? "ja" : "nein"
                        ], correct: sample.isCorrect)
                    }
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - Condition

    private var conditionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            assignmentTallyView
            // These two count the LIVE child's phase sessions only
            // (`dashboardSnapshot` is wiped at every "Nächstes Kind"); the
            // subtitle used to claim all sessions (B5(b), 2026-11-02).
            // Absent in the study build (r27): one arm, always threePhase.
            if ProctorControls.isShown(.studyArmCounts) {
            sectionHeader(title: "Studienarm",
                          subtitle: "Phasen-Sessions des aktuellen Kindes (nicht über alle Kinder)")
            let counts = Dictionary(grouping: vm.dashboardSnapshot.phaseSessionRecords,
                                     by: { $0.condition })
                .mapValues(\.count)
            VStack(spacing: 6) {
                ForEach(ThesisCondition.allCases, id: \.self) { condition in
                    HStack {
                        Text(conditionLabel(condition))
                        Spacer()
                        Text("\(counts[condition] ?? 0) Sessions")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Color.inkSoft)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 8))
                }
            }
            }

            // Audio axis (the pilot's primary between-subjects factor) —
            // counted separately; the two axes are orthogonal.
            sectionHeader(title: "Audio-Arm",
                          subtitle: "Phasen-Sessions des aktuellen Kindes (nicht über alle Kinder)")
            let audioCounts = Dictionary(grouping: vm.dashboardSnapshot.phaseSessionRecords,
                                          by: { $0.audioCondition })
                .mapValues(\.count)
            VStack(spacing: 6) {
                ForEach(PilotAudioCondition.allCases, id: \.self) { arm in
                    HStack {
                        Text("\(arm.displayName) (\(arm.rawValue))")
                        Spacer()
                        Text("\(audioCounts[arm] ?? 0) Sessions")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Color.inkSoft)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    /// Children per audio arm and per letter group on this device (B5(b),
    /// 2026-11-02): every sealed child and every logged enrolment, once
    /// each (`TracingViewModel.assignmentTally`). Allocation is
    /// `uuid % 3`, not balanced by construction; this is what lets the
    /// proctor see the imbalance and steer with an override.
    private var assignmentTallyView: some View {
        let tally = vm.assignmentTally
        return VStack(alignment: .leading, spacing: 6) {
            sectionHeader(title: "Zuweisung je Kind",
                          subtitle: "\(tally.children) Kinder auf diesem Gerät (Archiv + Einschreibungen), je Kind einmal gezählt")
            ForEach(PilotAudioCondition.allCases, id: \.self) { arm in
                tallyRow("\(arm.displayName) (\(arm.rawValue))", tally.arms[arm] ?? 0)
            }
            if tally.unknownArm > 0 {
                tallyRow("Arm unbekannt", tally.unknownArm)
            }
            ForEach(tally.subsets.keys.sorted(), id: \.self) { subset in
                tallyRow("Buchstaben \(subset)", tally.subsets[subset] ?? 0)
            }
            if tally.unknownSubset > 0 {
                tallyRow("Buchstaben unbekannt", tally.unknownSubset)
            }
        }
    }

    private func tallyRow(_ label: String, _ count: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("\(count) Kinder")
                .font(.callout.monospacedDigit())
                .foregroundStyle(Color.inkSoft)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Final test (protocol r27)

    /// The closing part of a session, described once and read-only. It
    /// replaces the five probe buttons and their Vortest / Post-Test /
    /// Nachtest texts: there is nothing for the proctor to start.
    private var finalTestSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Abschlusstest",
                          subtitle: "Die drei geübten Buchstaben, in Trainingsreihenfolge, nach der Pause")
            Text(ResearchStatus.finalTestDescription)
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
            Text(ResearchStatus.finalTestLine(pauseSeconds: vm.pauseSecondsSetting,
                                              glimpseSeconds: vm.glimpseSecondsSetting)
                 + " (in dieser Sitzung; Einstellungen → Abschlusstest)")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        }
    }

    // MARK: - Post-test (H6)

    /// Reachability for the post-test on all five study letters (protocol
    /// r12, David 2026-10-21, "Cold probe for all"; H6 built it for the
    /// two UNTRAINED letters only, which have no other entry point —
    /// `visibleLetterNames` filters them out of the practice pool).
    /// Tapping one starts a single COLD, sound-off `freeWrite` pass (see
    /// `startPostTest(letter:)`) and leaves the parent area so the child
    /// sees the tracing canvas directly.
    /// The study letters this SESSION did not train. Empty when the
    /// session trained all five (the `allFiveLetters` comparison switch),
    /// which the section below states instead of claiming a
    /// trained/untrained contrast.
    #if !STUDY_BUILD
    private var untrainedForThisSession: Set<String> {
        vm.effectiveTrainedSubset.untrainedLetters
    }

    private var postTestSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Three cold probes (2026-09-04): pretest, post-test (all five
            // since r12, 2026-10-21) and delayed test on all five study
            // letters. Each opens the letter directly in the freeWrite
            // phase — no demonstration, no scaffolding, audio off (r12),
            // letter not shown — and tags the row with its kind (`probe`
            // column).
            sectionHeader(title: "Vortest (alle fünf Buchstaben, vor dem Training)",
                          subtitle: "Einmaliger, kalter Schreibversuch je Buchstabe — Kovariate der Analyse")
            probeButtons(kind: .pretest, letters: TrainedLetterSubset.studyLetters)

            sectionHeader(title: "Post-Test (alle fünf Buchstaben, nach dem Training)",
                          subtitle: "Einmaliger, kalter Schreibversuch je Buchstabe ohne Ton — kein Vorführen, kein Nachspuren")
            // Reads the SESSION's untrained set, not the assignment axis
            // (2026-09-17). Under the `allFiveLetters` comparison switch
            // the assignment still names a 3-subset while the child
            // trained all five, so this section used to print "Diese 2
            // Buchstaben hat das Kind NICHT geübt" and offer exactly
            // those two trained letters as the untrained probe. The
            // count and the buttons now come from the same set the
            // export stamps.
            if untrainedForThisSession.isEmpty {
                Text("In dieser Sitzung wurden ALLE FÜNF Buchstaben geübt (Vergleichseinstellung „Alle fünf Buchstaben üben“). Es gibt damit keinen ungeübten Buchstaben: der Vergleich geübt/ungeübt, auf dem die Auswertung aufbaut, ist in dieser Konfiguration nicht verfügbar. Die Daten dieser Sitzung sind ein Vergleichslauf — die Spalte „trainedSubset“ weist sie als „AFILM“ aus, nicht als 3er-Teilmenge.")
                    .font(.caption)
                    .foregroundStyle(Color.inkSoft)
            } else {
                Text("Ungeübt: \(untrainedForThisSession.sorted().joined(separator: ", ")). Ein Antippen startet direkt einen einzigen freien Schreibversuch ohne Ton — Anschauen- und Nachspuren-Phase werden übersprungen, da sie selbst bereits Übung wären. Die Selbst-schreiben-Phase des letzten Trainingsdurchgangs ist Übung, nicht der Post-Test.")
                    .font(.caption)
                    .foregroundStyle(Color.inkSoft)
            }
            probeButtons(kind: .posttest, letters: TrainedLetterSubset.studyLetters)

            sectionHeader(title: "Nachtest (verzögert, alle fünf Buchstaben)",
                          subtitle: "Wochen später, auf dem wiederhergestellten Teilnehmer (siehe „Teilnehmer wiederherstellen“)")
            probeButtons(kind: .delayed, letters: TrainedLetterSubset.studyLetters)
        }
    }
    #endif

    private func startProbe(letter: String, kind: StudyProbe) {
        if let reason = vm.startColdProbe(letter: letter, kind: kind) {
            probeError = reason
        } else {
            onLeaveParentArea()
            // Belt-and-braces: dismisses this detail column if
            // that alone is ever sufficient. A no-op otherwise.
            dismiss()
        }
    }

    #if !STUDY_BUILD
    /// One button per letter for a cold probe of `kind`; each opens the
    /// letter directly in freeWrite and leaves the parent area.
    private func probeButtons(kind: StudyProbe, letters: [String]) -> some View {
        VStack(spacing: 8) {
            ForEach(letters, id: \.self) { letter in
                Button {
                    if let warning = vm.probeWarning(letter: letter, kind: kind) {
                        pendingProbe = PendingProbe(letter: letter, kind: kind, warning: warning)
                    } else {
                        startProbe(letter: letter, kind: kind)
                    }
                } label: {
                    Label("\(kind.displayName) starten: \(letter)", systemImage: "pencil.and.outline")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
    #endif

    // MARK: - Scheduler

    @ViewBuilder
    private var schedulerSection: some View {
        // Absent in the study build (r27): the scheduler's proxy is never fed
        // in a study session, and `r = +0.000` read as a green check.
        if ProctorControls.isShown(.spacedRepetitionSection) {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Spaced-Repetition-Effizienz",
                          subtitle: "Pearson-Korrelation Priorität ↔ Lernfortschritt")
            let proxy = vm.dashboardSnapshot.schedulerEffectivenessProxy
            HStack {
                Text("Effektivitäts-Proxy")
                Spacer()
                statusLabel(String(format: "r = %+.3f", proxy),
                            systemImage: proxy >= 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                            tint: proxy >= 0 ? .green : .orange)
                    .font(.callout.monospacedDigit())
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            Text("Positive Werte: Scheduler priorisiert korrekt schwächere Buchstaben. Werte um 0 deuten an, dass Empfehlungen keine systematische Wirkung zeigen.")
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
        }
        }
    }

    // MARK: - Per-phase records

    private var phaseRecordsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Phasen-Sessions (letzte 20)",
                          subtitle: "Roh-Daten der letzten Trainings-Schritte")
            let recent = Array(vm.dashboardSnapshot.phaseSessionRecords.suffix(20).reversed())
            if recent.isEmpty {
                emptyHint("Noch keine Phasen-Sessions abgeschlossen.")
            } else {
                VStack(spacing: 0) {
                    headerRow(["Buchstabe", "Phase", "Probe", "Wertung", "Form", "Tempo", "Druck", "Rhythmus"])
                    ForEach(Array(recent.enumerated()), id: \.offset) { _, rec in
                        dataRow([
                            rec.letter,
                            rec.phase,
                            PhaseRowPresentation.probeCell(rec),
                            String(format: "%.2f", rec.score),
                            rec.formAccuracy.map     { String(format: "%.2f", $0) } ?? "—",
                            rec.tempoConsistency.map { String(format: "%.2f", $0) } ?? "—",
                            rec.pressureControl.map  { String(format: "%.2f", $0) } ?? "—",
                            rec.rhythmScore.map      { String(format: "%.2f", $0) } ?? "—"
                        ], correct: nil)
                    }
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - Letter aggregate

    private var letterTableSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Buchstaben-Aggregate",
                          subtitle: "Sessions, Genauigkeit, Erkennungs-Mittel")
            let stats = vm.dashboardSnapshot.letterStats.values
                .sorted { $0.letter < $1.letter }
            if stats.isEmpty {
                emptyHint("Noch keine Sitzungs-Daten.")
            } else {
                VStack(spacing: 0) {
                    headerRow(["Buchstabe", "Sitzungen", "Ø Genauigkeit", "Trend", "KI Ø"])
                    ForEach(stats, id: \.letter) { stat in
                        let recAcc = vm.progress(for: stat.letter).recognitionAccuracy ?? []
                        let recAvg = recAcc.isEmpty ? "—" : String(format: "%.2f", recAcc.reduce(0, +) / Double(recAcc.count))
                        dataRow([
                            stat.letter,
                            "\(stat.accuracySamples.count)",
                            String(format: "%.2f", stat.averageAccuracy),
                            String(format: "%+.3f", stat.trend),
                            recAvg
                        ], correct: nil)
                    }
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - Helpers

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body(FontSize.md, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(Color.inkSoft)
        }
    }

    private func metricTile(label: String, value: Double, weight: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.inkSoft)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: "%.3f", value))
                    .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                Text("(× \(String(format: "%.2f", weight)))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private func headerRow(_ cells: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, c in
                Text(c)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.tertiarySystemBackground))
    }

    private func dataRow(_ cells: [String], correct: Bool?) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, c in
                Text(c)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(rowBackground(correct: correct))
    }

    private func rowBackground(correct: Bool?) -> Color {
        guard let correct else { return Color.clear }
        return correct ? Color.green.opacity(0.10) : Color.orange.opacity(0.12)
    }

    /// A status line the proctor has to be able to READ: the icon carries
    /// the colour, the words are ink. As text, system orange, green and red
    /// on this screen's cards measure about 2 to 1 to 3.5 to 1 (design audit
    /// 2026-11-10, finding 3), under the 4.5 to 1 a caption needs. The icon's
    /// shape says warning or fine without the colour.
    private func statusLabel(_ text: String, systemImage: String, tint: Color) -> some View {
        Label {
            Text(text).foregroundStyle(Color.ink)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint)
        }
    }

    private func emptyHint(_ message: String) -> some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(Color.inkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private func pct(_ value: CGFloat) -> String {
        String(format: "%.3f", value)
    }

    private func conditionLabel(_ c: ThesisCondition?) -> String {
        switch c {
        case .threePhase: return "threePhase (3 Phasen)"
        case .guidedOnly: return "guidedOnly"
        case .control:    return "control"
        case .none:       return "—"
        }
    }
}
