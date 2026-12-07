// ResearchExportPreparation.swift
// What the research export screen (`ExportCenterView`) runs when the
// proctor taps an export button (B4, B22; protocol r16). A view cannot be
// tested, so the screen's whole action lives here. Kept out of
// TracingViewModel.swift on purpose: it only calls the coordinator entry
// point the background and navigation paths already use.

import Foundation

extension TracingViewModel {
    /// Records the live child's finished-but-unscored free-writing trial
    /// before an export is built (B22, round-2 VERIFY-14). Opening the
    /// parent area holds the 2.0 s quiet window (`beginInterruption`), so a
    /// proctor who exported right after the last child lifted the pen got a
    /// file without that trial. The row is written `finalizedBy: "export"`.
    /// Study mode only, and a no-op unless such a production is pending
    /// (the same guard the background path applies). Returns true when a
    /// trial was recorded.
    @discardableResult
    func finalizeHeldTrialForExport() -> Bool {
        phaseTransitions.finalizeFinishedFreeWriteIfPending(finalizedBy: .export)
    }

    /// The combined research export the parent area shares: the held
    /// trial is recorded first (B22), then every participant, every
    /// enrolment, a `# setAside=` line for each archive file that could
    /// not be loaded (B4), and the `# withdrawals=` counts (R-060; per arm from r38, R-133). The held trial and the export's content
    /// are fixed on the main actor before the first suspension; the JSON
    /// encode and the file writes run off it (R-086).
    func makeResearchExport(format: DashboardExportFormat,
                            locations: ExportFileRetention.Locations = .live) async throws(ExportError) -> URL {
        finalizeHeldTrialForExport()
        return try await ParentDashboardExporter.combinedExportForSharingOffMain(
            participants: allParticipantExportSources,
            enrolments: enrolmentRecords,
            setAside: participantArchive.setAsideArchiveFiles,
            // R-060/R-133: how many children were withdrawn and erased, per arm.
            withdrawals: withdrawalTally.withdrawalCounts,
            format: format,
            locations: locations)
    }
}
