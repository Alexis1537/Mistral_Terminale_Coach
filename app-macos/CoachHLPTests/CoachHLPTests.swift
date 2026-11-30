import XCTest
@testable import CoachHLP

final class CoachHLPTests: XCTestCase {

    func testLesNeufOngletsSontDefinisSansDoublon() {
        XCTAssertEqual(Onglet.allCases.count, 9)
        XCTAssertEqual(Set(Onglet.allCases.map(\.rawValue)).count, Onglet.allCases.count)
    }

    func testLeBlocDeSessionFaitCinqPhasesQuiSommentA45Minutes() {
        XCTAssertEqual(Phase.allCases.count, 5)
        XCTAssertEqual(Phase.allCases.reduce(0) { $0 + $1.duree }, 45 * 60)
    }

    func testLePromptSystemeInterditDeRedigerAPlaceDeLEleve() {
        XCTAssertTrue(SYS_PROMPT.contains("Ne rédige jamais à sa place"))
    }

    func testLePromptSystemeSePresenteCommeIA() {
        XCTAssertTrue(SYS_PROMPT.contains("assistant IA"))
    }

    func testLePromptSystemeExigeAntiComplaisanceEtDeuxSources() {
        XCTAssertTrue(SYS_PROMPT.contains("anti-complaisance"))
        XCTAssertTrue(SYS_PROMPT.contains("deux sources fiables"))
    }

    func testLePromptSystemeDemandeProactivementLesPagesDuManuel() {
        XCTAssertTrue(SYS_PROMPT.contains("montre-moi les pages du manuel"))
    }

    func testReponseChatAvecContentChaine() throws {
        let json = """
        {"id":"cmpl-1","object":"chat.completion","choices":[{"index":0,"message":{"role":"assistant","content":"Bonjour !"},"finish_reason":"stop"}]}
        """.data(using: .utf8)!
        XCTAssertEqual(try MistralClient.parseReply(data: json), "Bonjour !")
    }

    func testReponseChatAvecContentListeDeChunks() throws {
        let json = """
        {"choices":[{"index":0,"message":{"role":"assistant","content":[{"type":"text","text":"Bon"},{"type":"citations","citations":[]},{"type":"text","text":"jour"}]}}]}
        """.data(using: .utf8)!
        XCTAssertEqual(try MistralClient.parseReply(data: json), "Bonjour")
    }

    func testReponseChatAvecContentNull() throws {
        let json = """
        {"choices":[{"index":0,"message":{"role":"assistant","content":null}}]}
        """.data(using: .utf8)!
        XCTAssertEqual(try MistralClient.parseReply(data: json), "")
    }

    // --- Vérification des interactions (brief #33, tickets #34-#36) ---

    private let clesUserDefaults = ["sessions", "chat", "planning", "checklist", "settings", "extraits"]

    override func setUp() {
        super.setUp()
        APIMode.override = nil
        for k in clesUserDefaults { UserDefaults.standard.removeObject(forKey: "coachHLP." + k) }
    }

    override func tearDown() {
        APIMode.override = nil
        for k in clesUserDefaults { UserDefaults.standard.removeObject(forKey: "coachHLP." + k) }
        super.tearDown()
    }

    private func attendre(_ condition: () -> Bool, timeout: TimeInterval = 5) {
        let limite = Date().addingTimeInterval(timeout)
        while !condition() && Date() < limite {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    func testEnvoyerUnMessageProduitUneReponseEtAucuneErreur() {
        let fake = FakeCoachAPI()
        APIMode.override = fake
        let store = AppStore()
        store.settings.mode = "texte"
        store.chat = []
        store.sendChat("Bonjour")
        attendre { store.chat.count == 2 && !store.chatSending }
        XCTAssertEqual(store.chat.count, 2, "message utilisateur + réponse assistant attendus")
        XCTAssertEqual(store.chat.last?.role, .assistant)
        XCTAssertEqual(store.chat.last?.text, fake.chatReply)
        XCTAssertEqual(store.chatError, "", "aucune erreur ne doit être affichée")
    }

    func testEnvoyerAvecEchecAPIProduitUneErreurAvecExtrait() {
        let fake = FakeCoachAPI()
        fake.failChat = true
        APIMode.override = fake
        let store = AppStore()
        store.settings.mode = "texte"
        store.chat = []
        store.sendChat("Bonjour")
        attendre { !store.chatSending && !store.chatError.isEmpty }
        XCTAssertEqual(store.chat.count, 1, "seul le message utilisateur reste dans le chat")
        XCTAssertTrue(store.chatError.contains("API 500"), "l'erreur doit contenir le code et l'extrait de la réponse : \(store.chatError)")
    }

    func testPlanningEnregistrePersisteAuRechargement() {
        let store = AppStore()
        store.planning[3] = DayPlan(heure: "18:00", type: "brouillon")
        store.savePlanning()
        XCTAssertEqual(AppStore().planning[3], DayPlan(heure: "18:00", type: "brouillon"))
    }

    func testReglagesEnregistresPersistentAuRechargement() {
        let store = AppStore()
        store.settings.model = "mistral-medium-latest"
        store.saveSettings()
        XCTAssertEqual(AppStore().settings.model, "mistral-medium-latest")
    }

    func testToutEffacerVideLeCarnet() {
        let store = AppStore()
        store.sessions = [SessionEntry(date: Date(), objectif: "obj", competence: "Problématique", note: 12, bilan: "bilan")]
        store.clearSessions()
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testChatReelAvecLaCleDuTrousseau() async throws {
        // Test live (approuvé par Alexis le 30 nov 2026) : la clé est lue dans le trousseau,
        // jamais imprimée ni écrite dans le dépôt. Sans clé (CI, simulateur), le test s'ignore.
        guard let key = KeychainHelper.load(), !key.isEmpty else {
            throw XCTSkip("pas de clé API dans le trousseau — test live ignoré")
        }
        // Régression #31 : la réponse réelle doit se décoder (content = string, chunks ou null).
        // Task.detached : la requête réseau ne doit pas dépendre de la boucle principale du test.
        let client = MistralClient(apiKey: key, model: Settings().model)
        let reponse = try await Task.detached {
            try await client.chat(messages: [ChatMessage(role: .user, text: "Réponds exactement par le mot : OK")])
        }.value
        XCTAssertFalse(reponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
