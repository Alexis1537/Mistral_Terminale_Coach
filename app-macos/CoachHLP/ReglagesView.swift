import SwiftUI

struct ReglagesView: View {
    @Environment(AppStore.self) var store: AppStore
    @Environment(UpdateController.self) var updater: UpdateController
    @State private var apiKeyInput = ""
    @State private var keyMessage = ""
    @State private var githubTokenInput = ""
    @State private var githubMessage = ""
    @State private var checking = false
    @State private var testMessage = ""
    @State private var showWipe = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                CatMascotView(size: 60)
                Text("Réglages").displayFont(19, .bold)
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                Text("Confort et voix").font(.system(size: 17, weight: .bold))
                Toggle("Confort de lecture (police adaptée, texte plus grand et plus espacé)", isOn: Binding(
                    get: { store.settings.confort },
                    set: { store.settings.confort = $0; store.saveSettings() }
                ))
                Toggle("Animation de récompense en fin de bloc (croquettes du chat)", isOn: Binding(
                    get: { store.settings.animationRecompense },
                    set: { store.settings.animationRecompense = $0; store.saveSettings() }
                ))
                Text("Décoche pour ne plus voir l'animation de fin de bloc (accessibilité).")
                    .font(.footnote).foregroundColor(AppTheme.muted)
                Divider()
                Text("Moteur de voix du coach").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("Moteur de voix", selection: Binding(
                    get: { store.settings.tts },
                    set: {
                        store.settings.tts = $0
                        store.settings.ttsUserChosen = true
                        store.saveSettings()
                        store.showToast(
                            $0 == "voxtral" ? "Voix Voxtral activée" : "Voix du Mac activée",
                            icon: "waveform",
                            style: .accent
                        )
                    }
                )) {
                    Text("Voix du Mac (hors ligne, gratuit)").tag("mac")
                    Text("Voxtral — Mistral (en ligne, voix très naturelle)").tag("voxtral")
                }
                .pickerStyle(.menu)
                if store.settings.tts == "voxtral" {
                    Picker("Voix Voxtral", selection: Binding(
                        get: { store.settings.voxtralVoice },
                        set: { store.settings.voxtralVoice = $0; store.saveSettings() }
                    )) {
                        Text("Marie").tag("voice_592")
                        Text("Camille").tag("voice_3141")
                        Text("Manon").tag("voice_3137")
                        Text("Léa").tag("voice_589")
                    }
                    .pickerStyle(.menu)
                    Text("Expressivité vocale Voxtral : \(String(format: "%.2f", store.settings.voxtralExpressiveness)) (sobre ↔ très vivante)")
                        .foregroundColor(AppTheme.muted).font(.subheadline)
                    Slider(value: Binding(
                        get: { store.settings.voxtralExpressiveness },
                        set: { store.settings.voxtralExpressiveness = $0; store.saveSettings() }
                    ), in: 1.0...2.3, step: 0.05)
                } else {
                    Picker("Voix du coach (voix françaises du Mac)", selection: Binding(
                        get: { store.settings.voiceName },
                        set: { store.settings.voiceName = $0; store.saveSettings() }
                    )) {
                        ForEach(store.speech.frenchVoices(), id: \.id) { voice in
                            Text("\(voice.name) (\(voice.language))").tag(voice.name)
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Vitesse de la voix : \(String(format: "%.2f", store.settings.rate))")
                        .foregroundColor(AppTheme.muted).font(.subheadline)
                    Slider(value: Binding(
                        get: { store.settings.rate },
                        set: { store.settings.rate = $0; store.saveSettings() }
                    ), in: 0.8...1.2, step: 0.05)
                }
                Divider()
                Text("Personnalité du coach").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("Personnalité du coach", selection: Binding(
                    get: { store.settings.personality },
                    set: { newVal in
                        store.settings.personality = newVal
                        store.settings.voxtralExpressiveness = newVal.defaultExpressiveness
                        store.saveSettings()
                    }
                )) {
                    ForEach(CoachPersonality.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settingsCoachPersonality")
                Text(store.settings.personality.description)
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)

                Button("Tester la voix") {
                    testMessage = ""
                    store.speech.speak(
                        store.settings.personality.testSamplePhrase,
                        settings: store.settings,
                        apiKey: KeychainHelper.load()
                    )
                }
                .secondaryButton()
                if !testMessage.isEmpty {
                    Text(testMessage).font(.footnote).foregroundColor(AppTheme.warn)
                }
                Text("Si Voxtral échoue (pas de clé API, ou hors ligne), l'app se replie automatiquement sur une voix du Mac.")
                    .font(.footnote).foregroundColor(AppTheme.muted)
                Divider()
                Text("Mode de conversation par défaut").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("Mode", selection: Binding(
                    get: { store.settings.mode },
                    set: { store.settings.mode = $0; store.saveSettings() }
                )) {
                    Text("Écrire").tag("texte")
                    Text("Parler").tag("vocal")
                }
                .pickerStyle(.segmented)
            }
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Text("Mon Prépabac, mon manuel & mon professeur").font(.system(size: 17, weight: .bold))
                Text("Par défaut, le coach connaît ton Prépabac HLP Terminale — Cours & entraînement (Hatier). Tu peux préciser ou compléter ici avec ton manuel de classe.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                TextField(
                    "Prépabac HLP Terminale — Cours & entraînement (Hatier)…",
                    text: Binding(
                        get: { store.settings.manuelHLP },
                        set: { store.settings.manuelHLP = $0; store.saveSettings() }
                    ),
                    axis: .vertical
                )
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("settingsManuelHLP")

                Divider()

                Text("Nom de mon professeur d'HLP (facultatif)").font(.subheadline.weight(.semibold))
                Text("Indique le nom de ton professeur (ou de tes professeurs de littérature et de philosophie) pour que le coach en parle naturellement. Cette information reste uniquement sur ce Mac.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                TextField(
                    "ex. : Mme Dupont (littérature), M. Martin (philosophie)…",
                    text: Binding(
                        get: { store.settings.professeurHLP },
                        set: { store.settings.professeurHLP = $0; store.saveSettings() }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("settingsProfesseurHLP")
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                Text("Connexion directe à Mistral (optionnel)").font(.system(size: 17, weight: .bold))
                Text("Colle ici ta propre clé API Mistral (console.mistral.ai). Elle est stockée uniquement dans le trousseau de ce Mac et n'est jamais écrite dans le dépôt.")
                    .font(.footnote).foregroundColor(AppTheme.muted)
                SecureField("sk-…", text: $apiKeyInput)
                    .textFieldStyle(.roundedBorder)
                Picker("Modèle", selection: Binding(
                    get: { store.settings.model },
                    set: { store.settings.model = $0; store.saveSettings() }
                )) {
                    Text("mistral-large-4-0 — Large 4 (recommandé)").tag("mistral-large-4-0")
                    Text("mistral-large-latest").tag("mistral-large-latest")
                    Text("mistral-medium-latest").tag("mistral-medium-latest")
                    Text("magistral-medium-latest (raisonnement)").tag("magistral-medium-latest")
                }
                .pickerStyle(.menu)
                Text("OCR des documents (photos, scans, PDF de corrigés)").foregroundColor(AppTheme.muted).font(.subheadline)
                Picker("OCR", selection: Binding(
                    get: { store.settings.ocr },
                    set: { store.settings.ocr = $0; store.saveSettings() }
                )) {
                    Text("Auto : Mistral OCR si clé API, sinon Vision local").tag("auto")
                    Text("Mistral OCR (cloud, mistral-ocr-latest — showcase)").tag("mistral")
                    Text("Vision (100 % on-device, hors ligne)").tag("vision")
                }
                .pickerStyle(.menu)
                Text("Mistral OCR extrait le markdown des pages (corrigés, manuels, PDF) ; en cas d'échec ou hors ligne, repli automatique sur Vision.").font(.footnote).foregroundColor(AppTheme.muted)
                HStack(spacing: 10) {
                    Button("Enregistrer localement") {
                        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !key.isEmpty else { return }
                        do {
                            try KeychainHelper.save(key)
                            let switchedToVoxtral = !store.settings.ttsUserChosen && store.settings.tts != "voxtral"
                            store.applyDefaultVoiceForAPIKey(hasAPIKey: true)
                            keyMessage = switchedToVoxtral
                                ? "Clé enregistrée localement (\(maskKey(key))) — voix Voxtral activée par défaut."
                                : "Clé enregistrée dans le trousseau de ce Mac uniquement : \(maskKey(key))"
                            store.showToast(
                                "Clé Mistral enregistrée",
                                subtitle: switchedToVoxtral ? "Voix Voxtral activée par défaut" : maskKey(key),
                                icon: switchedToVoxtral ? "waveform.circle.fill" : "key.fill",
                                style: .accent
                            )
                        } catch {
                            keyMessage = "Erreur trousseau : \(error.localizedDescription)"
                        }
                    }
                    .primaryButton()
                    .disabled(checking || apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button(checking ? "Vérification…" : "Vérifier la clé") {
                        let input = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        checking = true
                        Task {
                            let key: String? = input.isEmpty
                                ? await Task.detached { KeychainHelper.load(allowInteraction: true) }.value
                                : input
                            guard let key else {
                                checking = false
                                keyMessage = KeychainHelper.accessFailed
                                    ? "Le Mac n’a pas donné accès à la clé enregistrée dans le trousseau."
                                    : "Aucune clé à vérifier — colle-la d’abord."
                                return
                            }
                            if input.isEmpty { apiKeyInput = key }
                            do {
                                let ok = try await APIMode.client(apiKey: key, model: store.settings.model).checkKey()
                                await MainActor.run {
                                    checking = false
                                    if ok {
                                        store.applyDefaultVoiceForAPIKey(hasAPIKey: true)
                                    }
                                    keyMessage = ok ? "Clé valide (API Mistral atteinte)." : "Clé refusée par l'API."
                                }
                            } catch {
                                await MainActor.run {
                                    checking = false
                                    keyMessage = "Vérification impossible : \(error.localizedDescription)"
                                }
                            }
                        }
                    }
                    .secondaryButton()
                    .disabled(checking)
                }
                if !keyMessage.isEmpty {
                    Text(keyMessage).font(.footnote).foregroundColor(AppTheme.muted)
                }
            }
            .card()

            #if os(macOS)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Mises à jour").font(.system(size: 17, weight: .bold))
                    if let newVer = updater.availableUpdateVersion {
                        HStack(spacing: 5) {
                            Circle().fill(Color.red).frame(width: 7, height: 7)
                            Text("v\(newVer) disponible")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.red)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.12))
                        .clipShape(Capsule())
                    }
                }
                Text("Version installée : \(UpdateController.appVersionLabel)")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)
                Toggle(
                    "Vérifier automatiquement les mises à jour",
                    isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.setAutomaticallyChecks($0) }
                    )
                )
                Button("Vérifier les mises à jour") {
                    updater.checkForUpdates()
                }
                .secondaryButton()
                if !updater.statusMessage.isEmpty {
                    Text(updater.statusMessage)
                        .font(.footnote)
                        .foregroundColor(AppTheme.muted)
                }
            }
            .card()
            #endif

            VStack(alignment: .leading, spacing: 12) {
                Text("Retours de Claudia → GitHub (optionnel)").font(.system(size: 17, weight: .bold))
                Text("Colle un jeton GitHub (Fine-grained PAT, permission Contents : Read and write sur \(FeedbackService.defaultRepo)) pour que les retours dictés par Claudia s'ajoutent automatiquement dans \(FeedbackService.defaultFilePath). Stocké uniquement dans le trousseau du Mac.")
                    .font(.footnote).foregroundColor(AppTheme.muted)
                SecureField("github_pat_…", text: $githubTokenInput)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    Button("Enregistrer le jeton") {
                        let token = githubTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !token.isEmpty else { return }
                        do {
                            try KeychainHelper.saveGitHubToken(token)
                            githubMessage = "Jeton GitHub enregistré dans le trousseau : \(maskKey(token))"
                        } catch {
                            githubMessage = "Erreur trousseau : \(error.localizedDescription)"
                        }
                    }
                    .primaryButton()
                    .disabled(githubTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Supprimer le jeton") {
                        KeychainHelper.deleteGitHubToken()
                        githubTokenInput = ""
                        githubMessage = "Jeton GitHub supprimé du trousseau."
                    }
                    .secondaryButton()
                }
                if !githubMessage.isEmpty {
                    Text(githubMessage).font(.footnote).foregroundColor(AppTheme.muted)
                }
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                Text("Données").font(.system(size: 17, weight: .bold))
                Text("Chat, carnet de bord et réglages sont stockés uniquement sur ce Mac (UserDefaults + trousseau).")
                    .font(.footnote).foregroundColor(AppTheme.muted)
                Button("Tout effacer sur cet appareil") { showWipe = true }.dangerButton()
            }
            .card()
        }
        .onAppear {
            if let key = KeychainHelper.load() {
                apiKeyInput = key
                keyMessage = "Clé enregistrée localement : \(maskKey(key)) (premiers/derniers caractères seulement)"
            } else if KeychainHelper.accessFailed {
                keyMessage = "Pour autoriser ce Mac à lire la clé enregistrée, clique sur « Vérifier la clé »."
            }
            if let gh = KeychainHelper.loadGitHubToken() {
                githubTokenInput = gh
                githubMessage = "Jeton GitHub enregistré : \(maskKey(gh))"
            }
        }
        .alert("Tout effacer sur cet appareil ?", isPresented: $showWipe) {
            Button("Annuler", role: .cancel) {}
            Button("Tout effacer", role: .destructive) {
                store.wipeAll()
                apiKeyInput = ""
                keyMessage = "Données effacées."
            }
        } message: {
            Text("Chat, carnet, planning, checklist, réglages et clé API seront supprimés de ce Mac.")
        }
    }
}
