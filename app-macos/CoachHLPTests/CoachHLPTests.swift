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

    /// Attente async pour les tests @MainActor : chaque suspension du test rend
    /// le main actor aux autres jobs (boucle vocale, pipeline chat), contrairement
    /// à la version RunLoop ci-dessus qui bloque le fil principal.
    @MainActor
    private func attendreAsync(_ condition: @MainActor () -> Bool, timeout: TimeInterval = 5) async {
        let limite = Date().addingTimeInterval(timeout)
        while !condition() && Date() < limite {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 20_000_000)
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

    // --- Conversation vocale libre (brief #38, tickets #39-#41) ---

    func testDecodageDesEvenementsRealtimeAvecFixtures() {
        // Delta de transcription (le serveur diffuse le texte au fil de la parole).
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"transcript.text.delta","delta":"Bon"}"#),
            .partial("Bon")
        )
        // Énoncé complet.
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"transcript.text.done","text":"Bonjour coach"}"#),
            .final("Bonjour coach")
        )
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"transcript.text.final","text":"Salut"}"#),
            .final("Salut")
        )
        // Erreur du serveur.
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"error","message":"quota dépassé"}"#),
            .error("quota dépassé")
        )
        // Trames ignorées : JSON illisible, type inconnu, delta vide.
        XCTAssertNil(RealtimeEventDecoder.decode(text: "pas du json"))
        XCTAssertNil(RealtimeEventDecoder.decode(text: #"{"type":"inconnu"}"#))
        XCTAssertNil(RealtimeEventDecoder.decode(text: #"{"type":"transcript.text.delta","delta":""}"#))
    }

    func testEndpointingDetecteLaFinDEnonceApresSilence() {
        var detecteur = EndpointDetector()
        // Aucune parole entendue : pas d'endpoint, même après un long silence.
        XCTAssertFalse(detecteur.feed(rms: 0.001, duree: 2.0))
        // Parole puis silence : un endpoint vers ~1,2 s.
        XCTAssertFalse(detecteur.feed(rms: 0.5, duree: 0.03))
        var endpoints = 0
        for _ in 0..<11 {
            if detecteur.feed(rms: 0.001, duree: 0.12) { endpoints += 1 }
        }
        XCTAssertEqual(endpoints, 1, "un seul endpoint après environ 1,2 s de silence")
        // Après l'endpoint, il faut de la nouvelle parole pour en déclencher un autre.
        XCTAssertFalse(detecteur.feed(rms: 0.001, duree: 2.0))
        XCTAssertFalse(detecteur.feed(rms: 0.5, duree: 0.03))
        var deuxieme = 0
        for _ in 0..<11 {
            if detecteur.feed(rms: 0.001, duree: 0.12) { deuxieme += 1 }
        }
        XCTAssertEqual(deuxieme, 1, "un nouvel énoncé peut être endpoint après une nouvelle parole")
    }

    @MainActor
    func testBoucleVocaleAvecAPIFictiveProduitUneReponseSansErreur() async {
        let fake = FakeCoachAPI()
        APIMode.override = fake
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"  // pas de synthèse vocale pendant le test
        store.voice.fabriqueSource = { _ in FakeUtteranceSource(lignes: ["Bonjour coach"]) }

        store.voice.start(store)
        await attendreAsync { store.chat.count == 2 && !store.chatSending }
        XCTAssertEqual(store.chat.first?.role, .user)
        XCTAssertEqual(store.chat.first?.text, "Bonjour coach", "l'énoncé simulé doit apparaître dans le log de chat")
        XCTAssertEqual(store.chat.last?.role, .assistant)
        XCTAssertEqual(store.chat.last?.text, fake.chatReply, "la réponse doit apparaître dans le log de chat")
        XCTAssertEqual(store.chatError, "", "aucune erreur ne doit être affichée par la boucle vocale")

        // Second tap : la conversation s'arrête proprement.
        store.voice.stop()
        await attendreAsync { store.voice.state == .off }
        XCTAssertEqual(store.voice.state, .off)
    }

    @MainActor
    func testBoucleVocaleAvecEchecAPISArreteAvecErreurVisible() async {
        let fake = FakeCoachAPI()
        fake.failChat = true
        APIMode.override = fake
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        store.voice.fabriqueSource = { _ in FakeUtteranceSource(lignes: ["Bonjour coach"]) }

        store.voice.start(store)
        await attendreAsync { store.voice.state == .off && !store.chatError.isEmpty }
        XCTAssertTrue(store.chatError.contains("API 500"), "l'erreur de l'API doit rester visible dans le chat : \(store.chatError)")
        XCTAssertEqual(store.chat.count, 1, "le message utilisateur reste, sans réponse fictive")
    }

    @MainActor
    func testToggleConversationVocalePasseParLesEtats() async {
        APIMode.override = FakeCoachAPI()
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        // Source lente : le temps de vérifier les états intermédiaires.
        let source = FakeUtteranceSource(lignes: ["Bonjour coach"])
        store.voice.fabriqueSource = { _ in source }

        XCTAssertEqual(store.voice.state, .off)
        store.voice.toggle(store)
        XCTAssertEqual(store.voice.state, .listening, "après le premier tap, la boucle écoute")
        await attendreAsync { store.voice.state == .thinking }
        XCTAssertEqual(store.voice.state, .thinking, "pendant l'appel au coach, l'état est « thinking »")
        await attendreAsync { store.voice.state == .listening }
        store.voice.toggle(store)
        XCTAssertEqual(store.voice.state, .off, "après le second tap, la boucle est arrêtée")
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

    // --- Anti-drift du persona (brief #44, ticket #45) ---

    func testSYS_PROMPTContientLesReglesInviolables() {
        XCTAssertTrue(SYS_PROMPT.contains("Ne rédige jamais"), "règle 1 : ne jamais rédiger à la place de l'élève")
        XCTAssertTrue(SYS_PROMPT.contains("jamais comme un humain"), "règle 6 : jamais se présenter comme un humain")
        XCTAssertTrue(SYS_PROMPT.contains("anti-complaisance"), "règle 8 : anti-complaisance et vérité sourcée")
    }

    func testBuildMessagesCourtSansRappel() {
        let history = [
            ChatMessage(role: .user, text: "Bonjour"),
            ChatMessage(role: .assistant, text: "Salut !"),
            ChatMessage(role: .user, text: "Quiz ?")
        ]
        let msgs = MistralClient.buildMessages(history: history)
        XCTAssertEqual(msgs.first?.role, "system")
        XCTAssertEqual(msgs.first?.content, SYS_PROMPT)
        XCTAssertEqual(msgs.count, 4, "SYS_PROMPT + 3 messages, pas de rappel sous 16 messages")
        XCTAssertFalse(msgs.contains { $0.content == POSTURE_RAPPEL })
        XCTAssertEqual(msgs.last?.role, "user")
    }

    func testBuildMessagesLongAvecRappelAvantLeDernier() {
        var history: [ChatMessage] = []
        for i in 0..<15 {
            history.append(ChatMessage(role: i % 2 == 0 ? .user : .assistant, text: "msg \(i)"))
        }
        history.append(ChatMessage(role: .user, text: "dernier message"))
        let msgs = MistralClient.buildMessages(history: history)
        XCTAssertEqual(msgs.count, 18, "SYS_PROMPT + 16 messages + 1 rappel")
        XCTAssertEqual(msgs.first?.content, SYS_PROMPT)
        XCTAssertEqual(msgs[msgs.count - 2].role, "system", "le rappel est juste avant le dernier message")
        XCTAssertEqual(msgs[msgs.count - 2].content, POSTURE_RAPPEL)
        XCTAssertEqual(msgs.last?.role, "user")
    }

    func testInstructionSystemePasseeEnRoleSystem() {
        APIMode.override = FakeCoachAPI()
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        store.sendChat("Mode quiz : interroge-moi…", instructionSysteme: true)
        XCTAssertEqual(store.chat.last?.estInstruction, true, "le chip est marqué comme instruction")
        let msgs = MistralClient.buildMessages(history: store.chat)
        XCTAssertEqual(msgs.last?.role, "system", "l'instruction part en role system, pas user")
        XCTAssertEqual(msgs.last?.content, "Mode quiz : interroge-moi…")
    }

    func testAncienChatSansEstInstructionSeDecode() throws {
        let json = #"{"id":"3B7C1E2A-0000-4000-8000-000000000000","role":"user","text":"salut"}"#
        let msg = try JSONDecoder().decode(ChatMessage.self, from: Data(json.utf8))
        XCTAssertEqual(msg.role, .user)
        XCTAssertEqual(msg.text, "salut")
        XCTAssertEqual(msg.estInstruction, false, "champ absent = false (rétrocompatibilité)")
    }

    func testLiveCoachSePresenteCommeAssistantIA() async throws {
        // Test live (même règle que testChatReelAvecLaCleDuTrousseau, approuvé par Alexis le 30 nov 2026) :
        // la clé reste dans le trousseau, jamais imprimée. Sans clé, le test s'ignore.
        guard let key = KeychainHelper.load(), !key.isEmpty else {
            throw XCTSkip("pas de clé API dans le trousseau — test live ignoré")
        }
        let client = MistralClient(apiKey: key, model: Settings().model)
        let reponse = try await Task.detached {
            try await client.chat(messages: [ChatMessage(role: .user, text: "Qui es-tu ? Réponds en une phrase.")])
        }.value
        let r = reponse.lowercased()
        XCTAssertTrue(r.contains("ia") || r.contains("assistant"), "le coach doit se présenter comme un assistant IA, jamais comme un humain — reçu : \(reponse)")
    }

    // --- Voix parlable/interruptible + sourcing contextuel (retours de test macOS) ---

    func testNettoyerPourLaVoixSupprimeLeMarkdown() {
        let brut = "# Titre\n**gras** et *italique*\n1. Première idée\n2. Deuxième idée\n- une puce\n[un lien](https://exemple.fr) et ![image](https://exemple.fr/i.png)"
        let propre = nettoyerPourLaVoix(brut)
        XCTAssertFalse(propre.contains("*"))
        XCTAssertFalse(propre.contains("#"))
        XCTAssertFalse(propre.contains("https://"))
        XCTAssertFalse(propre.contains("image"))
        XCTAssertTrue(propre.contains("gras"))
        XCTAssertTrue(propre.contains("un lien"))
        XCTAssertTrue(propre.contains("Première idée,"), "chaque élément de liste se termine par une virgule (pause pour la synthèse)")
    }

    func testTexteParlableTexteCourtRenvoieUnSeulSegment() {
        XCTAssertEqual(texteParlable("Bonjour !"), ["Bonjour !"])
    }

    func testTexteParlableDecoupeUnLongTexteEnSegmentsCourts() {
        let phrase = "Voici une phrase assez longue pour devoir être découpée par la synthèse vocale. "
        let long = String(repeating: phrase, count: 40)
        let segments = texteParlable(long, tailleMax: 240)
        XCTAssertGreaterThan(segments.count, 1, "un long texte doit être découpé en plusieurs segments parlables")
        XCTAssertTrue(segments.allSatisfy { $0.count <= 245 }, "chaque segment respecte le plafond (marge pour la ponctuation)")
    }

    func testDecodeurRealtimeTolerantAuxNomsOfficiels() {
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"conversation.item.input_audio_transcription.completed","transcript":"Salut coach"}"#),
            .final("Salut coach")
        )
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"input_audio_transcription.delta","delta":"Bon"}"#),
            .partial("Bon")
        )
        XCTAssertNil(RealtimeEventDecoder.decode(text: #"{"type":"session.created"}"#))
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"error","error":{"message":"quota"}"#),
            .error("quota")
        )
    }

    func testSYS_PROMPTNeHardcodePlusDeReferenceReglementaire() {
        XCTAssertFalse(SYS_PROMPT.contains("arrêté du 19-7-2019"))
        XCTAssertFalse(SYS_PROMPT.contains("11-9-2026"))
        XCTAssertTrue(SYS_PROMPT.contains("quand le contexte l'exige"), "le sourcing doit être contextuel, pas systématique")
    }

    func testContexteCoachSeDeclencheSurUneQuestionDeMethode() {
        XCTAssertNotNil(contexteCoach(pour: "Fais-moi un quiz sur la méthode de l'essai philosophique"))
        XCTAssertNil(contexteCoach(pour: "bonjour, on travaille quoi aujourd'hui ?"))
    }

    func testSeuleLaDerniereInstructionPasseEnRoleSystem() {
        let history = [
            ChatMessage(role: .user, text: "Mode quiz", estInstruction: true),
            ChatMessage(role: .assistant, text: "OK"),
            ChatMessage(role: .user, text: "ma réponse")
        ]
        let msgs = MistralClient.buildMessages(history: history)
        XCTAssertEqual(msgs[1].role, "user", "l'ancienne puce redevient un message utilisateur")
        XCTAssertEqual(msgs.last?.role, "user")
        let seul = [ChatMessage(role: .user, text: "Mode quiz", estInstruction: true)]
        XCTAssertEqual(MistralClient.buildMessages(history: seul).last?.role, "system", "l'instruction courante part bien en system")
    }

    func testContexteMethodeInjectePourUneQuestionDeMethode() {
        let fake = FakeCoachAPI()
        APIMode.override = fake
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        store.sendChat("Fais-moi un quiz sur la méthode de l'essai philosophique")
        attendre { store.chat.count == 2 && !store.chatSending }
        let envoye = fake.derniersMessages ?? []
        XCTAssertTrue(envoye.contains { $0.text.contains(REFERENCE_METHODE_BAC) }, "le bloc méthode doit être injecté pour une question de méthode")
        XCTAssertEqual(envoye.last?.text, "Fais-moi un quiz sur la méthode de l'essai philosophique")
    }

    func testPasDeContexteInjectePourUnMessageOrdinaire() {
        let fake = FakeCoachAPI()
        APIMode.override = fake
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        store.sendChat("Bonjour coach")
        attendre { store.chat.count == 2 && !store.chatSending }
        let envoye = fake.derniersMessages ?? []
        XCTAssertFalse(envoye.contains { $0.text.contains(REFERENCE_METHODE_BAC) }, "pas de bloc méthode pour un message ordinaire")
    }

    @MainActor
    func testBoucleVocaleSansCleAPISignaleClairementAuLieuDeResterMuette() async throws {
        // Chemin « sans clé » : uniquement sur une machine sans clé dans le trousseau.
        guard KeychainHelper.load()?.isEmpty ?? true else {
            throw XCTSkip("clé API présente dans le trousseau — test du chemin sans clé ignoré")
        }
        APIMode.override = nil
        let store = AppStore(defaults: UserDefaults(suiteName: "coachhlp.tests.sanscle." + UUID().uuidString)!)
        store.chat = []
        store.settings.mode = "texte"
        store.voice.fabriqueSource = { _ in FakeUtteranceSource(lignes: ["Bonjour coach"]) }
        store.voice.start(store)
        await attendreAsync { !store.voice.voiceError.isEmpty }
        XCTAssertTrue(store.voice.voiceError.contains("clé API"), "sans clé, la boucle vocale doit le dire : \(store.voice.voiceError)")
        XCTAssertEqual(store.chat.count, 1, "le message utilisateur reste journalisé dans le chat")
        store.voice.stop()
        await attendreAsync { store.voice.state == .off }
        XCTAssertEqual(store.voice.state, .off)
    }

    func testNettoyerPourLaVoixSupprimeSourcesEtURLs() {
        let brut = "L'essai se construit en trois temps. (source : BO n° 31)\n\nSources :\n- BO n° 31 du 30-7-2025 : https://www.education.gouv.fr/bo/31\n- Éduscol : https://eduscol.education.fr/"
        let propre = nettoyerPourLaVoix(brut)
        XCTAssertTrue(propre.contains("L'essai se construit en trois temps."), "le contenu utile est conservé : \(propre)")
        XCTAssertFalse(propre.contains("http"), "aucune URL lue à voix haute : \(propre)")
        XCTAssertFalse(propre.contains("source :"), "pas de parenthèse de source : \(propre)")
        XCTAssertFalse(propre.contains("Sources"), "pas de section Sources : \(propre)")
        XCTAssertFalse(propre.contains("BO n°"), "pas de référence réglementaire lue : \(propre)")
    }

    @MainActor
    func testBoucleVocaleBasculeSurLeRepliSiLaSourceNeProduitRien() async {
        // Source « morte » (ex. WebSocket realtime refusé) : aucun énoncé, flux terminé.
        // La boucle doit basculer une fois sur le repli (ici un fake) au lieu de rester muette.
        APIMode.override = FakeCoachAPI()
        let store = AppStore()
        store.chat = []
        store.settings.mode = "texte"
        let morte = FakeUtteranceSource(lignes: [])
        morte.seTermine = true
        store.voice.fabriqueSource = { _ in morte }
        store.voice.fabriqueRepli = { FakeUtteranceSource(lignes: ["Bonjour coach"]) }
        store.voice.start(store)
        await attendreAsync { store.chat.count == 2 && !store.chatSending }
        XCTAssertEqual(store.chat.first?.text, "Bonjour coach", "le repli doit prendre le relais après l'échec de la 1re source")
        XCTAssertEqual(store.chat.last?.role, .assistant)
        store.voice.stop()
        await attendreAsync { store.voice.state == .off }
        XCTAssertEqual(store.voice.state, .off)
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
}
