import Foundation
import Observation
import SwiftData

@Observable
final class AppStore {
    var sessions: [SessionEntry]
    var chat: [ChatMessage]
    var planning: [Int: DayPlan]
    var checklist: [Bool]
    var settings: Settings
    var extraits: [ManuelExtrait]
    var chatSending = false
    var chatError = ""
    var lastPromptForCopy = ""

    let speech = SpeechService()

    private let defaults = UserDefaults.standard
    private let context: ModelContext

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

    /// L'app utilise `AppStore()` (conteneur sur disque) ; les tests créent leur propre
    /// conteneur et le passent avec `AppStore(container:)`.
    convenience init(inMemory: Bool = false) {
        self.init(container: Self.makeContainer(inMemory: inMemory))
    }

    init(container: ModelContainer) {
        context = ModelContext(container)
        sessions = []
        chat = []
        planning = [:]
        checklist = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
        settings = Settings()
        extraits = []
        // Réglages et extraits restent sur UserDefaults (hors périmètre de la migration, issue #16).
        settings = load("settings", Settings.self, Settings())
        extraits = load("extraits", [ManuelExtrait].self, [])
        migrerDepuisUserDefaults()
        rechargerDepuisSwiftData()
    }

    private static func makeContainer(inMemory: Bool) -> ModelContainer {
        let schema = Schema([SDSession.self, SDChatMessage.self, SDPlanningItem.self, SDChecklistItem.self])
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: inMemory)])
        } catch {
            if !inMemory {
                // Repli mémoire : un lancement ne doit jamais échouer à cause du magasin disque.
                return (try? ModelContainer(for: schema,
                                            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]))
                    ?? conteneurMemoireObligatoire(schema)
            }
            return conteneurMemoireObligatoire(schema)
        }
    }

    private static func conteneurMemoireObligatoire(_ schema: Schema) -> ModelContainer {
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        } catch {
            fatalError("SwiftData : impossible de créer même un conteneur en mémoire : \(error)")
        }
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

    // MARK: Persistance SwiftData (issue #16)

    /// Remplace tout le contenu SwiftData d'une entité par les modèles fournis (petits volumes, simplicité).
    private func remplacerEntite<T: PersistentModel>(_ type: T.Type, avec nouvelles: [T]) {
        do {
            try context.delete(model: T.self)
            nouvelles.forEach { context.insert($0) }
            try context.save()
        } catch {
            // Comme avant la migration : échec silencieux, les données restent en mémoire
            // et la sauvegarde suivante réessaiera.
        }
    }

    func saveSessions() {
        remplacerEntite(SDSession.self, avec: sessions.map {
            SDSession(id: $0.id, date: $0.date, objectif: $0.objectif, competence: $0.competence, note: $0.note, bilan: $0.bilan)
        })
    }

    func saveChat() {
        remplacerEntite(SDChatMessage.self, avec: chat.enumerated().map { ordre, message in
            SDChatMessage(id: message.id, ordre: ordre, role: message.role.rawValue, text: message.text)
        })
    }

    func savePlanning() {
        remplacerEntite(SDPlanningItem.self, avec: planning.map { jour, plan in
            SDPlanningItem(jour: jour, heure: plan.heure, type: plan.type)
        })
    }

    func saveChecklist() {
        remplacerEntite(SDChecklistItem.self, avec: checklist.enumerated().map { index, fait in
            SDChecklistItem(index: index, fait: fait)
        })
    }

    func saveSettings() { save("settings", settings) }
    func saveExtraits() { save("extraits", extraits) }

    // MARK: Migration douce depuis UserDefaults (issue #16)

    /// Lit une seule fois les anciennes clés `coachHLP.*` et les écrit dans SwiftData, puis les supprime.
    /// Une clé n'est supprimée que si sa migration a réussi : en cas d'échec elle reste en place
    /// (aucune perte, nouvelle tentative au lancement suivant).
    private func migrerDepuisUserDefaults() {
        migrerSessionsDepuisUserDefaults()
        migrerChatDepuisUserDefaults()
        migrerPlanningDepuisUserDefaults()
        migrerChecklistDepuisUserDefaults()
    }

    private func migrerSessionsDepuisUserDefaults() {
        let cle = "coachHLP.sessions"
        guard let data = defaults.data(forKey: cle) else { return }
        do {
            let anciennes = try decoder.decode([SessionEntry].self, from: data)
            let dejaLa = Set(try context.fetch(FetchDescriptor<SDSession>()).map(\.id))
            for session in anciennes where !dejaLa.contains(session.id) {
                context.insert(SDSession(id: session.id, date: session.date, objectif: session.objectif,
                                         competence: session.competence, note: session.note, bilan: session.bilan))
            }
            try context.save()
            defaults.removeObject(forKey: cle)
        } catch {
            // Clé conservée : nouvelle tentative au lancement suivant.
        }
    }

    private func migrerChatDepuisUserDefaults() {
        let cle = "coachHLP.chat"
        guard let data = defaults.data(forKey: cle) else { return }
        do {
            let anciens = try decoder.decode([ChatMessage].self, from: data)
            let existants = try context.fetch(FetchDescriptor<SDChatMessage>(sortBy: [SortDescriptor(\.ordre)]))
            var ordre = (existants.last?.ordre ?? -1) + 1
            for message in anciens where !existants.contains(where: { $0.id == message.id }) {
                context.insert(SDChatMessage(id: message.id, ordre: ordre, role: message.role.rawValue, text: message.text))
                ordre += 1
            }
            try context.save()
            defaults.removeObject(forKey: cle)
        } catch {
            // Clé conservée : nouvelle tentative au lancement suivant.
        }
    }

    private func migrerPlanningDepuisUserDefaults() {
        let cle = "coachHLP.planning"
        guard let data = defaults.data(forKey: cle) else { return }
        do {
            let ancien = try decoder.decode([Int: DayPlan].self, from: data)
            let dejaLa = Set(try context.fetch(FetchDescriptor<SDPlanningItem>()).map(\.jour))
            for (jour, plan) in ancien where !dejaLa.contains(jour) {
                context.insert(SDPlanningItem(jour: jour, heure: plan.heure, type: plan.type))
            }
            try context.save()
            defaults.removeObject(forKey: cle)
        } catch {
            // Clé conservée : nouvelle tentative au lancement suivant.
        }
    }

    private func migrerChecklistDepuisUserDefaults() {
        let cle = "coachHLP.checklist"
        guard let data = defaults.data(forKey: cle) else { return }
        do {
            let ancienne = try decoder.decode([Bool].self, from: data)
            let dejaLa = Set(try context.fetch(FetchDescriptor<SDChecklistItem>()).map(\.index))
            for (index, fait) in ancienne.enumerated() where !dejaLa.contains(index) {
                context.insert(SDChecklistItem(index: index, fait: fait))
            }
            try context.save()
            defaults.removeObject(forKey: cle)
        } catch {
            // Clé conservée : nouvelle tentative au lancement suivant.
        }
    }

    /// Recharge les tableaux en mémoire depuis SwiftData (au lancement et après migration).
    private func rechargerDepuisSwiftData() {
        if let items = try? context.fetch(FetchDescriptor<SDSession>(sortBy: [SortDescriptor(\.date)])) {
            sessions = items.map {
                SessionEntry(id: $0.id, date: $0.date, objectif: $0.objectif, competence: $0.competence, note: $0.note, bilan: $0.bilan)
            }
        }
        if let items = try? context.fetch(FetchDescriptor<SDChatMessage>(sortBy: [SortDescriptor(\.ordre)])) {
            chat = items.map {
                ChatMessage(id: $0.id, role: ChatMessage.Role(rawValue: $0.role) ?? .user, text: $0.text)
            }
        }
        if let items = try? context.fetch(FetchDescriptor<SDPlanningItem>(sortBy: [SortDescriptor(\.jour)])) {
            planning = Dictionary(items.map { ($0.jour, DayPlan(heure: $0.heure, type: $0.type)) },
                                  uniquingKeysWith: { _, dernier in dernier })
        }
        if let items = try? context.fetch(FetchDescriptor<SDChecklistItem>(sortBy: [SortDescriptor(\.index)])) {
            var liste = [Bool](repeating: false, count: CHECKLIST_ITEMS.count)
            for item in items {
                while liste.count <= item.index { liste.append(false) }
                liste[item.index] = item.fait
            }
            checklist = liste
        }
    }

    func addExtrait(source: String, texte: String) {
        extraits.append(ManuelExtrait(date: Date(), source: source, texte: texte))
        saveExtraits()
    }

    func addSession(objectif: String, competence: String, note: Double?, bilan: String) {
        sessions.append(SessionEntry(date: Date(), objectif: objectif, competence: competence, note: note, bilan: bilan))
        saveSessions()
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
        ["sessions", "chat", "planning", "checklist", "settings", "extraits"].forEach {
            defaults.removeObject(forKey: "coachHLP." + $0)
        }
        try? context.delete(model: SDSession.self)
        try? context.delete(model: SDChatMessage.self)
        try? context.delete(model: SDPlanningItem.self)
        try? context.delete(model: SDChecklistItem.self)
        try? context.save()
        KeychainHelper.delete()
        lastPromptForCopy = ""
        chatError = ""
    }

    func sendChat(_ text: String, pieceJointe: (nom: String, texte: String)? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var apiText = trimmed
        var display = trimmed
        if let pj = pieceJointe, !pj.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiText += "\n\n[Pièce jointe : \(pj.nom) — texte extrait par OCR on-device :\n\(pj.texte)]"
            display += "\n\n(pièce jointe OCR : \(pj.nom), \(pj.texte.count) caractères — envoyée au coach)"
        }
        guard !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        chat.append(ChatMessage(role: .user, text: display))
        saveChat()
        chatError = ""
        lastPromptForCopy = ""
        guard let key = KeychainHelper.load(), !key.isEmpty else {
            lastPromptForCopy = apiText
            return
        }
        chatSending = true
        Task {
            do {
                let client = MistralClient(apiKey: key, model: settings.model)
                let history = chat.dropLast().map { ChatMessage(role: $0.role, text: $0.text) }
                    + [ChatMessage(role: .user, text: apiText)]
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
