import Foundation
import Observation

/// Notification toast flottante animée (style 21st.dev / Sonner, #64).
struct AppToast: Identifiable, Equatable {
    enum Style: Equatable {
        case success
        case accent
        case info
        case warning
    }

    let id = UUID()
    let title: String
    let subtitle: String?
    let icon: String
    let style: Style
    let duration: Double
}

@Observable
final class AppStore {
    var sessions: [SessionEntry]
    var chat: [ChatMessage]
    var conversations: [ConversationThread]
    var activeConversationID: UUID?
    var homeworkRecords: [HomeworkRecord]
    /// Observations longitudinales distinctes par matière (`"hlp"` vs `"philo"`, #73).
    var coachObservations: [String: CoachObservation]
    var coachObservation: CoachObservation? {
        get { coachObservations[settings.activeSubject.rawValue] }
        set { coachObservations[settings.activeSubject.rawValue] = newValue }
    }
    var isRefreshingObservation = false
    /// Radar longitudinal de maîtrise des 6 compétences transversales HLP & Philo (#65).
    var skillProfile: SkillMasteryProfile
    /// Ateliers ciblés indépendants par matière (`"hlp"` vs `"philo"`, #73) pour basculer sans perdre son brouillon.
    var activeAteliers: [String: AtelierSession]
    var activeAtelier: AtelierSession? {
        get { activeAteliers[settings.activeSubject.rawValue] }
        set { activeAteliers[settings.activeSubject.rawValue] = newValue }
    }
    /// Codes d'annales déjà travaillés en atelier pour garantir des sujets toujours neufs (transfert).
    var completedAtelierAnnaleCodes: [String]
    var isPreparingAtelier = false
    var isScanningPrepabac = false
    var isScanningAtelierWork = false
    var isMarkingAtelier = false
    var isAtelierCoachThinking = false
    var atelierVoiceEnabled = false
    var atelierStatusMessage = ""
    /// Widget actuellement agrandi in situ sur la page d'Accueil (#59).
    var expandedWidget: HomeWidgetID? = nil
    /// Minuteur partagé du Bloc 45 min : continue de tourner en arrière-plan quand le widget est réduit.
    let sessionTimer = SessionTimer()
    var planning: [Int: DayPlan]
    var checklist: [Bool]
    var settings: Settings
    var extraits: [ManuelExtrait]
    var reward = RewardState()
    var activeToast: AppToast? = nil
    private var toastDismissTask: Task<Void, Never>? = nil
    var chatSending = false
    var chatError = ""
    var lastPromptForCopy = ""
    /// Pages de devoir / manuel jointes dans le Coach (partagées entre saisie écrite, dictée et conversation vocale).
    var pendingHomeworkPages: [PackagedPage] = []
    /// Note optionnelle saisie manuellement par l'élève avant l'envoi des pages (ex. « 9 » ou « 11,5 ») (#90).
    var pendingHomeworkGradeText: String = ""
    var isProcessingHomework = false
    var homeworkProcessingMessage = ""
    var homeworkWarningMessage = ""
    /// Mesures distinctes (Spécification §4) : délai avant une éventuelle phrase d'attente
    /// et délai avant le premier conseil utile.
    var lastAckLatencyMs: Int?
    var lastFirstAdviceLatencyMs: Int?
    var lastEvidenceBundle: EvidenceBundle?
    private var dernierePhraseAttente: String?
    var hasCompletedOnboarding: Bool
    static let cleOnboarding = "coachHLP.hasCompletedOnboarding"

    let speech = SpeechService()
    let voice = VoiceConversationController()

    private let defaults: UserDefaults

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Self.cleOnboarding)
            || ProcessInfo.processInfo.arguments.contains("-uitest-onboarding-done")
        sessions = []
        chat = []
        conversations = []
        activeConversationID = nil
        homeworkRecords = []
        coachObservations = [:]
        skillProfile = SkillMasteryProfile.empty()
        activeAteliers = [:]
        completedAtelierAnnaleCodes = []
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        sessions = load("sessions", [SessionEntry].self, [])
        chat = load("chat", [ChatMessage].self, [])
        conversations = load("conversations", [ConversationThread].self, [])
        homeworkRecords = load("homeworkRecords", [HomeworkRecord].self, [])
        let loadedObservations = load("coachObservations", [String: CoachObservation].self, [:])
        if !loadedObservations.isEmpty {
            coachObservations = loadedObservations
        } else if let legacyObs = load("coachObservation", CoachObservation?.self, nil) {
            coachObservations[BacSubject.hlp.rawValue] = legacyObs
        }
        completedAtelierAnnaleCodes = load("completedAtelierAnnaleCodes", [String].self, [])
        let loadedAteliers = load("activeAteliers", [String: AtelierSession].self, [:])
        if !loadedAteliers.isEmpty {
            activeAteliers = loadedAteliers
        } else if let legacyAtelier = load("activeAtelier", AtelierSession?.self, nil) {
            activeAteliers[legacyAtelier.subject.rawValue] = legacyAtelier
        }
        let loadedProfile = load("skillProfile", SkillMasteryProfile?.self, nil)
        if var p = loadedProfile {
            p.ensureAllSkills()
            skillProfile = p
        } else {
            skillProfile = SkillMasteryProfile.bootstrap(
                from: homeworkRecords,
                sessions: sessions,
                conversations: conversations
            )
        }
        planning = load("planning", [Int: DayPlan].self, [:])
        checklist = load("checklist", [Bool].self, [Bool](repeating: false, count: CHECKLIST_ITEMS.count))
        settings = load("settings", Settings.self, Settings())
        extraits = load("extraits", [ManuelExtrait].self, [])
        if !chat.isEmpty {
            if let existing = conversations.first(where: { $0.messages == chat }) {
                activeConversationID = existing.id
            } else {
                let now = Date()
                let migrated = ConversationThread(
                    subject: settings.activeSubject,
                    title: ConversationThread.makeTitle(from: chat, fallbackDate: now),
                    createdAt: now,
                    updatedAt: now,
                    messages: chat
                )
                conversations.insert(migrated, at: 0)
                activeConversationID = migrated.id
                save("conversations", conversations)
            }
        }
        // Si le fil chargé appartient à l'autre matière (ex. migration depuis une version antérieure),
        // aligne immédiatement le fil actif sur la matière sélectionnée (#88).
        if let activeID = activeConversationID,
           let thread = conversations.first(where: { $0.id == activeID }),
           thread.subject != settings.activeSubject {
            if let matching = conversations.first(where: { $0.subject == settings.activeSubject }) {
                activeConversationID = matching.id
                chat = matching.messages
            } else {
                activeConversationID = nil
                chat = []
            }
        }
        #if DEBUG
        // Tests UI : lancer l'app avec COACHHLP_FAKE_API=1 pour remplacer l'API Mistral par un fake.
        if ProcessInfo.processInfo.environment["COACHHLP_FAKE_API"] == "1" {
            APIMode.override = FakeCoachAPI()
        }
        #endif
    }

    /// Vrai tant que l'élève n'a pas encore défini son planning et que
    /// l'onboarding n'a pas déjà été complété.
    var needsOnboarding: Bool {
        planning.isEmpty && !hasCompletedOnboarding
    }

    /// À appeler quand l'élève enregistre son planning pendant l'onboarding :
    /// pose le flag persisté pour ne plus re-proposer l'onboarding.
    func completeOnboarding() {
        hasCompletedOnboarding = true
        defaults.set(true, forKey: Self.cleOnboarding)
    }

    private func load<T: Decodable>(_ key: String, _ type: T.Type, _ defaultValue: T) -> T {
        guard let data = defaults.data(forKey: "coachHLP." + key) else { return defaultValue }
        return (try? decoder.decode(type, from: data)) ?? defaultValue
    }

    private func save<T: Encodable>(_ key: String, _ value: T) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: "coachHLP." + key)
        }
    }

    func saveSessions() { save("sessions", sessions) }
    func saveChat() {
        save("chat", chat)
        syncActiveConversation()
    }
    func saveConversations() { save("conversations", conversations) }
    func saveHomeworkRecords() { save("homeworkRecords", homeworkRecords) }
    func saveCoachObservation() {
        if coachObservations.isEmpty {
            defaults.removeObject(forKey: "coachHLP.coachObservations")
            defaults.removeObject(forKey: "coachHLP.coachObservation")
        } else {
            save("coachObservations", coachObservations)
            if let hlpObs = coachObservations[BacSubject.hlp.rawValue] {
                save("coachObservation", hlpObs)
            } else {
                defaults.removeObject(forKey: "coachHLP.coachObservation")
            }
        }
    }
    func saveSkillProfile() { save("skillProfile", skillProfile) }
    func saveActiveAtelier() {
        if activeAteliers.isEmpty {
            defaults.removeObject(forKey: "coachHLP.activeAteliers")
            defaults.removeObject(forKey: "coachHLP.activeAtelier")
        } else {
            save("activeAteliers", activeAteliers)
            if let current = activeAtelier {
                save("activeAtelier", current)
            } else {
                defaults.removeObject(forKey: "coachHLP.activeAtelier")
            }
        }
    }
    func saveCompletedAtelierAnnales() {
        save("completedAtelierAnnaleCodes", completedAtelierAnnaleCodes)
    }
    func savePlanning() { save("planning", planning) }
    func saveChecklist() { save("checklist", checklist) }
    func saveSettings() { save("settings", settings) }
    func saveExtraits() { save("extraits", extraits) }

    /// Affiche un toast flottant animé en bas de l'écran avec fermeture automatique (#64).
    @MainActor
    func showToast(
        _ title: String,
        subtitle: String? = nil,
        icon: String = "checkmark.circle.fill",
        style: AppToast.Style = .success,
        duration: Double = 2.8
    ) {
        toastDismissTask?.cancel()
        let toast = AppToast(title: title, subtitle: subtitle, icon: icon, style: style, duration: duration)
        activeToast = toast
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0.4, duration) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self.activeToast?.id == toast.id {
                self.activeToast = nil
            }
        }
    }

    @MainActor
    func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeToast = nil
    }

    /// Bascule entre Mode HLP (spécialité, coeff. 16) et Mode Philo (tronc commun, coeff. 8) (#72, #73, #88).
    /// Chaque matière conserve ses propres notes, son observation, son fil de discussion actif et son atelier :
    /// un échange HLP ne peut donc jamais fuiter dans l'historique envoyé au Coach en Mode Philo (et inversement).
    @MainActor
    func switchSubject(to newSubject: BacSubject) {
        guard settings.activeSubject != newSubject else { return }
        speech.stop()
        if !chat.isEmpty {
            syncActiveConversation()
        }
        settings.activeSubject = newSubject
        saveSettings()

        if let latestForSubject = conversations.first(where: { $0.subject == newSubject }) {
            activeConversationID = latestForSubject.id
            chat = latestForSubject.messages
        } else {
            activeConversationID = nil
            chat = []
        }
        chatError = ""
        lastPromptForCopy = ""
        save("chat", chat)

        showToast(
            "\(newSubject.modeLabel) activé",
            subtitle: "\(newSubject.fullTitle) (coeff. \(newSubject.coefficient))",
            icon: newSubject.icon,
            style: .accent
        )
    }

    /// Bascule automatiquement le moteur vocal sur Voxtral dès qu'une clé API Mistral
    /// est enregistrée, sauf si l'élève a choisi manuellement un autre moteur dans Réglages (#63).
    func applyDefaultVoiceForAPIKey(hasAPIKey: Bool) {
        guard hasAPIKey, !settings.ttsUserChosen, settings.tts != "voxtral" else { return }
        settings.tts = "voxtral"
        saveSettings()
    }

    func addExtrait(source: String, texte: String) {
        extraits.append(ManuelExtrait(date: Date(), source: source, texte: texte))
        saveExtraits()
    }

    /// Enregistre le bilan du bloc. `blocTermine` est vrai quand le minuteur a
    /// atteint la phase Bilan : la récompense de fin de session s'affiche alors,
    /// sauf si l'animation est désactivée dans les réglages (accessibilité).
    func addSession(objectif: String, competence: String, note: Double?, bilan: String, blocTermine: Bool = false, subject: BacSubject? = nil) {
        sessions.append(SessionEntry(
            subject: subject ?? settings.activeSubject,
            date: Date(),
            objectif: objectif,
            competence: competence,
            note: note,
            bilan: bilan
        ))
        saveSessions()
        reward.celebrate(
            blocTermine: blocTermine,
            animationActivee: settings.animationRecompense,
            sessionsEnregistrees: sessions.count
        )
    }

    func exportCarnetJSON() -> Data {
        (try? encoder.encode(sessions)) ?? Data("[]".utf8)
    }

    func clearSessions() {
        sessions = []
        saveSessions()
    }

    /// Synchronise le fil actif `chat` dans l'historique persisté `conversations` (issue #49).
    private func syncActiveConversation() {
        guard !chat.isEmpty else { return }
        let now = Date()
        if let activeID = activeConversationID,
           let idx = conversations.firstIndex(where: { $0.id == activeID }) {
            conversations[idx].messages = chat
            conversations[idx].updatedAt = now
            if conversations[idx].title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                conversations[idx].title = ConversationThread.makeTitle(from: chat, fallbackDate: conversations[idx].createdAt)
            }
        } else {
            let thread = ConversationThread(
                subject: settings.activeSubject,
                title: ConversationThread.makeTitle(from: chat, fallbackDate: now),
                createdAt: now,
                updatedAt: now,
                messages: chat
            )
            conversations.insert(thread, at: 0)
            activeConversationID = thread.id
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        if conversations.count > 100 {
            conversations = Array(conversations.prefix(100))
        }
        saveConversations()
    }

    /// Archive l'échange courant (déjà dans l'historique) et ouvre une nouvelle conversation vierge.
    func startNewConversation() {
        speech.stop()
        if !chat.isEmpty {
            syncActiveConversation()
        }
        activeConversationID = nil
        chat = []
        chatError = ""
        lastPromptForCopy = ""
        save("chat", chat)
    }

    /// Rouvre une conversation passée depuis l'historique en alignant la matière active sur celle du fil.
    func openConversation(_ id: UUID) {
        guard let thread = conversations.first(where: { $0.id == id }) else { return }
        speech.stop()
        if !chat.isEmpty, activeConversationID != id {
            syncActiveConversation()
        }
        if settings.activeSubject != thread.subject {
            settings.activeSubject = thread.subject
            saveSettings()
        }
        activeConversationID = thread.id
        chat = thread.messages
        chatError = ""
        lastPromptForCopy = ""
        save("chat", chat)
    }

    /// Supprime un fil précis de l'historique (et vide l'écran si c'était le fil actif ou le chat courant).
    func deleteConversation(_ id: UUID) {
        let deletedMessages = conversations.first(where: { $0.id == id })?.messages
        conversations.removeAll { $0.id == id }
        saveConversations()
        let matchesCurrentChat = (activeConversationID == id)
            || (deletedMessages != nil && !chat.isEmpty && chat == deletedMessages)
        if matchesCurrentChat {
            speech.stop()
            activeConversationID = nil
            chat = []
            chatError = ""
            lastPromptForCopy = ""
            save("chat", chat)
        }
    }

    var activeConversation: ConversationThread? {
        guard let id = activeConversationID else { return nil }
        return conversations.first { $0.id == id }
    }

    func clearChat() {
        speech.stop()
        if let activeID = activeConversationID {
            conversations.removeAll { $0.id == activeID }
            saveConversations()
        }
        activeConversationID = nil
        chat = []
        chatError = ""
        lastPromptForCopy = ""
        save("chat", chat)
    }

    func wipeAll() {
        sessions = []
        chat = []
        conversations = []
        activeConversationID = nil
        homeworkRecords = []
        coachObservations = [:]
        skillProfile = SkillMasteryProfile.empty()
        activeAteliers = [:]
        completedAtelierAnnaleCodes = []
        atelierStatusMessage = ""
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        pendingHomeworkPages = []
        pendingHomeworkGradeText = ""
        homeworkProcessingMessage = ""
        homeworkWarningMessage = ""
        reward = RewardState()
        hasCompletedOnboarding = false
        ["sessions", "chat", "conversations", "homeworkRecords", "coachObservation", "coachObservations", "skillProfile", "activeAtelier", "activeAteliers", "completedAtelierAnnaleCodes", "planning", "checklist", "settings", "extraits", "hasCompletedOnboarding"].forEach {
            defaults.removeObject(forKey: "coachHLP." + $0)
        }
        KeychainHelper.delete()
        KeychainHelper.deleteGitHubToken()
        lastPromptForCopy = ""
        chatError = ""
    }

    /// Empaquette `pendingHomeworkPages` en un seul PDF, lance Mistral OCR + Vision manuscrit,
    /// puis envoie le tout au Coach. Affiche IMMÉDIATEMENT la bulle utilisateur (question + pages
    /// envoyées) dès le clic sur Envoyer pour que ce qu'elle a écrit ou dicté ne disparaisse jamais.
    @MainActor
    @discardableResult
    func submitPendingHomework(
        userNote: String,
        fromVoiceLoop: Bool = false,
        shouldSpeak: @escaping () -> Bool = { true }
    ) async -> Bool {
        guard !pendingHomeworkPages.isEmpty, !isProcessingHomework else { return false }
        let pagesToProcess = pendingHomeworkPages
        let savedGradeText = pendingHomeworkGradeText
        let manualGrade = parseManualGradeInput(savedGradeText) ?? extractGradeOutOf20(from: userNote)
        let pageCount = pagesToProcess.count
        let pagesLabel = "\(pageCount) page\(pageCount > 1 ? "s" : "")"
        let trimmedNote = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayHeader = trimmedNote.isEmpty
            ? "Peux-tu analyser ce devoir corrigé (\(pagesLabel)) et les annotations de mon professeur ?"
            : trimmedNote
        let gradeBadge = manualGrade.map { " · Note : \(formatGradeOutOf20($0))" } ?? ""

        // Bulle utilisateur immédiate (optimiste) + libération du champ de saisie.
        let optimisticMessage = ChatMessage(
            role: .user,
            text: "\(displayHeader)\n\n(✓ \(pagesLabel) envoyée\(pageCount > 1 ? "s" : "")\(gradeBadge) — lecture Mistral en cours…)"
        )
        chat.append(optimisticMessage)
        saveChat()
        pendingHomeworkPages = []
        pendingHomeworkGradeText = ""
        homeworkWarningMessage = ""
        isProcessingHomework = true
        homeworkProcessingMessage = "Lecture de \(pagesLabel) en cours…"

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        if settings.mode == "vocal", APIMode.override == nil, shouldSpeak() {
            let acc = "C'est bien reçu, je lis tes \(pagesLabel) et les annotations de ton prof…"
            speech.speak(acc, settings: settings, apiKey: key, expressiveness: settings.voxtralExpressiveness)
        }

        let packaged = await Task.detached(priority: .userInitiated) {
            DocumentPackager.package(pages: pagesToProcess)
        }.value

        guard let packaged else {
            isProcessingHomework = false
            homeworkProcessingMessage = ""
            homeworkWarningMessage = "Impossible d'assembler les pages en document PDF."
            chat.removeAll { $0.id == optimisticMessage.id }
            saveChat()
            pendingHomeworkPages = pagesToProcess
            pendingHomeworkGradeText = savedGradeText
            return false
        }

        let ocrResult = await OCRService.extractDocument(
            packaged,
            mode: settings.ocr,
            apiKey: key,
            visionModel: settings.model,
            analyzeHandwriting: true,
            skipGradeDetection: manualGrade != nil
        ) { step in
            await MainActor.run {
                self.homeworkProcessingMessage = step
            }
        }

        isProcessingHomework = false
        homeworkProcessingMessage = ""
        guard ocrResult.hasContent else {
            homeworkWarningMessage = ocrResult.warning ?? "Aucun texte n'a pu être lu sur ces pages. Vérifie la netteté des photos."
            chat.removeAll { $0.id == optimisticMessage.id }
            saveChat()
            pendingHomeworkPages = pagesToProcess
            pendingHomeworkGradeText = savedGradeText
            return false
        }
        if let warn = ocrResult.warning {
            homeworkWarningMessage = warn
        }
        sendHomework(
            userNote: userNote,
            ocrResult: ocrResult,
            manualGrade: manualGrade,
            fromVoiceLoop: fromVoiceLoop,
            existingUserMessageID: optimisticMessage.id,
            shouldSpeak: shouldSpeak
        )
        return true
    }

    /// Envoie un devoir corrigé multi-pages (ou un document importé) directement au Coach :
    /// affiche (ou met à jour) une bulle utilisateur concise et transmet au modèle le texte OCR +
    /// les annotations manuscrites déchiffrées avec une consigne de synthèse exécutive + cartes [CHOIX].
    func sendHomework(
        userNote: String,
        ocrResult: MultiPageOCRResult,
        manualGrade: Double? = nil,
        fromVoiceLoop: Bool = false,
        existingUserMessageID: UUID? = nil,
        shouldSpeak: @escaping () -> Bool = { true }
    ) {
        let trimmedNote = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let pagesLabel = "\(ocrResult.pageCount) page\(ocrResult.pageCount > 1 ? "s" : "")"
        let displayHeader = trimmedNote.isEmpty
            ? "Peux-tu analyser ce devoir corrigé (\(pagesLabel)) et les annotations de mon professeur ?"
            : trimmedNote

        // Extrait la note AVANT d'assembler le prompt afin que le Coach en tienne impérativement compte (#83 / #84 / #90).
        let detectedGrade = manualGrade
            ?? extractGradeOutOf20(from: trimmedNote)
            ?? ocrResult.detectedGrade
            ?? extractGradeOutOf20(from: ocrResult.teacherAnnotations)
            ?? extractGradeOutOf20(from: ocrResult.documentText)
        let gradeMeta = detectedGrade.map { " · Note : \(formatGradeOutOf20($0))" } ?? ""
        let meta = "✓ \(pagesLabel) envoyée\(ocrResult.pageCount > 1 ? "s" : "") · \(ocrResult.engine.rawValue)\(gradeMeta)"
        let gradeLine: String
        let bridgeTitle: String
        if let detectedGrade {
            let formatted = formatGradeOutOf20(detectedGrade)
            gradeLine = "- **Note relevée sur la copie : \(formatted)** (objectif visé : **15/20**). Prends impérativement cette note exacte en compte dans ton diagnostic."
            bridgeTitle = "Pourquoi tu as eu \(formatted) plutôt que 15/20"
        } else {
            gradeLine = "- **Note sur 20** : aucune note chiffrée n'a été extraite automatiquement ; vérifie attentivement s'il en figure une sur les pages de la copie ou dans les annotations (si la copie n'est pas notée ou la note coupée, mentionne-le brièvement en français courant sans jamais utiliser le sigle « OCR », et demande-la-lui simplement)."
            bridgeTitle = "Pourquoi ta copie n'est pas encore à 15/20"
        }

        let prepabacInstruction: String
        let atelierTagInstruction: String
        if settings.activeSubject == .philo {
            prepabacInstruction = "suivi d'une courte puce dédiée indiquant les pages exactes du **Prépabac Philosophie Terminale (Hatier)** recommandées (fiches numérotées exactes entre Fiche 1 et Fiche 51 + Mémo visuel + fiche de La Liste des Méthodes Philo, JAMAIS de fiches HLP ni de confusion entre numéro de chapitre Ch. 1–17 et numéro de fiche)."
            atelierTagInstruction = "Si un entraînement guidé est pertinent, la balise `[ATELIER:competence|Notion]` avec l'une des **17 notions officielles de Philosophie** (ex. `La vérité`, `La liberté`, `La conscience`, jamais un thème HLP)."
        } else {
            prepabacInstruction = "suivi d'une courte puce dédiée indiquant les pages exactes du **Prépabac HLP Terminale (Hatier)** recommandées (fiches numérotées précises entre Fiche 1 et Fiche 34 + Mémo visuel + Fiche 35 ou 36, jamais une plage vague)."
            atelierTagInstruction = "Si un entraînement guidé est pertinent, la balise `[ATELIER:competence|Theme]` avec l'un des **6 thèmes officiels d'HLP**."
        }

        let coachingGuide = """
        \(displayHeader)

        Consignes d'analyse (synthèse exécutive de haute précision + vérification factuelle stricte + transition explicative sur la note + approfondissement à la carte, fond avant la forme, français 100 % naturel sans émojis ni anglicismes) :
        - Entre directement dans l'analyse : aucune auto-présentation, aucun préambule ni rappel de ton rôle. N'utilise aucun émoji et aucun sigle technique anglais (dis « la lecture de ta copie » ou « les photos », jamais « OCR »).
        \(gradeLine)
        - **VÉRIFICATION FACTUELLE OBLIGATOIRE (ZÉRO OUBLI)** : avant de rédiger, vérifie **chaque paire auteur ↔ œuvre, chaque citation, chaque siècle et chaque thèse** présents dans le texte de la copie. S'il existe une ou plusieurs **erreurs factuelles manifestes** (ex. œuvre attribuée au mauvais auteur, citation attribuée à un autre penseur, contresens net sur une thèse, erreur d'époque), tu DOIS **les signaler franchement et sans détour** (en commençant la section « \(bridgeTitle) » par **Attention — erreurs factuelles à corriger tout de suite :**, sans émoji) en indiquant clairement ce qui est faux et la vraie référence exacte — **même si le professeur ne l'a pas relevé dans la marge** — et ne compte JAMAIS une référence mal attribuée parmi ses points forts !
        - **MISE EN PAGE ÉDITORIALE AÉRÉE OBLIGATOIRE (ZÉRO MUR DE TEXTE)** : utilise impérativement de vrais titres Markdown `### `, une ligne vide entre chaque bloc, des **puces courtes (`- `)** de 1 à 2 lignes maximum avec les mots clés en **gras**, et des blocs citation `> ` pour les encadrés (l'interface retire le Markdown avant la voix, donc soigne la lecture visuelle !).
        - Donne une **synthèse exécutive claire, fidèle et structurée** avec exactement 4 titres `### ` dans cet ordre :
          - `### Ce qui fonctionne déjà bien`
            2 puces `- ` courtes et précises ancrées UNIQUEMENT dans les vrais auteurs, arguments ou passages réellement présents ET factuellement justes dans la copie (et les remarques positives du professeur s'il y en a). N'invente et ne confonds JAMAIS un auteur ou une œuvre, et n'inclus jamais une référence mal attribuée comme point fort.
          - `### Annotations clés de ton professeur` (utilise son nom s'il figure dans ton contexte)
            3 à 5 puces `- ` courtes (1 ligne chacune) synthétisant les **3 à 5 remarques manuscrites les plus décisives** (note/appréciation générale, problématique, plan, argumentation, exemples, conclusion — citation exacte en **gras** + ce qu'il attend concrètement). Ne fais PAS une liste exhaustive de chaque « ? » mineur (garde le décryptage exhaustif pour l'Option A). Si une annotation porte `(?)` ou `[illisible]` ou semble incohérente avec la copie, ne bâtis JAMAIS un conseil dessus et signale honnêtement l'incertitude.
          - `### \(bridgeTitle)`
            - Si la copie contient des erreurs factuelles manifestes, commence par un encadré dédié :
              `> Attention — erreurs factuelles à corriger tout de suite :` suivi sur des puces ou points concis de chaque fausse attribution + vraie référence exacte.
            - Ensuite, 2 à 3 phrases claires (ou 2 puces courtes) faisant la **transition explicite** reliant ce que Claudia a écrit et ce que le professeur a relevé aux critères réels du bac — explique clairement *la raison pour laquelle* elle obtient cette note plutôt que le **15/20** qu'elle vise.
            - Termine cette section par un court encadré bonus distinct :
              `> Bonus 16–19/20 :` 1 à 2 phrases expliquant ce que font concrètement les copies d'excellence sur ce type de sujet.
          - `### Priorité n° 1 pour atteindre 15/20`
            1 axe majeur concret et actionnable (avec une formule de méthode en **gras**, sans jamais rédiger à sa place ni pinailler sur l'orthographe/grammaire), \(prepabacInstruction)
        - Termine STRICTEMENT dans cet ordre, sans AUCUN paragraphe supplémentaire après la question :
          1. La question exacte : « Souhaites-tu que j’aille plus dans le détail ? »
          2. \(atelierTagInstruction)
          3. Le bloc `[CHOIX]` de 3 cartes cliquables :
             - A | Décrypter en détail chaque annotation du professeur
             - B | Travailler le fond, la progression et les transitions sur cette copie
             - C | 3 actions concrètes et un mini-exercice ciblé pour le prochain devoir
        """
        sendChat(
            coachingGuide,
            pieceJointe: (nom: "Devoir corrigé · \(pagesLabel) · \(ocrResult.engine.rawValue)", texte: ocrResult.combinedForCoach),
            fromVoiceLoop: fromVoiceLoop,
            displayOverride: "\(displayHeader)\n\n(\(meta))",
            existingUserMessageID: existingUserMessageID,
            shouldSpeak: shouldSpeak
        )

        // Enregistre automatiquement le devoir dans le journal longitudinal (#53).
        let summaryExcerpt = String(
            (ocrResult.teacherAnnotations.isEmpty ? ocrResult.documentText : ocrResult.teacherAnnotations)
                .replacingOccurrences(of: "\n", with: " ")
                .prefix(260)
        )
        let record = HomeworkRecord(
            subject: settings.activeSubject,
            date: Date(),
            title: trimmedNote.isEmpty ? "Devoir corrigé (\(pagesLabel))" : String(trimmedNote.prefix(64)),
            grade: detectedGrade,
            pageCount: ocrResult.pageCount,
            summary: summaryExcerpt,
            conversationID: activeConversationID
        )
        recordHomework(record)
    }

    /// Ajoute un devoir analysé au journal longitudinal (#53) et met à jour l'observation macro + radar de maîtrise (#65).
    func recordHomework(_ record: HomeworkRecord) {
        homeworkRecords.insert(record, at: 0)
        if homeworkRecords.count > 60 {
            homeworkRecords = Array(homeworkRecords.prefix(60))
        }
        saveHomeworkRecords()
        skillProfile = SkillMasteryProfile.bootstrap(
            from: homeworkRecords,
            sessions: sessions,
            conversations: conversations,
            existing: skillProfile
        )
        saveSkillProfile()
        if APIMode.override == nil {
            let recordSubject = record.subject
            Task { @MainActor in
                await refreshCoachObservation(for: recordSubject)
            }
        }
    }

    /// Dernier devoir analysé rattaché à la conversation active (pour la pastille de correction de note — #90).
    var latestHomeworkRecordForActiveConversation: HomeworkRecord? {
        guard let activeID = activeConversationID else { return nil }
        return homeworkRecords.first { $0.conversationID == activeID }
    }

    /// Corrige en 1 clic la note du devoir de la conversation active (met à jour `HomeworkRecord` + Progression
    /// immédiatement et demande au Coach de recaler brièvement son analyse sur la vraie note) (#90).
    @MainActor
    func correctLatestHomeworkGrade(_ newGrade: Double, recalibrateWithCoach: Bool = true) {
        let clamped = max(0.0, min(20.0, (newGrade * 100).rounded() / 100))
        let formatted = formatGradeOutOf20(clamped)
        var previousGrade: Double? = nil

        if let activeID = activeConversationID,
           let idx = homeworkRecords.firstIndex(where: { $0.conversationID == activeID }) {
            previousGrade = homeworkRecords[idx].grade
            homeworkRecords[idx].grade = clamped
            saveHomeworkRecords()
            refreshSkillProfileFromHistory()
            if APIMode.override == nil {
                let recordSubject = homeworkRecords[idx].subject
                Task { @MainActor in
                    await refreshCoachObservation(for: recordSubject)
                }
            }
        } else if let idx = homeworkRecords.firstIndex(where: { $0.subject == settings.activeSubject }) {
            previousGrade = homeworkRecords[idx].grade
            homeworkRecords[idx].grade = clamped
            saveHomeworkRecords()
            refreshSkillProfileFromHistory()
        }

        showToast("Note mise à jour : \(formatted)", icon: "checkmark.circle.fill", style: .success)

        guard recalibrateWithCoach else { return }
        let prevClause = previousGrade.map { " (et non \(formatGradeOutOf20($0)))" } ?? ""
        let followUp = "Correction de note : j'ai eu \(formatted)\(prevClause) sur ce devoir. Peux-tu recaler brièvement ton analyse « Pourquoi tu as eu \(formatted) plutôt que 15/20 » en 3 points concis sans répéter tout le reste ?"
        sendChat(followUp)
    }

    // MARK: - Atelier ciblé HLP (#65) : Rappel → Transfert → Prépabac → Bloc 45 min → Correction & Débriefing

    /// Synchronise le radar des 6 compétences HLP à partir des copies, séances et échanges actuels.
    func refreshSkillProfileFromHistory() {
        skillProfile = SkillMasteryProfile.bootstrap(
            from: homeworkRecords,
            sessions: sessions,
            conversations: conversations,
            existing: skillProfile
        )
        saveSkillProfile()
    }

    /// Lance un nouvel Atelier ciblé (HLP ou Philosophie Tronc commun) sur une annale officielle neuve.
    @MainActor
    @discardableResult
    func startTargetedAtelier(
        for requestedSkill: HLPSkill? = nil,
        subject: BacSubject? = nil,
        theme: String? = nil,
        openSessionWidget: Bool = true
    ) -> AtelierSession {
        refreshSkillProfileFromHistory()
        let activeSubject = subject ?? settings.activeSubject
        let chosenTheme = theme ?? (activeSubject == .philo ? settings.notionPhilo : settings.theme)
        let bookTitle = activeSubject == .philo ? settings.manuelPhilo : settings.manuelHLP
        let proposal = AtelierEngine.buildProposal(
            profile: skillProfile,
            subject: activeSubject,
            requestedSkill: requestedSkill,
            preferredTheme: chosenTheme,
            completedAnnaleCodes: Set(completedAtelierAnnaleCodes),
            manuelHLP: bookTitle
        )
        if settings.activeSubject != activeSubject {
            settings.activeSubject = activeSubject
            saveSettings()
        }
        activeAteliers[activeSubject.rawValue] = proposal
        saveActiveAtelier()
        atelierStatusMessage = ""
        sessionTimer.reset()
        if openSessionWidget {
            expandedWidget = .session
        }
        return proposal
    }

    /// Change l'annale de l'atelier en cours pour un autre sujet officiel neuf (sans perdre le rappel).
    @MainActor
    func swapActiveAtelierAnnale(to specificAnnale: SujetAnnale? = nil) {
        guard var atelier = activeAtelier else { return }
        let nextAnnale: SujetAnnale
        if let specificAnnale {
            nextAnnale = specificAnnale
        } else {
            var excluded = Set(completedAtelierAnnaleCodes)
            excluded.insert(atelier.annale.code)
            let entry = skillProfile.entry(for: atelier.skill)
            nextAnnale = AnnalesBank.selectFreshPaper(
                for: atelier.skill,
                subject: atelier.subject,
                preferredTheme: nil,
                excluding: excluded,
                preferredDifficulty: entry.level.recommendedDifficulty
            )
        }
        atelier.annale = nextAnnale
        atelier.evaluation = nil
        atelier.currentStep = .preparer
        atelier.prepNotes = AtelierPrepNotes()
        atelier.coachTurns = []
        atelier.readyToWriteSuggested = false
        atelier.prepabacPrompt = atelier.prepabacRecommendation.atelierPromptText
        activeAtelier = atelier
        saveActiveAtelier()
        showToast("Nouveau sujet sélectionné", subtitle: "\(nextAnnale.annee) — \(nextAnnale.auteur)", icon: "arrow.triangle.2.circlepath", style: .accent)
    }

    @MainActor
    func setActiveAtelierExercisePart(_ part: AtelierExercisePart) {
        guard var atelier = activeAtelier else { return }
        atelier.exercisePart = part
        atelier.prepabacPrompt = atelier.prepabacRecommendation.atelierPromptText
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func setActiveAtelierStep(_ step: AtelierStep, autoStartTimer: Bool = false) {
        guard var atelier = activeAtelier else { return }
        atelier.currentStep = step
        if step == .rediger {
            speech.stop()
        }
        var openingToSpeak: String? = nil
        if (step == .reflechir || step == .debriefer), atelier.turns(for: step).isEmpty {
            let opening = AtelierEngine.openingCoachTurn(for: atelier, step: step)
            atelier.coachTurns.append(AtelierCoachTurn(role: .assistant, text: opening, step: step))
            if atelierVoiceEnabled && APIMode.override == nil {
                openingToSpeak = opening
            }
        }
        activeAtelier = atelier
        saveActiveAtelier()
        sessionTimer.selectPhase(step.correspondingTimerPhaseIndex)
        if autoStartTimer && !sessionTimer.running {
            sessionTimer.toggle()
        }
        if let text = openingToSpeak {
            let key = KeychainHelper.load()
            speech.speak(text, settings: settings, apiKey: key, expressiveness: settings.voxtralExpressiveness)
        }
    }

    @MainActor
    func setActiveAtelierWritingMode(_ mode: AtelierWritingMode) {
        guard var atelier = activeAtelier else { return }
        atelier.writingMode = mode
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func updateActiveAtelierPrepNotes(problematique: String? = nil, axes: String? = nil, exemples: String? = nil) {
        guard var atelier = activeAtelier else { return }
        if let problematique { atelier.prepNotes.problematique = problematique }
        if let axes { atelier.prepNotes.axes = axes }
        if let exemples { atelier.prepNotes.exemples = exemples }
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func clearActiveAtelierPrepabac() {
        guard var atelier = activeAtelier else { return }
        atelier.prepabacAttachment = nil
        atelier.prepabacSummary = nil
        atelier.structuredLessonGuide = nil
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func updateActiveAtelierDraft(_ text: String) {
        guard var atelier = activeAtelier else { return }
        atelier.draftText = text
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func togglePrepabacModelAnswerLock() {
        guard var atelier = activeAtelier, var prep = atelier.prepabacAttachment else { return }
        prep.containsModelAnswer.toggle()
        atelier.prepabacAttachment = prep
        activeAtelier = atelier
        saveActiveAtelier()
    }

    @MainActor
    func dismissActiveAtelier() {
        speech.stop()
        activeAtelier = nil
        atelierStatusMessage = ""
        saveActiveAtelier()
    }

    /// Scanne 1 à 4+ pages du Prépabac (Hatier) via Mistral OCR, les enregistre dans `extraits`,
    /// détecte automatiquement la présence éventuelle d'un corrigé expliqué (verrouillé jusqu'à l'étape 4),
    /// et extrait une synthèse structurée (3 repères + 1 règle d'or) sans jamais injecter `SYS_PROMPT`.
    /// Quand `append == true`, ajoute les nouvelles pages au scan Prépabac déjà joint (ex. p. 43 ajoutée après p. 42).
    @MainActor
    @discardableResult
    func attachPrepabacPages(_ pages: [PackagedPage], sourceLabel: String = "", append: Bool = false) async -> Bool {
        guard !pages.isEmpty, !isScanningPrepabac, activeAtelier != nil else { return false }
        isScanningPrepabac = true
        atelierStatusMessage = "Lecture Mistral OCR de \(pages.count) page\(pages.count > 1 ? "s" : "") Prépabac…"
        defer { isScanningPrepabac = false }

        let packaged = await Task.detached(priority: .userInitiated) {
            DocumentPackager.package(pages: pages)
        }.value

        guard let packaged else {
            atelierStatusMessage = "Impossible d'assembler les pages Prépabac."
            return false
        }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let ocrResult = await OCRService.extractDocument(
            packaged,
            mode: settings.ocr,
            apiKey: key,
            visionModel: settings.model,
            analyzeHandwriting: false
        ) { step in
            await MainActor.run { self.atelierStatusMessage = step }
        }

        guard ocrResult.hasContent else {
            atelierStatusMessage = ocrResult.warning ?? "Aucun texte reconnu sur ces pages Prépabac."
            return false
        }

        let cleanSource = sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel: String
        if !cleanSource.isEmpty {
            finalLabel = cleanSource
        } else if let existing = activeAtelier?.prepabacAttachment, append {
            finalLabel = existing.sourceLabel
        } else if let atelier = activeAtelier {
            finalLabel = "\(atelier.subject.defaultPrepabacTitle) — \(atelier.skill.shortLabel) · \(atelier.annale.entree)"
        } else {
            finalLabel = settings.activeSubject.defaultPrepabacTitle
        }

        // Sauvegarde dans la bibliothèque locale Manuels & Prépabac pour réutilisation future.
        addExtrait(source: finalLabel, texte: ocrResult.documentText)

        let combinedText: String
        let totalPages: Int
        if append, let existing = activeAtelier?.prepabacAttachment {
            combinedText = existing.extractedText + "\n\n---\n\n" + ocrResult.documentText
            totalPages = existing.pageCount + ocrResult.pageCount
        } else {
            combinedText = ocrResult.documentText
            totalPages = ocrResult.pageCount
        }

        let containsModel = AtelierEngine.detectContainsModelAnswer(combinedText)
        let attachment = AtelierPrepabacAttachment(
            sourceLabel: finalLabel,
            extractedText: combinedText,
            pageCount: totalPages,
            containsModelAnswer: containsModel
        )
        await applyPrepabacAttachment(attachment)
        return true
    }

    /// Réutilise un extrait Prépabac / manuel déjà scanné dans l'atelier actif.
    @MainActor
    func attachSavedExtraitToAtelier(_ extrait: ManuelExtrait) async {
        guard let atelier = activeAtelier else { return }
        let attachment = AtelierPrepabacAttachment(
            sourceLabel: extrait.source.isEmpty ? atelier.subject.defaultPrepabacTitle : extrait.source,
            extractedText: extrait.texte,
            pageCount: 1,
            containsModelAnswer: AtelierEngine.detectContainsModelAnswer(extrait.texte)
        )
        await applyPrepabacAttachment(attachment)
    }

    @MainActor
    private func applyPrepabacAttachment(_ attachment: AtelierPrepabacAttachment) async {
        guard var atelier = activeAtelier else { return }
        atelier.prepabacAttachment = attachment
        atelier.prepabacSummary = nil
        atelier.structuredLessonGuide = nil
        activeAtelier = atelier
        saveActiveAtelier()

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let canCallAPI = APIMode.override != nil || (key != nil && !key!.isEmpty)
        if canCallAPI {
            atelierStatusMessage = "Le Coach extrait les repères clés de ton Prépabac…"
            let prompt = AtelierEngine.buildPrepabacLessonPrompt(session: atelier, attachment: attachment)
            let client = APIMode.client(apiKey: key, model: settings.model)
            if let raw = try? await client.chatDirect(
                systemPrompt: AtelierEngine.prepabacSystemPrompt,
                messages: [ChatMessage(role: .user, text: prompt)],
                temperature: 0.25
            ), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let summary = AtelierEngine.parsePrepabacSummary(raw, session: atelier)
                let cleanGuide = summary.takeaways.map { "• \($0)" }.joined(separator: "\n")
                if var latest = activeAtelier {
                    latest.prepabacSummary = summary
                    latest.structuredLessonGuide = cleanGuide
                    activeAtelier = latest
                    saveActiveAtelier()
                }
            }
        } else {
            if var latest = activeAtelier {
                let lockNote = attachment.containsModelAnswer
                    ? "Corrigé expliqué détecté et gardé caché jusqu'à l'étape 4."
                    : "Repères de cours prêts pour préparer tes idées."
                let fallback = AtelierPrepabacSummary(
                    takeaways: [
                        "Pages enregistrées (« \(attachment.sourceLabel) »).",
                        lockNote
                    ],
                    goldenRule: SkillMasteryProfile.defaultMethodFor(skill: latest.skill),
                    firstWarmupQuestion: nil
                )
                latest.prepabacSummary = fallback
                latest.structuredLessonGuide = fallback.takeaways.map { "• \($0)" }.joined(separator: "\n")
                activeAtelier = latest
                saveActiveAtelier()
            }
        }

        atelierStatusMessage = ""
        showToast(
            "Prépabac intégré (\(attachment.pageCount) page\(attachment.pageCount > 1 ? "s" : ""))",
            subtitle: attachment.containsModelAnswer ? "Corrigé verrouillé jusqu'à la correction" : "Repères prêts pour l'étape 2",
            icon: "book.pages.fill",
            style: .success
        )
    }

    /// Envoie une réponse ou une question de Claudia au Coach intégré dans le panneau latéral de l'Atelier
    /// (Étape 2 : échauffement interactif qui remplit automatiquement sa feuille de préparation ;
    /// Étape 4 : débrief & micro-exercice en direct) (#75).
    @MainActor
    func sendAtelierCoachMessage(_ rawText: String) async {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAtelierCoachThinking, var atelier = activeAtelier else { return }

        let step = atelier.currentStep
        guard step == .reflechir || step == .debriefer else { return }

        speech.stop()
        atelier.coachTurns.append(AtelierCoachTurn(role: .user, text: trimmed, step: step))
        activeAtelier = atelier
        saveActiveAtelier()

        isAtelierCoachThinking = true
        defer { isAtelierCoachThinking = false }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let canCallAPI = APIMode.override != nil || (key != nil && !key!.isEmpty)

        var replyText = ""
        if canCallAPI {
            let client = APIMode.client(apiKey: key, model: settings.model)
            let stepHistory = atelier.turns(for: step).suffix(10).map {
                ChatMessage(role: $0.role, text: $0.text)
            }

            if step == .reflechir {
                let sys = AtelierEngine.buildWarmupSystemPrompt(session: atelier)
                if let raw = try? await client.chatDirect(systemPrompt: sys, messages: stepHistory, temperature: 0.35) {
                    let parsed = AtelierEngine.parseWarmupReply(raw)
                    replyText = parsed.coachReply
                    if var latest = activeAtelier {
                        if let p = parsed.problematiqueUpdate { latest.prepNotes.problematique = p }
                        if let a = parsed.axesUpdate { latest.prepNotes.axes = a }
                        if let e = parsed.exemplesUpdate { latest.prepNotes.exemples = e }
                        if parsed.readyToWrite { latest.readyToWriteSuggested = true }
                        latest.coachTurns.append(AtelierCoachTurn(role: .assistant, text: replyText, step: step))
                        activeAtelier = latest
                        saveActiveAtelier()
                    }
                }
            } else {
                let sys = AtelierEngine.buildDebriefSystemPrompt(session: atelier)
                if let raw = try? await client.chatDirect(systemPrompt: sys, messages: stepHistory, temperature: 0.35) {
                    replyText = AtelierEngine.sanitizeUtilityText(raw)
                    if !replyText.isEmpty, var latest = activeAtelier {
                        latest.coachTurns.append(AtelierCoachTurn(role: .assistant, text: replyText, step: step))
                        activeAtelier = latest
                        saveActiveAtelier()
                    }
                }
            }
        }

        if replyText.isEmpty {
            let fallback: String
            if step == .reflechir {
                fallback = "Bonne piste ! Je garde ton idée. Ajoute-la dans ta feuille à gauche (ou passe directement à la rédaction quand tu te sens prête)."
            } else {
                fallback = "Merci pour ton essai ! Vérifie que ta formulation répond directement à l'axe d'amélioration, puis clique sur « Terminer l'atelier » quand tu es satisfaite."
            }
            replyText = fallback
            if var latest = activeAtelier {
                latest.coachTurns.append(AtelierCoachTurn(role: .assistant, text: fallback, step: step))
                activeAtelier = latest
                saveActiveAtelier()
            }
        }

        if atelierVoiceEnabled && APIMode.override == nil && !replyText.isEmpty {
            speech.speak(replyText, settings: settings, apiKey: key, expressiveness: settings.voxtralExpressiveness)
        }
    }

    /// Demande un indice socratique court (2-3 phrases max, sans rédiger à sa place) pendant l'étape 3 (Rédiger) (#75).
    @MainActor
    func requestAtelierHint() async {
        guard !isAtelierCoachThinking, let atelier = activeAtelier else { return }
        isAtelierCoachThinking = true
        defer { isAtelierCoachThinking = false }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let canCallAPI = APIMode.override != nil || (key != nil && !key!.isEmpty)
        var hintText = ""
        if canCallAPI {
            let client = APIMode.client(apiKey: key, model: settings.model)
            let sys = AtelierEngine.buildHintSystemPrompt(session: atelier)
            let prompt = AtelierEngine.buildHintPrompt(session: atelier)
            if let raw = try? await client.chatDirect(
                systemPrompt: sys,
                messages: [ChatMessage(role: .user, text: prompt)],
                temperature: 0.35
            ) {
                hintText = AtelierEngine.sanitizeUtilityText(raw)
            }
        }
        if hintText.isEmpty {
            hintText = "Pense à repartir de ta règle d'or : « \(atelier.effectiveGoldenRule) ». Pose d'abord ton idée directrice en une phrase claire, puis illustre-la avec un exemple précis."
        }
        if var latest = activeAtelier {
            latest.coachTurns.append(AtelierCoachTurn(role: .assistant, text: hintText, step: .rediger))
            activeAtelier = latest
            saveActiveAtelier()
        }
    }

    /// Scanne les photos d'un brouillon manuscrit écrit sur papier pendant la phase 3 (Production).
    @MainActor
    @discardableResult
    func attachAtelierHandwrittenPages(_ pages: [PackagedPage]) async -> Bool {
        guard !pages.isEmpty, !isScanningAtelierWork, activeAtelier != nil else { return false }
        isScanningAtelierWork = true
        atelierStatusMessage = "Lecture de ton brouillon manuscrit (\(pages.count) page\(pages.count > 1 ? "s" : ""))…"
        defer { isScanningAtelierWork = false }

        let packaged = await Task.detached(priority: .userInitiated) {
            DocumentPackager.package(pages: pages)
        }.value

        guard let packaged else {
            atelierStatusMessage = "Impossible d'assembler les photos de ton brouillon."
            return false
        }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        // Brouillon personnel de Claudia (sans annotations de professeur) : Mistral OCR lit directement
        // son écriture manuscrite en ~2–3 s sans lancer la passe Vision « marges du prof » (#80).
        let ocrResult = await OCRService.extractDocument(
            packaged,
            mode: settings.ocr,
            apiKey: key,
            visionModel: settings.model,
            analyzeHandwriting: false
        ) { step in
            await MainActor.run { self.atelierStatusMessage = step }
        }

        guard ocrResult.hasContent else {
            atelierStatusMessage = ocrResult.warning ?? "Aucun texte manuscrit reconnu — vérifie la netteté des photos."
            return false
        }

        if var atelier = activeAtelier {
            let combined = ocrResult.combinedForCoach
            if atelier.handwrittenOCRText.isEmpty {
                atelier.handwrittenOCRText = combined
                atelier.handwrittenPageCount = ocrResult.pageCount
            } else {
                atelier.handwrittenOCRText += "\n\n---\n\n" + combined
                atelier.handwrittenPageCount += ocrResult.pageCount
            }
            activeAtelier = atelier
            saveActiveAtelier()
        }
        atelierStatusMessage = ""
        showToast("Brouillon manuscrit lu", subtitle: "\(ocrResult.pageCount) page(s) prête(s) pour la correction", icon: "doc.viewfinder.fill", style: .success)
        return true
    }

    /// Corrige la production de l'atelier (clavier et/ou manuscrit), attribue une note d'entraînement /20
    /// strictement séparée des notes lycée, et prépare le débriefing pas à pas en phase 4.
    @MainActor
    @discardableResult
    func markActiveAtelier() async -> AtelierEvaluation? {
        guard let atelier = activeAtelier, atelier.hasSubmission, !isMarkingAtelier else { return nil }
        isMarkingAtelier = true
        atelierStatusMessage = "Le Coach lit ta production et prépare la correction…"
        defer { isMarkingAtelier = false }

        let entry = skillProfile.entry(for: atelier.skill)
        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let canCallAPI = APIMode.override != nil || (key != nil && !key!.isEmpty)

        var evaluation: AtelierEvaluation?
        if canCallAPI {
            let prompt = AtelierEngine.buildMarkingPrompt(session: atelier)
            let client = APIMode.client(apiKey: key, model: settings.model)
            if let raw = try? await client.chatDirect(
                systemPrompt: AtelierEngine.markingSystemPrompt,
                messages: [ChatMessage(role: .user, text: prompt)],
                temperature: 0.25
            ) {
                evaluation = AtelierEngine.parseEvaluationJSON(raw, skillEntry: entry)
            }
        }
        let finalEval = evaluation ?? AtelierEngine.buildFallbackEvaluation(session: atelier, skillEntry: entry)

        var openingDebriefToSpeak: String? = nil
        if var latest = activeAtelier {
            latest.evaluation = finalEval
            latest.currentStep = .debriefer
            latest.coachTurns.removeAll { $0.step == .debriefer }
            let opening = AtelierEngine.openingCoachTurn(for: latest, step: .debriefer)
            latest.coachTurns.append(AtelierCoachTurn(role: .assistant, text: opening, step: .debriefer))
            if atelierVoiceEnabled && APIMode.override == nil {
                openingDebriefToSpeak = opening
            }
            activeAtelier = latest
            saveActiveAtelier()
        }
        atelierStatusMessage = ""
        sessionTimer.selectPhase(Phase.autoEvaluation.rawValue)
        if let text = openingDebriefToSpeak {
            speech.speak(text, settings: settings, apiKey: key, expressiveness: settings.voxtralExpressiveness)
        }
        showToast(
            String(format: "Correction prête — %g/20 (entraînement)", finalEval.indicativeScore),
            subtitle: "Séparée de tes notes lycée",
            icon: "checkmark.seal.fill",
            style: .success
        )
        return finalEval
    }

    /// Clôture l'atelier actif en phase 5 (Bilan) :
    /// - enregistre la séance + la note d'entraînement dans `sessions` (Quiz & entraînements, JAMAIS Notes lycée),
    /// - marque l'annale comme travaillée (garantit un sujet neuf la prochaine fois),
    /// - met à jour `skillProfile` + nouvelle ancre mémorielle,
    /// - déclenche la récompense F12 (croquettes du chat).
    @MainActor
    func completeActiveAtelier(bilan: String) {
        guard let atelier = activeAtelier else { return }
        let trimmedBilan = bilan.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalBilan = trimmedBilan.isEmpty
            ? (atelier.evaluation?.nextMethodStep ?? "Atelier « \(atelier.skill.label) » terminé sur \(atelier.annale.annee).")
            : trimmedBilan

        let trainingScore = atelier.evaluation?.indicativeScore
        let objectif = "Atelier \(atelier.subject.shortBadge) \(atelier.skill.shortLabel) — \(atelier.annale.annee) (\(atelier.annale.auteur))"

        addSession(
            objectif: objectif,
            competence: atelier.skill.competenceName,
            note: trainingScore,
            bilan: finalBilan,
            blocTermine: true,
            subject: atelier.subject
        )

        if !completedAtelierAnnaleCodes.contains(atelier.annale.code) {
            completedAtelierAnnaleCodes.append(atelier.annale.code)
            saveCompletedAtelierAnnales()
        }

        let newAnchor = SkillMemoryAnchor(
            date: Date(),
            sourceTitle: "\(atelier.annale.annee) — \(atelier.annale.auteur)",
            whatWorked: atelier.evaluation?.whatWorked.first ?? "Transfert réalisé sur une annale officielle neuve.",
            whatSlipped: atelier.evaluation?.whatToFix.first ?? "Poursuivre l'approfondissement sur ce pilier.",
            agreedMethod: atelier.evaluation?.nextMethodStep ?? SkillMasteryProfile.defaultMethodFor(skill: atelier.skill)
        )
        skillProfile.update(atelier.skill, score: trainingScore, anchor: newAnchor)
        saveSkillProfile()

        speech.stop()
        activeAtelier = nil
        atelierStatusMessage = ""
        saveActiveAtelier()
        sessionTimer.reset()
        if expandedWidget == .session {
            expandedWidget = nil
        }

        showToast(
            "Atelier enregistré !",
            subtitle: "\(atelier.skill.label) : \(skillProfile.entry(for: atelier.skill).level.label)",
            icon: "sparkles",
            style: .success
        )

        if APIMode.override == nil {
            let completedSubject = atelier.subject
            Task { @MainActor in
                await refreshCoachObservation(for: completedSubject)
            }
        }
    }

    /// Ouvre un widget précis de l'Accueil en mode étendu (utilisé par les liens Ressources/Manuels/Barre latérale).
    func openWidget(_ widget: HomeWidgetID?) {
        expandedWidget = widget
    }

    // MARK: - Vues filtrées par matière active (Mode HLP vs Mode Philo, #73)

    func homeworkRecords(for subject: BacSubject) -> [HomeworkRecord] {
        homeworkRecords.filter { $0.subject == subject }
    }

    func sessions(for subject: BacSubject) -> [SessionEntry] {
        sessions.filter { $0.subject == subject }
    }

    func conversations(for subject: BacSubject) -> [ConversationThread] {
        conversations.filter { $0.subject == subject }
    }

    var activeHomeworkRecords: [HomeworkRecord] {
        homeworkRecords(for: settings.activeSubject)
    }

    var activeSessions: [SessionEntry] {
        sessions(for: settings.activeSubject)
    }

    var activeConversations: [ConversationThread] {
        conversations(for: settings.activeSubject)
    }

    func schoolGrades(for subject: BacSubject) -> [(date: Date, grade: Double, label: String)] {
        homeworkRecords(for: subject)
            .compactMap { h -> (Date, Double, String)? in
                guard let g = h.grade else { return nil }
                return (h.date, g, h.title)
            }
            .sorted { $0.0 < $1.0 }
    }

    func practiceGrades(for subject: BacSubject) -> [(date: Date, grade: Double, label: String)] {
        sessions(for: subject)
            .compactMap { s -> (Date, Double, String)? in
                guard let n = s.note else { return nil }
                return (s.date, n, s.competence)
            }
            .sorted { $0.0 < $1.0 }
    }

    func schoolAverage(for subject: BacSubject) -> Double? {
        let g = schoolGrades(for: subject).map(\.grade)
        guard !g.isEmpty else { return nil }
        return g.reduce(0, +) / Double(g.count)
    }

    func practiceAverage(for subject: BacSubject) -> Double? {
        let g = practiceGrades(for: subject).map(\.grade)
        guard !g.isEmpty else { return nil }
        return g.reduce(0, +) / Double(g.count)
    }

    /// Notes scolaires officielles de la matière active (copies / contrôles du lycée) — distinctes des quiz (#59, #73).
    var schoolGrades: [(date: Date, grade: Double, label: String)] {
        schoolGrades(for: settings.activeSubject)
    }

    /// Scores d'entraînement & auto-évaluations de la matière active (sessions 45 min & quiz Coach) (#59, #73).
    var practiceGrades: [(date: Date, grade: Double, label: String)] {
        practiceGrades(for: settings.activeSubject)
    }

    var schoolAverage: Double? {
        schoolAverage(for: settings.activeSubject)
    }

    var practiceAverage: Double? {
        practiceAverage(for: settings.activeSubject)
    }

    /// Toutes les notes chronologiques de la matière active (devoirs importés + sessions notées).
    var allProgressionGrades: [(date: Date, grade: Double, label: String)] {
        (schoolGrades + practiceGrades).sorted { $0.0 < $1.0 }
    }

    /// Analyse macro / tendances & causes racines pour la matière demandée (Mode HLP ou Mode Philo, #53, #73).
    @MainActor
    func refreshCoachObservation(for subject: BacSubject? = nil) async {
        guard !isRefreshingObservation else { return }
        let targetSubject = subject ?? settings.activeSubject
        let subjectHomeworks = homeworkRecords(for: targetSubject)
        let subjectSessions = sessions(for: targetSubject)
        let subjectConversations = conversations(for: targetSubject)
        let totalSources = subjectHomeworks.count + subjectSessions.count + subjectConversations.count
        guard totalSources > 0 else {
            coachObservations.removeValue(forKey: targetSubject.rawValue)
            saveCoachObservation()
            return
        }
        isRefreshingObservation = true
        defer { isRefreshingObservation = false }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let canCallAPI = APIMode.override != nil || (key != nil && !key!.isEmpty)

        if canCallAPI {
            var digestLines: [String] = []
            if !subjectHomeworks.isEmpty {
                digestLines.append("DEVOIRS IMPORTÉS (\(subjectHomeworks.count)) :")
                for h in subjectHomeworks.prefix(8) {
                    let g = h.grade.map { String(format: "%.1f/20", $0) } ?? "note non précisée"
                    digestLines.append("- [\(h.subject.shortBadge)] \(dateHeureFormatter.string(from: h.date)) | \(h.title) | \(g) | \(h.summary)")
                }
            }
            if !subjectSessions.isEmpty {
                digestLines.append("SESSIONS 45 MIN (\(subjectSessions.count)) :")
                for s in subjectSessions.suffix(8) {
                    let g = s.note.map { String(format: "%.1f/20", $0) } ?? "—"
                    digestLines.append("- [\(s.subject.shortBadge)] \(s.competence) | \(g) | \(s.bilan.prefix(120))")
                }
            }
            if !subjectConversations.isEmpty {
                digestLines.append("ÉCHANGES RÉCENTS (\(subjectConversations.count)) :")
                for c in subjectConversations.prefix(6) {
                    digestLines.append("- [\(c.subject.shortBadge)] \(c.title) → \(c.previewText.prefix(120))")
                }
            }

            let subjectRole = targetSubject == .philo
                ? "Tu es le Coach de Philosophie Tronc commun (coeff. 8, Dissertation / Explication de texte) de Claudia (Terminale, objectif 15/20 au bac 2027)."
                : "Tu es le Coach de Spécialité HLP (coeff. 16, Question d'interprétation + Essai) de Claudia (Terminale, objectif 15/20 au bac 2027)."

            let prompt = """
            \(subjectRole)
            Analyse sa progression GLOBALE en \(targetSubject.fullTitle) (macro, multi-devoirs, tendances et causes racines — pas le détail tactique d'une seule copie).
            Réponds UNIQUEMENT par un objet JSON valide avec ces 4 champs texte courts en français (1 à 2 phrases max par champ, ton chaleureux, honnête, sans émoji) :
            {
              "progressWin": "Ce qui progresse réellement ou ses points forts durables",
              "watchTrend": "Tendance de fond ou cause racine récurrente à surveiller (si 1 seul devoir, axe principal repéré)",
              "weeklyFocus": "1 habitude concrète à travailler cette semaine pour gagner des points",
              "drillPrompt": "Une question directe prête à envoyer au Coach pour faire un mini-exercice ciblé de 10 min sur ce point"
            }

            Données de suivi (\(targetSubject.shortBadge)) :
            \(digestLines.joined(separator: "\n"))
            """
            let client = APIMode.client(apiKey: key, model: settings.model)
            if let raw = try? await client.chat(messages: [ChatMessage(role: .user, text: prompt)], subject: targetSubject),
               let parsed = Self.parseCoachObservationJSON(
                   raw,
                   homeworkCount: subjectHomeworks.count,
                   conversationCount: subjectConversations.count,
                   sessionCount: subjectSessions.count
               ) {
                coachObservations[targetSubject.rawValue] = parsed
                saveCoachObservation()
                return
            }
        }

        // Repli déterministe propre si hors ligne ou sans clé API.
        coachObservations[targetSubject.rawValue] = Self.buildFallbackObservation(
            homeworks: subjectHomeworks,
            conversations: subjectConversations,
            sessions: subjectSessions,
            subject: targetSubject
        )
        saveCoachObservation()
    }

    static func parseCoachObservationJSON(
        _ raw: String,
        homeworkCount: Int,
        conversationCount: Int,
        sessionCount: Int
    ) -> CoachObservation? {
        guard let start = raw.firstIndex(of: "{"),
              let end = raw.lastIndex(of: "}"),
              start < end else { return nil }
        let jsonStr = String(raw[start...end])
        struct Payload: Decodable {
            let progressWin: String
            let watchTrend: String
            let weeklyFocus: String
            let drillPrompt: String
        }
        guard let data = jsonStr.data(using: .utf8),
              let p = try? JSONDecoder().decode(Payload.self, from: data),
              !p.progressWin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !p.weeklyFocus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return CoachObservation(
            updatedAt: Date(),
            homeworkCount: homeworkCount,
            conversationCount: conversationCount,
            sessionCount: sessionCount,
            progressWin: p.progressWin.trimmingCharacters(in: .whitespacesAndNewlines),
            watchTrend: p.watchTrend.trimmingCharacters(in: .whitespacesAndNewlines),
            weeklyFocus: p.weeklyFocus.trimmingCharacters(in: .whitespacesAndNewlines),
            drillPrompt: p.drillPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    static func buildFallbackObservation(
        homeworks: [HomeworkRecord],
        conversations: [ConversationThread],
        sessions: [SessionEntry],
        subject: BacSubject = .hlp
    ) -> CoachObservation {
        let grades = homeworks.compactMap(\.grade) + sessions.compactMap(\.note)
        let avgStr = grades.isEmpty ? nil : String(format: "%.1f/20", grades.reduce(0, +) / Double(grades.count))
        let matiere = subject == .philo ? "en Philosophie" : "en HLP"
        let win: String
        if let avg = avgStr {
            win = "Tu as déjà \(homeworks.count) copie\(homeworks.count > 1 ? "s" : "") analysée\(homeworks.count > 1 ? "s" : "") et \(sessions.count) session\(sessions.count > 1 ? "s" : "") \(matiere) (moyenne \(avg)) : ta régularité paie !"
        } else {
            win = "Tu prends le bon réflexe \(matiere) avec le Coach (\(conversations.count) échange\(conversations.count > 1 ? "s" : "") enregistré\(conversations.count > 1 ? "s" : ""))."
        }
        let watch = homeworks.isEmpty
            ? "Importe ta prochaine copie corrigée \(matiere) dans le Coach pour que je puisse repérer les remarques récurrentes de ton professeur."
            : "Continue à vérifier sur chaque copie \(matiere) que ta problématique pose une vraie tension philosophique et que chaque exemple sert une thèse explicite."
        let focus = subject == .philo
            ? "Choisir 1 méthode précise cette semaine (problématiser avec un repère p. 310 ou bâtir un plan dialectique) et la tester sur un mini-exercice de 15 min."
            : "Choisir 1 méthode précise cette semaine (problématiser en 2 phrases ou relier exemple → thèse) et la tester sur un mini-exercice de 15 min."
        let drill = subject == .philo
            ? "Fais-moi un mini-exercice ciblé de 10 minutes pour m'entraîner à problématiser un sujet de dissertation de Philosophie et utiliser un repère du programme."
            : "Fais-moi un mini-exercice ciblé de 10 minutes pour m'entraîner à formuler une vraie problématique HLP et relier mes exemples à une thèse."
        return CoachObservation(
            updatedAt: Date(),
            homeworkCount: homeworks.count,
            conversationCount: conversations.count,
            sessionCount: sessions.count,
            progressWin: win,
            watchTrend: watch,
            weeklyFocus: focus,
            drillPrompt: drill
        )
    }

    /// Route intelligemment selon la complexité du tour (« horses for courses ») :
    /// - Tour conversationnel simple / court (sans devoir joint ni recherche officielle ni demande analytique)
    ///   → `mistral-small-latest` pour une latence réellement conversationnelle ;
    /// - Devoir joint, approfondissement, plan, quiz analytique ou suivi d'un devoir
    ///   → modèle principal configuré (par défaut `mistral-large-4-0`).
    static func choisirModelePourTour(
        message: String,
        defaultModel: String,
        hasAttachment: Bool,
        needsLookup: Bool,
        recentHistory: [ChatMessage]
    ) -> String {
        guard !hasAttachment, !needsLookup else { return defaultModel }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let mots = trimmed.split { $0.isWhitespace || $0.isNewline }

        // Tout clic d'option, approfondissement, plan, analyse, notion philosophique ou message >= 12 mots → modèle principal.
        let indicesProfonds = [
            "option ", "plus dans le détail", "plus de détails", "approfondi",
            "explique", "analyse", "problématique", "plan", "transition",
            "essai", "dissertation", "commentaire", "interprétation", "compar",
            "kant", "platon", "rousseau", "aristote", "descartes", "montaigne",
            "hugo", "perec", "renan", "quiz", "exercice", "barème", "annotation"
        ]
        if mots.count >= 12 || indicesProfonds.contains(where: { lower.contains($0) }) {
            return defaultModel
        }
        // Si un devoir a été partagé dans les 4 derniers tours, on garde le modèle principal pour le suivi.
        if recentHistory.suffix(4).contains(where: { $0.text.contains("Devoir corrigé") }) {
            return defaultModel
        }
        return "mistral-small-latest"
    }

    func sendChat(_ text: String, pieceJointe: (nom: String, texte: String)? = nil, instructionSysteme: Bool = false, fromVoiceLoop: Bool = false, displayOverride: String? = nil, existingUserMessageID: UUID? = nil, shouldSpeak: @escaping () -> Bool = { true }) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var apiText = trimmed
        var display = trimmed
        if let pj = pieceJointe, !pj.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiText += "\n\n[Pièce jointe : \(pj.nom) — texte extrait :\n\(pj.texte)]"
            display += (display.isEmpty ? "" : "\n\n") + "(\(pj.nom) — envoyé au coach)"
        }
        if let customDisplay = displayOverride, !customDisplay.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            display = customDisplay
        }
        guard !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let coordonneVoix = !fromVoiceLoop && voice.state != .off
        if coordonneVoix {
            speech.stop()
            voice.suspendForExternalSend()
        }
        if let existingID = existingUserMessageID, let idx = chat.firstIndex(where: { $0.id == existingID }) {
            chat[idx].text = display
        } else {
            chat.append(ChatMessage(role: .user, text: display, estInstruction: instructionSysteme))
        }
        saveChat()
        // Si l'élève indique sa note dans un message de suivi pour un devoir déjà importé sans note détectée,
        // on complète rétroactivement le HomeworkRecord et le radar de progression (#83).
        if pieceJointe == nil,
           !instructionSysteme,
           let convID = activeConversationID,
           let followUpGrade = extractGradeOutOf20(from: trimmed),
           let hwIdx = homeworkRecords.firstIndex(where: { $0.conversationID == convID && $0.grade == nil }) {
            homeworkRecords[hwIdx].grade = followUpGrade
            saveHomeworkRecords()
            refreshSkillProfileFromHistory()
        }
        chatError = ""
        lastPromptForCopy = ""
        // Avec un fake injecté (tests), la clé trousseau est inutile : on ne la lit pas
        // (SecItemCopyMatching peut bloquer le thread principal plusieurs secondes).
        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        // Sans clé trousseau, on ne peut appeler l'API réelle — sauf si un test a injecté un fake.
        guard APIMode.override != nil || (key.map { !$0.isEmpty } ?? false) else {
            lastPromptForCopy = apiText
            if coordonneVoix {
                voice.resumeAfterExternalSend()
            }
            return
        }
        chatSending = true
        if coordonneVoix {
            voice.trackExternalTurn(self)
        }
        lastAckLatencyMs = nil
        lastFirstAdviceLatencyMs = nil
        lastEvidenceBundle = nil
        let mood = DetecteurHumeurEleve.detecter(dans: trimmed)
        let turnExpressiveness = mood.expressiveness(base: settings.voxtralExpressiveness)
        let tourDebut = Date()
        Task {
            @MainActor final class EtatFlux {
                var decoupeur = DecoupeurFluxParole()
                var paroleDemarree = false
                var premierConseilEnregistre = false
                var messageIndex: Int?
            }
            let etat = await MainActor.run { EtatFlux() }
            var tacheAttente: Task<Void, Never>?
            do {
                let modeleTour = Self.choisirModelePourTour(
                    message: trimmed,
                    defaultModel: settings.model,
                    hasAttachment: pieceJointe != nil,
                    needsLookup: EvidenceLookupService.needsLookup(for: apiText),
                    recentHistory: chat
                )
                let client = APIMode.client(apiKey: key, model: modeleTour)
                var history = chat.dropLast().map { ChatMessage(role: $0.role, text: $0.text, estInstruction: $0.estInstruction) }

                var systemContextBlocks: [String] = []

                // Vérification documentaire F13 si la question porte sur une règle, session ou corrigé.
                // Confidentialité : ne jamais lancer de recherche publique sur un tour contenant une copie jointe.
                let autoriseRecherche = pieceJointe == nil && (APIMode.override == nil || EvidenceLookupMode.overrideFetcher != nil)
                if autoriseRecherche && EvidenceLookupService.needsLookup(for: apiText) {
                    await MainActor.run {
                        if self.settings.mode == "vocal", shouldSpeak() {
                            let phrase = EvidenceLookupService.phraseAttente(pour: apiText, dernierePhrase: self.dernierePhraseAttente)
                            self.dernierePhraseAttente = phrase
                            self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key, expressiveness: turnExpressiveness)
                            self.speech.enqueueStreamingSegment(phrase)
                            etat.paroleDemarree = true
                            self.lastAckLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                        }
                    }
                    let bundle = await EvidenceLookupService.lookup(for: apiText)
                    await MainActor.run { self.lastEvidenceBundle = bundle }
                    systemContextBlocks.append(bundle.formatForCoachPrompt())
                } else if settings.mode == "vocal",
                          let plan = EvidenceLookupService.fillerPlan(
                              for: trimmed,
                              hasAttachment: pieceJointe != nil,
                              dernierePhrase: self.dernierePhraseAttente
                          ) {
                    // Phrase d'attente calibrée uniquement pour une copie jointe ou une question
                    // analytique longue dépassant son seuil (jamais de remplissage pompeux sur une question simple).
                    tacheAttente = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: plan.delayNs)
                        guard !Task.isCancelled, !etat.premierConseilEnregistre, !etat.paroleDemarree,
                              self.settings.mode == "vocal", shouldSpeak() else { return }
                        self.dernierePhraseAttente = plan.phrase
                        self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key, expressiveness: turnExpressiveness)
                        self.speech.enqueueStreamingSegment(plan.phrase)
                        etat.paroleDemarree = true
                        self.lastAckLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                    }
                }

                // Personnalité du coach (si différente du défaut) + style oral naturel (mode vocal) + empathie situationnelle.
                var directivesTon: [String] = []
                if settings.personality != .equilibre {
                    directivesTon.append(settings.personality.promptDirective)
                }
                if settings.mode == "vocal" {
                    directivesTon.append(VOCAL_STYLE_PROMPT)
                }
                if let moodHint = mood.promptHint {
                    directivesTon.append(moodHint)
                }
                if !directivesTon.isEmpty {
                    systemContextBlocks.append("[Direction de ton]\n" + directivesTon.joined(separator: "\n"))
                }

                let activeSubject = settings.activeSubject

                // Contexte manuel / Prépabac personnalisé si renseigné dans Réglages
                // (sinon le Prépabac Hatier exact est déjà connu via SYS_PROMPT / SYS_PROMPT_PHILO).
                let manuel = (activeSubject == .philo ? settings.manuelPhilo : settings.manuelHLP)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !manuel.isEmpty {
                    let label = activeSubject == .philo ? "Prépabac & manuel Philosophie" : "Prépabac & manuel HLP"
                    systemContextBlocks.append("[Contexte élève — \(label)]\nLivre de référence de l'élève : \(manuel). Appuie-toi dessus quand tu parles de son Prépabac ou de son manuel, sans deviner un autre éditeur.")
                }

                // Nom du professeur renseigné localement dans Réglages (#71 / #72) — jamais utilisé en recherche publique.
                let prof = (activeSubject == .philo ? settings.professeurPhilo : settings.professeurHLP)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !prof.isEmpty {
                    let matiere = activeSubject == .philo ? "de Philosophie (tronc commun)" : "d'HLP"
                    systemContextBlocks.append("[Contexte élève — professeur \(matiere)]\nLe professeur \(matiere) de l'élève s'appelle : \(prof). Utilise naturellement ce nom (et le bon genre) quand tu évoques son professeur ou les annotations de ses copies.")
                }

                // Mémoire longitudinale (#53) + Radar des 6 compétences (#65, injecté dès qu'il y a des données réelles).
                if let obs = coachObservation {
                    systemContextBlocks.append("[Mémoire de progression — Observation du coach]\nPoint fort : \(obs.progressWin)\nTendance à surveiller : \(obs.watchTrend)\nCap de la semaine : \(obs.weeklyFocus)")
                }
                if skillProfile.hasRecordedEvidence {
                    let radarSummary = skillProfile.promptSummaryForCoach
                    if !radarSummary.isEmpty {
                        systemContextBlocks.append("[Radar de maîtrise HLP & Philo — ancres mémorielles]\n\(radarSummary)")
                    }
                }

                // Grounding contextuel : le bloc méthode n'est injecté que quand le
                // message porte sur la méthode/quiz/épreuve — jamais systématiquement.
                if let contexte = contexteCoach(pour: apiText, subject: activeSubject) {
                    let titre = activeSubject == .philo
                        ? "[Contexte de travail — méthode du bac Philosophie]"
                        : "[Contexte de travail — méthode du bac HLP]"
                    systemContextBlocks.append("\(titre)\n\(contexte)")
                }
                // Sommaire exact du Prépabac (Hatier) injecté uniquement si la question porte
                // sur un thème/notion du programme, une méthode bac ou le Prépabac (#66 / #72).
                if activeSubject == .philo {
                    if let prepabacCtx = PrepabacPhiloIndex.contextForCoachMessage(apiText, currentNotion: settings.notionPhilo) {
                        systemContextBlocks.append(prepabacCtx)
                    }
                } else if let prepabacCtx = PrepabacIndex.contextForCoachMessage(apiText, currentTheme: settings.theme) {
                    systemContextBlocks.append(prepabacCtx)
                }

                // Tous les blocs de contexte runtime sont regroupés en UN seul bloc système
                // (fusionné dans le message `system` par `MistralClient.buildMessages`), évitant
                // d'envoyer 5–7 messages `role: "user"` consécutifs avant la vraie question.
                if !systemContextBlocks.isEmpty {
                    history.append(ChatMessage(
                        role: .user,
                        text: systemContextBlocks.joined(separator: "\n\n"),
                        estContexteSysteme: true
                    ))
                }
                history.append(ChatMessage(role: .user, text: apiText, estInstruction: instructionSysteme))

                let reply = try await client.chatStream(messages: history, subject: activeSubject) { delta in
                    await MainActor.run {
                        if let idx = etat.messageIndex, idx < self.chat.count {
                            self.chat[idx].text += delta
                        } else {
                            self.chat.append(ChatMessage(role: .assistant, text: delta))
                            etat.messageIndex = self.chat.count - 1
                        }
                        if self.settings.mode == "vocal", shouldSpeak() {
                            let phrases = etat.decoupeur.ajouter(delta)
                            if !phrases.isEmpty {
                                tacheAttente?.cancel()
                                if !etat.premierConseilEnregistre {
                                    etat.premierConseilEnregistre = true
                                    self.lastFirstAdviceLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                                }
                                if !etat.paroleDemarree {
                                    self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key, expressiveness: turnExpressiveness)
                                    etat.paroleDemarree = true
                                }
                                for phrase in phrases {
                                    self.speech.enqueueStreamingSegment(phrase)
                                }
                            }
                        } else if etat.paroleDemarree {
                            tacheAttente?.cancel()
                            self.speech.stop()
                            etat.paroleDemarree = false
                        }
                    }
                }
                tacheAttente?.cancel()
                await MainActor.run {
                    let refs = self.lastEvidenceBundle?.references ?? []
                    if let idx = etat.messageIndex, idx < self.chat.count {
                        self.chat[idx].text = reply
                        self.chat[idx].sources = refs
                    } else {
                        self.chat.append(ChatMessage(role: .assistant, text: reply, sources: refs))
                    }
                    saveChat()
                    chatSending = false
                    if !etat.premierConseilEnregistre && !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        etat.premierConseilEnregistre = true
                        self.lastFirstAdviceLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                    }
                    if settings.mode == "vocal", shouldSpeak() {
                        let fin = etat.decoupeur.terminer()
                        if !fin.isEmpty {
                            if !etat.paroleDemarree {
                                speech.beginStreamingSpeak(settings: settings, apiKey: key, expressiveness: turnExpressiveness)
                                etat.paroleDemarree = true
                            }
                            for phrase in fin {
                                speech.enqueueStreamingSegment(phrase)
                            }
                        }
                        if etat.paroleDemarree {
                            speech.finishStreamingSpeak()
                        }
                    } else if etat.paroleDemarree {
                        speech.stop()
                    }
                }
            } catch {
                tacheAttente?.cancel()
                await MainActor.run {
                    speech.finishStreamingSpeak()
                    chatSending = false
                    chatError = "Erreur : \(error.localizedDescription) — vérifie ta clé API dans Réglages, ou copie-colle dans Le Chat."
                }
            }
        }
    }
}
