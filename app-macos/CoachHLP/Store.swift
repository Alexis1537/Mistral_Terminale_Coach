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
        // Tests UI : lancer l'app avec COACHHLP_FAKE_API=1 pour remplacer l'API Mistral par un fake.
        if ProcessInfo.processInfo.environment["COACHHLP_FAKE_API"] == "1" {
            APIMode.override = FakeCoachAPI()
        }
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

    func sendChat(_ text: String, pieceJointe: (nom: String, texte: String)? = nil, instructionSysteme: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var apiText = trimmed
        var display = trimmed
        if let pj = pieceJointe, !pj.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiText += "\n\n[Pièce jointe : \(pj.nom) — texte extrait par OCR on-device :\n\(pj.texte)]"
            display += "\n\n(pièce jointe OCR : \(pj.nom), \(pj.texte.count) caractères — envoyée au coach)"
        }
        guard !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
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
            return
        }
        chatSending = true
        Task {
            do {
                let client = APIMode.client(apiKey: key, model: settings.model)
                var history = chat.dropLast().map { ChatMessage(role: $0.role, text: $0.text, estInstruction: $0.estInstruction) }
                // Grounding contextuel : le bloc méthode n'est injecté que quand le
                // message porte sur la méthode/quiz/épreuve — jamais systématiquement.
                if let contexte = contexteCoach(pour: apiText) {
                    history.append(ChatMessage(role: .user, text: "[Contexte de travail — méthode du bac HLP]\n\(contexte)"))
                }
                history.append(ChatMessage(role: .user, text: apiText, estInstruction: instructionSysteme))
                let reply = try await client.chat(messages: history)
                await MainActor.run {
                    chat.append(ChatMessage(role: .assistant, text: reply))
                    saveChat()
                    chatSending = false
                    if settings.mode == "vocal" {
                        speech.speak(reply, settings: settings, apiKey: key)
                    }
                }
            } catch {
                await MainActor.run {
                    chatSending = false
                    chatError = "Erreur : \(error.localizedDescription) — vérifie ta clé API dans Réglages, ou copie-colle dans Le Chat."
                }
            }
        }
    }
}
