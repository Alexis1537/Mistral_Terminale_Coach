import SwiftUI
import Combine
import Observation

@Observable
final class SessionTimer {
    var phaseIndex = 0
    var remaining = Phase.allCases[0].duree
    var running = false
    private var cancellable: AnyCancellable?

    var phase: Phase { Phase.allCases[phaseIndex] }
    var progress: Double {
        Double(phase.duree - remaining) / Double(phase.duree)
    }
    /// Vrai quand le bloc a atteint sa dernière phase (Bilan) : c'est le moment
    /// où la récompense de fin de session peut s'afficher (F12).
    var blocTermine: Bool { phase == .bilan }

    func toggle() {
        running ? pause() : start()
    }

    func start() {
        guard !running else { return }
        running = true
        cancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.tick() }
    }

    func pause() {
        running = false
        cancellable?.cancel()
        cancellable = nil
    }

    func next() {
        pause()
        if phaseIndex < Phase.allCases.count - 1 { phaseIndex += 1 }
        remaining = phase.duree
    }

    func selectPhase(_ index: Int) {
        guard Phase.allCases.indices.contains(index) else { return }
        pause()
        phaseIndex = index
        remaining = phase.duree
    }

    func reset() {
        pause()
        phaseIndex = 0
        remaining = Phase.allCases[0].duree
    }

    private func tick() {
        if remaining > 0 { remaining -= 1 }
        if remaining <= 0 {
            if phaseIndex < Phase.allCases.count - 1 {
                phaseIndex += 1
                remaining = phase.duree
            } else {
                remaining = 0
                pause()
            }
        }
    }
}

struct SessionView: View {
    @Environment(AppStore.self) var store: AppStore
    var navigate: (Onglet) -> Void
    @State private var timer = SessionTimer()
    @State private var objectif = ""
    @State private var competence = COMPETENCES[0]
    @State private var mode = "texte"
    @State private var bilan = ""
    @State private var note = ""
    @State private var saveMessage = ""

    var joursBac: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: BAC_DATE).day ?? 0)
    }

    var todayPlan: DayPlan? {
        store.planning[weekday0Based()]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    CatMascotView(size: 84)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Bonjour, rêveuse !")
                            .displayFont(26, .bold)
                        Text(todayThemeSubtitle)
                            .foregroundColor(AppTheme.muted)
                        HStack {
                            Image(systemName: "graduationcap")
                            Text("\(joursBac) jours avant le bac")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundColor(AppTheme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(hex: 0xefe7fd))
                        .cornerRadius(999)
                    }
                    Button {
                        store.openWidget(.coach)
                        navigate(.accueil)
                    } label: {
                        Label("Discuter avec mon coach", systemImage: "mic.fill")
                            .displayFont(16, .bold)
                    }
                    .primaryButton()
                    .padding(.top, 10)
                    Spacer()
                }
            }
            .card()

            if let plan = todayPlan, let type = TYPES[plan.type] {
                Text("Aujourd'hui : \(type) à \(plan.heure) — n'oublie pas !")
                    .font(.system(size: 16, weight: .bold))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xefe7fd))
                    .cornerRadius(16)
                    .padding(.bottom, 16)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Mise en route").displayFont(19, .bold)
                Text("Objectif de ce bloc (une phrase)").foregroundColor(AppTheme.muted).font(.subheadline)
                TextField("Ex. : trouver une problématique originale", text: $objectif)
                    .textFieldStyle(.roundedBorder)
                Text("Compétence travaillée aujourd'hui").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("Compétence", selection: $competence) {
                    ForEach(COMPETENCES, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                Text("Aujourd'hui, tu préfères…").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("Mode", selection: $mode) {
                    Text("Écrire").tag("texte")
                    Text("Parler").tag("vocal")
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, _ in
                    store.settings.mode = mode
                    store.saveSettings()
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Phase \(timer.phaseIndex + 1)/\(Phase.allCases.count) — \(timer.phase.nom)")
                    .font(.system(size: 17, weight: .bold))
                Text(fmtTime(timer.remaining))
                    .displayFont(56, .bold)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                ProgressView(value: timer.progress)
                    .tint(AppTheme.accent)
                    .frame(height: 10)
                Text(timer.phase.desc)
                    .foregroundColor(AppTheme.muted)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    Button(timer.running ? "Pause" : (timer.remaining == timer.phase.duree ? "Démarrer" : "Reprendre")) {
                        timer.toggle()
                    }
                    .primaryButton(AppTheme.ok, dark: Color(hex: 0x4a7038))
                    Button("Phase suivante") { timer.next() }.secondaryButton()
                    Button("Recommencer") { timer.reset() }.secondaryButton()
                }
                Text("Pendant la phase Production, passe dans l'onglet « Coach » : il vérifie ton travail sans jamais rédiger à ta place.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Bilan de la session").displayFont(19, .bold)
                Text("Ce que je retiens (une phrase)").foregroundColor(AppTheme.muted).font(.subheadline)
                TextEditor(text: $bilan)
                    .frame(minHeight: 70)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.line, lineWidth: 1))
                Text("Note du devoir travaillé (sur 20, si tu en as une)").foregroundColor(AppTheme.muted).font(.subheadline)
                TextField("ex. 10.5", text: $note)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                Button("Enregistrer dans le carnet de bord") {
                    let parsed = Double(note.replacingOccurrences(of: ",", with: "."))
                    store.addSession(
                        objectif: objectif, competence: competence, note: parsed, bilan: bilan,
                        blocTermine: timer.blocTermine
                    )
                    saveMessage = "Session enregistrée. Bravo pour ce bloc !"
                    objectif = ""
                    bilan = ""
                    note = ""
                }
                .primaryButton()
                if !saveMessage.isEmpty {
                    Text(saveMessage).foregroundColor(AppTheme.ok).font(.footnote)
                }
            }
            .card()
        }
        .onAppear {
            mode = store.settings.mode
        }
    }

    var todayThemeSubtitle: String {
        "Aujourd'hui : thème « \(store.settings.theme) » — prêt pour ton bloc de 45 min ?"
    }
}
