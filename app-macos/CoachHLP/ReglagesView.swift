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
    @State private var manuelHLPInput = ""
    @State private var professeurHLPInput = ""
    @State private var manuelPhiloInput = ""
    @State private var professeurPhiloInput = ""

    private static let voxtralVoiceNames: [String: String] = [
        "voice_592": "Marie",
        "voice_3141": "Camille",
        "voice_3137": "Manon",
        "voice_589": "Léa"
    ]

    private func saveTeacherHLP() {
        let trimmed = professeurHLPInput.trimmingCharacters(in: .whitespacesAndNewlines)
        professeurHLPInput = trimmed
        store.settings.professeurHLP = trimmed
        store.saveSettings()
        if trimmed.isEmpty {
            store.showToast("Professeur d'HLP effacé", icon: "person.crop.circle.badge.minus", style: .info)
        } else {
            store.showToast(
                "Professeur d'HLP intégré au Coach",
                subtitle: "Le Coach connaîtra désormais \(trimmed)",
                icon: "checkmark.seal.fill",
                style: .success
            )
        }
    }

    private func saveTeacherPhilo() {
        let trimmed = professeurPhiloInput.trimmingCharacters(in: .whitespacesAndNewlines)
        professeurPhiloInput = trimmed
        store.settings.professeurPhilo = trimmed
        store.saveSettings()
        if trimmed.isEmpty {
            store.showToast("Professeur de Philo effacé", icon: "person.crop.circle.badge.minus", style: .info)
        } else {
            store.showToast(
                "Professeur de Philo intégré au Coach",
                subtitle: "Le Coach connaîtra désormais \(trimmed)",
                icon: "checkmark.seal.fill",
                style: .success
            )
        }
    }

    private func saveBookHLP() {
        let trimmed = manuelHLPInput.trimmingCharacters(in: .whitespacesAndNewlines)
        manuelHLPInput = trimmed
        store.settings.manuelHLP = trimmed
        store.saveSettings()
        store.showToast(
            trimmed.isEmpty ? "Prépabac HLP (Hatier) par défaut rétabli" : "Manuel HLP intégré au Coach",
            subtitle: trimmed.isEmpty ? nil : trimmed,
            icon: "book.closed.fill",
            style: .success
        )
    }

    private func saveBookPhilo() {
        let trimmed = manuelPhiloInput.trimmingCharacters(in: .whitespacesAndNewlines)
        manuelPhiloInput = trimmed
        store.settings.manuelPhilo = trimmed
        store.saveSettings()
        store.showToast(
            trimmed.isEmpty ? "Prépabac Philo (Hatier) par défaut rétabli" : "Manuel Philo intégré au Coach",
            subtitle: trimmed.isEmpty ? nil : trimmed,
            icon: "building.columns.fill",
            style: .success
        )
    }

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
                    set: {
                        store.settings.confort = $0
                        store.saveSettings()
                        store.showToast(
                            $0 ? "Confort de lecture activé" : "Confort de lecture désactivé",
                            icon: "textformat.size",
                            style: .success
                        )
                    }
                ))
                Toggle("Animation de récompense en fin de bloc (croquettes du chat)", isOn: Binding(
                    get: { store.settings.animationRecompense },
                    set: {
                        store.settings.animationRecompense = $0
                        store.saveSettings()
                        store.showToast(
                            $0 ? "Récompense de fin de bloc activée" : "Récompense de fin de bloc désactivée",
                            icon: "sparkles",
                            style: .success
                        )
                    }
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
                        set: {
                            store.settings.voxtralVoice = $0
                            store.saveSettings()
                            store.showToast(
                                "Voix Voxtral : \(Self.voxtralVoiceNames[$0] ?? $0)",
                                icon: "waveform.circle.fill",
                                style: .success
                            )
                        }
                    )) {
                        Text("Marie").tag("voice_592")
                        Text("Camille").tag("voice_3141")
                        Text("Manon").tag("voice_3137")
                        Text("Léa").tag("voice_589")
                    }
                    .pickerStyle(.menu)
                    Text("Expressivité vocale Voxtral : \(String(format: "%.2f", store.settings.voxtralExpressiveness)) (sobre ↔ très vivante)")
                        .foregroundColor(AppTheme.muted).font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { min(1.55, max(0.85, store.settings.voxtralExpressiveness)) },
                            set: { store.settings.voxtralExpressiveness = $0; store.saveSettings() }
                        ),
                        in: 0.85...1.55,
                        step: 0.05,
                        onEditingChanged: { editing in
                            if !editing {
                                store.showToast(
                                    "Expressivité vocale enregistrée",
                                    subtitle: String(format: "Niveau %.2f", store.settings.voxtralExpressiveness),
                                    icon: "slider.horizontal.3",
                                    style: .success
                                )
                            }
                        }
                    )
                } else {
                    Picker("Voix du coach (voix françaises du Mac)", selection: Binding(
                        get: { store.settings.voiceName },
                        set: {
                            store.settings.voiceName = $0
                            store.saveSettings()
                            store.showToast("Voix du Mac enregistrée", subtitle: $0, icon: "speaker.wave.2.fill", style: .success)
                        }
                    )) {
                        ForEach(store.speech.frenchVoices(), id: \.id) { voice in
                            Text("\(voice.name) (\(voice.language))").tag(voice.name)
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Vitesse de la voix : \(String(format: "%.2f", store.settings.rate))")
                        .foregroundColor(AppTheme.muted).font(.subheadline)
                    Slider(
                        value: Binding(
                            get: { store.settings.rate },
                            set: { store.settings.rate = $0; store.saveSettings() }
                        ),
                        in: 0.8...1.2,
                        step: 0.05,
                        onEditingChanged: { editing in
                            if !editing {
                                store.showToast(
                                    "Vitesse de la voix enregistrée",
                                    subtitle: String(format: "%.2f×", store.settings.rate),
                                    icon: "gauge.medium",
                                    style: .success
                                )
                            }
                        }
                    )
                }
                Divider()
                Text("Personnalité du coach").foregroundColor(AppTheme.muted).font(.subheadline)
                SlidingPillSwitch(
                    options: CoachPersonality.allCases.map { p in
                        SlidingPillOption(value: p, label: p.label)
                    },
                    selection: Binding(
                        get: { store.settings.personality },
                        set: { newVal in
                            store.settings.personality = newVal
                            store.settings.voxtralExpressiveness = newVal.defaultExpressiveness
                            store.saveSettings()
                            store.showToast(
                                "Personnalité : \(newVal.label)",
                                subtitle: "Appliquée aux prochaines réponses",
                                icon: "sparkles",
                                style: .accent
                            )
                        }
                    )
                )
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
                SlidingPillSwitch(
                    options: [
                        SlidingPillOption(value: "texte", label: "Écrire", icon: "keyboard"),
                        SlidingPillOption(value: "vocal", label: "Parler", icon: "waveform")
                    ],
                    selection: Binding(
                        get: { store.settings.mode },
                        set: {
                            store.settings.mode = $0
                            store.saveSettings()
                            store.showToast(
                                $0 == "vocal" ? "Mode vocal par défaut activé" : "Mode écrit par défaut activé",
                                icon: $0 == "vocal" ? "waveform" : "keyboard",
                                style: .success
                            )
                        }
                    )
                )
            }
            .card()

            VStack(alignment: .leading, spacing: 14) {
                Text("Mes Prépabac, manuels & professeurs").font(.system(size: 17, weight: .bold))
                Text("Le Coach connaît déjà par défaut tes deux Prépabac Hatier (HLP & Philosophie). Indique ici les noms de tes professeurs pour qu'il en parle naturellement. Tout reste uniquement sur ce Mac.")
                    .font(.footnote)
                    .foregroundColor(AppTheme.muted)

                // Bloc Spécialité HLP
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        SubjectBadgePill(subject: .hlp)
                        Text("Spécialité HLP (coeff. 16)").font(.subheadline.weight(.bold))
                        Spacer()
                        if !store.settings.professeurHLP.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Label("Intégré : \(store.settings.professeurHLP)", systemImage: "checkmark.circle.fill")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(hex: 0xecfdf3))
                                .foregroundColor(Color(hex: 0x15803d))
                                .clipShape(Capsule())
                        }
                    }

                    Text("Professeur(s) d'HLP").font(.caption.weight(.semibold)).foregroundColor(AppTheme.muted)
                    HStack(spacing: 8) {
                        TextField("ex. : Mme Dupont (littérature), M. Martin (philo HLP)…", text: $professeurHLPInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveTeacherHLP() }
                            .accessibilityIdentifier("settingsProfesseurHLP")
                        Button("Enregistrer") { saveTeacherHLP() }
                            .secondaryButton(AppTheme.accent)
                            .accessibilityIdentifier("saveProfesseurHLPButton")
                    }

                    Text("Prépabac / manuel HLP (facultatif)").font(.caption.weight(.semibold)).foregroundColor(AppTheme.muted)
                    HStack(spacing: 8) {
                        TextField("Prépabac HLP Terminale — Cours & entraînement (Hatier)", text: $manuelHLPInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveBookHLP() }
                            .accessibilityIdentifier("settingsManuelHLP")
                        Button("Enregistrer") { saveBookHLP() }
                            .secondaryButton(AppTheme.accent)
                    }
                }
                .padding(12)
                .background(AppTheme.accentSoft.opacity(0.32))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Bloc Philosophie Tronc commun
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        SubjectBadgePill(subject: .philo)
                        Text("Philosophie Tronc commun (coeff. 8)").font(.subheadline.weight(.bold))
                        Spacer()
                        if !store.settings.professeurPhilo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Label("Intégré : \(store.settings.professeurPhilo)", systemImage: "checkmark.circle.fill")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(hex: 0xecfdf3))
                                .foregroundColor(Color(hex: 0x15803d))
                                .clipShape(Capsule())
                        }
                    }

                    Text("Professeur de Philosophie (Tronc commun)").font(.caption.weight(.semibold)).foregroundColor(AppTheme.muted)
                    HStack(spacing: 8) {
                        TextField("ex. : M. Bernard…", text: $professeurPhiloInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveTeacherPhilo() }
                            .accessibilityIdentifier("settingsProfesseurPhilo")
                        Button("Enregistrer") { saveTeacherPhilo() }
                            .secondaryButton(Color(hex: 0x4f46e5))
                            .accessibilityIdentifier("saveProfesseurPhiloButton")
                    }

                    Text("Prépabac / manuel Philosophie (facultatif)").font(.caption.weight(.semibold)).foregroundColor(AppTheme.muted)
                    HStack(spacing: 8) {
                        TextField("Prépabac Philosophie Terminale — Cours & entraînement (Hatier)", text: $manuelPhiloInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveBookPhilo() }
                            .accessibilityIdentifier("settingsManuelPhilo")
                        Button("Enregistrer") { saveBookPhilo() }
                            .secondaryButton(Color(hex: 0x4f46e5))
                    }
                }
                .padding(12)
                .background(Color(hex: 0xeef2ff).opacity(0.65))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0xc7d2fe), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    set: {
                        store.settings.model = $0
                        store.saveSettings()
                        store.showToast("Modèle Mistral sélectionné", subtitle: $0, icon: "cpu", style: .success)
                    }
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
                    set: {
                        store.settings.ocr = $0
                        store.saveSettings()
                        let label = $0 == "mistral" ? "Mistral OCR" : ($0 == "vision" ? "Vision hors ligne" : "Auto (Mistral + repli Vision)")
                        store.showToast("Moteur OCR enregistré", subtitle: label, icon: "doc.viewfinder", style: .success)
                    }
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
                        set: {
                            updater.setAutomaticallyChecks($0)
                            store.showToast(
                                $0 ? "Mises à jour automatiques activées" : "Mises à jour automatiques désactivées",
                                icon: "arrow.triangle.2.circlepath",
                                style: .success
                            )
                        }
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
                            store.showToast("Jeton GitHub enregistré", subtitle: maskKey(token), icon: "key.fill", style: .success)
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
                        store.showToast("Jeton GitHub supprimé", icon: "trash", style: .info)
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
            manuelHLPInput = store.settings.manuelHLP
            professeurHLPInput = store.settings.professeurHLP
            manuelPhiloInput = store.settings.manuelPhilo
            professeurPhiloInput = store.settings.professeurPhilo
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
        .onDisappear {
            // Sauvegarde discrète si Claudia a modifié un champ sans cliquer sur Enregistrer.
            let mHLP = manuelHLPInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let pHLP = professeurHLPInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let mPhilo = manuelPhiloInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let pPhilo = professeurPhiloInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if mHLP != store.settings.manuelHLP || pHLP != store.settings.professeurHLP
                || mPhilo != store.settings.manuelPhilo || pPhilo != store.settings.professeurPhilo {
                store.settings.manuelHLP = mHLP
                store.settings.professeurHLP = pHLP
                store.settings.manuelPhilo = mPhilo
                store.settings.professeurPhilo = pPhilo
                store.saveSettings()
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
