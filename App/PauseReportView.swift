import SwiftUI
import SwimInstructorCore

/// Pause melden (krank, verletzt, Urlaub). Ihre Tage heißen im Plan wie der Grund ("Krank") und haben kein Training; in
/// der Pause stimmt der Coach nichts neu ab und schickt keine Mitteilung zum Training. Erst am Tag danach plant er neu.
/// Ab 7 Tagen schreibt die App den Gesamtplan außer der Reihe fort (nach Krankheit oder Verletzung erst nach dem Ende):
/// Er steigt danach vom Ist aus wieder ein, statt dort weiterzumachen, wo er vor der Pause stand.
struct PauseReportView: View {
    @EnvironmentObject private var todayLoader: MultiSportTodayLoader
    @EnvironmentObject private var reviewRunner: MacroReviewRunner
    @EnvironmentObject private var weekLoader: MultiSportWeekLoader
    @EnvironmentObject private var coach: BackgroundCoach
    @Environment(\.dismiss) private var dismiss

    private let store: PauseReportStoring

    @State private var kind = PauseReport.Kind.sick
    @State private var from = Date()
    @State private var isOngoing = true
    @State private var to = Date()
    @State private var existing: PauseReport?

    init(store: PauseReportStoring = UserDefaultsPauseReportStore()) {
        self.store = store
    }

    private var draft: PauseReport {
        PauseReport(
            kind: kind,
            from: PlanFormatting.isoDay(from),
            to: isOngoing ? nil : PlanFormatting.isoDay(to),
            reportedAt: Date()
        )
    }

    var body: some View {
        Form {
            Group {
                Section {
                    Picker("Grund", selection: $kind) {
                        ForEach(PauseReport.Kind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    DatePicker("Ab", selection: $from, displayedComponents: .date)
                    Toggle("Dauert noch an", isOn: $isOngoing)
                    if !isOngoing {
                        DatePicker("Bis einschließlich", selection: $to, in: from..., displayedComponents: .date)
                    }
                } footer: {
                    Text(footer)
                }

                Section {
                    Button("Pause melden") { save() }
                        .disabled(draft.problem != nil)
                    if let problem = draft.problem {
                        Text(problem).font(.footnote).foregroundStyle(.red)
                    }
                }

                if let existing {
                    Section("Zuletzt gemeldet") {
                        LabeledContent(existing.kind.title, value: period(existing))
                        Button("Meldung löschen", role: .destructive) {
                            store.setReport(nil)
                            self.existing = nil
                            // Die Tage der Pause bekommen ihr Training zurück, und der Coach plant ab heute neu.
                            applyChange()
                        }
                    }
                }
            }
            .cardRows()
        }
        .themedList()
        .navigationTitle("Pause melden")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { existing = store.report() }
    }

    private var footer: String {
        let pause = draft.waitsForItsEnd
            ? String(localized: "Bis zum Ende der Pause plant dein Coach kein Training und schickt keine Mitteilungen zum Training. Danach stellt er deinen Plan neu auf und steigt locker wieder ein.")
            : String(localized: "Bis zum Ende der Pause plant dein Coach kein Training und schickt keine Mitteilungen zum Training. Danach stellt er deinen Plan neu auf.")
        guard draft.triggersReview() else { return pause }
        let review = draft.waitsForItsEnd
            ? String(localized: "Ab \(PauseReport.reviewDays) Tagen schreibt die App danach auch den Gesamtplan fort.")
            : String(localized: "Ab \(PauseReport.reviewDays) Tagen schreibt die App den Gesamtplan gleich fort. Das dauert ein bis drei Minuten, danach kommt eine Mitteilung.")
        return pause + " " + review
    }

    private func period(_ report: PauseReport) -> String {
        let from = PlanFormatting.germanDate(report.from)
        if let to = report.to { return String(localized: "\(from) bis \(PlanFormatting.germanDate(to))") }
        return String(localized: "seit \(from)")
    }

    private func save() {
        let report = draft
        store.setReport(report)
        existing = store.report()
        // Die Tage der Pause werden im Plan zu Tagen ohne Training ("Krank").
        applyChange()
        // Nach Krankheit oder Verletzung erst, wenn sie vorbei ist (prüft der Runner selbst).
        if let reading = todayLoader.reading {
            reviewRunner.startIfDue(reading: reading)
        }
        dismiss()
    }

    /// Pause eintragen, Mitteilungen zurücknehmen und Heute nachziehen: In der Pause ohne Anfrage ein Tag ohne
    /// Training; ist heute wieder ein normaler Tag (Pause früher beendet oder gelöscht), stimmt der Coach die nächsten
    /// Tage neu ab, bevor er den Plan für heute schreibt.
    private func applyChange() {
        weekLoader.syncPause()
        coach.pauseChanged()
        Task { await todayLoader.refreshIfNeeded() }
    }
}
