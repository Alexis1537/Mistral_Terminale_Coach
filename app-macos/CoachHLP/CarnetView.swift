import SwiftUI
#if os(macOS)
import AppKit
#endif

struct CarnetView: View {
    @Environment(AppStore.self) var store: AppStore
    @State private var showClear = false
    @State private var exportMessage = ""
    @State private var onlyActiveSubject = true

    var scopedSessions: [SessionEntry] {
        onlyActiveSubject ? store.activeSessions : store.sessions
    }

    var sessionsTries: [SessionEntry] {
        scopedSessions.sorted { $0.date > $1.date }
    }

    var notes: [Double] {
        scopedSessions.compactMap { $0.note }
    }

    var moyenne: Double? {
        guard !notes.isEmpty else { return nil }
        return notes.reduce(0, +) / Double(notes.count)
    }

    var body: some View {
        let subject = store.settings.activeSubject
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    CatMascotView(size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text("Carnet de bord").displayFont(19, .bold)
                            if onlyActiveSubject {
                                SubjectBadgePill(subject: subject)
                            }
                        }
                        Text(onlyActiveSubject
                             ? "Ton journal de progression \(subject.fullTitle) : chaque session de 45 min terminée (objectif, note et bilan) s'enregistre ici pour suivre ton avancée vers 14/20."
                             : "Toutes tes sessions de 45 min enregistrées (HLP et Philosophie réunies).")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                SlidingPillSwitch(
                    options: [
                        SlidingPillOption(
                            value: true,
                            label: subject.modeLabel,
                            icon: subject.icon,
                            gradient: subject == .philo
                                ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                                : [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
                        ),
                        SlidingPillOption(value: false, label: "Toutes les matières (\(store.sessions.count))")
                    ],
                    selection: $onlyActiveSubject,
                    compact: true
                )
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    stat("\(scopedSessions.count)", "sessions")
                    stat(moyenne.map { String(format: "%.1f/20", $0) } ?? "—", "moyenne des notes")
                    stat(notes.isEmpty ? "—" : String(format: "%g/20", notes.max() ?? 0), "meilleure note")
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(AppTheme.line)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(AppTheme.ok)
                            .frame(width: geo.size.width * CGFloat((moyenne ?? 0) / 20.0))
                        Rectangle()
                            .fill(AppTheme.warn)
                            .frame(width: 3, height: 22)
                            .offset(x: geo.size.width * 0.70 - 1.5, y: -5)
                    }
                    .frame(height: 12)
                }
                .frame(height: 12)
                Text("Barre verte : moyenne actuelle. Repère rouge : objectif 14/20.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)

                if sessionsTries.isEmpty {
                    Text("Aucune session enregistrée pour l'instant. Lance un bloc de 45 min dans l'onglet « Session » !")
                        .foregroundColor(AppTheme.muted)
                        .padding(.vertical, 8)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(sessionsTries) { s in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    SubjectBadgePill(subject: s.subject)
                                    Text(dateHeureFormatter.string(from: s.date))
                                        .font(.footnote)
                                        .foregroundColor(AppTheme.muted)
                                    Text(s.competence)
                                        .font(.footnote)
                                        .fontWeight(.semibold)
                                        .foregroundColor(AppTheme.accent)
                                    Spacer()
                                    Text(s.note.map { "\($0)/20" } ?? "—")
                                        .font(.footnote)
                                        .fontWeight(.bold)
                                }
                                if !s.objectif.isEmpty {
                                    Text("Objectif : \(s.objectif)").font(.footnote)
                                }
                                if !s.bilan.isEmpty {
                                    Text("Bilan : \(s.bilan)").font(.footnote).foregroundColor(AppTheme.muted)
                                }
                            }
                            .padding(10)
                            .background(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.line, lineWidth: 1))
                            .cornerRadius(12)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button("Exporter (JSON)") { exporter() }.secondaryButton()
                    Button("Tout effacer") { showClear = true }.dangerButton()
                }
                if !exportMessage.isEmpty {
                    Text(exportMessage).font(.footnote).foregroundColor(AppTheme.ok)
                }
            }
            .card()
        }
        .alert("Effacer tout le carnet de bord sur cet appareil ?", isPresented: $showClear) {
            Button("Annuler", role: .cancel) {}
            Button("Effacer", role: .destructive) { store.clearSessions() }
        } message: {
            Text("Cette action est définitive. Pense à exporter en JSON avant.")
        }
    }

    func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).displayFont(22, .bold)
            Text(label).font(.caption).foregroundColor(AppTheme.muted)
        }
        .padding(10)
        .frame(minWidth: 110, alignment: .leading)
        .background(AppTheme.accentSoft)
        .cornerRadius(12)
    }

    func exporter() {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "carnet-coach-hlp.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.exportCarnetJSON().write(to: url)
                exportMessage = "Exporté : \(url.lastPathComponent)"
            } catch {
                exportMessage = "Erreur d'export : \(error.localizedDescription)"
            }
        }
        #else
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("carnet-coach-hlp.json")
        do {
            try store.exportCarnetJSON().write(to: url)
            exportMessage = "Exporté dans Documents : carnet-coach-hlp.json"
        } catch {
            exportMessage = "Erreur d'export : \(error.localizedDescription)"
        }
        #endif
    }
}
