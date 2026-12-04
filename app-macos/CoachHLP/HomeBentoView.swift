import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#endif

/// Accueil en grille de widgets dynamiques style Swapy / Apple iOS-macOS (#59) :
/// - Ligne 1 équilibrée (3 + 5 + 4) : Bac HLP · Planning · Bloc 45 min (guidé)
/// - Ligne 2 symétrique (4 + 4 + 4) : Coach HLP · Observation · Progression (Notes lycée vs Quiz)
/// - Cliquer sur un widget l'agrandit dynamiquement in situ (avec bouton `✕` en haut à droite) ;
///   Coach HLP passe en plein écran confortable (780 px) ; glisser-déposer permet d'échanger les widgets.
struct HomeBentoView: View {
    @Environment(AppStore.self) var store: AppStore
    let navigate: (Onglet) -> Void

    private struct DaySelection: Identifiable { let id: Int }
    @State private var editDay: DaySelection?
    @State private var showCarnetSheet = false
    @State private var notifStatus = ""
    @State private var row2Order: [HomeWidgetID] = [.coach, .observation, .progression]
    @State private var dropTargetWidget: HomeWidgetID? = nil

    // État local de la séance 45 min dans le widget Bloc 45 min étendu
    @State private var sessionObjectif = ""
    @State private var sessionCompetence = COMPETENCES[0]
    @State private var sessionBilan = ""
    @State private var sessionNote = ""
    @State private var sessionSaveMessage = ""

    private var joursBac: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: BAC_DATE).day ?? 0)
    }

    private var todayPlan: DayPlan? {
        store.planning[weekday0Based()]
    }

    private var todaySubtitle: String {
        let jour = JOURS[weekday0Based()]
        let sujetLabel = store.settings.activeSubject == .philo
            ? "Notion Philo : \(store.settings.notionPhilo)"
            : "Thème HLP : \(store.settings.theme)"
        if let plan = todayPlan, let label = TYPES[plan.type] {
            return "\(jour) · Séance \(label) à \(plan.heure) · \(sujetLabel)"
        }
        return "\(jour) · \(sujetLabel)"
    }

    private var completedChecklistCount: Int {
        store.checklist.filter { $0 }.count
    }

    private var isCoachExpanded: Bool {
        store.expandedWidget == .coach
    }

    var body: some View {
        Group {
            if isCoachExpanded {
                // Coach HLP en plein écran confortable (zéro espace perdu, colonne 780 px) + bouton ✕
                CoachView(onCollapseToWidgets: {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                        store.expandedWidget = nil
                    }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if store.needsOnboarding {
                            onboardingBanner
                        }

                        topGreetingHeader

                        // LIGNE 1 : Bac HLP (3) · Planning (5) · Bloc 45 min (4) — s'adapte si un widget s'agrandit
                        row1Layout

                        // LIGNE 2 : Coach HLP (4) · Observation (4) · Progression (4) — taille identique & swappable !
                        row2Layout
                    }
                    .padding(22)
                    .frame(maxWidth: 1180)
                    .frame(maxWidth: .infinity)
                }
                .transition(.opacity)
                .task {
                    let totalSources = store.activeHomeworkRecords.count + store.activeConversations.count + store.activeSessions.count
                    if store.coachObservation == nil && totalSources > 0 {
                        await store.refreshCoachObservation()
                    }
                }
                .onChange(of: store.settings.activeSubject) { _, newSubject in
                    Task {
                        let totalSources = store.homeworkRecords(for: newSubject).count
                            + store.conversations(for: newSubject).count
                            + store.sessions(for: newSubject).count
                        if store.coachObservations[newSubject.rawValue] == nil && totalSources > 0 {
                            await store.refreshCoachObservation(for: newSubject)
                        }
                    }
                }
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: store.expandedWidget)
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

    // MARK: - En-tête unique (1 seul badge ✨ Assistant IA conforme UE + Vue widgets)

    private var topGreetingHeader: some View {
        HStack(spacing: 12) {
            CatMascotView(size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bonjour Claudia")
                    .displayFont(22, .bold)
                    .foregroundColor(AppTheme.ink)
                Text(todaySubtitle)
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
                    .lineLimit(1)
            }

            Spacer()

            if store.expandedWidget != nil {
                Button {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                        store.expandedWidget = nil
                    }
                } label: {
                    Label("Vue widgets", systemImage: "square.grid.2x2")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(AppTheme.card)
                        .foregroundColor(AppTheme.accentDark)
                        .overlay(Capsule().stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.2))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill()
            } else if row2Order != [.coach, .observation, .progression] {
                Button {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                        row2Order = [.coach, .observation, .progression]
                    }
                    store.showToast("Ordre des widgets réinitialisé", icon: "square.grid.2x2", style: .accent)
                } label: {
                    Label("Réinitialiser l'ordre", systemImage: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(AppTheme.card)
                        .foregroundColor(AppTheme.muted)
                        .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1.2))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .popPill()
                .help("Remettre les 3 widgets dans leur ordre d'origine")
            }
        }
    }

    private var onboardingBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundColor(AppTheme.accentDark)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bienvenue sur Coach HLP et Philo !")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(AppTheme.ink)
                Text("Touche 2 ou 3 jours dans ton Planning ci-dessous pour régler ton rythme hebdomadaire et activer tes rappels.")
                    .font(.caption)
                    .foregroundColor(AppTheme.muted)
            }
            Spacer()
            Button("Plus tard") { store.completeOnboarding() }
                .font(.caption.weight(.semibold))
                .foregroundColor(AppTheme.accentDark)
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(AppTheme.accentSoft.opacity(0.8))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Ligne 1 dynamique : Bac (3) · Planning (5) · Bloc 45 min (4)

    @ViewBuilder
    private var row1Layout: some View {
        if store.expandedWidget == .session {
            // Bloc 45 min étendu (studio Atelier ciblé / séance libre) + Bac & Planning à côté
            HStack(alignment: .top, spacing: 14) {
                sessionWidget
                    .frame(maxWidth: .infinity)
                    .layoutPriority(2)
                VStack(spacing: 14) {
                    bacWidget
                    planningWidget
                }
                .frame(width: 300)
            }
        } else if store.expandedWidget == .bac {
            HStack(alignment: .top, spacing: 14) {
                bacWidget.frame(maxWidth: .infinity).layoutPriority(1.6)
                sessionWidget.frame(width: 320)
            }
            planningWidget
        } else if store.expandedWidget == .planning {
            HStack(alignment: .top, spacing: 14) {
                planningWidget.frame(maxWidth: .infinity).layoutPriority(1.8)
                bacWidget.frame(width: 240)
            }
            sessionWidget
        } else {
            // État compact équilibré 3 + 5 + 4 = 12 (toujours côte à côte sur macOS >= 860 pt)
            HStack(alignment: .top, spacing: 14) {
                bacWidget.frame(width: 218, height: 164)
                planningWidget.frame(maxWidth: .infinity, minHeight: 164, maxHeight: 164)
                sessionWidget.frame(width: 295, height: 164)
            }
        }
    }

    // MARK: - Ligne 2 symétrique : Coach (4) · Observation (4) · Progression (4) + reflow dynamique 8+4

    @ViewBuilder
    private var row2Layout: some View {
        if store.expandedWidget == .observation {
            HStack(alignment: .top, spacing: 14) {
                observationWidget.frame(maxWidth: .infinity).layoutPriority(2)
                VStack(spacing: 14) {
                    progressionWidget
                    coachWidget
                }
                .frame(width: 310)
            }
        } else if store.expandedWidget == .progression {
            HStack(alignment: .top, spacing: 14) {
                progressionWidget.frame(maxWidth: .infinity).layoutPriority(2)
                VStack(spacing: 14) {
                    observationWidget
                    coachWidget
                }
                .frame(width: 310)
            }
        } else {
            // 3 widgets modulaires côte à côte (4 + 4 + 4 = 12) strictement alignés en hauteur
            // grâce à HStack + fixedSize(vertical: true) + maxHeight: .infinity sur chaque carte !
            HStack(alignment: .top, spacing: 14) {
                ForEach(row2Order) { widgetID in
                    row2CardView(for: widgetID)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(
                                    AppTheme.accent,
                                    style: StrokeStyle(lineWidth: 2.5, dash: [7, 5])
                                )
                                .opacity(dropTargetWidget == widgetID ? 1 : 0)
                                .scaleEffect(dropTargetWidget == widgetID ? 1.015 : 1.0)
                                .animation(.spring(response: 0.25, dampingFraction: 0.72), value: dropTargetWidget)
                        )
                        .draggable(widgetID.rawValue)
                        .dropDestination(for: String.self) { items, _ in
                            dropTargetWidget = nil
                            guard let draggedRaw = items.first,
                                  let dragged = HomeWidgetID(rawValue: draggedRaw),
                                  let fromIdx = row2Order.firstIndex(of: dragged),
                                  let toIdx = row2Order.firstIndex(of: widgetID),
                                  fromIdx != toIdx else { return false }
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                                row2Order.swapAt(fromIdx, toIdx)
                            }
                            return true
                        } isTargeted: { targeted in
                            withAnimation(.easeInOut(duration: 0.16)) {
                                dropTargetWidget = targeted ? widgetID : (dropTargetWidget == widgetID ? nil : dropTargetWidget)
                            }
                        }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func row2CardView(for id: HomeWidgetID) -> some View {
        switch id {
        case .coach: coachWidget
        case .observation: observationWidget
        case .progression: progressionWidget
        default: EmptyView()
        }
    }

    // MARK: - En-tête unifié de widget (icône ⤢ compacte, bouton ✕ quand agrandi)

    private func widgetHeader(
        title: String,
        icon: String,
        widget: HomeWidgetID,
        darkSurface: Bool = false,
        subjectBadge: BacSubject? = nil
    ) -> some View {
        let isExpanded = store.expandedWidget == widget
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(darkSurface ? Color(hex: 0xc4b5fd) : (subjectBadge == .philo ? Color(hex: 0x4f46e5) : AppTheme.accent))
            Text(title)
                .displayFont(15, .bold)
                .foregroundColor(darkSurface ? .white : AppTheme.ink)
                .lineLimit(1)
            if let subjectBadge {
                SubjectBadgePill(subject: subjectBadge)
            }
            Spacer()
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                    store.expandedWidget = isExpanded ? nil : widget
                }
            } label: {
                Image(systemName: isExpanded ? "xmark" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: isExpanded ? 11.5 : 10.5, weight: .bold))
                    .foregroundColor(
                        isExpanded
                            ? AppTheme.ink
                            : (darkSurface ? .white : AppTheme.accentDark)
                    )
                    .frame(width: 28, height: 28)
                    .background(
                        isExpanded
                            ? Color.white.opacity(0.95)
                            : (darkSurface ? Color.white.opacity(0.16) : AppTheme.accentSoft.opacity(0.85))
                    )
                    .overlay(Circle().stroke(darkSurface ? Color.white.opacity(0.2) : AppTheme.line, lineWidth: 1))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Réduire ce widget" : "Agrandir ce widget")
            .accessibilityIdentifier("widgetToggle_\(widget.rawValue)")
        }
    }

    // MARK: - WIDGET 1 : Bac HLP / Bac Philo Countdown

    private var bacWidget: some View {
        let isExpanded = store.expandedWidget == .bac
        let isPhilo = store.settings.activeSubject == .philo
        return VStack(alignment: .leading, spacing: 10) {
            widgetHeader(
                title: isPhilo ? "Bac Philo" : "Bac HLP",
                icon: isPhilo ? "building.columns.fill" : "graduationcap.fill",
                widget: .bac,
                darkSurface: true
            )

            if isExpanded {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(joursBac) jours")
                        .displayFont(32, .bold)
                        .foregroundColor(.white)
                    Text(isPhilo
                         ? "avant l'épreuve de philosophie tronc commun (coeff. 8 · 4 h)"
                         : "avant l'épreuve de spécialité HLP (coeff. 16 · 4 h)")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.85))
                }
                HStack(spacing: 10) {
                    roadmapChip("Nov → Janv", isPhilo ? "17 notions, repères et problématisation" : "Méthode, quiz et maîtrise des notions clés", active: true)
                    roadmapChip("Févr → Mai", isPhilo ? "Plans dialectiques et explications de texte" : "Brouillons guidés et plans détaillés", active: false)
                    roadmapChip("Mai → Juin", "Devoirs complets en temps limité (4 h)", active: false)
                }
            } else {
                Text("J-\(joursBac)")
                    .displayFont(34, .bold)
                    .foregroundColor(.white)
                Text(isPhilo ? "Tronc commun · Coeff. 8" : "Spécialité · Coeff. 16")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.82))
                Spacer(minLength: 4)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        Capsule().fill(Color(hex: 0x34d399))
                            .frame(width: max(20, geo.size.width * 0.42))
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: isPhilo
                    ? [Color(hex: 0x1e1b4b), Color(hex: 0x1d4ed8)]
                    : [Color(hex: 0x2b1a4a), Color(hex: 0x5b21b6)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: (isPhilo ? Color(hex: 0x1e1b4b) : Color(hex: 0x2b1a4a)).opacity(0.24), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: !isExpanded, glowColor: isPhilo ? Color(hex: 0x38bdf8) : Color(hex: 0xf472b6)))
        .modifier(ConditionalCardTapModifier(enabled: !isExpanded) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { store.expandedWidget = .bac }
        })
    }

    private func roadmapChip(_ period: String, _ desc: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(period)
                .font(.caption.weight(.bold))
                .foregroundColor(active ? Color(hex: 0x34d399) : Color(hex: 0xc4b5fd))
            Text(desc)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(active ? 0.18 : 0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - WIDGET 2 : Planning compact en haut

    private var planningWidget: some View {
        let isExpanded = store.expandedWidget == .planning
        let todayIdx = weekday0Based()

        return VStack(alignment: .leading, spacing: 10) {
            widgetHeader(title: "Planning", icon: "calendar", widget: .planning)

            HStack(spacing: 6) {
                // Semaine française : Lundi (1) → Dimanche (0)
                ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { wd in
                    let plan = store.planning[wd]
                    let isToday = wd == todayIdx
                    Button {
                        editDay = DaySelection(id: wd)
                    } label: {
                        VStack(spacing: 3) {
                            Text(isExpanded ? JOURS_COURTS[wd].uppercased() : String(JOURS_COURTS[wd].prefix(1)).uppercased())
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(isToday ? .white : (plan != nil ? AppTheme.accentDark : AppTheme.muted))
                            Text(plan.map { isExpanded ? "\(TYPES_SHORT[$0.type] ?? $0.type)\n\($0.heure)" : $0.heure } ?? "off")
                                .font(.system(size: 9.5, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .foregroundColor(isToday ? .white.opacity(0.9) : AppTheme.muted)
                                .lineLimit(isExpanded ? 2 : 1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: isExpanded ? 66 : 56)
                        .background(
                            isToday
                                ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x8b5cf6), Color(hex: 0xec4899)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                : AnyShapeStyle(plan != nil ? Color(hex: 0xfbe5f3) : Color.white.opacity(0.92))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(
                                isToday ? Color(hex: 0xbe185d).opacity(0.35) : (plan != nil ? Color(hex: 0xec4899).opacity(0.4) : Color(hex: 0xf3d1e4)),
                                lineWidth: 1.2
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bentoDay_\(wd)")
                }
            }

            if isExpanded {
                HStack(spacing: 10) {
                    if store.settings.activeSubject == .philo {
                        Text("Notion Philo :")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.muted)
                        Picker("Notion Philo", selection: Binding(
                            get: { store.settings.notionPhilo },
                            set: { newVal in
                                store.settings.notionPhilo = newVal
                                store.saveSettings()
                                store.showToast("Notion Philo enregistrée", subtitle: newVal, icon: "building.columns.fill", style: .accent)
                            }
                        )) {
                            ForEach(NOTIONS_PHILO, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    } else {
                        Text("Thème HLP :")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.muted)
                        Picker("Thème HLP", selection: Binding(
                            get: { store.settings.theme },
                            set: { newVal in
                                store.settings.theme = newVal
                                store.saveSettings()
                                store.showToast("Thème HLP enregistré", subtitle: newVal, icon: "book.closed.fill", style: .accent)
                            }
                        )) {
                            ForEach(THEMES, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    Spacer()
                    Button {
                        activerRappels()
                    } label: {
                        Label("Activer les rappels", systemImage: "bell.badge")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.accentSoft)
                            .foregroundColor(AppTheme.accentDark)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(AppTheme.accentSoft.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !notifStatus.isEmpty {
                    Text(notifStatus).font(.caption).foregroundColor(AppTheme.ok)
                }
            } else {
                Spacer(minLength: 0)
                HStack {
                    if let plan = todayPlan, let type = TYPES[plan.type] {
                        Text("Aujourd'hui : **\(type)** à **\(plan.heure)**")
                            .font(.caption)
                            .foregroundColor(AppTheme.ink)
                    } else {
                        Text("Touche un jour pour planifier ta semaine")
                            .font(.caption)
                            .foregroundColor(AppTheme.muted)
                    }
                    Spacer()
                    Button { activerRappels() } label: {
                        Label("Rappels", systemImage: "bell")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(AppTheme.accentDark)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xfff5fa), Color(hex: 0xfde8f3)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(hex: 0xf5cde2), lineWidth: 1.3))
        .shadow(color: Color(hex: 0xec4899).opacity(0.09), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: !isExpanded, glowColor: Color(hex: 0xec4899)))
    }

    // MARK: - WIDGET 3 : Bloc 45 min (Contexte clair + studio guidé in situ !)

    private var sessionWidget: some View {
        let isExpanded = store.expandedWidget == .session
        let timer = store.sessionTimer

        return VStack(alignment: .leading, spacing: 10) {
            widgetHeader(title: "Bloc 45 min", icon: "timer", widget: .session, subjectBadge: store.settings.activeSubject)

            if isExpanded {
                // Switch coulissant style 21st.dev : Atelier ciblé vs Séance libre (#72)
                HStack(spacing: 10) {
                    Text("Mode :")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Color(hex: 0x4c3575))

                    let isPhilo = store.settings.activeSubject == .philo
                    let activeGradient: [Color] = isPhilo
                        ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                        : [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]

                    SlidingPillSwitch(
                        options: [
                            SlidingPillOption(
                                value: true,
                                label: isPhilo ? "Atelier ciblé Philo" : "Atelier ciblé HLP",
                                icon: "sparkles",
                                gradient: activeGradient
                            ),
                            SlidingPillOption(
                                value: false,
                                label: "Séance libre",
                                icon: "timer",
                                gradient: [Color(hex: 0x6d3fd4), Color(hex: 0x8b5cf6)]
                            )
                        ],
                        selection: Binding<Bool>(
                            get: { store.activeAtelier != nil },
                            set: { wantsAtelier in
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                    if wantsAtelier {
                                        if store.activeAtelier == nil {
                                            store.startTargetedAtelier(openSessionWidget: true)
                                        }
                                    } else {
                                        if store.activeAtelier != nil {
                                            store.dismissActiveAtelier()
                                        }
                                    }
                                }
                            }
                        ),
                        compact: true
                    )
                    .accessibilityIdentifier("atelierModeToggle")

                    Spacer()

                    if store.activeAtelier != nil {
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                store.startTargetedAtelier(openSessionWidget: true)
                            }
                            store.showToast("Nouvel atelier proposé", subtitle: store.activeAtelier?.annale.annee, icon: "sparkles", style: .accent)
                        } label: {
                            Label("Nouvel atelier", systemImage: "arrow.clockwise")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.9))
                                .foregroundColor(AppTheme.accentDark)
                                .overlay(Capsule().stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Axe conseillé : \(store.skillProfile.prioritySkill.shortLabel)")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(AppTheme.accentDark)
                    }
                }

                if let activeAtelier = store.activeAtelier {
                    // Barre chrono + 5 phases compacte pour afficher l'Atelier complet immédiatement au-dessus de la ligne de flottaison (#67)
                    VStack(spacing: 8) {
                        HStack(spacing: 10) {
                            Text(fmtTime(timer.remaining))
                                .displayFont(24, .bold)
                                .foregroundColor(AppTheme.ink)
                                .monospacedDigit()
                            ProgressView(value: timer.progress)
                                .tint(AppTheme.accent)
                                .frame(maxWidth: 180)
                            Spacer()
                            Button {
                                timer.toggle()
                            } label: {
                                Label(timer.running ? "Pause" : "Lancer le chrono", systemImage: timer.running ? "pause.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.accent)
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("sessionStartPauseButton")

                            Button {
                                timer.next()
                            } label: {
                                Image(systemName: "forward.end.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(7)
                                    .background(Color.white)
                                    .foregroundColor(AppTheme.accentDark)
                                    .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Passer à l'étape suivante")

                            Button {
                                timer.reset()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.caption.weight(.bold))
                                    .padding(7)
                                    .background(Color.white)
                                    .foregroundColor(AppTheme.muted)
                                    .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Réinitialiser le chrono")
                        }

                        HStack(spacing: 4) {
                            ForEach(Phase.allCases) { p in
                                let isCurrent = p.rawValue == timer.phaseIndex
                                let isDone = p.rawValue < timer.phaseIndex
                                let shortName: String = {
                                    switch p {
                                    case .miseEnRoute: return "1. Mise en route"
                                    case .lectureActive: return "2. Lecture"
                                    case .production: return "3. Production"
                                    case .autoEvaluation: return "4. Correction"
                                    case .bilan: return "5. Bilan"
                                    }
                                }()
                                Button {
                                    timer.selectPhase(p.rawValue)
                                } label: {
                                    HStack(spacing: 3) {
                                        if isDone {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                        }
                                        Text(shortName)
                                            .font(.caption2.weight(isCurrent ? .bold : .semibold))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 5)
                                    .background(isCurrent ? AppTheme.accent : (isDone ? Color(hex: 0xecfdf3) : Color.white.opacity(0.75)))
                                    .foregroundColor(isCurrent ? .white : (isDone ? Color(hex: 0x15803d) : AppTheme.ink))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(isCurrent ? AppTheme.accent : (isDone ? Color(hex: 0x86efac) : AppTheme.line), lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                if p != .bilan {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundColor(AppTheme.muted.opacity(0.6))
                                }
                            }
                        }
                    }
                    .padding(11)
                    .background(Color.white.opacity(0.92))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    AtelierStudioView(atelier: activeAtelier) {
                        openCoachExpanded()
                    }
                } else {
                    // Encadré d'instruction clair lié directement à l'étape active & au bouton Lancer (Séance libre)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ÉTAPE \(timer.phaseIndex + 1) SUR 5 · \(timer.phase.nom.uppercased()) (\(timer.phase.duree / 60) MIN)")
                            .font(.caption2.weight(.heavy))
                            .foregroundColor(AppTheme.accentDark)
                        Text(timer.phaseIndex == 0
                             ? "Avant de lancer le chrono : écris en une ligne ton objectif précis pour ces 45 minutes, choisis la compétence, puis clique sur « Lancer le chrono » (ou passe en mode Atelier ciblé HLP)."
                             : timer.phase.desc)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)

                        if timer.phaseIndex == 0 {
                            HStack(spacing: 8) {
                                TextField("Ex. Bâtir une problématique + un plan sur Rousseau…", text: $sessionObjectif)
                                    .textFieldStyle(.roundedBorder)
                                Picker("Compétence", selection: $sessionCompetence) {
                                    ForEach(COMPETENCES, id: \.self) { Text($0).tag($0) }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(width: 200)
                            }
                        }
                    }
                    .padding(13)
                    .background(Color.white.opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1.2))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                    HStack(alignment: .top, spacing: 14) {
                        // Chrono actif
                        VStack(spacing: 10) {
                            Text(fmtTime(timer.remaining))
                                .displayFont(38, .bold)
                                .foregroundColor(AppTheme.ink)
                                .monospacedDigit()
                            ProgressView(value: timer.progress)
                                .tint(AppTheme.accent)
                            HStack(spacing: 8) {
                                Button {
                                    timer.toggle()
                                } label: {
                                    Label(timer.running ? "Pause" : "Lancer le chrono", systemImage: timer.running ? "pause.fill" : "play.fill")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(AppTheme.accent)
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("sessionStartPauseButton")

                                Button {
                                    timer.next()
                                } label: {
                                    Image(systemName: "forward.end.fill")
                                        .font(.caption.weight(.bold))
                                        .padding(8)
                                        .background(Color.white)
                                        .foregroundColor(AppTheme.accentDark)
                                        .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Passer à l'étape suivante")

                                Button {
                                    timer.reset()
                                } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.caption.weight(.bold))
                                        .padding(8)
                                        .background(Color.white)
                                        .foregroundColor(AppTheme.muted)
                                        .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Réinitialiser le bloc")
                            }
                        }
                        .frame(width: 220)
                        .padding(14)
                        .background(Color.white.opacity(0.92))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        // Liste cliquable des 5 phases
                        VStack(spacing: 6) {
                            ForEach(Phase.allCases) { p in
                                let isCurrent = p.rawValue == timer.phaseIndex
                                Button {
                                    timer.selectPhase(p.rawValue)
                                } label: {
                                    HStack {
                                        Text("\(p.rawValue + 1). \(p.nom)")
                                            .font(.caption.weight(isCurrent ? .bold : .medium))
                                            .foregroundColor(isCurrent ? AppTheme.accentDark : AppTheme.ink)
                                        Spacer()
                                        Text("\(p.duree / 60) min")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(isCurrent ? AppTheme.accentDark : AppTheme.muted)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(isCurrent ? Color.white : Color.white.opacity(0.55))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(isCurrent ? AppTheme.accent : Color.clear, lineWidth: 1.2))
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Bilan & auto-évaluation (enregistré dans Quiz & entraînements — séparé des notes lycée !)
                    HStack(spacing: 8) {
                        TextField("Ce que je retiens (bilan de la séance)…", text: $sessionBilan)
                            .textFieldStyle(.roundedBorder)
                        TextField("Note /20", text: $sessionNote)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 82)
                        Button("Enregistrer le bilan") {
                            let parsed = Double(sessionNote.replacingOccurrences(of: ",", with: "."))
                            store.addSession(
                                objectif: sessionObjectif.trimmingCharacters(in: .whitespacesAndNewlines),
                                competence: sessionCompetence,
                                note: parsed,
                                bilan: sessionBilan.trimmingCharacters(in: .whitespacesAndNewlines),
                                blocTermine: timer.blocTermine
                            )
                            sessionSaveMessage = "Bilan enregistré dans Quiz & entraînements !"
                            sessionObjectif = ""
                            sessionBilan = ""
                            sessionNote = ""
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(AppTheme.ok)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                    if !sessionSaveMessage.isEmpty {
                        Text(sessionSaveMessage).font(.caption).foregroundColor(AppTheme.ok)
                    }
                }
            } else {
                if let activeAtelier = store.activeAtelier {
                    Text("Atelier \(activeAtelier.subject.shortBadge) en cours : \(activeAtelier.skill.shortLabel) · \(activeAtelier.annale.annee)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppTheme.accentDark)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(store.settings.activeSubject == .philo
                         ? "Atelier ciblé Philo sur annales + Prépabac (17 notions) ou bloc libre en 5 étapes."
                         : "Atelier ciblé HLP sur annales + Prépabac ou bloc libre en 5 étapes guidées.")
                        .font(.caption)
                        .foregroundColor(Color(hex: 0x4c3575))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 2)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(timer.running ? fmtTime(timer.remaining) : "45:00")
                            .displayFont(24, .bold)
                            .foregroundColor(AppTheme.accentDark)
                            .monospacedDigit()
                        HStack(spacing: 4) {
                            Image(systemName: "scope")
                                .font(.caption2)
                                .foregroundColor(AppTheme.accent)
                            Text("Axe : \(store.skillProfile.prioritySkill.shortLabel)")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(AppTheme.accentDark)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                            if store.activeAtelier == nil {
                                store.startTargetedAtelier(openSessionWidget: true)
                            } else {
                                store.expandedWidget = .session
                            }
                        }
                    } label: {
                        Label(timer.running || store.activeAtelier != nil ? "Reprendre" : "Atelier", systemImage: "play.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(AppTheme.accent)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .shadow(color: AppTheme.accentDark.opacity(0.28), radius: 6, y: 3)
                    }
                    .buttonStyle(.plain)
                    .popPill(isFilled: true)
                    .accessibilityIdentifier("bentoOpenSessionButton")
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xede3ff), Color(hex: 0xdcc9ff)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.accent.opacity(0.32), lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.10), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: !isExpanded, glowColor: AppTheme.accent))
        .modifier(ConditionalCardTapModifier(enabled: !isExpanded) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                if store.activeAtelier == nil {
                    store.startTargetedAtelier(openSessionWidget: true)
                } else {
                    store.expandedWidget = .session
                }
            }
        })
    }

    // MARK: - WIDGET 4 : Coach HLP (4 cols compact -> Plein écran au clic !)

    private var coachWidget: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.accent)
                HStack(spacing: 5) {
                    Text("Coach HLP et Philo")
                        .displayFont(15, .bold)
                        .foregroundColor(AppTheme.ink)
                        .lineLimit(1)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: store.settings.activeSubject == .philo ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)] : [AppTheme.accent, Color(hex: 0xec4899)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .accessibilityLabel("Intelligence artificielle")
                    SubjectBadgePill(subject: store.settings.activeSubject)
                }
                Spacer()
                Button {
                    openCoachExpanded()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(AppTheme.accentDark)
                        .frame(width: 28, height: 28)
                        .background(AppTheme.accentSoft.opacity(0.85))
                        .overlay(Circle().stroke(AppTheme.line, lineWidth: 1))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Ouvrir le Coach en plein écran")
                .accessibilityIdentifier("widgetToggle_coach")
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Importe les photos d'un devoir corrigé, dicte une question ou lance un quiz vocal.")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    quickCoachActionPill("Photos", icon: "paperclip") {
                        openCoachExpanded()
                    }
                    quickCoachActionPill("Voix", icon: "waveform") {
                        openCoachExpanded()
                    }
                    quickCoachActionPill("Quiz", icon: "brain.head.profile") {
                        openCoachExpanded()
                        if store.settings.activeSubject == .philo {
                            store.sendChat(
                                "Mode quiz Philosophie Tronc commun (notion « \(store.settings.notionPhilo) ») : pose-moi 6 questions courtes une par une (définitions, repères conceptuels, distinctions et auteurs du programme), évalue le fond sans me pénaliser sur la forme, corrige en 2 phrases max et donne mon score à la fin.",
                                instructionSysteme: true
                            )
                        } else if let quizPrompt = CHIPS.first(where: { $0.0 == "quiz" })?.1 {
                            store.sendChat(quizPrompt, instructionSysteme: true)
                        }
                    }
                }

                Button {
                    openCoachExpanded()
                } label: {
                    HStack {
                        Text("Discuter avec le Coach")
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accentDark.opacity(0.25), radius: 7, y: 3)
                }
                .buttonStyle(.plain)
                .popPill(isFilled: true)
                .accessibilityIdentifier("bentoOpenCoachButton")

                Divider().overlay(AppTheme.line)

                VStack(alignment: .leading, spacing: 7) {
                    Text("RÉCENTS (\(store.settings.activeSubject.shortBadge.uppercased()))")
                        .font(.caption2.weight(.heavy))
                        .foregroundColor(AppTheme.muted)
                    if store.activeConversations.isEmpty {
                        Text(store.settings.activeSubject == .philo
                             ? "Tes derniers devoirs et questions de Philosophie apparaîtront ici."
                             : "Tes derniers devoirs et questions d'HLP apparaîtront ici.")
                            .font(.caption)
                            .foregroundColor(AppTheme.muted.opacity(0.85))
                    } else {
                        ForEach(store.activeConversations.prefix(2)) { thread in
                            let grade = extractGradeOutOf20(from: thread.title)
                            Button {
                                store.openConversation(thread.id)
                                openCoachExpanded()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: grade != nil ? "doc.text.fill" : "bubble.left.fill")
                                        .font(.caption)
                                        .foregroundColor(thread.subject == .philo ? Color(hex: 0x4f46e5) : AppTheme.accent)
                                    SubjectBadgePill(subject: thread.subject)
                                    Text(thread.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(AppTheme.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let grade {
                                        Text(String(format: "%g/20", grade))
                                            .font(.caption2.weight(.bold))
                                            .foregroundColor(Color(hex: 0xb45309))
                                    } else {
                                        Text(heureString(thread.updatedAt))
                                            .font(.caption2)
                                            .foregroundColor(AppTheme.muted)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .popRow(cornerRadius: 11)
                        }
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(AppTheme.accentSoft.opacity(0.32))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppTheme.card)
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [AppTheme.accent, Color(hex: 0xec4899)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.accent.opacity(0.32), lineWidth: 1.3))
        .shadow(color: AppTheme.accentDark.opacity(0.09), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: true, glowColor: AppTheme.accent))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { openCoachExpanded() }
    }

    private func openCoachExpanded() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            store.expandedWidget = .coach
        }
    }

    private func quickCoachActionPill(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(label).font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.white)
            .foregroundColor(AppTheme.ink)
            .overlay(Capsule().stroke(AppTheme.line, lineWidth: 1.1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .popPill()
    }

    // MARK: - WIDGET 5 : Observation du coach (même gabarit 4 cols que Progression !)

    private var observationWidget: some View {
        let isExpanded = store.expandedWidget == .observation
        let subject = store.settings.activeSubject
        let obs = store.coachObservation
        let totalSources = store.activeHomeworkRecords.count + store.activeConversations.count + store.activeSessions.count

        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                widgetHeader(title: "Observation", icon: "safari.fill", widget: .observation, subjectBadge: subject)
            }

            if let obs {
                VStack(alignment: .leading, spacing: 10) {
                    if isExpanded {
                        HStack {
                            Text("Synthèse longitudinale basée sur \(obs.homeworkCount) copie\(obs.homeworkCount > 1 ? "s" : "") et \(obs.conversationCount) échange\(obs.conversationCount > 1 ? "s" : "").")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                            Spacer()
                            Button {
                                Task { await store.refreshCoachObservation() }
                            } label: {
                                Label(store.isRefreshingObservation ? "Analyse…" : "Actualiser", systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.accentSoft)
                                    .foregroundColor(AppTheme.accentDark)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isRefreshingObservation)
                        }
                    }

                    obsCard(
                        label: "Ce qui progresse",
                        icon: "arrow.up.right.circle.fill",
                        text: obs.progressWin,
                        tint: Color(hex: 0x15803d),
                        bg: Color(hex: 0xecfdf3),
                        border: Color(hex: 0xbbf7d0)
                    )
                    obsCard(
                        label: "Tendance à surveiller",
                        icon: "exclamationmark.triangle.fill",
                        text: obs.watchTrend,
                        tint: Color(hex: 0xb45309),
                        bg: Color(hex: 0xfffbeb),
                        border: Color(hex: 0xfde68a)
                    )
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Cap de la semaine", systemImage: "target")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundColor(AppTheme.accentDark)
                        Text(obs.weeklyFocus)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                    store.startTargetedAtelier(openSessionWidget: true)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                    Text("Atelier 45 min")
                                }
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(AppTheme.accent)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .popPill(isFilled: true)

                            Button {
                                let prompt = obs.drillPrompt.isEmpty
                                    ? "Aide-moi à travailler mon cap de la semaine : \(obs.weeklyFocus)"
                                    : obs.drillPrompt
                                openCoachExpanded()
                                store.sendChat(prompt)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Coach")
                                    Image(systemName: "arrow.right")
                                }
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.white)
                                .foregroundColor(AppTheme.accentDark)
                                .overlay(Capsule().stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .popPill()
                        }
                    }
                    .padding(12)
                    .background(AppTheme.accentSoft.opacity(0.65))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.accent.opacity(0.28), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                    if isExpanded {
                        SkillMasteryRadarGrid(profile: store.skillProfile) { skill in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                store.startTargetedAtelier(for: skill, openSessionWidget: true)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(totalSources == 0
                         ? (subject == .philo
                            ? "Importe ton premier devoir corrigé de Philosophie ou pose quelques questions en Mode Philo : j'afficherai ici tes tendances et ton cap de la semaine en Philo."
                            : "Importe ton premier devoir corrigé d'HLP ou pose quelques questions au Coach : j'afficherai ici tes tendances globales, causes racines et ton cap de la semaine.")
                         : "Tu as déjà \(totalSources) élément\(totalSources > 1 ? "s" : "") enregistré\(totalSources > 1 ? "s" : "") en \(subject.shortBadge). Génère ton observation macro.")
                        .font(.subheadline)
                        .foregroundColor(AppTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    if totalSources > 0 {
                        Button {
                            Task { await store.refreshCoachObservation() }
                        } label: {
                            Label(store.isRefreshingObservation ? "Analyse en cours…" : "Générer mon observation", systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AppTheme.accent)
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isRefreshingObservation)
                    } else {
                        Button { openCoachExpanded() } label: {
                            Label("Importer mon premier devoir", systemImage: "doc.text.magnifyingglass")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AppTheme.accentSoft)
                                .foregroundColor(AppTheme.accentDark)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .popPill(isFilled: true)
                    }
                    if isExpanded {
                        SkillMasteryRadarGrid(profile: store.skillProfile) { skill in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                store.startTargetedAtelier(for: skill, openSessionWidget: true)
                            }
                        }
                        .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 4)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xfff0f7), Color(hex: 0xfce4f1)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color(hex: 0xec4899), Color(hex: 0xf59e0b)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(hex: 0xf4c2de), lineWidth: 1.3))
        .shadow(color: Color(hex: 0xec4899).opacity(0.10), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: !isExpanded, glowColor: Color(hex: 0xec4899)))
        .modifier(ConditionalCardTapModifier(enabled: !isExpanded) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { store.expandedWidget = .observation }
        })
    }

    private func obsCard(label: String, icon: String, text: String, tint: Color, bg: Color, border: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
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

    // MARK: - WIDGET 6 : Progression (DISTINGUE Notes lycée vs Quiz & entraînements !)

    private var progressionWidget: some View {
        let isExpanded = store.expandedWidget == .progression
        let subject = store.settings.activeSubject
        let schoolAvg = store.schoolAverage
        let practiceAvg = store.practiceAverage
        let schoolTint = subject == .philo ? Color(hex: 0x4f46e5) : Color(hex: 0x7c3aed)
        let schoolBg = subject == .philo ? Color(hex: 0xeef2ff) : Color(hex: 0xf3ecff)

        return VStack(alignment: .leading, spacing: 11) {
            widgetHeader(title: "Progression", icon: "chart.line.uptrend.xyaxis", widget: .progression, subjectBadge: subject)

            // 2 cartes bien distinctes : Notes scolaires du lycée vs Scores Quiz & entraînements (filtrées par matière active)
            HStack(spacing: 8) {
                dualScoreBox(
                    title: "Notes lycée",
                    icon: "graduationcap.fill",
                    average: schoolAvg,
                    subtitle: "\(store.schoolGrades.count) copie\(store.schoolGrades.count > 1 ? "s" : "") \(subject.shortBadge)",
                    tint: schoolTint,
                    bg: schoolBg
                )
                dualScoreBox(
                    title: "Quiz Coach",
                    icon: "brain.head.profile",
                    average: practiceAvg,
                    subtitle: "\(store.practiceGrades.count) séance\(store.practiceGrades.count > 1 ? "s" : "") \(subject.shortBadge)",
                    tint: Color(hex: 0x0d9488),
                    bg: Color(hex: 0xecfdf5)
                )
            }

            if isExpanded {
                // Carnet détaillé en 2 colonnes séparées
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Copies scolaires \(subject.shortBadge) (Lycée)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(schoolTint)
                        if store.schoolGrades.isEmpty {
                            Text(subject == .philo
                                 ? "Importe un devoir noté de Philosophie dans Coach pour suivre tes notes du lycée."
                                 : "Importe un devoir noté d'HLP dans Coach pour suivre tes notes du lycée.")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        } else {
                            ForEach(Array(store.schoolGrades.reversed().prefix(6).enumerated()), id: \.offset) { _, item in
                                HStack {
                                    Text(item.label).font(.caption).lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%g/20", item.grade))
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(schoolTint)
                                }
                                Divider()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quiz & sessions 45 min (\(subject.shortBadge))")
                            .font(.caption.weight(.bold))
                            .foregroundColor(Color(hex: 0x0d9488))
                        if store.practiceGrades.isEmpty {
                            Text("Enregistre une auto-évaluation en fin de bloc 45 min (\(subject.shortBadge)) pour suivre tes entraînements.")
                                .font(.caption)
                                .foregroundColor(AppTheme.muted)
                        } else {
                            ForEach(Array(store.practiceGrades.reversed().prefix(6).enumerated()), id: \.offset) { _, item in
                                HStack {
                                    Text(item.label).font(.caption).lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%g/20", item.grade))
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(Color(hex: 0x0d9488))
                                }
                                Divider()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                SkillMasteryRadarGrid(profile: store.skillProfile) { skill in
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                        store.startTargetedAtelier(for: skill, openSessionWidget: true)
                    }
                }

                HStack {
                    Button {
                        showCarnetSheet = true
                    } label: {
                        Label("Ouvrir le carnet complet & exporter JSON", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.bold))
                            .foregroundColor(AppTheme.accentDark)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            } else {
                // Graphique double courbe : Lycée (violet plein) vs Quiz (turquoise pointillé) + Cap 14/20
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        HStack(spacing: 4) {
                            Circle().fill(Color(hex: 0x7c3aed)).frame(width: 7, height: 7)
                            Text("Lycée").font(.caption2.weight(.bold)).foregroundColor(Color(hex: 0x7c3aed))
                        }
                        HStack(spacing: 4) {
                            Circle().fill(Color(hex: 0x0d9488)).frame(width: 7, height: 7)
                            Text("Quiz").font(.caption2.weight(.bold)).foregroundColor(Color(hex: 0x0d9488))
                        }
                        Spacer()
                        Text("Cap 14/20")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(Color(hex: 0xd97706))
                    }

                    DualGradeSparklineView(
                        schoolGrades: store.schoolGrades.map(\.grade),
                        practiceGrades: store.practiceGrades.map(\.grade),
                        subjectLabel: subject.shortBadge,
                        schoolColor: schoolTint
                    )
                    .frame(height: 112)

                    Button {
                        showCarnetSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Text("Voir tout le carnet & exporter")
                            Image(systemName: "arrow.right")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundColor(AppTheme.accentDark)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("openCarnetFromBento")
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xf2efff), Color(hex: 0xe8faf5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color(hex: 0x7c3aed), Color(hex: 0x0d9488)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(hex: 0xc9d7f5), lineWidth: 1.3))
        .shadow(color: Color(hex: 0x7c3aed).opacity(0.09), radius: 12, y: 5)
        .modifier(MagneticWidgetModifier(enabled: !isExpanded, glowColor: Color(hex: 0x0d9488)))
        .modifier(ConditionalCardTapModifier(enabled: !isExpanded) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) { store.expandedWidget = .progression }
        })
    }

    private func dualScoreBox(
        title: String,
        icon: String,
        average: Double?,
        subtitle: String,
        tint: Color,
        bg: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(title).font(.caption2.weight(.heavy)).textCase(.uppercase)
            }
            .foregroundColor(tint)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(average.map { String(format: "%.1f", $0) } ?? "—")
                    .displayFont(21, .bold)
                    .foregroundColor(tint)
                Text("/20")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(tint.opacity(0.75))
            }
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(AppTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(bg)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.24), lineWidth: 1.1))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    content.title = "Coach HLP et Philo — c'est l'heure !"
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

/// Graphique double courbe : Notes lycée (violet plein) vs Quiz & entraînements (turquoise pointillé) + repère 14/20.
private struct DualGradeSparklineView: View {
    let schoolGrades: [Double]
    let practiceGrades: [Double]
    var subjectLabel: String = "HLP"
    var schoolColor: Color = Color(hex: 0x7c3aed)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let targetY = h * (1.0 - 14.0 / 20.0)

            ZStack {
                if schoolGrades.isEmpty && practiceGrades.isEmpty {
                    Text("Tes courbes Lycée et Quiz (\(subjectLabel)) apparaîtront ici dès ta première copie ou session notée.")
                        .font(.caption)
                        .foregroundColor(AppTheme.muted.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                } else {
                    // Repère objectif 14/20 (uniquement quand des notes existent pour ne jamais barrer le texte vide)
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: targetY))
                        p.addLine(to: CGPoint(x: w, y: targetY))
                    }
                    .stroke(Color(hex: 0xd97706).opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))

                    curveLayer(grades: practiceGrades, width: w, height: h, color: Color(hex: 0x0d9488), dashed: true)
                    curveLayer(grades: schoolGrades, width: w, height: h, color: schoolColor, dashed: false)
                }
            }
        }
    }

    @ViewBuilder
    private func curveLayer(grades: [Double], width w: CGFloat, height h: CGFloat, color: Color, dashed: Bool) -> some View {
        if grades.count >= 2 {
            let pts = grades.enumerated().map { idx, val -> CGPoint in
                let x = 6 + (w - 12) * CGFloat(idx) / CGFloat(max(1, grades.count - 1))
                let clamped = max(0.0, min(20.0, val))
                let y = 6 + (h - 12) * (1.0 - CGFloat(clamped / 20.0))
                return CGPoint(x: x, y: y)
            }
            Path { p in
                p.move(to: pts[0])
                for pt in pts.dropFirst() { p.addLine(to: pt) }
            }
            .stroke(
                color,
                style: StrokeStyle(lineWidth: dashed ? 2.2 : 2.8, lineCap: .round, lineJoin: .round, dash: dashed ? [5, 3] : [])
            )
            ForEach(Array(pts.enumerated()), id: \.offset) { idx, pt in
                Circle()
                    .fill(idx == pts.count - 1 ? color : Color.white)
                    .frame(width: dashed ? 6.5 : 8, height: dashed ? 6.5 : 8)
                    .overlay(Circle().stroke(color, lineWidth: 2))
                    .position(pt)
            }
        } else if let only = grades.first {
            let y = 6 + (h - 12) * (1.0 - CGFloat(max(0.0, min(20.0, only)) / 20.0))
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .position(x: w * 0.5, y: y)
        }
    }
}

/// Feuille d'édition rapide d'un jour du planning depuis le widget Planning.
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
                    store.showToast("Planning mis à jour", icon: "calendar.badge.checkmark", style: .success)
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

/// Hub « Ressources » unifiant Méthode, Manuels & photos et Sources ouvertes en 3 sous-onglets.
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
            SlidingPillSwitch(
                options: [
                    SlidingPillOption(value: Section.methode, label: Section.methode.rawValue, icon: "list.bullet.clipboard"),
                    SlidingPillOption(value: Section.manuels, label: Section.manuels.rawValue, icon: "book.pages"),
                    SlidingPillOption(value: Section.sources, label: Section.sources.rawValue, icon: "globe.europe.africa")
                ],
                selection: $selectedSection
            )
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

/// Effet d'interaction magnétique et dynamique sur les widgets (#62, #63) :
/// zéro déformation 3D/échelle sur le texte (rendu CoreText 100 % net, sans flou) ;
/// élévation nette au pixel près, halo lumineux radial, bordure magnétique qui suit le curseur
/// et ombre flottante directionnelle.
private struct MagneticWidgetModifier: ViewModifier {
    let enabled: Bool
    let glowColor: Color

    @State private var isHovered = false
    @State private var hoverPoint: CGPoint = .zero
    @State private var cardSize: CGSize = CGSize(width: 300, height: 240)

    private var normalizedX: CGFloat {
        guard cardSize.width > 1 else { return 0.5 }
        return max(0, min(1, hoverPoint.x / cardSize.width))
    }

    private var normalizedY: CGFloat {
        guard cardSize.height > 1 else { return 0.5 }
        return max(0, min(1, hoverPoint.y / cardSize.height))
    }

    private var shadowOffsetX: CGFloat {
        guard enabled && isHovered else { return 0 }
        return -(normalizedX - 0.5) * 10
    }

    private var shadowOffsetY: CGFloat {
        guard enabled && isHovered else { return 0 }
        return 10 - (normalizedY - 0.5) * 6
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if enabled && isHovered {
                    let center = UnitPoint(x: normalizedX, y: normalizedY)
                    ZStack {
                        RadialGradient(
                            colors: [glowColor.opacity(0.11), Color.clear],
                            center: center,
                            startRadius: 6,
                            endRadius: 190
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(
                                RadialGradient(
                                    colors: [
                                        glowColor.opacity(0.75),
                                        Color(hex: 0xec4899).opacity(0.35),
                                        glowColor.opacity(0.10)
                                    ],
                                    center: center,
                                    startRadius: 8,
                                    endRadius: 170
                                ),
                                lineWidth: 1.6
                            )
                    }
                    .allowsHitTesting(false)
                }
            }
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { cardSize = geo.size }
                        .onChange(of: geo.size) { _, newSize in cardSize = newSize }
                }
            )
            .offset(y: enabled && isHovered ? -3 : 0)
            .shadow(
                color: enabled && isHovered ? glowColor.opacity(0.22) : .clear,
                radius: enabled && isHovered ? 20 : 0,
                x: shadowOffsetX,
                y: shadowOffsetY
            )
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)
            .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.85), value: hoverPoint)
            #if os(macOS)
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverPoint = location
                    if !isHovered { isHovered = true }
                case .ended:
                    isHovered = false
                }
            }
            #endif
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
                    Image(systemName: "book.pages.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(AppTheme.accent.opacity(0.30))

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

/// Attache `.onTapGesture` uniquement quand la carte est compacte (jamais en mode étendu,
/// afin de ne jamais intercepter les clics sur les boutons enfants sur macOS — #67).
private struct ConditionalCardTapModifier: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture(perform: action)
        } else {
            content
        }
    }
}
