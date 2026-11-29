import XCTest
import SwiftData
@testable import CoachHLP

/// Tests de la persistance SwiftData (issue #16) : insert/fetch/delete de chaque @Model,
/// persistance et rechargement « au lancement », et migration douce depuis UserDefaults.
final class SwiftDataStoreTests: XCTestCase {

    private let clesMigration = [
        "coachHLP.sessions", "coachHLP.chat", "coachHLP.planning", "coachHLP.checklist",
        "coachHLP.settings", "coachHLP.extraits",
    ]

    override func setUp() {
        super.setUp()
        nettoyerUserDefaults()
    }

    override func tearDown() {
        nettoyerUserDefaults()
        super.tearDown()
    }

    // MARK: - Utilitaires

    private func nettoyerUserDefaults() {
        clesMigration.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    /// Conteneur en mémoire, mêmes modèles que ceux de l'app.
    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([SDSession.self, SDChatMessage.self, SDPlanningItem.self, SDChecklistItem.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Insert / fetch / delete de chaque modèle

    func testLeModeleSessionSInsereSeLitEtSeSupprime() throws {
        // Given un conteneur en mémoire, When on insère une session, Then on la relit, et elle disparaît après delete.
        let container = try makeContainer()
        let context = ModelContext(container)
        context.insert(SDSession(date: Date(timeIntervalSince1970: 1_700_000_000),
                                 objectif: "Dissertation", competence: "Problématique", note: 12.5, bilan: "bien"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDSession>()), 1)
        let relue = try context.fetch(FetchDescriptor<SDSession>()).first
        XCTAssertEqual(relue?.objectif, "Dissertation")
        XCTAssertEqual(relue?.competence, "Problématique")
        XCTAssertEqual(relue?.note, 12.5)
        XCTAssertEqual(relue?.bilan, "bien")
        if let relue { context.delete(relue) }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDSession>()), 0)
    }

    func testLeModeleChatMessageSInsereSeLitEtSeSupprime() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.insert(SDChatMessage(ordre: 0, role: ChatMessage.Role.user.rawValue, text: "bonjour"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDChatMessage>()), 1)
        let relue = try context.fetch(FetchDescriptor<SDChatMessage>()).first
        XCTAssertEqual(relue?.role, "user")
        XCTAssertEqual(relue?.text, "bonjour")
        if let relue { context.delete(relue) }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDChatMessage>()), 0)
    }

    func testLeModelePlanningItemSInsereSeLitEtSeSupprime() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.insert(SDPlanningItem(jour: 3, heure: "18:00", type: "devoir"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDPlanningItem>()), 1)
        let relue = try context.fetch(FetchDescriptor<SDPlanningItem>()).first
        XCTAssertEqual(relue?.jour, 3)
        XCTAssertEqual(relue?.heure, "18:00")
        XCTAssertEqual(relue?.type, "devoir")
        if let relue { context.delete(relue) }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDPlanningItem>()), 0)
    }

    func testLeModeleChecklistItemSInsereSeLitEtSeSupprime() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.insert(SDChecklistItem(index: 2, fait: true))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDChecklistItem>()), 1)
        let relue = try context.fetch(FetchDescriptor<SDChecklistItem>()).first
        XCTAssertEqual(relue?.index, 2)
        XCTAssertEqual(relue?.fait, true)
        if let relue { context.delete(relue) }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SDChecklistItem>()), 0)
    }

    // MARK: - Persistance et rechargement « au lancement » (critère 2 de l'issue #16)

    func testUneSessionEnregistreeEstPersisteeEtRechargeeAuLancement() throws {
        // Given un AppStore sur le conteneur, When on enregistre une session puis on relance, Then elle est rechargée.
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.addSession(objectif: "Commentaire", competence: "Analyse du texte", note: 13, bilan: "à garder")
        XCTAssertEqual(store.sessions.count, 1)

        let relance = AppStore(container: container)
        XCTAssertEqual(relance.sessions.count, 1)
        XCTAssertEqual(relance.sessions.first?.objectif, "Commentaire")
        XCTAssertEqual(relance.sessions.first?.competence, "Analyse du texte")
        XCTAssertEqual(relance.sessions.first?.note, 13)
        XCTAssertEqual(relance.sessions.first?.bilan, "à garder")
    }

    func testUnMessageDeChatPersisteEtSeRechargeAuLancementDansLeMemeOrdre() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.chat = [ChatMessage(role: .user, text: "ma question"),
                      ChatMessage(role: .assistant, text: "ma réponse")]
        store.saveChat()

        let relance = AppStore(container: container)
        XCTAssertEqual(relance.chat.map(\.role), [.user, .assistant])
        XCTAssertEqual(relance.chat.map(\.text), ["ma question", "ma réponse"])
    }

    func testLePlanningPersisteEtSeRechargeAuLancement() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.planning[2] = DayPlan(heure: "17:30", type: "brouillon")
        store.planning[5] = DayPlan(heure: "10:00", type: "methode")
        store.savePlanning()

        let relance = AppStore(container: container)
        XCTAssertEqual(relance.planning.count, 2)
        XCTAssertEqual(relance.planning[2], DayPlan(heure: "17:30", type: "brouillon"))
        XCTAssertEqual(relance.planning[5], DayPlan(heure: "10:00", type: "methode"))
    }

    func testLaChecklistPersisteEtSeRechargeAuLancement() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        XCTAssertEqual(store.checklist.count, CHECKLIST_ITEMS.count)
        store.checklist[0] = true
        store.checklist[CHECKLIST_ITEMS.count - 1] = true
        store.saveChecklist()

        let relance = AppStore(container: container)
        XCTAssertEqual(relance.checklist.count, CHECKLIST_ITEMS.count)
        XCTAssertEqual(relance.checklist[0], true)
        XCTAssertEqual(relance.checklist[CHECKLIST_ITEMS.count - 1], true)
        XCTAssertEqual(relance.checklist.dropFirst().dropLast().allSatisfy { !$0 }, true)
    }

    func testClearSessionsVideAussiSwiftData() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.addSession(objectif: "x", competence: "Plan", note: nil, bilan: "")
        store.clearSessions()
        let relance = AppStore(container: container)
        XCTAssertEqual(relance.sessions.count, 0)
    }

    // MARK: - Migration douce depuis UserDefaults (critères 1 et 3 de l'issue #16)

    private func semerUserDefaults() throws {
        let encodeur = JSONEncoder()

        encodeur.dateEncodingStrategy = .iso8601
        let sessions = [SessionEntry(date: Date(timeIntervalSince1970: 1_700_000_000),
                                     objectif: "Commentaire", competence: "Analyse du texte", note: 13, bilan: "bien"),
                        SessionEntry(date: Date(timeIntervalSince1970: 1_700_086_400),
                                     objectif: "Essai", competence: "Plan", note: nil, bilan: "à revoir")]
        let chat = [ChatMessage(role: .user, text: "ma question"),
                    ChatMessage(role: .assistant, text: "ma réponse")]
        let planning: [Int: DayPlan] = [2: DayPlan(heure: "17:30", type: "brouillon"),
                                        5: DayPlan(heure: "10:00", type: "methode")]
        let checklist = (0..<CHECKLIST_ITEMS.count).map { $0 % 2 == 0 }
        UserDefaults.standard.set(try encodeur.encode(sessions), forKey: "coachHLP.sessions")
        UserDefaults.standard.set(try encodeur.encode(chat), forKey: "coachHLP.chat")
        UserDefaults.standard.set(try encodeur.encode(planning), forKey: "coachHLP.planning")
        UserDefaults.standard.set(try encodeur.encode(checklist), forKey: "coachHLP.checklist")
    }

    func testLaMigrationDepuisUserDefaultsLitUneFoisEcritDansSwiftDataEtNettoieLesCles() throws {
        // Given des données existantes en UserDefaults, When on migre (premier lancement),
        // Then elles sont toutes dans SwiftData (aucune perte) et les 4 clés migrées sont supprimées.
        try semerUserDefaults()
        let container = try makeContainer()

        let store = AppStore(container: container)
        XCTAssertEqual(store.sessions.map(\.objectif), ["Commentaire", "Essai"])
        XCTAssertEqual(store.sessions.map(\.competence), ["Analyse du texte", "Plan"])
        XCTAssertEqual(store.sessions.map(\.note), [13, nil])
        XCTAssertEqual(store.chat.map(\.role), [.user, .assistant])
        XCTAssertEqual(store.chat.map(\.text), ["ma question", "ma réponse"])
        XCTAssertEqual(store.planning[2], DayPlan(heure: "17:30", type: "brouillon"))
        XCTAssertEqual(store.planning[5], DayPlan(heure: "10:00", type: "methode"))
        XCTAssertEqual(store.checklist, (0..<CHECKLIST_ITEMS.count).map { $0 % 2 == 0 })

        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.sessions"))
        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.chat"))
        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.planning"))
        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.checklist"))

        // Relance : les données viennent maintenant de SwiftData, sans double insertion.
        let relance = AppStore(container: container)
        XCTAssertEqual(relance.sessions.map(\.objectif), ["Commentaire", "Essai"])
        XCTAssertEqual(relance.sessions.count, 2)
        XCTAssertEqual(relance.chat.map(\.text), ["ma question", "ma réponse"])
        XCTAssertEqual(relance.planning.count, 2)
        XCTAssertEqual(relance.checklist, store.checklist)
    }

    func testLeDeuxiemeLancementNeDoublePasLesDonneesMigrees() throws {
        // Given une migration déjà faite, When on relance, Then rien n'est dupliqué (lecture unique).
        try semerUserDefaults()
        let container = try makeContainer()
        _ = AppStore(container: container)
        _ = AppStore(container: container)
        _ = AppStore(container: container)
        let dernier = AppStore(container: container)
        XCTAssertEqual(dernier.sessions.count, 2)
        XCTAssertEqual(dernier.chat.count, 2)
        XCTAssertEqual(dernier.checklist.count, CHECKLIST_ITEMS.count)
    }

    func testUneMigrationEchoueeConserveLesClesPourUneNouvelleTentative() throws {
        // Given une clé sessions illisible (données corrompues), When on migre,
        // Then la clé est conservée (aucune perte) et l'app démarre quand même.
        UserDefaults.standard.set(Data([0x00, 0x01, 0x02]), forKey: "coachHLP.sessions")
        let container = try makeContainer()
        let store = AppStore(container: container)
        XCTAssertEqual(store.sessions.count, 0)
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "coachHLP.sessions"))
    }

    // MARK: - Hors périmètre de la migration : settings et extraits (critère : rien ne casse)

    func testLesReglagesRestentPersistesSurUserDefaults() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.settings.rate = 0.8
        store.settings.theme = "Les métamorphoses du moi"
        store.saveSettings()
        let relance = AppStore(container: container)
        XCTAssertEqual(relance.settings.rate, 0.8)
        XCTAssertEqual(relance.settings.theme, "Les métamorphoses du moi")
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "coachHLP.settings"))
    }

    func testLesExtraitsRestentPersistesSurUserDefaults() throws {
        let container = try makeContainer()
        let store = AppStore(container: container)
        store.addExtrait(source: "Manuel p. 42", texte: "La sensation ne se partage pas")
        let relance = AppStore(container: container)
        XCTAssertEqual(relance.extraits.count, 1)
        XCTAssertEqual(relance.extraits.first?.source, "Manuel p. 42")
        XCTAssertEqual(relance.extraits.first?.texte, "La sensation ne se partage pas")
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "coachHLP.extraits"))
    }

    func testWipeAllVideSwiftDataEtUserDefaults() throws {
        try semerUserDefaults()
        let container = try makeContainer()
        let store = AppStore(container: container)
        XCTAssertEqual(store.sessions.count, 2)
        store.wipeAll()
        XCTAssertEqual(store.sessions.count, 0)
        XCTAssertEqual(store.chat.count, 0)
        XCTAssertEqual(store.planning.count, 0)
        XCTAssertEqual(store.checklist, [Bool](repeating: false, count: CHECKLIST_ITEMS.count))
        let relance = AppStore(container: container)
        XCTAssertEqual(relance.sessions.count, 0)
        XCTAssertEqual(relance.chat.count, 0)
        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.extraits"))
        XCTAssertNil(UserDefaults.standard.data(forKey: "coachHLP.settings"))
    }
}
