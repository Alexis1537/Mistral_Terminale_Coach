import Foundation
import Observation

@Observable
final class AppStore {
    var sessions: [SessionEntry]
    var chat: [ChatMessage]
    var conversations: [ConversationThread]
    var activeConversationID: UUID?
    var planning: [Int: DayPlan]
    var checklist: [Bool]
    var settings: Settings
    var extraits: [ManuelExtrait]
    var reward = RewardState()
    var chatSending = false
    var chatError = ""
    var lastPromptForCopy = ""
    /// Pages de devoir / manuel jointes dans le Coach (partagées entre saisie écrite, dictée et conversation vocale).
    var pendingHomeworkPages: [PackagedPage] = []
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
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        sessions = load("sessions", [SessionEntry].self, [])
        chat = load("chat", [ChatMessage].self, [])
        conversations = load("conversations", [ConversationThread].self, [])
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
    func savePlanning() { save("planning", planning) }
    func saveChecklist() { save("checklist", checklist) }
    func saveSettings() { save("settings", settings) }
    func saveExtraits() { save("extraits", extraits) }

    func addExtrait(source: String, texte: String) {
        extraits.append(ManuelExtrait(date: Date(), source: source, texte: texte))
        saveExtraits()
    }

    /// Enregistre le bilan du bloc. `blocTermine` est vrai quand le minuteur a
    /// atteint la phase Bilan : la récompense de fin de session s'affiche alors,
    /// sauf si l'animation est désactivée dans les réglages (accessibilité).
    func addSession(objectif: String, competence: String, note: Double?, bilan: String, blocTermine: Bool = false) {
        sessions.append(SessionEntry(date: Date(), objectif: objectif, competence: competence, note: note, bilan: bilan))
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

    /// Rouvre une conversation passée depuis l'historique.
    func openConversation(_ id: UUID) {
        guard let thread = conversations.first(where: { $0.id == id }) else { return }
        speech.stop()
        if !chat.isEmpty, activeConversationID != id {
            syncActiveConversation()
        }
        activeConversationID = thread.id
        chat = thread.messages
        chatError = ""
        lastPromptForCopy = ""
        save("chat", chat)
    }

    /// Supprime un fil précis de l'historique (et vide l'écran si c'était le fil actif).
    func deleteConversation(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        saveConversations()
        if activeConversationID == id {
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
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        pendingHomeworkPages = []
        homeworkProcessingMessage = ""
        homeworkWarningMessage = ""
        reward = RewardState()
        hasCompletedOnboarding = false
        ["sessions", "chat", "conversations", "planning", "checklist", "settings", "extraits", "hasCompletedOnboarding"].forEach {
            defaults.removeObject(forKey: "coachHLP." + $0)
        }
        KeychainHelper.delete()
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
        let pageCount = pagesToProcess.count
        let pagesLabel = "\(pageCount) page\(pageCount > 1 ? "s" : "")"
        let trimmedNote = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayHeader = trimmedNote.isEmpty
            ? "Peux-tu analyser ce devoir corrigé (\(pagesLabel)) et les annotations de mon professeur ?"
            : trimmedNote

        // Bulle utilisateur immédiate (optimiste) + libération du champ de saisie.
        let optimisticMessage = ChatMessage(
            role: .user,
            text: "\(displayHeader)\n\n(✓ \(pagesLabel) envoyée\(pageCount > 1 ? "s" : "") — lecture Mistral en cours…)"
        )
        chat.append(optimisticMessage)
        saveChat()
        pendingHomeworkPages = []
        homeworkWarningMessage = ""
        isProcessingHomework = true
        homeworkProcessingMessage = "Assemblage de \(pagesLabel) en un document…"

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
            return false
        }

        let key = APIMode.override != nil ? nil : KeychainHelper.load()
        let ocrResult = await OCRService.extractDocument(
            packaged,
            mode: settings.ocr,
            apiKey: key,
            visionModel: settings.model,
            analyzeHandwriting: true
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
            return false
        }
        if let warn = ocrResult.warning {
            homeworkWarningMessage = warn
        }
        sendHomework(
            userNote: userNote,
            ocrResult: ocrResult,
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
        fromVoiceLoop: Bool = false,
        existingUserMessageID: UUID? = nil,
        shouldSpeak: @escaping () -> Bool = { true }
    ) {
        let trimmedNote = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let pagesLabel = "\(ocrResult.pageCount) page\(ocrResult.pageCount > 1 ? "s" : "")"
        let displayHeader = trimmedNote.isEmpty
            ? "Peux-tu analyser ce devoir corrigé (\(pagesLabel)) et les annotations de mon professeur ?"
            : trimmedNote
        let meta = "✓ \(pagesLabel) envoyée\(ocrResult.pageCount > 1 ? "s" : "") · \(ocrResult.engine.rawValue)"

        let coachingGuide = """
        \(displayHeader)

        Consignes d'analyse (synthèse exécutive riche + approfondissement à la carte, fond avant la forme) :
        - Entre directement dans l'analyse : aucune auto-présentation, aucun préambule ni rappel de ton rôle.
        - Donne une **synthèse exécutive claire et substantielle** (structurée avec 3 petits titres, lisible d'un coup d'œil sans mur de texte) :
          1. **Ce qui fonctionne déjà bien** : 2 forces précises en citant ses vrais arguments, auteurs ou passages.
          2. **Annotations de ton professeur** : reprends **chaque** remarque manuscrite déchiffrée (marge et interligne), cite-la brièvement et indique le passage visé + ce que le prof attend. Si un mot est incertain `(?)`, dis-le honnêtement sans inventer.
          3. **Priorité n° 1 pour viser 14–15/20** : 1 axe majeur concret (sans jamais rédiger à sa place, sans pinailler sur l'orthographe/grammaire).
        - Termine par un bloc `[CHOIX]` de 3 cartes cliquables permettant à l'élève d'approfondir au choix :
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
                    history.append(ChatMessage(role: .user, text: bundle.formatForCoachPrompt()))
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
                    history.append(ChatMessage(role: .user, text: "[Direction de ton]\n" + directivesTon.joined(separator: "\n")))
                }

                // Contexte manuel HLP renseigné par l'élève dans Réglages (évite au coach de deviner).
                let manuel = settings.manuelHLP.trimmingCharacters(in: .whitespacesAndNewlines)
                if !manuel.isEmpty {
                    history.append(ChatMessage(
                        role: .user,
                        text: "[Contexte élève — manuel HLP principal]\nL'élève utilise ce manuel d'HLP : \(manuel). Appuie-toi dessus quand tu parles de son manuel, sans deviner un autre éditeur."
                    ))
                }

                // Grounding contextuel : le bloc méthode n'est injecté que quand le
                // message porte sur la méthode/quiz/épreuve — jamais systématiquement.
                if let contexte = contexteCoach(pour: apiText) {
                    history.append(ChatMessage(role: .user, text: "[Contexte de travail — méthode du bac HLP]\n\(contexte)"))
                }
                history.append(ChatMessage(role: .user, text: apiText, estInstruction: instructionSysteme))

                let reply = try await client.chatStream(messages: history) { delta in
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
