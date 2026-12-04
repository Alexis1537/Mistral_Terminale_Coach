import SwiftUI

@main
struct CoachHLPApp: App {
    @State private var store: AppStore
    @State private var updater = UpdateController()

    init() {
        // Quand l'app sert d'hôte aux tests unitaires XCTest, isoler le store pour ne
        // jamais polluer le vrai UserDefaults de l'élève (#63).
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let testDefaults = UserDefaults(suiteName: "coachhlp.testhost.ephemeral") ?? .standard
            _store = State(initialValue: AppStore(defaults: testDefaults))
        } else {
            _store = State(initialValue: AppStore())
        }
        // Précharge la clé sans afficher de dialogue système.
        if APIMode.override == nil {
            DispatchQueue.global(qos: .userInitiated).async { _ = KeychainHelper.load() }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(ongletInitial: .accueil)
                .environment(store)
                .environment(updater)
                .preferredColorScheme(.light)
                #if os(macOS)
                .frame(minWidth: 1040, minHeight: 700)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 840)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Vérifier les mises à jour…") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates && UpdateController.hasPublicEdKey)
            }
        }
        #endif
    }
}

enum Onglet: String, CaseIterable, Identifiable, Hashable {
    case accueil = "Accueil"
    case ressources = "Ressources"
    case reglages = "Réglages"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .accueil: return "house.fill"
        case .ressources: return "books.vertical"
        case .reglages: return "gearshape"
        }
    }
}

struct ContentView: View {
    let ongletInitial: Onglet
    #if os(macOS)
    @State private var selection: Onglet?
    #else
    @State private var path: [Onglet] = []
    #endif

    init(ongletInitial: Onglet) {
        self.ongletInitial = ongletInitial
        #if os(macOS)
        _selection = State(initialValue: ongletInitial)
        #else
        _path = State(initialValue: [])
        #endif
    }
    @Environment(AppStore.self) var store: AppStore
    @Environment(UpdateController.self) var updater: UpdateController
    @State private var hookTestApplique = false
    @State private var showFeedback = false

    private var ongletCourantNom: String {
        #if os(macOS)
        return (selection ?? .accueil).rawValue
        #else
        return (path.last ?? .accueil).rawValue
        #endif
    }

    var navigate: (Onglet) -> Void {
        { onglet in
            #if os(macOS)
            selection = onglet
            #else
            path.append(onglet)
            #endif
        }
    }

    private var brandToolbarTitle: some View {
        HStack(spacing: 5) {
            Text("Coach HLP et Philo")
                .font(.headline.weight(.bold))
                .foregroundColor(AppTheme.ink)
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: store.settings.activeSubject == .philo
                            ? [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                            : [AppTheme.accent, Color(hex: 0xec4899)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .accessibilityLabel("Intelligence artificielle")
        }
        .padding(.horizontal, 2)
    }

    private var subjectModeSwitcher: some View {
        SlidingPillSwitch(
            options: [
                SlidingPillOption(
                    value: BacSubject.hlp,
                    label: BacSubject.hlp.modeLabel,
                    icon: BacSubject.hlp.icon,
                    gradient: [Color(hex: 0x7c3aed), Color(hex: 0xec4899)]
                ),
                SlidingPillOption(
                    value: BacSubject.philo,
                    label: BacSubject.philo.modeLabel,
                    icon: BacSubject.philo.icon,
                    gradient: [Color(hex: 0x4f46e5), Color(hex: 0x0284c7)]
                )
            ],
            selection: Binding(
                get: { store.settings.activeSubject },
                set: { store.switchSubject(to: $0) }
            ),
            compact: true
        )
        .accessibilityIdentifier("subjectModeSwitcher")
        .help("Basculer entre Spécialité HLP (coeff. 16) et Philosophie Tronc commun (coeff. 8)")
    }

    var body: some View {
        ZStack {
            navigation
            if store.reward.isPresented {
                RewardView(message: store.reward.message) {
                    store.reward.dismiss()
                    store.openWidget(.session)
                    navigate(.accueil)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.activeToast {
                ToastBannerView(toast: toast) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        store.dismissToast()
                    }
                }
                .id(toast.id)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(99)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: store.activeToast?.id)
        .animation(.easeOut(duration: 0.25), value: store.reward.isPresented)
        .toolbar {
            if #available(macOS 26.0, iOS 26.0, *) {
                ToolbarItem(placement: .navigation) {
                    brandToolbarTitle
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .principal) {
                    subjectModeSwitcher
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigation) {
                    brandToolbarTitle
                }
                ToolbarItem(placement: .principal) {
                    subjectModeSwitcher
                }
            }
            if let version = updater.availableUpdateVersion {
                ToolbarItem(placement: .automatic) {
                    Button {
                        updater.checkForUpdates()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("Mise à jour v\(version)")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.12))
                        .foregroundColor(.red)
                        .overlay(Capsule().stroke(Color.red.opacity(0.35), lineWidth: 1))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Une nouvelle version de Coach HLP et Philo est disponible — clique pour l'installer")
                    .accessibilityIdentifier("updateAvailableButton")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    showFeedback.toggle()
                } label: {
                    Label("Donner mon avis", systemImage: "megaphone")
                }
                .help("Dicter ou écrire un retour sur l'app")
                .accessibilityIdentifier("openFeedbackButton")
                .popover(isPresented: $showFeedback, arrowEdge: .bottom) {
                    FeedbackSheetView(ongletCourant: ongletCourantNom)
                        .environment(store)
                }
            }
        }
        .onAppear {
            // Point d'entrée des tests UI : affiche la récompense au lancement,
            // sans faire attendre 45 minutes au test. Sans cet argument, rien ne change.
            guard !hookTestApplique else { return }
            hookTestApplique = true
            if ProcessInfo.processInfo.arguments.contains("UITEST_RECOMPENSE") {
                store.reward.celebrate(blocTermine: true, animationActivee: true)
            }
        }
        .task {
            // Si une clé Mistral est déjà enregistrée, basculer automatiquement sur Voxtral par défaut (#63).
            guard APIMode.override == nil else { return }
            let hasKey = await Task.detached(priority: .userInitiated) {
                !(KeychainHelper.load() ?? "").isEmpty
            }.value
            store.applyDefaultVoiceForAPIKey(hasAPIKey: hasKey)
        }
    }

    @ViewBuilder
    private var navigation: some View {
        #if os(macOS)
        NavigationSplitView {
            VStack(spacing: 0) {
                List(Onglet.allCases, selection: $selection) { onglet in
                    HStack {
                        Label(onglet.rawValue, systemImage: onglet.icon)
                        if onglet == .reglages && updater.hasAvailableUpdate {
                            Spacer()
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                                .accessibilityLabel("Mise à jour disponible")
                        }
                    }
                    .tag(onglet)
                }
                .listStyle(.sidebar)

                // Pilule minuteur actif quand un bloc 45 min tourne en arrière-plan (#59)
                if store.sessionTimer.running {
                    Button {
                        store.openWidget(.session)
                        selection = .accueil
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(Color(hex: 0x16a34a))
                                .frame(width: 8, height: 8)
                            Text("Bloc : \(fmtTime(store.sessionTimer.remaining))")
                                .font(.caption.weight(.bold))
                                .foregroundColor(AppTheme.accentDark)
                                .monospacedDigit()
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.accentSoft)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .help("Revenir au bloc de 45 minutes en cours")
                }
            }
            .navigationTitle("Coach HLP et Philo")
            .navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 230)
        } detail: {
            content(for: selection ?? .accueil)
                .navigationTitle("")
        }
        #else
        NavigationStack(path: $path) {
            List(Onglet.allCases) { onglet in
                NavigationLink(value: onglet) {
                    Label(onglet.rawValue, systemImage: onglet.icon)
                }
            }
            .navigationTitle("Coach HLP et Philo")
            .navigationDestination(for: Onglet.self) { onglet in
                content(for: onglet)
            }
        }
        #endif
    }

    private func content(for onglet: Onglet) -> some View {
        Group {
            if onglet == .accueil {
                HomeBentoView(navigate: navigate)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if store.voice.state != .off {
                            HStack(spacing: 10) {
                                Image(systemName: "waveform")
                                    .foregroundColor(AppTheme.accent)
                                Text("Conversation vocale active (\(store.voice.state.label))")
                                    .font(.footnote.weight(.medium))
                                Spacer()
                                Button("Aller au Coach") {
                                    store.openWidget(.coach)
                                    navigate(.accueil)
                                }
                                .secondaryButton()
                                Button("Arrêter") { store.voice.stop() }
                                    .secondaryButton(AppTheme.warn)
                            }
                            .padding(10)
                            .background(AppTheme.accentSoft)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.accent.opacity(0.35), lineWidth: 1))
                            .cornerRadius(12)
                            .padding(.bottom, 12)
                        }
                        destination(for: onglet)
                    }
                    .padding(20)
                    .frame(maxWidth: 780, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            LinearGradient(
                colors: [AppTheme.bgTop, AppTheme.bgMid, AppTheme.bgBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .font(store.settings.confort ? confortFont : appBodyFont(size: 18))
        .tracking(store.settings.confort ? 0.8 : 0.3)
        .lineSpacing(store.settings.confort ? 10 : 7)
        .foregroundColor(AppTheme.ink)
    }

    @ViewBuilder
    private func destination(for onglet: Onglet) -> some View {
        switch onglet {
        case .accueil: HomeBentoView(navigate: navigate)
        case .ressources: RessourcesHubView(navigate: navigate)
        case .reglages: ReglagesView()
        }
    }
}
