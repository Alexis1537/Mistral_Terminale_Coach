import SwiftUI
import UserNotifications

/// Écran d'Accueil en grille Bento (Apple Santé × 21st.dev, issues #53 & #54) :
/// réunit « Observation du coach », Progression vers 14/20 (Carnet), Planning de la semaine,
/// Récents dans le Coach et lanceur rapide Bloc 45 min sur une seule vue claire.
struct HomeBentoView: View {
    @Environment(AppStore.self) var store: AppStore
    let navigate: (Onglet) -> Void

    private struct DaySelection: Identifiable { let id: Int }
    @State private var editDay: DaySelection?
    @State private var showCarnetSheet = false
    @State private var notifStatus = ""

    private var todayPlan: DayPlan? {
        store.planning[weekday0Based()]
    }

    private var todaySubtitle: String {
        let jour = JOURS[weekday0Based()]
        if let plan = todayPlan, let label = TYPES[plan.type] {
            return "\(jour) · Séance \(label) prévue à \(plan.heure)"
        }
        return "\(jour) · Journée libre — touche un jour dans ton planning pour planifier"
    }

    private var allGrades: [(date: Date, grade: Double, label: String)] {
        store.allProgressionGrades
    }

    private var averageGrade: Double? {
        guard !allGrades.isEmpty else { return nil }
        return allGrades.map(\.grade).reduce(0, +) / Double(allGrades.count)
    }

    private var bestGrade: Double? {
        allGrades.map(\.grade).max()
    }

    private var completedChecklistCount: Int {
        store.checklist.filter { $0 }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if store.needsOnboarding {
                    onboardingBanner
                }

                greetingHeader

                // Ligne 1 : Observation du coach (60 %) + Progression vers 14/20 (40 %)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        observationTile
                            .frame(maxWidth: .infinity)
                            .layoutPriority(1.45)
                        progressionTile
                            .frame(width: 315)
                    }
                    VStack(spacing: 16) {
                        observationTile
                        progressionTile
                    }
                }

                // Ligne 2 : Planning de la semaine + Récents dans le Coach + Bloc 45 min
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        planningTile
                            .frame(maxWidth: .infinity)
                        recentCoachTile
                            .frame(width: 285)
                        sessionLauncherTile
                            .frame(width: 225)
                    }
                    VStack(spacing: 16) {
                        planningTile
                        HStack(alignment: .top, spacing: 16) {
                            recentCoachTile
                            sessionLauncherTile
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1120)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showCarnetSheet) {
            NavigationStack {
                ScrollView {
                    CarnetView()
                        .padding(20)
                }
                .background(
                    LinearGradient(
                        colors: [AppTheme.bgTop, AppTheme.bgMid, AppTheme.bgBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fermer") { showCarnetSheet = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 680, minHeight: 540)
            #endif
        }
        .sheet(item: $editDay) { sel in
            BentoDayEditSheet(weekday: sel.id)
                .environment(store)
        }
    }

    // MARK: - Bandeau d'onboarding doux (si planning encore vide)

    private var onboardingBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundColor(AppTheme.accentDark)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bienvenue sur Coach HLP !")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                Text("Touche 2 ou 3 jours dans ton Planning ci-dessous pour régler ton rythme hebdomadaire et activer tes rappels.")
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
            }
            Spacer()
            Button("Plus tard") {
                store.completeOnboarding()
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(AppTheme.accentDark)
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(AppTheme.accentSoft.opacity(0.8))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - En-tête Accueil

    private var greetingHeader: some View {
        HStack(spacing: 14) {
            CatMascotView(size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("Bonjour Claudia")
                    .displayFont(24, .bold)
                    .foregroundColor(AppTheme.ink)
                HStack(spacing: 6) {
                    Circle()
                        .fill(todayPlan != nil ? AppTheme.accent : AppTheme.muted.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text(todaySubtitle)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.muted)
                }
            }

            Spacer()

            Button {
                navigate(.coach)
            } label: {
                Label("Ouvrir le Coach", systemImage: "bubble.left.and.bubble.right.fill")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accentDark.opacity(0.28), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bentoOpenCoachButton")

            Button {
                navigate(.session)
            } label: {
                Label("Session 45 min", systemImage: "timer")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(AppTheme.card)
                    .foregroundColor(AppTheme.ink)
                    .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1.3))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bentoOpenSessionButton")
        }
    }

    // MARK: - Tuile 1 : Observation du coach (#53)

    private var observationTile: some View {
        let obs = store.coachObservation
        let totalSources = store.homeworkRecords.count + store.conversations.count + store.sessions.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "safari.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AppTheme.accent)
                Text("Observation du coach")
                    .displayFont(16, .bold)
                    .foregroundColor(AppTheme.ink)
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("Assistant IA")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(AppTheme.accentSoft)
                .foregroundColor(AppTheme.accentDark)
                .clipShape(Capsule())

                Spacer()

                if let obs {
                    Text("Basé sur \(obs.homeworkCount) devoir\(obs.homeworkCount > 1 ? "s" : "") · \(obs.conversationCount) échange\(obs.conversationCount > 1 ? "s" : "")")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.accentSoft)
                        .foregroundColor(AppTheme.accentDark)
                        .clipShape(Capsule())
                }

                if totalSources > 0 {
                    Button {
                        Task { await store.refreshCoachObservation() }
                    } label: {
                        Group {
                            if store.isRefreshingObservation {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AppTheme.accentDark)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .background(AppTheme.accentSoft.opacity(0.7))
                        .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isRefreshingObservation)
                    .help("Actualiser l'analyse macro à partir de tes devoirs et échanges")
                    .accessibilityIdentifier("refreshObservationButton")
                }
            }

            if let obs {
                VStack(alignment: .leading, spacing: 10) {
                    observationRow(
                        label: "Ce qui progresse",
                        icon: "arrow.up.right.circle.fill",
                        text: obs.progressWin,
                        tint: Color(hex: 0x15803d),
                        bg: Color(hex: 0xecfdf3),
                        border: Color(hex: 0xbbf7d0)
                    )
                    observationRow(
                        label: "Tendance à surveiller",
                        icon: "exclamationmark.triangle.fill",
                        text: obs.watchTrend,
                        tint: Color(hex: 0xb45309),
                        bg: Color(hex: 0xfffbeb),
                        border: Color(hex: 0xfde68a)
                    )
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Cap de la semaine", systemImage: "target")
                                .font(.caption2.weight(.heavy))
                                .textCase(.uppercase)
                                .foregroundColor(AppTheme.accentDark)
                            Text(obs.weeklyFocus)
                                .font(.subheadline)
                                .foregroundColor(AppTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Button {
                            let prompt = obs.drillPrompt.isEmpty
                                ? "Aide-moi à travailler mon cap de la semaine : \(obs.weeklyFocus)"
                                : obs.drillPrompt
                            navigate(.coach)
                            store.sendChat(prompt)
                        } label: {
                            HStack(spacing: 5) {
                                Text("Travailler ce point")
                                Image(systemName: "arrow.right")
                            }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(AppTheme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(AppTheme.accentSoft.opacity(0.65))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.accent.opacity(0.28), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(totalSources == 0
                         ? "Importe ton premier devoir corrigé ou pose quelques questions au Coach : j'analyserai tes tendances globales (points forts, erreurs récurrentes et priorité de la semaine) directement ici."
                         : "Tu as déjà \(totalSources) élément\(totalSources > 1 ? "s" : "") enregistré\(totalSources > 1 ? "s" : ""). Lance ton premier bilan macro pour voir ce qui progresse et ton cap de la semaine.")
                        .font(.subheadline)
                        .foregroundColor(AppTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        if totalSources > 0 {
                            Button {
                                Task { await store.refreshCoachObservation() }
                            } label: {
                                Label(
                                    store.isRefreshingObservation ? "Analyse en cours…" : "Générer mon observation",
                                    systemImage: "sparkles"
                                )
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(AppTheme.accent)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isRefreshingObservation)
                        }
                        Button {
                            navigate(.coach)
                        } label: {
                            Label("Importer un devoir corrigé", systemImage: "doc.text.magnifyingglass")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .foregroundColor(AppTheme.accentDark)
                                .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .padding(20)
        .background(AppTheme.card)
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [AppTheme.accent, Color(hex: 0xec4899), Color(hex: 0xf59e0b)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.line, lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.07), radius: 14, y: 6)
    }

    private func observationRow(
        label: String,
        icon: String,
        text: String,
        tint: Color,
        bg: Color,
        border: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label, systemImage: icon)
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .foregroundColor(tint)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(bg)
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: - Tuile 2 : Progression vers 14/20 (Anneau Apple Santé + Sparkline + Carnet)

    private var progressionTile: some View {
        let progressRatio = min(1.0, max(0.0, (averageGrade ?? 0) / 20.0))

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.ok)
                Text("Progression vers 14/20")
                    .displayFont(15.5, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
            }

            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(AppTheme.accentSoft, lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: progressRatio)
                        .stroke(
                            AngularGradient(
                                colors: [AppTheme.accent, Color(hex: 0x22c55e), AppTheme.accent],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    // Repère discret à 14/20 (70 % du tour)
                    Circle()
                        .fill(Color(hex: 0xd97706))
                        .frame(width: 7, height: 7)
                        .offset(y: -41)
                        .rotationEffect(.degrees(360 * 0.70))

                    VStack(spacing: 1) {
                        Text(averageGrade.map { String(format: "%.1f", $0) } ?? "—")
                            .displayFont(20, .bold)
                            .foregroundColor(AppTheme.ink)
                        Text("/ 20")
                            .font(.caption2)
                            .foregroundColor(AppTheme.muted)
                    }
                }
                .frame(width: 92, height: 92)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Courbe des notes")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.muted)
                    GradeSparklineView(grades: allGrades.map(\.grade))
                        .frame(height: 54)
                    Text("Repère ambre : cap 14/20")
                        .font(.caption2)
                        .foregroundColor(AppTheme.muted)
                }
            }

            HStack(spacing: 8) {
                miniKPI("\(store.sessions.count)", "sessions")
                miniKPI("\(store.homeworkRecords.count)", "copies")
                miniKPI(bestGrade.map { String(format: "%g/20", $0) } ?? "—", "meilleure")
            }

            Button {
                showCarnetSheet = true
            } label: {
                HStack(spacing: 4) {
                    Text("Ouvrir le carnet complet & exporter JSON")
                    Image(systemName: "arrow.right")
                }
                .font(.caption.weight(.bold))
                .foregroundColor(AppTheme.accentDark)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openCarnetFromBento")
        }
        .padding(20)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.line, lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.07), radius: 14, y: 6)
    }

    private func miniKPI(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundColor(AppTheme.ink)
            Text(label)
                .font(.caption2)
                .foregroundColor(AppTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AppTheme.accentSoft.opacity(0.45))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Tuile 3 : Planning de la semaine (absorbe l'ancien onglet Planning)

    private var planningTile: some View {
        let todayIdx = weekday0Based()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.accent)
                Text("Planning de la semaine")
                    .displayFont(15.5, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
                Button {
                    activerRappels()
                } label: {
                    Label("Rappels", systemImage: "bell.badge")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.accentSoft.opacity(0.7))
                        .foregroundColor(AppTheme.accentDark)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { wd in
                    let plan = store.planning[wd]
                    let isToday = wd == todayIdx
                    Button {
                        editDay = DaySelection(id: wd)
                    } label: {
                        VStack(spacing: 4) {
                            Text(JOURS_COURTS[wd].uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(isToday ? .white.opacity(0.9) : AppTheme.muted)
                            Text(plan.map { TYPES_SHORT[$0.type] ?? $0.type } ?? "off")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(isToday ? .white : (plan != nil ? AppTheme.accentDark : AppTheme.ink))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text(plan?.heure ?? "—")
                                .font(.system(size: 10))
                                .foregroundColor(isToday ? .white.opacity(0.85) : AppTheme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 76)
                        .background(
                            isToday
                                ? AppTheme.accent
                                : (plan != nil ? AppTheme.accentSoft.opacity(0.65) : Color.white)
                        )
                        .overlay(
                            Capsule().stroke(
                                isToday ? AppTheme.accentDark : (plan != nil ? AppTheme.accent.opacity(0.4) : AppTheme.line),
                                lineWidth: isToday ? 1.5 : 1
                            )
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bentoDay_\(wd)")
                }
            }

            HStack(spacing: 8) {
                Text("Thème :")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppTheme.muted)
                Picker("Thème HLP", selection: Binding(
                    get: { store.settings.theme },
                    set: { store.settings.theme = $0; store.saveSettings() }
                )) {
                    ForEach(THEMES, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppTheme.accentSoft.opacity(0.35))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !notifStatus.isEmpty {
                Text(notifStatus)
                    .font(.caption2)
                    .foregroundColor(AppTheme.ok)
            }
        }
        .padding(18)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.line, lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.06), radius: 12, y: 5)
    }

    // MARK: - Tuile 4 : Récents dans le Coach (pont vers Historique #49)

    private var recentCoachTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(AppTheme.accent)
                Text("Récents dans le Coach")
                    .displayFont(15, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
            }

            if store.conversations.isEmpty {
                Text("Tes derniers devoirs analysés et tes questions au Coach apparaîtront ici pour reprendre en 1 clic.")
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
                    .padding(.vertical, 10)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 7) {
                    ForEach(store.conversations.prefix(3)) { thread in
                        let grade = extractGradeOutOf20(from: thread.title)
                        Button {
                            store.openConversation(thread.id)
                            navigate(.coach)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: grade != nil ? "doc.text.fill" : "bubble.left.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(AppTheme.accent)
                                    .frame(width: 26, height: 26)
                                    .background(AppTheme.accentSoft.opacity(0.8))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(thread.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(AppTheme.ink)
                                        .lineLimit(1)
                                    Text("\(thread.questionCount) question\(thread.questionCount > 1 ? "s" : "") · \(heureString(thread.updatedAt))")
                                        .font(.caption2)
                                        .foregroundColor(AppTheme.muted)
                                }
                                Spacer(minLength: 4)
                                if let grade {
                                    Text(String(format: "%g/20", grade))
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color(hex: 0xfffbeb))
                                        .foregroundColor(Color(hex: 0xb45309))
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                navigate(.coach)
            } label: {
                Text("Ouvrir tout l'historique →")
                    .font(.caption.weight(.bold))
                    .foregroundColor(AppTheme.accentDark)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.line, lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.06), radius: 12, y: 5)
    }

    // MARK: - Tuile 5 : Lanceur Bloc 45 min

    private var sessionLauncherTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "timer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.accent)
                Text("Bloc 45 min")
                    .displayFont(15, .bold)
                    .foregroundColor(AppTheme.ink)
                Spacer()
            }

            // Barre des 5 phases (5 · 10 · 20 · 7 · 3 min)
            HStack(spacing: 3) {
                Capsule().fill(Color(hex: 0xc4b5fd)).frame(height: 7)
                Capsule().fill(Color(hex: 0xa78bfa)).frame(height: 7)
                Capsule().fill(AppTheme.accent).frame(height: 7)
                Capsule().fill(Color(hex: 0xf472b6)).frame(height: 7)
                Capsule().fill(Color(hex: 0x34d399)).frame(height: 7)
            }

            Text("5 phases guidées avec minuteur et récompense chat à la fin du bilan.")
                .font(.caption)
                .foregroundColor(AppTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Réflexes 14/20")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(AppTheme.accentDark)
                Spacer()
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundColor(Color(hex: 0x16a34a))
                    Text("\(completedChecklistCount)/\(CHECKLIST_ITEMS.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(AppTheme.ink)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.85))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button {
                navigate(.session)
            } label: {
                Label("Démarrer", systemImage: "play.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accentDark.opacity(0.28), radius: 6, y: 3)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [AppTheme.card, AppTheme.accentSoft.opacity(0.55)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppTheme.line, lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.06), radius: 12, y: 5)
    }

    private func activerRappels() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                guard granted else {
                    notifStatus = "Notifications refusées dans Réglages Système."
                    return
                }
                center.removeAllPendingNotificationRequests()
                var count = 0
                for (wd, plan) in store.planning {
                    let parts = plan.heure.split(separator: ":").compactMap { Int($0) }
                    guard parts.count == 2 else { continue }
                    var dc = DateComponents()
                    dc.weekday = wd == 6 ? 1 : wd + 2
                    dc.hour = parts[0]
                    dc.minute = parts[1]
                    let content = UNMutableNotificationContent()
                    content.title = "Coach HLP — c'est l'heure !"
                    content.body = "Séance prévue : \(TYPES[plan.type] ?? plan.type) (45 min)."
                    content.sound = .default
                    let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
                    center.add(UNNotificationRequest(identifier: "hlp-\(wd)", content: content, trigger: trigger))
                    count += 1
                }
                notifStatus = count == 0
                    ? "Ajoute au moins un jour avant d'activer les rappels."
                    : "\(count) rappel(s) hebdomadaire(s) activé(s)."
            }
        }
    }
}

/// Courbe sparkline minimaliste façon Apple Santé pour l'évolution des notes sur 20.
private struct GradeSparklineView: View {
    let grades: [Double]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let targetY = h * (1.0 - 14.0 / 20.0)

            ZStack {
                // Ligne pointillée objectif 14/20
                Path { p in
                    p.move(to: CGPoint(x: 0, y: targetY))
                    p.addLine(to: CGPoint(x: w, y: targetY))
                }
                .stroke(Color(hex: 0xd97706).opacity(0.55), style: StrokeStyle(lineWidth: 1.1, dash: [4, 4]))

                if grades.count >= 2 {
                    let points = grades.enumerated().map { idx, val -> CGPoint in
                        let x = w * CGFloat(idx) / CGFloat(max(1, grades.count - 1))
                        let clamped = max(0.0, min(20.0, val))
                        let y = h * (1.0 - CGFloat(clamped / 20.0))
                        return CGPoint(x: x, y: y)
                    }
                    Path { p in
                        p.move(to: points[0])
                        for pt in points.dropFirst() { p.addLine(to: pt) }
                    }
                    .stroke(
                        LinearGradient(colors: [AppTheme.accent, Color(hex: 0x22c55e)], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                    ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                        Circle()
                            .fill(idx == points.count - 1 ? Color(hex: 0x16a34a) : Color.white)
                            .frame(width: 7, height: 7)
                            .overlay(Circle().stroke(AppTheme.accent, lineWidth: 1.8))
                            .position(pt)
                    }
                } else if let only = grades.first {
                    let y = h * (1.0 - CGFloat(max(0.0, min(20.0, only)) / 20.0))
                    Circle()
                        .fill(AppTheme.accent)
                        .frame(width: 8, height: 8)
                        .position(x: w * 0.5, y: y)
                } else {
                    Text("Ajoute un devoir ou une session notée")
                        .font(.caption2)
                        .foregroundColor(AppTheme.muted.opacity(0.75))
                }
            }
        }
    }
}

/// Feuille d'édition rapide d'un jour du planning depuis la tuile Bento.
private struct BentoDayEditSheet: View {
    @Environment(AppStore.self) var store: AppStore
    @Environment(\.dismiss) var dismiss
    let weekday: Int

    @State private var type: String = "off"
    @State private var heure: Date = dateFromHeure("18:00")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(JOURS[weekday]).displayFont(19, .bold)
            Picker("Séance", selection: $type) {
                Text("Jour off").tag("off")
                ForEach(["methode", "brouillon", "devoir"], id: \.self) { key in
                    Text(TYPES[key] ?? key).tag(key)
                }
            }
            if type != "off" {
                DatePicker("Heure", selection: $heure, displayedComponents: .hourAndMinute)
            }
            HStack {
                Button("Annuler") { dismiss() }.secondaryButton()
                Spacer()
                Button("Enregistrer") {
                    if type == "off" {
                        store.planning.removeValue(forKey: weekday)
                    } else {
                        store.planning[weekday] = DayPlan(heure: heureString(heure), type: type)
                    }
                    store.savePlanning()
                    store.completeOnboarding()
                    dismiss()
                }
                .primaryButton()
            }
        }
        .padding(22)
        .frame(minWidth: 320)
        .onAppear {
            if let existing = store.planning[weekday] {
                type = existing.type
                heure = dateFromHeure(existing.heure)
            } else {
                type = "methode"
                heure = dateFromHeure("18:00")
            }
        }
    }
}

/// Hub « Ressources » unifiant Méthode, Manuels & photos et Sources ouvertes en 3 sous-onglets (#54).
struct RessourcesHubView: View {
    enum Section: String, CaseIterable, Identifiable {
        case methode = "Méthode"
        case manuels = "Manuels & photos"
        case sources = "Sources ouvertes"
        var id: String { rawValue }
    }

    let navigate: (Onglet) -> Void
    @State private var selectedSection: Section = .methode

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Section Ressources", selection: $selectedSection) {
                ForEach(Section.allCases) { sec in
                    Text(sec.rawValue).tag(sec)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("ressourcesHubPicker")

            switch selectedSection {
            case .methode:
                MethodeView()
            case .manuels:
                PhotosManuelView(navigate: navigate)
            case .sources:
                RessourcesView(navigate: navigate)
            }
        }
    }
}

/// Animation SwiftUI en boucle (#50) : une loupe parcourt un petit livre dont les pages tournent
/// pendant que Mistral déchiffre la copie ou les annotations manuscrites du professeur.
struct FlippingBookMagnifierView: View {
    let message: String

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pageAngle = sin(t * 3.4) * 28.0
            let magX = cos(t * 2.2) * 8.0
            let magY = sin(t * 4.4) * 3.5

            HStack(spacing: 12) {
                ZStack {
                    // Livre ouvert
                    Image(systemName: "book.pages.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(AppTheme.accent.opacity(0.30))

                    // Page qui tourne doucement
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .stroke(AppTheme.accent.opacity(0.65), lineWidth: 1)
                        )
                        .frame(width: 11, height: 15)
                        .offset(x: 4)
                        .rotation3DEffect(
                            .degrees(pageAngle),
                            axis: (x: 0, y: 1, z: 0),
                            anchor: .leading
                        )

                    // Loupe qui balaie la page
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppTheme.accentDark)
                        .shadow(color: .white.opacity(0.9), radius: 2)
                        .offset(x: magX, y: magY)
                }
                .frame(width: 38, height: 28)

                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppTheme.accentDark)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.accentSoft.opacity(0.8))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}
