import SwiftUI

@main
struct CoachHLPApp: App {
    @State private var store = AppStore()
    @State private var updater = UpdateController()

    init() {
        // Précharge la clé sans afficher de dialogue système.
        if APIMode.override == nil {
            DispatchQueue.global(qos: .userInitiated).async { _ = KeychainHelper.load() }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(ongletInitial: store.needsOnboarding ? .planning : .session)
                .environment(store)
                .environment(updater)
                #if os(macOS)
                .frame(minWidth: 920, minHeight: 620)
                #endif
        }
        #if os(macOS)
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
    case session = "Session"
    case coach = "Coach"
    case carnet = "Carnet de bord"
    case planning = "Planning"
    case methode = "Méthode"
    case manuels = "Manuels & photos"
    case ressources = "Ressources"
    case reglages = "Réglages"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .session: return "timer"
        case .coach: return "bubble.left.and.bubble.right"
        case .carnet: return "book.closed"
        case .planning: return "calendar"
        case .methode: return "list.bullet.clipboard"
        case .manuels: return "photo.on.rectangle.angled"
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
        _path = State(initialValue: ongletInitial == .planning ? [.planning] : [])
        #endif
    }
    @Environment(AppStore.self) var store: AppStore
    @Environment(UpdateController.self) var updater: UpdateController
    @State private var hookTestApplique = false
    @State private var showFeedback = false

    private var ongletCourantNom: String {
        #if os(macOS)
        return (selection ?? .session).rawValue
        #else
        return (path.last ?? .session).rawValue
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

    var body: some View {
        ZStack {
            navigation
            if store.reward.isPresented {
                RewardView(message: store.reward.message) {
                    store.reward.dismiss()
                    navigate(.session)
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.reward.isPresented)
        .toolbar {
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
                    .help("Une nouvelle version de Coach HLP est disponible — clique pour l'installer")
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
    }

    @ViewBuilder
    private var navigation: some View {
        #if os(macOS)
        NavigationSplitView {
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
            .navigationTitle("Coach HLP — Terminale")
        } detail: {
            content(for: selection ?? .session)
        }
        #else
        NavigationStack(path: $path) {
            List(Onglet.allCases) { onglet in
                NavigationLink(value: onglet) {
                    Label(onglet.rawValue, systemImage: onglet.icon)
                }
            }
            .navigationTitle("Coach HLP — Terminale")
            .navigationDestination(for: Onglet.self) { onglet in
                content(for: onglet)
            }
        }
        #endif
    }

    private func content(for onglet: Onglet) -> some View {
        Group {
            if onglet == .coach {
                CoachView()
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
                                Button("Aller au Coach") { navigate(.coach) }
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
        case .session: SessionView(navigate: navigate)
        case .coach: CoachView()
        case .carnet: CarnetView()
        case .planning: PlanningView()
        case .methode: MethodeView()
        case .manuels: PhotosManuelView(navigate: navigate)
        case .ressources: RessourcesView(navigate: navigate)
        case .reglages: ReglagesView()
        }
    }
}
