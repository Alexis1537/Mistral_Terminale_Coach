import SwiftUI
import UserNotifications

struct PlanningView: View {
    @Environment(AppStore.self) var store: AppStore
    private struct DaySelection: Identifiable { let id: Int }
    @State private var editDay: DaySelection?
    @State private var notifMessage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                Text("Planning").displayFont(19, .bold)
            }
            .card()

            if let plan = store.planning[weekday0Based()], let type = TYPES[plan.type] {
                Text("Aujourd'hui : \(type) à \(plan.heure) — n'oublie pas !")
                    .font(.system(size: 16, weight: .bold))
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0xefe7fd))
                    .cornerRadius(16)
                    .padding(.bottom, 16)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Ton planning HLP (chaque semaine)").font(.system(size: 17, weight: .bold))
                Text("Touche un jour pour choisir quoi y faire : « méthode » (quiz, fiches) jusqu'à janvier, entraînement ensuite. Un jour non choisi = jour off.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 10) {
                    ForEach(0..<7) { wd in
                        let plan = store.planning[wd]
                        Button {
                            editDay = DaySelection(id: wd)
                        } label: {
                            VStack(spacing: 4) {
                                Text(JOURS_COURTS[wd].uppercased())
                                    .font(.caption)
                                    .foregroundColor(plan != nil ? .white : AppTheme.muted)
                                Text(plan.map { TYPES_SHORT[$0.type] ?? $0.type } ?? "off")
                                    .displayFont(16, .bold)
                                    .foregroundColor(plan != nil ? .white : AppTheme.ink)
                                Text(plan?.heure ?? "")
                                    .font(.caption2)
                                    .foregroundColor(plan != nil ? .white.opacity(0.9) : AppTheme.muted)
                            }
                            .frame(width: 72, height: 96)
                            .background(plan != nil ? AppTheme.accent : Color.white)
                            .cornerRadius(999)
                            .overlay(RoundedRectangle(cornerRadius: 999).stroke(plan != nil ? AppTheme.accent : AppTheme.line, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 10) {
                    Button("Activer les rappels") { activerRappels() }.secondaryButton()
                }
                if !notifMessage.isEmpty {
                    Text(notifMessage).font(.footnote).foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Thème d'étude en cours").font(.system(size: 17, weight: .bold))
                Picker("Entrée du programme", selection: Binding(
                    get: { store.settings.theme },
                    set: { store.settings.theme = $0; store.saveSettings() }
                )) {
                    ForEach(THEMES, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                Text("Sujets d'entraînement du bac indexés (fichiers dans annales/, jamais publiés) :")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                let sujets = SUJETS.filter { $0.entree == store.settings.theme }
                if sujets.isEmpty {
                    Text("Aucun sujet indexé pour cette entrée pour l'instant.").font(.footnote).foregroundColor(AppTheme.muted)
                } else {
                    ForEach(sujets) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(s.annee) — \(s.auteur)").font(.subheadline).fontWeight(.semibold)
                            Text("Interprétation : \(s.interp)").font(.footnote)
                            Text("Essai : \(s.essai)").font(.footnote)
                        }
                        .padding(10)
                        .background(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.line, lineWidth: 1))
                        .cornerRadius(12)
                    }
                }
            }
            .card()
        }
        .sheet(item: $editDay) { sel in
            DayEditorView(weekday: sel.id)
                .environment(store)
        }
    }

    func activerRappels() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                guard granted else {
                    notifMessage = "Rappels refusés — on te le dira dans l'app (bannière)."
                    return
                }
                center.removeAllPendingNotificationRequests()
                for (wd, plan) in store.planning {
                    var comps = DateComponents()
                    comps.weekday = wd + 1
                    let parts = plan.heure.split(separator: ":")
                    comps.hour = Int(parts.first.map { String($0) } ?? "18")
                    comps.minute = Int(parts.count > 1 ? String(parts[1]) : "0")
                    let content = UNMutableNotificationContent()
                    content.title = "Coach HLP"
                    content.body = "N'oublie pas : aujourd'hui \(TYPES[plan.type] ?? plan.type) à \(plan.heure) !"
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let request = UNNotificationRequest(identifier: "coach-hlp-\(wd)", content: content, trigger: trigger)
                    center.add(request)
                }
                notifMessage = "Rappels activés."
            }
        }
    }
}

struct DayEditorView: View {
    @Environment(AppStore.self) var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let weekday: Int

    @State private var heure: Date = Date()
    @State private var type = "methode"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(JOURS[weekday])s").displayFont(20, .bold)
            Text("Heure du bloc").foregroundColor(AppTheme.muted).font(.subheadline)
            DatePicker("Heure", selection: $heure, displayedComponents: .hourAndMinute)
                .labelsHidden()
            Text("Quoi faire ce jour-là ?").foregroundColor(AppTheme.muted).font(.subheadline)
            Picker("Type", selection: $type) {
                Text("Méthode").tag("methode")
                Text("Brouillon").tag("brouillon")
                Text("Devoir").tag("devoir")
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Button("Enregistrer") {
                    store.planning[weekday] = DayPlan(heure: heureString(heure), type: type)
                    store.savePlanning()
                    store.completeOnboarding()
                    dismiss()
                }
                .primaryButton()
                Button("Jour off") {
                    store.planning.removeValue(forKey: weekday)
                    store.savePlanning()
                    dismiss()
                }
                .secondaryButton()
                Button("Annuler", role: .cancel) { dismiss() }
            }
        }
        .padding(24)
        .frame(width: 380)
        .onAppear {
            if let plan = store.planning[weekday] {
                heure = dateFromHeure(plan.heure)
                type = plan.type
            }
        }
    }
}
