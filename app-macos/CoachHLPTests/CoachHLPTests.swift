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

    // MARK: - F12 — récompense de fin de session (« croquettes », issue #14)

    /// Un magasin isolé : chaque test a ses propres UserDefaults, rien ne fuit
    /// dans les réglages réels de l'app.
    private func makeStore(_ nom: String) -> (AppStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: nom)!
        defaults.removePersistentDomain(forName: nom)
        return (AppStore(defaults: defaults), defaults)
    }

    func testEnregistrerLaSessionApresLeBilanAfficheLaRecompense() {
        let (store, _) = makeStore("coachhlp.tests.f12.recompense")
        store.addSession(
            objectif: "Trouver une problématique originale", competence: "Plan",
            note: 12, bilan: "Je retiens qu'une problématique part d'une tension.",
            blocTermine: true
        )
        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertTrue(store.reward.isPresented, "la récompense doit s'afficher après le bilan")
        XCTAssertFalse(store.reward.message.isEmpty, "la récompense porte une phrase encourageante")
    }

    func testEnregistrerLaSessionSansBilanTermineNAffichePasLaRecompense() {
        let (store, _) = makeStore("coachhlp.tests.f12.sansbilan")
        store.addSession(objectif: "", competence: "Plan", note: nil, bilan: "", blocTermine: false)
        XCTAssertEqual(store.sessions.count, 1, "la session est enregistrée même sans récompense")
        XCTAssertFalse(store.reward.isPresented)
    }

    func testLaRecompenseSeDesactiveDansLesReglages() {
        let (store, _) = makeStore("coachhlp.tests.f12.desactivee")
        store.settings.animationRecompense = false
        store.addSession(objectif: "", competence: "Plan", note: nil, bilan: "", blocTermine: true)
        XCTAssertEqual(store.sessions.count, 1, "désactiver l'animation ne doit pas empêcher d'enregistrer")
        XCTAssertFalse(store.reward.isPresented, "animation désactivée : aucune récompense affichée")
    }

    func testFermerLaRecompenseRevientALaSession() {
        var reward = RewardState()
        reward.celebrate(blocTermine: true, animationActivee: true)
        XCTAssertTrue(reward.isPresented)
        reward.dismiss()
        XCTAssertFalse(reward.isPresented)
    }

    func testLeMinuteurSignaleLeBlocTermineALaPhaseBilan() {
        let timer = SessionTimer()
        XCTAssertFalse(timer.blocTermine)
        for _ in 0..<(Phase.allCases.count - 1) { timer.next() }
        XCTAssertEqual(timer.phase, .bilan)
        XCTAssertTrue(timer.blocTermine, "le bloc est terminé quand la phase Bilan est atteinte")
        timer.reset()
        XCTAssertFalse(timer.blocTermine)
    }

    func testLeReglageAnimationDeRecompenseEstActifParDefautEtPersiste() {
        XCTAssertTrue(Settings().animationRecompense, "animation de récompense active par défaut")
        let nom = "coachhlp.tests.f12.reglage"
        let (store, defaults) = makeStore(nom)
        store.settings.animationRecompense = false
        store.saveSettings()
        let relu = AppStore(defaults: defaults)
        XCTAssertFalse(relu.settings.animationRecompense, "le réglage désactivé doit être relu")
    }

    func testLesReglagesEnregistresAvantF12RestentValides() throws {
        let ancien = #"{"confort":true,"tts":"voxtral","voxtralVoice":"voice_592","voiceName":"","rate":0.95,"mode":"vocal","model":"mistral-large-4-0","ocr":"auto","theme":"Les métamorphoses du moi"}"#
        let settings = try JSONDecoder().decode(Settings.self, from: Data(ancien.utf8))
        XCTAssertTrue(settings.confort, "les réglages existants ne doivent pas être perdus")
        XCTAssertEqual(settings.theme, "Les métamorphoses du moi")
        XCTAssertTrue(settings.animationRecompense, "nouveau réglage : actif par défaut")
    }

    func testLesMessagesDeRecompenseSontEncourageantsEtSansEmoji() {
        XCTAssertGreaterThanOrEqual(RewardState.messages.count, 2)
        for message in RewardState.messages {
            XCTAssertFalse(message.isEmpty)
            XCTAssertFalse(
                message.unicodeScalars.contains { $0.properties.isEmojiPresentation },
                "aucun émoji dans l'interface (design kawaii v3) : \(message)"
            )
        }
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

final class StoreTests: XCTestCase {
    private var suite: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "test.f11.onboarding." + UUID().uuidString
        suite = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        suite = nil
        suiteName = nil
        super.tearDown()
    }

    func testPremierLancementSansPlanningProposeOnboarding() {
        let store = AppStore(defaults: suite)
        XCTAssertTrue(store.planning.isEmpty)
        XCTAssertTrue(store.needsOnboarding)
    }

    func testApresChoixDuPlanningPlusDeProposition() {
        let store = AppStore(defaults: suite)
        store.planning[2] = DayPlan(heure: "18:00", type: "methode")
        store.completeOnboarding()
        XCTAssertFalse(store.needsOnboarding)
    }

    func testLeChoixDuPlanningPersisteApresUneRelance() {
        let store = AppStore(defaults: suite)
        store.completeOnboarding()
        let relance = AppStore(defaults: suite)
        XCTAssertTrue(relance.hasCompletedOnboarding)
        XCTAssertFalse(relance.needsOnboarding)
    }
}
