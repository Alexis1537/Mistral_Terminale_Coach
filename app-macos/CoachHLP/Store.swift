import Foundation
import Observation

@Observable
final class AppStore {
    var sessions: [SessionEntry]
    var chat: [ChatMessage]
    var planning: [Int: DayPlan]
    var checklist: [Bool]
    var settings: Settings
    var extraits: [ManuelExtrait]
    var reward = RewardState()
    var chatSending = false
    var chatError = ""
    var lastPromptForCopy = ""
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
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        sessions = load("sessions", [SessionEntry].self, [])
        chat = load("chat", [ChatMessage].self, [])
        planning = load("planning", [Int: DayPlan].self, [:])
        checklist = load("checklist", [Bool].self, [Bool](repeating: false, count: CHECKLIST_ITEMS.count))
        settings = load("settings", Settings.self, Settings())
        extraits = load("extraits", [ManuelExtrait].self, [])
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
    func saveChat() { save("chat", chat) }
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

    func wipeAll() {
        sessions = []
        chat = []
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        reward = RewardState()
        hasCompletedOnboarding = false
        ["sessions", "chat", "planning", "checklist", "settings", "extraits", "hasCompletedOnboarding"].forEach {
            defaults.removeObject(forKey: "coachHLP." + $0)
        }
        KeychainHelper.delete()
        lastPromptForCopy = ""
        chatError = ""
    }

    /// Envoie un devoir corrigé multi-pages (ou un document importé) directement au Coach :
    /// affiche une bulle utilisateur concise et transmet au modèle le texte OCR + les annotations
    /// manuscrites déchiffrées avec une consigne de coaching claire et progressive.
    func sendHomework(userNote: String, ocrResult: MultiPageOCRResult) {
        let trimmedNote = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let pagesLabel = "\(ocrResult.pageCount) page\(ocrResult.pageCount > 1 ? "s" : "")"
        let displayHeader = trimmedNote.isEmpty
            ? "Peux-tu analyser ce devoir corrigé (\(pagesLabel)) et les annotations de mon professeur ?"
            : trimmedNote
        let meta = "Devoir corrigé (\(pagesLabel), \(ocrResult.engine.rawValue))"

        let coachingGuide = """
        \(displayHeader)

        Consignes d'analyse (format progressif, fond avant la forme) :
        - Commence par un résumé court et encourageant (3 à 5 puces max) : ce qui fonctionne déjà bien, les 2–3 remarques clés du professeur (en les expliquant simplement), et 1 action prioritaire concrète.
        - Si une annotation manuscrite du professeur est signalée comme peu lisible, dis-le honnêtement sans inventer.
        - Ne rédige rien à ma place, puis demande-moi par quel point je veux commencer ou si je souhaite aller plus dans le détail.
        """
        sendChat(
            coachingGuide,
            pieceJointe: (nom: meta, texte: ocrResult.combinedForCoach),
            displayOverride: "\(displayHeader)\n\n(\(meta))"
        )
    }

    func sendChat(_ text: String, pieceJointe: (nom: String, texte: String)? = nil, instructionSysteme: Bool = false, fromVoiceLoop: Bool = false, displayOverride: String? = nil, shouldSpeak: @escaping () -> Bool = { true }) {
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
        chat.append(ChatMessage(role: .user, text: display, estInstruction: instructionSysteme))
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
                let client = APIMode.client(apiKey: key, model: settings.model)
                var history = chat.dropLast().map { ChatMessage(role: $0.role, text: $0.text, estInstruction: $0.estInstruction) }

                // Vérification documentaire F13 si la question porte sur une règle, session ou corrigé.
                // Confidentialité : ne jamais lancer de recherche publique sur un tour contenant une copie jointe.
                let autoriseRecherche = pieceJointe == nil && (APIMode.override == nil || EvidenceLookupMode.overrideFetcher != nil)
                if autoriseRecherche && EvidenceLookupService.needsLookup(for: apiText) {
                    await MainActor.run {
                        if self.settings.mode == "vocal", shouldSpeak() {
                            let phrase = EvidenceLookupService.phraseAttente(pour: apiText, dernierePhrase: self.dernierePhraseAttente)
                            self.dernierePhraseAttente = phrase
                            self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key)
                            self.speech.enqueueStreamingSegment(phrase)
                            etat.paroleDemarree = true
                            self.lastAckLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                        }
                    }
                    let bundle = await EvidenceLookupService.lookup(for: apiText)
                    await MainActor.run { self.lastEvidenceBundle = bundle }
                    history.append(ChatMessage(role: .user, text: bundle.formatForCoachPrompt()))
                } else if settings.mode == "vocal" {
                    // Pour les questions sans recherche documentaire mais un peu lentes (> 1,5 s),
                    // prononce une brève phrase d'attente en français sans avancer de fait incertain.
                    tacheAttente = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard !Task.isCancelled, !etat.premierConseilEnregistre, !etat.paroleDemarree,
                              self.settings.mode == "vocal", shouldSpeak() else { return }
                        let phrase = EvidenceLookupService.phraseReflexion(dernierePhrase: self.dernierePhraseAttente)
                        self.dernierePhraseAttente = phrase
                        self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key)
                        self.speech.enqueueStreamingSegment(phrase)
                        etat.paroleDemarree = true
                        self.lastAckLatencyMs = Int(Date().timeIntervalSince(tourDebut) * 1000)
                    }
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
                                    self.speech.beginStreamingSpeak(settings: self.settings, apiKey: key)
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
                                speech.beginStreamingSpeak(settings: settings, apiKey: key)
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
