import XCTest
import AVFoundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import CoachHLP

final class CoachHLPTests: XCTestCase {

    func testLesTroisOngletsSontDefinisSansDoublon() {
        XCTAssertEqual(Onglet.allCases.count, 3)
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
        let (store, _) = makeStore("coachhlp.tests.send.ok")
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
        let (store, _) = makeStore("coachhlp.tests.send.fail")
        store.settings.mode = "texte"
        store.chat = []
        store.sendChat("Bonjour")
        attendre { !store.chatSending && !store.chatError.isEmpty }
        XCTAssertEqual(store.chat.count, 1, "seul le message utilisateur reste dans le chat")
        XCTAssertTrue(store.chatError.contains("API 500"), "l'erreur doit contenir le code et l'extrait de la réponse : \(store.chatError)")
    }

    func testPlanningEnregistrePersisteAuRechargement() {
        let (store, defaults) = makeStore("coachhlp.tests.planning.persist")
        store.planning[3] = DayPlan(heure: "18:00", type: "brouillon")
        store.savePlanning()
        XCTAssertEqual(AppStore(defaults: defaults).planning[3], DayPlan(heure: "18:00", type: "brouillon"))
    }

    func testReglagesEnregistresPersistentAuRechargement() {
        let (store, defaults) = makeStore("coachhlp.tests.settings.persist")
        store.settings.model = "mistral-large-latest"
        store.saveSettings()
        XCTAssertEqual(AppStore(defaults: defaults).settings.model, "mistral-large-latest")
    }

    func testToutEffacerVideLeCarnet() {
        let (store, _) = makeStore("coachhlp.tests.carnet.clear")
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
        let (store, _) = makeStore("coachhlp.tests.voice.ok")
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
        let (store, _) = makeStore("coachhlp.tests.voice.fail")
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
        let (store, _) = makeStore("coachhlp.tests.voice.toggle")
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
        let (store, _) = makeStore("coachhlp.tests.instruction.system")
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
        XCTAssertTrue(
            r.contains("ia") || r.contains("assistant") || r.contains("virtuel") || r.contains("intelligence artificielle"),
            "le coach doit se présenter comme un assistant IA / coach virtuel, jamais comme un humain — reçu : \(reponse)"
        )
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
            RealtimeEventDecoder.decode(text: #"{"type":"transcription.text.delta","text":"Bonjour"}"#),
            .partial("Bonjour")
        )
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"transcription.done","text":"Bonjour coach"}"#),
            .final("Bonjour coach")
        )
        XCTAssertEqual(
            RealtimeEventDecoder.decode(text: #"{"type":"transcription.done","text":""}"#),
            .final("")
        )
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
            RealtimeEventDecoder.decode(text: #"{"type":"error","error":{"message":"quota"}}"#),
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
        let (store, _) = makeStore("coachhlp.tests.contexte.methode")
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
        let (store, _) = makeStore("coachhlp.tests.contexte.ordinaire")
        store.chat = []
        store.settings.mode = "texte"
        store.sendChat("Bonjour coach")
        attendre { store.chat.count == 2 && !store.chatSending }
        let envoye = fake.derniersMessages ?? []
        XCTAssertFalse(envoye.contains { $0.text.contains(REFERENCE_METHODE_BAC) }, "pas de bloc méthode pour un message ordinaire")
    }

    @MainActor
    func testLaPrecisionGardeLaQuestionInitialeEtLaDemandeDuCoach() async {
        let fake = FakeCoachAPI()
        let questionInitiale = "Comment j’améliore le deuxième ?"
        let demandeDePrecision = "Tu parles du deuxième argument ou du deuxième exemple ?"
        let precision = "Le deuxième argument."
        fake.chatReply = demandeDePrecision
        APIMode.override = fake
        let defaults = UserDefaults(suiteName: "coachhlp.tests.precision." + UUID().uuidString)!
        let store = AppStore(defaults: defaults)
        store.settings.mode = "texte"

        store.sendChat(questionInitiale)
        await attendreAsync { !store.chatSending }
        XCTAssertEqual(store.chat.last?.text, demandeDePrecision)

        fake.chatReply = "Cherche un élément du texte qui étaye ton deuxième argument."
        store.sendChat(precision)
        await attendreAsync { !store.chatSending }
        let messages = MistralClient.buildMessages(history: fake.derniersMessages ?? [])
        XCTAssertEqual(messages.map(\.role), ["system", "user", "assistant", "user"])
        XCTAssertEqual(messages.dropFirst().map(\.content), [questionInitiale, demandeDePrecision, precision])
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
    func testArreterLaLectureAnnuleLesSegmentsEnAttente() async {
        let fake = FakeCoachAPI()
        var appels = 0
        var terminer: CheckedContinuation<Data, Never>?
        fake.speechResponse = {
            appels += 1
            if appels > 1 { return Data() }
            return await withCheckedContinuation { terminer = $0 }
        }
        APIMode.override = fake
        let speech = SpeechService()
        var settings = Settings()
        settings.tts = "voxtral"
        let texte = String(repeating: "Voici comment justifier une interprétation du texte. ", count: 40)
        XCTAssertGreaterThan(texteParlable(texte).count, 1)
        speech.speak(texte, settings: settings, apiKey: "test")
        await attendreAsync { terminer != nil }
        XCTAssertNotNil(terminer)
        XCTAssertTrue(speech.isSpeaking)
        speech.stop()
        terminer?.resume(returning: Data())
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(appels, 1)
        XCTAssertFalse(speech.isSpeaking)
    }

    @MainActor
    func testBoucleVocaleBasculeSurLeRepliSiLaSourceNeProduitRien() async {
        // Source « morte » (ex. WebSocket realtime refusé) : aucun énoncé, flux terminé.
        // La boucle doit basculer une fois sur le repli (ici un fake) au lieu de rester muette.
        APIMode.override = FakeCoachAPI()
        let (store, _) = makeStore("coachhlp.tests.voice.repli")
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

    func testCaptureMicroMulticanalEmetRMSCalculEtPCM16k() throws {
        // Simule une interface audio 4 entrées @ 48 kHz avec le micro uniquement sur l'entrée 3 (canal 2).
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4)!
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, interleaved: false, channelLayout: layout)
        let frameCount: AVAudioFrameCount = 4800 // 100 ms
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let canaux = buffer.floatChannelData!
        for c in 0..<4 {
            for i in 0..<Int(frameCount) {
                canaux[c][i] = (c == 2) ? Float(sin(2.0 * .pi * 440.0 * Double(i) / 48000.0)) * 0.5 : 0
            }
        }

        let capture = MicrophoneCapture()
        try capture.preparerConversion(sampleRate: 48000)

        var recuRMS: Float = 0
        var recuDuree: TimeInterval = 0
        var recuPCM = Data()
        capture.onLevel = { rms, duree in
            recuRMS = rms
            recuDuree = duree
        }
        capture.onChunk = { data in
            recuPCM.append(data)
        }

        capture.traiter(buffer)

        XCTAssertGreaterThan(recuRMS, 0.3, "la parole sur l'entrée 3 doit déclencher le détecteur de niveau")
        XCTAssertEqual(recuDuree, 0.1, accuracy: 0.005)
        XCTAssertGreaterThan(recuPCM.count, 2000, "100 ms à 16 kHz Int16 doit produire ~3200 octets")
        let nonZero = recuPCM.contains { $0 != 0 }
        XCTAssertTrue(nonZero, "les octets PCM envoyés à Voxtral doivent contenir le signal du canal actif")
    }

    func testNettoyerPourLaVoixPrononceLesRatiosAvecSurSansToucherAuxDates() {
        let brut = "Question 2/8 : comment viser 14/20 ou 14-15/20 pour l'épreuve du 14/06/2027 ?"
        let propre = nettoyerPourLaVoix(brut)
        XCTAssertTrue(propre.contains("Question 2 sur 8"), "2/8 doit devenir 2 sur 8 : \(propre)")
        XCTAssertTrue(propre.contains("14 sur 20"), "14/20 doit devenir 14 sur 20 : \(propre)")
        XCTAssertTrue(propre.contains("14 à 15 sur 20"), "14-15/20 doit devenir 14 à 15 sur 20 : \(propre)")
        XCTAssertTrue(propre.contains("14/06/2027"), "les dates ne doivent pas être modifiées : \(propre)")
    }

    func testParseStreamDeltaSSE() {
        let line = #"data: {"choices":[{"delta":{"content":"Question 2/8"}}]}"#
        XCTAssertEqual(MistralClient.parseStreamDelta(line: line), "Question 2/8")
        XCTAssertNil(MistralClient.parseStreamDelta(line: "data: [DONE]"))
        XCTAssertNil(MistralClient.parseStreamDelta(line: ""))
        XCTAssertNil(MistralClient.parseStreamDelta(line: ": keep-alive"))
    }

    func testDecoupeurFluxParoleEmetDesLaPremierePhraseEtIgnoreLesSources() {
        var decoupeur = DecoupeurFluxParole()
        let p1 = decoupeur.ajouter("Question 2/8 : commence par dégager l'idée centrale. ")
        XCTAssertEqual(p1, ["Question 2 sur 8 : commence par dégager l'idée centrale."])
        let p2 = decoupeur.ajouter("Ensuite, cite un passage précis.\n\nSources :\n- BO 2027 : https://example.com")
        XCTAssertEqual(p2, ["Ensuite, cite un passage précis."])
        let fin = decoupeur.terminer()
        XCTAssertTrue(fin.isEmpty, "rien après la section Sources ne doit être lu à voix haute")
    }

    // MARK: - Phase 3 : Recherche documentaire F13 & délais séparés

    private struct FakeEvidenceFetcher: EvidenceFetcher {
        let pages: [URL: String]
        let delayNanoseconds: UInt64

        init(pages: [URL: String], delayNanoseconds: UInt64 = 0) {
            self.pages = pages
            self.delayNanoseconds = delayNanoseconds
        }

        func fetchText(from url: URL) async throws -> String {
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard let text = pages[url] else { throw URLError(.cannotFindHost) }
            return text
        }
    }

    func testEvidenceSanitizeQueryRetireDonneesPersonnellesEtCopie() {
        let raw = """
        Je m'appelle Claudia, mon mail est claudia@example.com, j'ai eu 9/20. « Voici un très long extrait de ma copie personnelle sur Rousseau qui ne doit jamais sortir dans une recherche publique. » Est-ce que cette règle est encore celle de ma session du bac 2027 ?
        [Pièce jointe : copie.pdf — texte extrait par OCR on-device : texte privé]
        """
        let sanitized = EvidenceLookupService.sanitizeQuery(from: raw)
        XCTAssertFalse(sanitized.lowercased().contains("claudia"))
        XCTAssertFalse(sanitized.contains("@"))
        XCTAssertFalse(sanitized.contains("9/20"))
        XCTAssertFalse(sanitized.contains("copie personnelle"))
        XCTAssertFalse(sanitized.contains("Pièce jointe"))
        XCTAssertTrue(sanitized.contains("session du bac 2027"))
    }

    func testEvidenceRule2027EcarteAncienneVersionEtDedupliqueCopies() async {
        let boURL = URL(string: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N")!
        let hubURL = URL(string: "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g")!
        let attendusURL = URL(string: "https://eduscol.education.gouv.fr/sites/default/files/document/ra19lyceeg1-thlpattendus-epreuveselements-evaluation1205353pdf-83928.pdf")!
        let fetcher = FakeEvidenceFetcher(pages: [
            boURL: "Note de service applicable à partir de la session 2027 : l'épreuve HLP comporte une question d'interprétation et un essai évalués selon la nouvelle échelle.",
            hubURL: "Ressources HLP éduscol : la note de service applicable à la session 2027 remplace l'ancienne définition de l'épreuve.",
            attendusURL: "Attendus des épreuves HLP : l'essai demande un raisonnement organisé, sans plan en trois parties imposé."
        ])

        let bundle = await EvidenceLookupService.lookup(
            for: "Est-ce que cette règle est encore celle de ma session du bac 2027 ?",
            fetcher: fetcher
        )
        if case .verified(let count) = bundle.status {
            XCTAssertGreaterThanOrEqual(count, 2)
        } else {
            XCTFail("Attendu .verified avec >= 2 sources indépendantes, reçu : \(bundle.status)")
        }
        XCTAssertTrue(bundle.discardedSuperseded.contains { $0.id == "old-definition-superseded" },
                      "l'ancienne définition doit être explicitement écartée")
        XCTAssertFalse(bundle.supportingPassages.contains { $0.source.id == "old-definition-superseded" })

        // Deux copies du même texte canonique ne doivent compter que pour UNE seule source.
        let duplicateRegistry = [
            OfficialSourceDescriptor(
                id: "copy-1", canonicalDocumentID: "MENE2622659N", title: "Copie 1",
                url: boURL, kind: .officialRule, status: .active(fromSession: 2027),
                sessionLabel: "2027", topics: ["règle", "2027"]
            ),
            OfficialSourceDescriptor(
                id: "copy-2", canonicalDocumentID: "MENE2622659N", title: "Copie 2 du même BO",
                url: hubURL, kind: .officialRule, status: .active(fromSession: 2027),
                sessionLabel: "2027", topics: ["règle", "2027"]
            )
        ]
        let dupBundle = await EvidenceLookupService.lookup(
            for: "Règle 2027 ?",
            registry: duplicateRegistry,
            fetcher: fetcher
        )
        if case .partial(let count, _) = dupBundle.status {
            XCTAssertEqual(count, 1, "deux copies du même document ne doivent compter que pour 1 source")
        } else {
            XCTFail("Attendu .partial(1) pour deux copies du même texte, reçu : \(dupBundle.status)")
        }
    }

    func testEvidenceDistingueSujetZeroCommenteDeCorrigeOfficiel() async {
        let sujetZeroURL = URL(string: "https://eduscol.education.gouv.fr/document/24361/download")!
        let fetcher = FakeEvidenceFetcher(pages: [
            sujetZeroURL: "Sujet zéro n°2 commenté : les éléments d'évaluation valorisent la précision des citations du texte et la problématisation."
        ])
        let bundle = await EvidenceLookupService.lookup(
            for: "Le corrigé valorisait quoi sur le sujet zéro n°2 ?",
            fetcher: fetcher
        )
        XCTAssertEqual(bundle.supportingPassages.first?.source.kind, .practicePaperWithCommentary)
        XCTAssertTrue(bundle.supportingPassages.first?.excerpt.contains("éléments d'évaluation") ?? false)
        XCTAssertTrue(bundle.notice?.contains("sujet d'entraînement") ?? false)
        XCTAssertTrue(bundle.formatForCoachPrompt().contains("sujet zéro d'entraînement commenté"))
    }

    func testEvidenceNonVerifiableSignaleClairementSansInventer() async {
        let emptyFetcher = FakeEvidenceFetcher(pages: [:])
        let bundle = await EvidenceLookupService.lookup(
            for: "Est-ce que cette règle est encore celle de ma session du bac 2027 ?",
            fetcher: emptyFetcher
        )
        if case .unverifiable = bundle.status {
            XCTAssertTrue(bundle.formatForCoachPrompt().contains("Je n'ai pas pu vérifier ce point"))
        } else {
            XCTFail("Attendu .unverifiable quand aucune source n'est joignable, reçu : \(bundle.status)")
        }
    }

    @MainActor
    func testSendChatVocalAvecRechercheMesureAttenteEtPremierConseilSeparement() async {
        let boURL = URL(string: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N")!
        let hubURL = URL(string: "https://eduscol.education.gouv.fr/5805/programmes-et-ressources-en-humanites-litterature-et-philosophie-voie-g")!
        let fakeFetcher = FakeEvidenceFetcher(
            pages: [
                boURL: "Note de service 2027 : l'épreuve HLP évalue la maîtrise de l'interprétation et de l'essai.",
                hubURL: "Ressources HLP éduscol : référence officielle vers la note 2027."
            ],
            delayNanoseconds: 60_000_000
        )
        let fakeAPI = FakeCoachAPI()
        fakeAPI.chatReply = "La règle applicable à ta session 2027 est celle de la note de service récente. Essaie d'abord de dégager l'enjeu du texte."
        APIMode.override = fakeAPI
        EvidenceLookupMode.overrideFetcher = fakeFetcher
        defer {
            APIMode.override = nil
            EvidenceLookupMode.overrideFetcher = nil
        }

        let defaults = UserDefaults(suiteName: "coachhlp.tests.evidence.latency." + UUID().uuidString)!
        let store = AppStore(defaults: defaults)
        store.settings.mode = "vocal"
        store.settings.tts = "mac"

        store.sendChat("Est-ce que cette règle est encore celle de ma session du bac 2027 ?")
        await attendreAsync { !store.chatSending }
        store.speech.stop()

        XCTAssertNotNil(store.lastEvidenceBundle)
        XCTAssertNotNil(store.lastAckLatencyMs, "le délai avant la phrase d'attente doit être mesuré")
        XCTAssertNotNil(store.lastFirstAdviceLatencyMs, "le délai avant le premier conseil utile doit être mesuré")
        if let ack = store.lastAckLatencyMs, let first = store.lastFirstAdviceLatencyMs {
            XCTAssertLessThanOrEqual(ack, first, "la phrase d'attente doit précéder le premier conseil utile")
        }
        let envoye = fakeAPI.derniersMessages ?? []
        XCTAssertTrue(envoye.contains { $0.text.contains("Vérification documentaire") },
                      "le bloc de vérification documentaire doit être injecté dans l'historique envoyé au modèle")
    }

    func testEndpointingAdapteLeBruitDeFondDInterfaceAudio() {
        var detecteur = EndpointDetector()
        // Bruit ambiant modéré (~0,018) avant parole : ne doit pas empêcher la détection de fin de phrase.
        for _ in 0..<20 {
            XCTAssertFalse(detecteur.feed(rms: 0.018, duree: 0.05))
        }
        // Parole nette (0,35) puis retour au bruit ambiant (0,022) : ne coupe pas à 0,55 s,
        // mais déclenche proprement vers ~1,2 s une fois la phrase terminée.
        XCTAssertFalse(detecteur.feed(rms: 0.35, duree: 0.05))
        for _ in 0..<11 {
            XCTAssertFalse(detecteur.feed(rms: 0.022, duree: 0.05, transcript: "Peux-tu m'aider ?"),
                           "ne doit pas couper la parole après seulement 0,55 s")
        }
        var declenche = false
        for _ in 0..<15 {
            if detecteur.feed(rms: 0.022, duree: 0.05, transcript: "Peux-tu m'aider ?") {
                declenche = true
                break
            }
        }
        XCTAssertTrue(declenche, "le retour au bruit de fond de l'interface audio doit déclencher la fin d'énoncé vers 1,2 s")
    }

    func testPhrasesDAttenteVarientSansRepetitionImmediate() {
        XCTAssertGreaterThanOrEqual(EvidenceLookupService.phrasesAttenteReflexion.count, 4)
        XCTAssertGreaterThanOrEqual(EvidenceLookupService.phrasesAttenteRegle.count, 4)
        XCTAssertGreaterThanOrEqual(EvidenceLookupService.phrasesAttenteSujet.count, 4)
        var precedente: String?
        for _ in 0..<8 {
            let suivante = EvidenceLookupService.phraseReflexion(dernierePhrase: precedente)
            XCTAssertNotEqual(suivante, precedente, "deux phrases d'attente consécutives ne doivent pas être identiques")
            precedente = suivante
        }
    }

    func testEvidenceWebFallbackEtDetectionContradiction() async {
        let query = "Qui a écrit les Essais de Montaigne ?"
        let wikiURL = EvidenceLookupService.wikipediaSearchURL(for: EvidenceLookupService.sanitizeQuery(from: query))!
        let wikiJSON = """
        {"query":{"search":[
            {"title":"Essais (Montaigne)","snippet":"Les <span class=\\"searchmatch\\">Essais</span> sont l'œuvre majeure de Michel de Montaigne publiée en 1580."},
            {"title":"Michel de Montaigne","snippet":"Michel de Montaigne est un philosophe humaniste français du XVIe siècle, auteur des Essais."}
        ]}}
        """
        let fetcher = FakeEvidenceFetcher(pages: [wikiURL: wikiJSON])
        let bundle = await EvidenceLookupService.lookup(for: query, fetcher: fetcher)
        if case .verified(let count) = bundle.status {
            XCTAssertEqual(count, 2)
        } else {
            XCTFail("Attendu .verified(2) via le repli Wikipédia FR, reçu : \(bundle.status)")
        }
        XCTAssertEqual(bundle.references.count, 2)

        // Détection de contradiction entre deux sources actives.
        let urlA = URL(string: "https://example.org/a")!
        let urlB = URL(string: "https://example.org/b")!
        let reg = [
            OfficialSourceDescriptor(id: "a", canonicalDocumentID: "doc-a", title: "Source A", url: urlA, kind: .officialRule, status: .active(fromSession: 2027), sessionLabel: "2027", topics: ["essai"]),
            OfficialSourceDescriptor(id: "b", canonicalDocumentID: "doc-b", title: "Source B", url: urlB, kind: .officialGuidance, status: .active(fromSession: 2027), sessionLabel: "2027", topics: ["essai"])
        ]
        let conflictingFetcher = FakeEvidenceFetcher(pages: [
            urlA: "L'essai HLP suit un plan en trois parties obligatoire.",
            urlB: "L'essai HLP ne demande pas obligatoire un plan en trois parties, sans plan imposé."
        ])
        let conflictBundle = await EvidenceLookupService.lookup(for: "L'essai HLP ?", registry: reg, fetcher: conflictingFetcher, allowWebFallback: false)
        if case .contradictory = conflictBundle.status {
            XCTAssertTrue(conflictBundle.formatForCoachPrompt().contains("CONTRADICTOIRE"))
        } else {
            XCTFail("Attendu .contradictory, reçu : \(conflictBundle.status)")
        }
    }

    func testChatMessageDecodeTolereAbsenceDeSourcesEtPersisteReferences() throws {
        let ancienJSON = #"{"id":"00000000-0000-0000-0000-000000000001","role":"assistant","text":"Bonjour"}"#
        let ancien = try JSONDecoder().decode(ChatMessage.self, from: Data(ancienJSON.utf8))
        XCTAssertTrue(ancien.sources.isEmpty)

        let ref = VerifiedReference(title: "Note 2027", url: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N", kindLabel: "règle", sessionLabel: "2027", excerpt: "Extrait vérifié.")
        let nouveau = ChatMessage(role: .assistant, text: "Réponse", sources: [ref])
        let data = try JSONEncoder().encode(nouveau)
        let relu = try JSONDecoder().decode(ChatMessage.self, from: data)
        XCTAssertEqual(relu.sources, [ref])
    }

    func testUpdateControllerExposeVersionEtFeedURL() {
        XCTAssertFalse(UpdateController.appVersionLabel.isEmpty)
        let controller = UpdateController()
        XCTAssertFalse(controller.canCheckForUpdates, "en test XCTest, Sparkle ne démarre pas")
    }

    // MARK: - Retours test Claudia (tolérance fond/forme, granularité, export, couche vocale, fin de parole)

    func testPromptSystemePrivilegieLeFondSurLaFormeEtLaConcisionProgressive() {
        XCTAssertTrue(SYS_PROMPT.contains("Fond avant la forme"))
        XCTAssertTrue(SYS_PROMPT.contains("orthographe"))
        XCTAssertTrue(SYS_PROMPT.contains("granularité progressive"))
        XCTAssertTrue(SYS_PROMPT.contains("Souhaites-tu que j’aille plus dans le détail ?"))
        XCTAssertTrue(POSTURE_RAPPEL.contains("fond"))
        XCTAssertTrue(POSTURE_RAPPEL.contains("détail"))
    }

    func testExportReponseEtConversationEnMarkdownEtTexteBrut() {
        let ref = VerifiedReference(
            title: "Note de service 2027",
            url: "https://www.education.gouv.fr/bo/2026/Hebdo4/MENE2622659N",
            kindLabel: "règle",
            sessionLabel: "2027",
            excerpt: "Extrait officiel."
        )
        let msg = ChatMessage(role: .assistant, text: "## Résumé\n- **Idée 1** : comprendre le texte.\n- *Idée 2* : problématiser.", sources: [ref])

        let md = formatCoachAnswerForExport(msg, asMarkdown: true)
        XCTAssertTrue(md.contains("## Résumé"))
        XCTAssertTrue(md.contains("**Idée 1**"))
        XCTAssertTrue(md.contains("## Sources vérifiées"))
        XCTAssertTrue(md.contains("Note de service 2027"))

        let txt = formatCoachAnswerForExport(msg, asMarkdown: false)
        XCTAssertFalse(txt.contains("##"))
        XCTAssertFalse(txt.contains("**"))
        XCTAssertTrue(txt.contains("Résumé"))
        XCTAssertTrue(txt.contains("Idée 1 : comprendre le texte."))
        XCTAssertTrue(txt.contains("Sources vérifiées :"))

        let conv = formatConversationForExport([
            ChatMessage(role: .user, text: "Que peux-tu faire ?"),
            msg
        ], asMarkdown: true)
        XCTAssertTrue(conv.contains("# Conversation Coach HLP"))
        XCTAssertTrue(conv.contains("## Élève"))
        XCTAssertTrue(conv.contains("## Coach HLP"))
    }

    func testEndpointingNeCoupePasUnePhraseIncompleteEtConclutUnePhraseComplete() {
        // Phrase incomplète (hésitation ou préposition en suspens) → ne coupe pas à 1,5 s.
        var det = EndpointDetector()
        XCTAssertFalse(det.feed(rms: 0.4, duree: 0.05, transcript: "Je voulais savoir euh"))
        for _ in 0..<15 {
            XCTAssertFalse(det.feed(rms: 0.001, duree: 0.1, transcript: "Je voulais savoir euh"),
                           "une hésitation en milieu de phrase ne doit pas être coupée après 1,5 s")
        }
        // Une nouvelle activité de transcription remet le compteur de silence à zéro.
        det.noterActiviteTranscription()
        for _ in 0..<10 {
            XCTAssertFalse(det.feed(rms: 0.001, duree: 0.1, transcript: "Je voulais savoir comment faire une problématique sur le"))
        }

        // Question complète avec ponctuation finale → conclut vers 0,95 s.
        XCTAssertEqual(EndpointDetector.silenceRequis(pour: "Peux-tu me faire un quiz ?"), 0.95, accuracy: 0.01)
        // Réponse courte autonome → conclut vers 0,75 s.
        XCTAssertEqual(EndpointDetector.silenceRequis(pour: "Oui"), 0.75, accuracy: 0.01)
        // Phrase neutre sans ponctuation → pause naturelle ~1,35 s.
        XCTAssertEqual(EndpointDetector.silenceRequis(pour: "J'aimerais réviser Rousseau et la sensibilité"), 1.35, accuracy: 0.01)
    }

    @MainActor
    func testConversationVocaleSeCoordonneAvecLaPuceQuizSansConflit() async {
        final class SpyUtteranceSource: UtteranceSource {
            var onError: ((String) -> Void)?
            var suspendCount = 0
            var resumeCount = 0
            private var continuation: AsyncStream<String>.Continuation?

            func stream() -> AsyncStream<String> {
                AsyncStream { self.continuation = $0 }
            }
            func suspendre() { suspendCount += 1 }
            func reprendre() { resumeCount += 1 }
            func stop() { continuation?.finish() }
        }

        let fake = FakeCoachAPI()
        fake.chatReply = "Question 1/8 : quelle est la différence entre essai et dissertation ?"
        APIMode.override = fake
        let store = AppStore(defaults: UserDefaults(suiteName: "coachhlp.tests.voice.quiz." + UUID().uuidString)!)
        store.settings.mode = "texte"
        let spy = SpyUtteranceSource()
        store.voice.fabriqueSource = { _ in spy }

        store.voice.start(store)
        await attendreAsync { store.voice.state == .listening }
        // Déclenche la puce Quiz pendant que la conversation vocale écoute.
        store.sendChat(CHIPS[0].1, instructionSysteme: true)
        XCTAssertGreaterThanOrEqual(spy.suspendCount, 1, "le micro doit être suspendu immédiatement au lancement du quiz")
        await attendreAsync { store.chat.count == 2 && !store.chatSending && store.voice.state == .listening }
        XCTAssertEqual(store.chat.last?.text, fake.chatReply)
        XCTAssertGreaterThanOrEqual(spy.resumeCount, 1, "l'écoute doit reprendre après la question du quiz")
        store.voice.stop()
        await attendreAsync { store.voice.state == .off }
    }

    func testSeparerCorpsEtSourcesEtNeJamaisEnoncerLesSources() {
        let reponse = """
        L'essai HLP demande une réponse personnelle organisée (BO spécial n° 4, p. 112–114) [1].
        Tu peux choisir librement ton plan (éduscol, « Les attendus »).

        **Sources :**
        - [BO spécial n° 4](https://www.education.gouv.fr/bo/4)
        - Éduscol : https://eduscol.education.gouv.fr/5805
        """
        let (corps, sources) = separerCorpsEtSources(reponse)
        XCTAssertTrue(corps.contains("L'essai HLP demande une réponse personnelle organisée"))
        XCTAssertFalse(corps.contains("Sources :"))
        XCTAssertEqual(sources.count, 2)
        XCTAssertEqual(sources[0].url?.absoluteString, "https://www.education.gouv.fr/bo/4")
        XCTAssertEqual(sources[1].url?.absoluteString, "https://eduscol.education.gouv.fr/5805")

        let voix = nettoyerPourLaVoix(reponse)
        XCTAssertFalse(voix.contains("BO"), "aucune référence BO ne doit être prononcée : \(voix)")
        XCTAssertFalse(voix.contains("éduscol"), "aucune référence éduscol ne doit être prononcée : \(voix)")
        XCTAssertFalse(voix.contains("[1]"), "aucune note entre crochets ne doit être prononcée : \(voix)")
        XCTAssertFalse(voix.contains("Sources"), "aucune section Sources ne doit être prononcée : \(voix)")
        XCTAssertTrue(voix.contains("Tu peux choisir librement ton plan."))
    }

    func testFeedbackServiceFormateEtSauvegardeLocalementEtConstruitURLIssue() {
        let suiteName = "coachhlp.tests.feedback." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let entry = FeedbackEntry(
            date: Date(timeIntervalSince1970: 1_796_155_200),
            categorie: "Voix",
            onglet: "Coach",
            texte: "Le micro me laisse maintenant finir ma phrase."
        )
        FeedbackService.saveLocally(entry, defaults: defaults)
        let saved = FeedbackService.loadLocal(defaults: defaults)
        XCTAssertEqual(saved, [entry])

        let mdInitial = FeedbackService.appendToMarkdown(existing: nil, entry: entry)
        XCTAssertTrue(mdInitial.hasPrefix("# Retours de Claudia — Coach HLP"))
        XCTAssertTrue(mdInitial.contains("[Voix] (Coach)"))
        XCTAssertTrue(mdInitial.contains("Le micro me laisse maintenant finir ma phrase."))

        let mdSecond = FeedbackService.appendToMarkdown(existing: mdInitial, entry: entry)
        XCTAssertTrue(mdSecond.contains("---"))

        let issueURL = FeedbackService.githubIssueURL(for: entry)
        XCTAssertNotNil(issueURL)
        XCTAssertTrue(issueURL?.absoluteString.contains("github.com/Alexis1537/Mistral_Terminale_Coach/issues/new") ?? false)
    }

    // MARK: - Import multi-pages, empaquetage PDF et déchiffrage manuscrit Mistral

    private func makeSyntheticPNG(width: Int, height: Int, red: CGFloat) -> Data {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: red, green: 0.9, blue: 0.85, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let img = ctx.makeImage()!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func testDocumentPackagerAssemblePlusieursImagesEtPDFEnUnSeulPDFMultiPages() {
        let img1 = makeSyntheticPNG(width: 600, height: 800, red: 0.95)
        let img2 = makeSyntheticPNG(width: 800, height: 1000, red: 0.80)

        guard let firstPack = DocumentPackager.packageRawItems([
            (label: "Page 1", data: img1),
            (label: "Page 2", data: img2)
        ]) else {
            return XCTFail("L'empaquetage de 2 images doit réussir")
        }
        XCTAssertEqual(firstPack.pageCount, 2)
        XCTAssertTrue(DocumentPackager.isPDF(firstPack.pdfData))
        let pdfDoc = PDFDocument(data: firstPack.pdfData)
        XCTAssertEqual(pdfDoc?.pageCount, 2)

        // Ré-empaqueter un PDF de 2 pages + 1 nouvelle photo donne un PDF unique de 3 pages.
        let img3 = makeSyntheticPNG(width: 500, height: 700, red: 0.70)
        guard let combined = DocumentPackager.packageRawItems([
            (label: "Devoir.pdf", data: firstPack.pdfData),
            (label: "Page 3", data: img3)
        ]) else {
            return XCTFail("L'empaquetage mixte PDF + photo doit réussir")
        }
        XCTAssertEqual(combined.pageCount, 3)
        XCTAssertEqual(PDFDocument(data: combined.pdfData)?.pageCount, 3)
    }

    func testOCRServiceDetecteMimeHEICPDFJPEG() {
        XCTAssertEqual(OCRService.mimeTypeOf(Data([0x25, 0x50, 0x44, 0x46, 0x2D])), "application/pdf")
        XCTAssertEqual(OCRService.mimeTypeOf(Data([0xFF, 0xD8, 0xFF, 0xE0])), "image/jpeg")
        XCTAssertEqual(OCRService.mimeTypeOf(Data([0x89, 0x50, 0x4E, 0x47, 0x0D])), "image/png")
        let fakeHeic = Data([0x00, 0x00, 0x00, 0x18]) + Data("ftypheic".utf8)
        XCTAssertEqual(OCRService.mimeTypeOf(fakeHeic), "image/heic")
    }

    func testOCRServiceHybrideEnvoiePDFMultiPagesEtDechiffreAnnotationsManuscrites() async {
        let fake = FakeCoachAPI()
        fake.ocrReply = "### Page 1\nTexte de la copie.\n\n---\n\n### Page 2\nSuite de la copie."
        fake.handwritingReply = "[Page 1 — marge gauche] → « Le cheminement est confus » → paragraphe 2."
        APIMode.override = fake
        defer { APIMode.override = nil }

        let img1 = makeSyntheticPNG(width: 400, height: 600, red: 0.9)
        let img2 = makeSyntheticPNG(width: 400, height: 600, red: 0.85)
        let doc = DocumentPackager.packageRawItems([("P1", img1), ("P2", img2)])!

        let result = await OCRService.extractDocument(doc, mode: "auto", apiKey: "test-key", analyzeHandwriting: true)
        XCTAssertEqual(result.engine, .mistralHybrid)
        XCTAssertEqual(result.pageCount, 2)
        XCTAssertNil(result.warning)
        XCTAssertTrue(DocumentPackager.isPDF(fake.dernierOCRData ?? Data()), "Mistral OCR doit recevoir le PDF unique assemblé")
        XCTAssertEqual(fake.dernierVisionPageCount, 4, "Mistral Vision examine les 2 pages complètes + leurs 2 zooms marge gauche (le tiers supérieur étant géré par le lecteur de note dédié #88)")
        XCTAssertTrue(result.combinedForCoach.contains("Le cheminement est confus"))
        XCTAssertTrue(result.combinedForCoach.contains("Suite de la copie."))
    }

    func testOCRServiceSignaleLeRepliSansLeMasquerEnCasDEchecMistral() async {
        let fake = FakeCoachAPI()
        fake.failOCR = true
        APIMode.override = fake
        defer { APIMode.override = nil }

        let img1 = makeSyntheticPNG(width: 300, height: 400, red: 0.9)
        let doc = DocumentPackager.packageRawItems([("P1", img1)])!

        let result = await OCRService.extractDocument(doc, mode: "auto", apiKey: "test-key", analyzeHandwriting: true)
        XCTAssertEqual(result.engine, .visionFallback)
        XCTAssertNotNil(result.warning, "Un échec Mistral OCR ne doit plus être avalé silencieusement")
    }

    func testSendHomeworkGardeLaBullePropreEtSanitizeProtegeLaCopie() async {
        let fake = FakeCoachAPI()
        fake.chatReply = "Voici 3 points clés sur ton devoir. Souhaites-tu qu'on approfondisse ?"
        APIMode.override = fake
        defer { APIMode.override = nil }

        let suiteName = "coachhlp.tests.homework." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        store.settings.mode = "texte"
        let ocr = MultiPageOCRResult(
            documentText: "Texte confidentiel complet de la copie d'élève sur Rousseau.",
            teacherAnnotations: "[Page 1 — marge] → « confus »",
            pageCount: 4,
            engine: .mistralHybrid,
            warning: nil
        )
        store.sendHomework(userNote: "Aide-moi sur ce devoir", ocrResult: ocr)

        // Attend la fin de la tâche asynchrone
        for _ in 0..<40 where store.chatSending {
            try? await Task.sleep(nanoseconds: 25_000_000)
        }

        XCTAssertEqual(store.chat.first?.role, .user)
        let bulle = store.chat.first?.text ?? ""
        XCTAssertTrue(bulle.contains("Aide-moi sur ce devoir"))
        XCTAssertTrue(bulle.contains("4 pages"))
        XCTAssertFalse(bulle.contains("Texte confidentiel complet"), "La bulle affichée ne doit pas être noyée sous le texte OCR brut")

        let sentToAPI = fake.derniersMessages?.last?.text ?? ""
        XCTAssertTrue(sentToAPI.contains("Texte confidentiel complet"))
        XCTAssertTrue(sentToAPI.contains("« confus »"))

        // Vérifie aussi la protection confidentialité sur EvidenceLookupService
        let sanitized = EvidenceLookupService.sanitizeQuery(from: "Analyse mon devoir [Annotations manuscrites] texte privé")
        XCTAssertFalse(sanitized.contains("texte privé"))
    }

    // MARK: - Rendu Markdown sans étoiles, choix cliquables, slash → ou, manuel HLP et zéro intro

    func testMarkdownBlockParserSupprimeLesEtoilesBrutesEtGereLeStreaming() {
        let md = """
        ### Analyse de la page 3

        - **Points forts :** bonnes références.
        - *Transition* à préciser.

        > « Le cheminement est confus »

        1. Reformuler le lien entre Kant et Platon.
        """
        let blocks = MarkdownBlockParser.parse(md)
        XCTAssertEqual(blocks.count, 4)
        if case .heading(_, let level, let title) = blocks[0] {
            XCTAssertEqual(level, 3)
            XCTAssertEqual(title, "Analyse de la page 3")
        } else {
            XCTFail("Attendu un titre")
        }
        if case .bulletList(_, let items) = blocks[1] {
            XCTAssertEqual(items.count, 2)
        } else {
            XCTFail("Attendu une liste à puces")
        }
        if case .blockquote(_, let quote) = blocks[2] {
            XCTAssertTrue(quote.contains("cheminement est confus"))
        } else {
            XCTFail("Attendu une citation")
        }
        if case .numberedList(_, let items) = blocks[3] {
            XCTAssertEqual(items.first?.number, "1")
        } else {
            XCTFail("Attendu une liste numérotée")
        }

        // Streaming avec ** non fermé : aucune étoile brute ne doit rester
        let partial = MarkdownBlockParser.sanitizeStreamingLine("Voici un **point en cours")
        XCTAssertFalse(partial.contains("**"))
    }

    func testSeparerCorpsEtChoixExtraitLesCartesCliquablesEtNettoieLaCopie() {
        let raw = """
        Bonne synthèse sur Platon !

        [CHOIX]
        - A | Reformuler la transition avant Kant
        - B | Travailler la problématique
        - C | Faire un quiz de 5 min
        [/CHOIX]
        """
        let res = separerCorpsEtChoix(raw)
        XCTAssertEqual(res.corps, "Bonne synthèse sur Platon !")
        XCTAssertEqual(res.choix.count, 3)
        XCTAssertEqual(res.choix[0].badge, "A")
        XCTAssertEqual(res.choix[0].label, "Reformuler la transition avant Kant")

        let msg = ChatMessage(role: .assistant, text: "**Bravo !** " + raw)
        let copied = formatCoachAnswerForCopy(msg)
        XCTAssertFalse(copied.contains("**"))
        XCTAssertFalse(copied.contains("[CHOIX]"))
        XCTAssertTrue(copied.contains("Bonne synthèse sur Platon !"))
    }

    func testVoixRemplaceSlashEntreMotsParOuEtIgnoreLesBalisesChoix() {
        let texte = """
        Tu peux comparer littérature/philosophie ou manuel / pré-bac : c'est juste / presque juste / partiellement juste.
        Note visée : 14/20 avant le 14/06/2027.
        [CHOIX]
        - A | Option secrète
        [/CHOIX]
        """
        let voix = nettoyerPourLaVoix(texte)
        XCTAssertTrue(voix.contains("littérature ou philosophie"), "slash entre mots doit devenir 'ou' : \(voix)")
        XCTAssertTrue(voix.contains("manuel ou pré-bac"), "slash espacé doit devenir 'ou' : \(voix)")
        XCTAssertTrue(voix.contains("juste ou presque juste ou partiellement juste"), "slashes enchaînés : \(voix)")
        XCTAssertTrue(voix.contains("14 sur 20"), "les notes restent 'sur' : \(voix)")
        XCTAssertTrue(voix.contains("14/06/2027"), "les dates restent intactes : \(voix)")
        XCTAssertFalse(voix.contains("CHOIX"))
        XCTAssertFalse(voix.contains("Option secrète"))
    }

    func testSettingsManuelHLPEstInjecteDansLeContexteCoachEtRegle8SansBavardage() async {
        let fake = FakeCoachAPI()
        fake.chatReply = "On regarde le chapitre 2 de ton Hatier."
        APIMode.override = fake
        defer { APIMode.override = nil }

        let suiteName = "coachhlp.tests.manuel." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        store.settings.mode = "texte"
        store.settings.manuelHLP = "Hatier HLP Terminale éd. 2024"
        store.saveSettings()

        // Recharge pour vérifier la persistance
        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.settings.manuelHLP, "Hatier HLP Terminale éd. 2024")

        reloaded.sendChat("On révise la sensibilité ?")
        for _ in 0..<40 where reloaded.chatSending {
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        let allTexts = (fake.derniersMessages ?? []).map(\.text).joined(separator: "\n")
        XCTAssertTrue(allTexts.contains("Hatier HLP Terminale éd. 2024"))
        XCTAssertTrue(SYS_PROMPT.contains("Ne te présente PAS"))
        XCTAssertTrue(coachDemandeImportDocument("Peux-tu me montre-moi les pages du manuel sur ce thème ?"))
    }

    func testFillerAdapteALaComplexiteEtDevoirNeDeclenchePasRechercheOfficielle() {
        // « Analyse mon devoir corrigé » ne doit PAS déclencher une recherche dans les textes officiels.
        XCTAssertFalse(EvidenceLookupService.needsLookup(for: "Je veux que tu analyses mon devoir corrigé."))
        XCTAssertFalse(EvidenceLookupService.needsLookup(for: "Peux-tu analyser ce devoir corrigé et les annotations de mon professeur ?"))
        // En revanche, une vraie question sur un corrigé d'annale / règle officielle le déclenche bien.
        XCTAssertTrue(EvidenceLookupService.needsLookup(for: "Le corrigé officiel du sujet zéro valorisait quoi ?"))
        XCTAssertTrue(EvidenceLookupService.needsLookup(for: "Est-ce que cette règle est encore celle de ma session du bac 2027 ?"))

        // Question simple / courte / clic d'option → AUCUNE phrase de remplissage.
        XCTAssertNil(EvidenceLookupService.fillerPlan(for: "Bonjour", hasAttachment: false))
        XCTAssertNil(EvidenceLookupService.fillerPlan(for: "Option A : reformuler la transition", hasAttachment: false))
        XCTAssertNil(EvidenceLookupService.fillerPlan(for: "C'est quoi une problématique ?", hasAttachment: false))

        // Devoir joint → phrase naturelle dédiée à la lecture de la copie (jamais « textes officiels »).
        let planCopie = EvidenceLookupService.fillerPlan(for: "Analyse mon devoir", hasAttachment: true)
        XCTAssertNotNil(planCopie)
        XCTAssertFalse(planCopie?.phrase.lowercased().contains("officiel") ?? true)

        // Question analytique longue → phrase sobre après un délai long (>= 2,5 s).
        let longue = "Peux-tu m'aider à comparer la conception de l'éducation chez Rousseau dans l'Émile et celle de Kant dans Réflexions sur l'éducation pour mon essai ?"
        let planLong = EvidenceLookupService.fillerPlan(for: longue, hasAttachment: false)
        XCTAssertNotNil(planLong)
        XCTAssertGreaterThanOrEqual(planLong?.delayNs ?? 0, 2_500_000_000)
    }

    func testRoutageModeleRapideConversationnelEtModelePrincipalPourDevoirEtApprofondissement() {
        let flagship = "mistral-large-4-0"
        // Question conversationnelle simple → modèle rapide
        XCTAssertEqual(
            AppStore.choisirModelePourTour(message: "On travaille mon dernier devoir ?", defaultModel: flagship, hasAttachment: false, needsLookup: false, recentHistory: []),
            "mistral-small-latest"
        )
        XCTAssertEqual(
            AppStore.choisirModelePourTour(message: "Bonjour", defaultModel: flagship, hasAttachment: false, needsLookup: false, recentHistory: []),
            "mistral-small-latest"
        )
        // Devoir joint, clic d'option A/B/C, demande approfondie ou suivi d'un devoir → modèle flagship
        XCTAssertEqual(
            AppStore.choisirModelePourTour(message: "Analyse", defaultModel: flagship, hasAttachment: true, needsLookup: false, recentHistory: []),
            flagship
        )
        XCTAssertEqual(
            AppStore.choisirModelePourTour(message: "Option A : Décrypter les annotations", defaultModel: flagship, hasAttachment: false, needsLookup: false, recentHistory: []),
            flagship
        )
        XCTAssertEqual(
            AppStore.choisirModelePourTour(
                message: "Oui vas-y",
                defaultModel: flagship,
                hasAttachment: false,
                needsLookup: false,
                recentHistory: [ChatMessage(role: .user, text: "Analyse\n\n(Devoir corrigé · 3 pages · Mistral OCR + Vision)")]
            ),
            flagship
        )
    }

    // MARK: - Voix expressive Voxtral 3, humeur situationnelle, personnalité et bulle optimiste

    func testDetecteurHumeurEleveEtExpressiviteVoxtral() {
        let frustre = DetecteurHumeurEleve.detecter(dans: "J'en ai marre, je comprends rien à Kant !")
        XCTAssertEqual(frustre, .decouragement)
        XCTAssertNotNil(frustre.promptHint)
        XCTAssertGreaterThan(frustre.expressiveness(base: 1.20), 1.20)
        XCTAssertLessThanOrEqual(frustre.expressiveness(base: 1.55), 1.55, "l'expressivité Voxtral doit rester plafonnée pour éviter les hallucinations vocales")

        let declic = DetecteurHumeurEleve.detecter(dans: "Ah oui trop bien, j'ai compris maintenant !")
        XCTAssertEqual(declic, .reussite)
        XCTAssertNotNil(declic.promptHint)

        let doute = DetecteurHumeurEleve.detecter(dans: "J'hésite un peu sur cette idée…")
        XCTAssertEqual(doute, .hesitation)

        let neutre = DetecteurHumeurEleve.detecter(dans: "Quels sont les thèmes du programme ?")
        XCTAssertEqual(neutre, .neutre)
        XCTAssertNil(neutre.promptHint)
    }

    func testPersonnaliteCoachPersisteEtPreserveRegleAntiComplaisance() throws {
        let ancienJSON = #"{"confort":false,"tts":"voxtral","voxtralVoice":"voice_592","voiceName":"","rate":0.95,"mode":"vocal","model":"mistral-large-4-0","ocr":"auto","theme":"Les expressions de la sensibilité"}"#
        let dec = try JSONDecoder().decode(Settings.self, from: Data(ancienJSON.utf8))
        XCTAssertEqual(dec.personality, .equilibre)
        XCTAssertEqual(dec.voxtralExpressiveness, 1.20, accuracy: 0.01)

        for p in CoachPersonality.allCases {
            XCTAssertFalse(p.promptDirective.isEmpty)
            XCTAssertFalse(p.testSamplePhrase.isEmpty)
        }
        XCTAssertTrue(CoachPersonality.chaleureux.promptDirective.contains("règle 13"))
    }

    func testParseSpeechStreamChunkDecodeAudioBase64SSE() {
        let sampleBytes = Data([0x01, 0x02, 0x03, 0x04])
        let b64 = sampleBytes.base64EncodedString()
        let line = "data: {\"audio_data\":\"\(b64)\"}"
        XCTAssertEqual(MistralClient.parseSpeechStreamChunk(line: line), sampleBytes)
        XCTAssertNil(MistralClient.parseSpeechStreamChunk(line: "data: [DONE]"))
        XCTAssertNil(MistralClient.parseSpeechStreamChunk(line: "event: speech.audio.delta"))
    }

    @MainActor
    func testSubmitPendingHomeworkAfficheImmediatementLaQuestionEtLesPagesSansDoublon() async {
        let fake = FakeCoachAPI()
        fake.ocrReply = "Texte de la copie."
        fake.handwritingReply = "[Page 1] → « confus »"
        fake.chatReply = "Voici ta synthèse."
        APIMode.override = fake
        defer { APIMode.override = nil }

        let suiteName = "coachhlp.tests.optimistic." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        store.settings.mode = "texte"
        let p1 = DocumentPackager.extractPages(from: makeSyntheticPNG(width: 240, height: 320, red: 0.9), label: "P1")
        let p2 = DocumentPackager.extractPages(from: makeSyntheticPNG(width: 240, height: 320, red: 0.85), label: "P2")
        store.pendingHomeworkPages = p1 + p2

        let ok = await store.submitPendingHomework(userNote: "Regarde surtout ma conclusion")
        XCTAssertTrue(ok)
        for _ in 0..<40 where store.chatSending {
            try? await Task.sleep(nanoseconds: 25_000_000)
        }

        let userMessages = store.chat.filter { $0.role == .user }
        XCTAssertEqual(userMessages.count, 1, "Un seul message utilisateur doit apparaître (pas de doublon optimiste)")
        XCTAssertTrue(userMessages[0].text.contains("Regarde surtout ma conclusion"))
        XCTAssertTrue(userMessages[0].text.contains("2 pages"))
        XCTAssertTrue(store.pendingHomeworkPages.isEmpty)
    }

    // MARK: - Stabilité & qualité de l'analyse de devoir (OCR ancré, Vision haute résolution, température, contexte système)

    func testOCRServiceTransmetLeBrouillonOCRDeChaquePageALaPasseVision() async {
        let fake = FakeCoachAPI()
        fake.ocrReply = """
        ### Page 1
        Introduction avec exducere et Jules Ferry.

        ---

        ### Page 2
        Développement sur Churchill et Ernest Renan.

        ---

        ### Page 3
        Conclusion avec Rousseau et Kant.
        """
        fake.handwritingReply = "[Page — marge] → « pas clair »"
        APIMode.override = fake
        defer { APIMode.override = nil }

        let p1 = makeSyntheticPNG(width: 400, height: 600, red: 0.9)
        let p2 = makeSyntheticPNG(width: 400, height: 600, red: 0.85)
        let p3 = makeSyntheticPNG(width: 400, height: 600, red: 0.8)
        let doc = DocumentPackager.packageRawItems([("P1", p1), ("P2", p2), ("P3", p3)])!

        let res = await OCRService.extractDocument(doc, mode: "auto", apiKey: "test-key", analyzeHandwriting: true)
        XCTAssertEqual(res.engine, .mistralHybrid)
        XCTAssertTrue(fake.derniersOCRDrafts[1]?.contains("Jules Ferry") == true, "La page 1 Vision doit recevoir le brouillon OCR de la page 1")
        XCTAssertTrue(fake.derniersOCRDrafts[2]?.contains("Ernest Renan") == true, "La page 2 Vision doit recevoir le brouillon OCR de la page 2")
        XCTAssertTrue(fake.derniersOCRDrafts[3]?.contains("Rousseau et Kant") == true, "La page 3 Vision doit recevoir le brouillon OCR de la page 3")
        XCTAssertFalse(fake.derniersOCRDrafts[1]?.contains("Ernest Renan") == true, "Le brouillon OCR de la page 1 ne doit pas mélanger la page 2")
    }

    func testDocumentPackagerDecoupeLaMargeGaucheEnPleineResolution() {
        let highRes = makeSyntheticPNG(width: 1600, height: 2200, red: 0.95)
        let doc = DocumentPackager.packageRawItems([("Page 1", highRes)])!
        let inputs = DocumentPackager.visionPageInputs(from: doc)
        XCTAssertEqual(inputs.count, 1)

        func pixelHeight(of data: Data) -> Int {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return 0 }
            return img.height
        }

        let fullH = pixelHeight(of: inputs[0].fullJPEG)
        let marginH = pixelHeight(of: inputs[0].leftMarginJPEG ?? Data())
        XCTAssertEqual(fullH, 1500, "La page entière Vision doit être optimisée à 1500 px (#80)")
        XCTAssertEqual(marginH, 1650, "Le zoom marge gauche doit être découpé depuis la pleine résolution puis plafonné à 1650 px (#80)")
        XCTAssertEqual(doc.pages[0].height, 2200, "La page source conservée dans PackagedDocument reste à 2200 px")
    }

    func testVisionModelCandidatesRespecteLeModelePrincipalEtTemperatureEstCalibree() {
        XCTAssertEqual(
            MistralClient.visionModelCandidates(preferred: "mistral-large-4-0"),
            ["mistral-large-4-0", "mistral-large-latest"]
        )
        XCTAssertEqual(
            MistralClient.visionModelCandidates(preferred: "mistral-medium-latest"),
            ["mistral-large-4-0", "mistral-large-latest"]
        )
        XCTAssertEqual(
            MistralClient.visionModelCandidates(preferred: "magistral-medium-latest"),
            ["mistral-large-4-0", "mistral-large-latest"]
        )

        let homeworkTurn = [ChatMessage(role: .user, text: "Analyse ce devoir\n\n[Pièce jointe : Devoir corrigé — texte extrait :\nTexte]")]
        let normalTurn = [ChatMessage(role: .user, text: "Explique-moi le concept de liberté chez Rousseau.")]
        XCTAssertEqual(MistralClient.recommendedTemperature(for: homeworkTurn), 0.25, accuracy: 0.001)
        XCTAssertEqual(MistralClient.recommendedTemperature(for: normalTurn), 0.45, accuracy: 0.001)
    }

    func testBuildMessagesFusionneLeContexteSystemeSansEmpilerLesMessagesUser() async {
        let contextMsg = ChatMessage(
            role: .user,
            text: "[Contexte élève — professeur d'HLP]\nLe professeur d'HLP s'appelle Mme Capet.\n\n[Sommaire exact — Prépabac]",
            estContexteSysteme: true
        )
        let userMsg = ChatMessage(role: .user, text: "Analyse mon devoir corrigé.")
        let built = MistralClient.buildMessages(history: [contextMsg, userMsg], subject: .hlp)

        XCTAssertEqual(built.count, 2, "1 seul message system consolidé + 1 seul message user")
        XCTAssertEqual(built[0].role, "system")
        XCTAssertTrue(built[0].content.contains("Mme Capet"))
        XCTAssertTrue(built[0].content.contains("[Sommaire exact — Prépabac]"))
        XCTAssertEqual(built[1].role, "user")
        XCTAssertEqual(built[1].content, "Analyse mon devoir corrigé.")

        // Vérifie aussi que sendHomework produit un seul bloc contexte système + synthèse 3–5 annotations clés
        let fake = FakeCoachAPI()
        fake.chatReply = "Synthèse claire."
        APIMode.override = fake
        defer { APIMode.override = nil }

        let (store, _) = makeStore("coachhlp.tests.consistency.homework." + UUID().uuidString)
        store.settings.mode = "texte"
        store.settings.professeurHLP = "Madame Capet"
        let ocr = MultiPageOCRResult(
            documentText: "Éducation, Rousseau, Kant et Jules Ferry.",
            teacherAnnotations: "[Page 1 — marge] → « pas clair »",
            pageCount: 3,
            engine: .mistralHybrid,
            warning: nil
        )
        store.sendHomework(userNote: "", ocrResult: ocr)
        for _ in 0..<40 where store.chatSending {
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        let rawHistory = fake.derniersMessages ?? []
        let apiMsgs = MistralClient.buildMessages(history: rawHistory, subject: .hlp)
        XCTAssertEqual(apiMsgs.filter { $0.role == "user" }.count, 1, "Un seul tour user envoyé à Mistral (pas 6–7 messages user empilés)")
        XCTAssertTrue(apiMsgs.first?.content.contains("Madame Capet") == true)
        let userPrompt = apiMsgs.last?.content ?? ""
        XCTAssertTrue(userPrompt.contains("3 à 5 remarques manuscrites les plus décisives"))
        XCTAssertFalse(userPrompt.contains("reprends **chaque** remarque"))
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

    // MARK: - Régression #48 (Voxtral PCM Float32 24 kHz) & #49 (Historique des conversations)

    func testVoxtralPCMDecoderDecodeFloat32LittleEndianSansCorruptionMemeFragment() {
        // Échantillons Float32 LE réalistes (format exact renvoyé par Voxtral TTS 3).
        let expected: [Float] = [0.017333984, 0.01574707, 0.013916016, 0.012084961, -0.125, 0.42, -0.3125, 0.0]
        var raw = Data()
        for f in expected {
            var le = f.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { raw.append(contentsOf: $0) }
        }

        // Coupe volontairement sur des frontières non alignées (5, 7, reste) pour tester le carry.
        var decoder = VoxtralPCMDecoder()
        var decoded: [Float] = []
        decoded.append(contentsOf: decoder.decode(raw.subdata(in: 0..<5)))
        decoded.append(contentsOf: decoder.decode(raw.subdata(in: 5..<12)))
        decoded.append(contentsOf: decoder.decode(raw.subdata(in: 12..<raw.count)))

        XCTAssertEqual(decoder.detectedEncoding, .float32LE)
        XCTAssertEqual(decoded.count, expected.count)
        for (a, b) in zip(decoded, expected) {
            XCTAssertEqual(a, b, accuracy: 0.0001)
        }
    }

    func testVoxtralPCMDecoderDetecteRepliInt16LEEtIgnoreEnteteWAV() {
        // Construit un petit flux Int16 LE (qui interprété en Float32 contient des valeurs hors plage/subnormales).
        let intSamples: [Int16] = [12000, -15000, 24000, -28000, 16384, -16384, 8192, -8192]
        var raw = Data()
        for s in intSamples {
            var le = s.littleEndian
            withUnsafeBytes(of: &le) { raw.append(contentsOf: $0) }
        }
        var decoder = VoxtralPCMDecoder()
        let decoded = decoder.decode(raw)
        XCTAssertEqual(decoder.detectedEncoding, .int16LE)
        XCTAssertEqual(decoded.count, intSamples.count)
        XCTAssertEqual(decoded[0], Float(12000) / 32768.0, accuracy: 0.0001)

        // Vérifie aussi la suppression d'un en-tête RIFF/WAVE Float32 (audioFormat = 3).
        var wav = Data("RIFF".utf8)
        wav.append(contentsOf: [0, 0, 0, 0])
        wav.append(Data("WAVE".utf8))
        wav.append(Data("fmt ".utf8))
        wav.append(contentsOf: [16, 0, 0, 0, 3, 0, 1, 0]) // PCM IEEE Float, mono
        wav.append(Data(repeating: 0, count: 44 - wav.count))
        var sample: UInt32 = Float(0.25).bitPattern.littleEndian
        withUnsafeBytes(of: &sample) { wav.append(contentsOf: $0) }
        var wavDecoder = VoxtralPCMDecoder()
        let wavSamples = wavDecoder.decode(wav)
        XCTAssertEqual(wavDecoder.detectedEncoding, .float32LE)
        XCTAssertEqual(wavSamples.count, 1)
        XCTAssertEqual(wavSamples[0], 0.25, accuracy: 0.0001)

        // Un silence initial Float32 contenant un échantillon subnormal ne doit JAMAIS basculer en int16LE (#81).
        let subnormalSamples: [Float] = [0.0, Float.leastNonzeroMagnitude, 0.0, Float.leastNonzeroMagnitude]
        var subRaw = Data()
        for f in subnormalSamples {
            var le = f.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { subRaw.append(contentsOf: $0) }
        }
        var subDecoder = VoxtralPCMDecoder()
        _ = subDecoder.decode(subRaw)
        XCTAssertEqual(subDecoder.detectedEncoding, .float32LE, "un silence initial subnormal ne doit pas corrompre le segment en int16LE")
    }

    func testHistoriqueConversationsArchiveRouvreFiltreEtExporte() {
        let store = AppStore(defaults: suite)
        store.chat = [
            ChatMessage(role: .user, text: "Quelle problématique sur Rousseau et la sensibilité ?"),
            ChatMessage(role: .assistant, text: "Bonne question.\n[CHOIX]\nA | Explorer Rousseau\nB | Faire un plan\n[/CHOIX]")
        ]
        store.saveChat()
        XCTAssertEqual(store.conversations.count, 1)
        let firstID = try! XCTUnwrap(store.activeConversationID)
        XCTAssertTrue(store.conversations[0].title.contains("Rousseau"))

        // Nouveau fil sans perdre le premier
        store.startNewConversation()
        XCTAssertTrue(store.chat.isEmpty)
        XCTAssertEqual(store.conversations.count, 1)

        // Second fil
        store.chat = [
            ChatMessage(role: .user, text: "Peux-tu m'expliquer l'essai de Montaigne ?"),
            ChatMessage(role: .assistant, text: "Montaigne pratique une écriture réflexive.")
        ]
        store.saveChat()
        XCTAssertEqual(store.conversations.count, 2)

        // Persistance après relance
        let reloaded = AppStore(defaults: suite)
        XCTAssertEqual(reloaded.conversations.count, 2)

        // Recherche insensible aux accents
        let filtered = reloaded.conversations.filter { $0.matches(query: "sensibilite") }
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered[0].id, firstID)

        // Réouverture du premier fil
        reloaded.openConversation(firstID)
        XCTAssertEqual(reloaded.activeConversationID, firstID)
        XCTAssertEqual(reloaded.chat.count, 2)
        XCTAssertTrue(reloaded.chat[0].text.contains("Rousseau"))

        // Export propre sans balises [CHOIX]
        let md = formatConversationForExport(reloaded.chat, asMarkdown: true, title: reloaded.activeConversation?.title, date: Date())
        XCTAssertTrue(md.contains("# Quelle problématique sur Rousseau"))
        XCTAssertFalse(md.contains("[CHOIX]"))

        // Suppression d'un fil
        reloaded.deleteConversation(firstID)
        XCTAssertEqual(reloaded.conversations.count, 1)
        XCTAssertTrue(reloaded.chat.isEmpty)
    }

    func testAppcastParserDetecteDerniereVersionEtCompareLesBuilds() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <item>
              <sparkle:version>7</sparkle:version>
              <sparkle:shortVersionString>1.0.2</sparkle:shortVersionString>
            </item>
            <item>
              <sparkle:version>8</sparkle:version>
              <sparkle:shortVersionString>1.0.3</sparkle:shortVersionString>
            </item>
          </channel>
        </rss>
        """
        let latest = UpdateController.parseLatestAppcastRelease(xml: xml)
        XCTAssertEqual(latest, AppcastRelease(build: "8", shortVersion: "1.0.3"))
        XCTAssertTrue(UpdateController.isRemoteNewer(remoteBuild: "8", currentBuild: "7"))
        XCTAssertFalse(UpdateController.isRemoteNewer(remoteBuild: "7", currentBuild: "7"))
        XCTAssertFalse(UpdateController.isRemoteNewer(remoteBuild: "6", currentBuild: "7"))
    }

    func testFeedbackAreasInclutRetourGeneralEtAssocieLOngletActif() {
        XCTAssertEqual(FeedbackService.areas.first, "Retour général")
        XCTAssertTrue(FeedbackService.areas.contains("Coach & chat"))
        XCTAssertTrue(FeedbackService.areas.contains("Voix & micro"))
        XCTAssertEqual(FeedbackService.defaultArea(forTab: "Coach"), "Coach & chat")
        XCTAssertEqual(FeedbackService.defaultArea(forTab: "Réglages"), "Réglages & mises à jour")
        XCTAssertEqual(FeedbackService.defaultArea(forTab: "Inconnu"), "Retour général")
    }

    func testSplitUserAttachmentStatusExtraitLaPastilleVerteSansPerdreLaQuestion() {
        let raw = "Bonjour coach regarde mon devoir\n\n(✓ 3 pages envoyées — lecture Mistral en cours…)"
        let split = CoachView.splitUserAttachmentStatus(raw)
        XCTAssertEqual(split.body, "Bonjour coach regarde mon devoir")
        XCTAssertEqual(split.statusBadge, "3 pages envoyées — lecture Mistral en cours…")

        let plain = CoachView.splitUserAttachmentStatus("Simple question sur Montaigne")
        XCTAssertEqual(plain.body, "Simple question sur Montaigne")
        XCTAssertNil(plain.statusBadge)
    }

    func testExtractionNoteSur20EtObservationCoachLongitudinale() async {
        XCTAssertEqual(extractGradeOutOf20(from: "J'ai eu 9/20 à mon dernier devoir") ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "Note : 11,5 / 20 — bon travail") ?? -1, 11.5, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "14.5/20") ?? -1, 14.5, accuracy: 0.001)
        XCTAssertNil(extractGradeOutOf20(from: "25/20 impossible"))
        XCTAssertNil(extractGradeOutOf20(from: "Aucun chiffre ici"))

        let json = """
        ```json
        {
          "progressWin": "Tes références gagnent en précision.",
          "watchTrend": "Problématique trop proche du sujet sur 2 copies.",
          "weeklyFocus": "Ajouter ta thèse juste après chaque exemple.",
          "drillPrompt": "Fais-moi un exercice de 10 min sur la problématique."
        }
        ```
        """
        let parsed = AppStore.parseCoachObservationJSON(json, homeworkCount: 2, conversationCount: 5, sessionCount: 3)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.homeworkCount, 2)
        XCTAssertEqual(parsed?.progressWin, "Tes références gagnent en précision.")
        XCTAssertEqual(parsed?.weeklyFocus, "Ajouter ta thèse juste après chaque exemple.")

        let store = AppStore(defaults: suite)
        let fake = FakeCoachAPI()
        fake.chatReply = json
        APIMode.override = fake
        defer { APIMode.override = nil }

        store.recordHomework(HomeworkRecord(
            date: Date(),
            title: "Devoir sensibilité",
            grade: 11.5,
            pageCount: 3,
            summary: "Bonnes références, problématique à affiner",
            conversationID: nil
        ))
        await store.refreshCoachObservation()
        XCTAssertEqual(store.homeworkRecords.count, 1)
        XCTAssertEqual(store.allProgressionGrades.first?.grade ?? -1, 11.5, accuracy: 0.001)
        XCTAssertEqual(store.coachObservation?.progressWin, "Tes références gagnent en précision.")

        let reloaded = AppStore(defaults: suite)
        XCTAssertEqual(reloaded.homeworkRecords.count, 1)
        XCTAssertEqual(reloaded.coachObservation?.weeklyFocus, "Ajouter ta thèse juste après chaque exemple.")
    }

    #if os(macOS)
    func testLocalSecretVaultChiffreEtPersisteEntreMisesAJourSansClairSurDisque() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coachhlp-vault-\(UUID().uuidString)", isDirectory: true)
        let fileURL = tmpDir.appendingPathComponent(".secrets.enc")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let secretMistral = "fake-mistral-key-1234567890"
        let secretGitHub = "fake-github-pat-0987654321"
        let vault1 = LocalSecretVault(fileURL: fileURL, keyMaterial: "TEST-HW-UUID-ABC")
        try vault1.set(secretMistral, forKey: "mistralApiKey")
        try vault1.set(secretGitHub, forKey: "githubFeedbackToken")

        // Jamais en clair sur disque
        let rawOnDisk = try Data(contentsOf: fileURL)
        let rawString = String(data: rawOnDisk, encoding: .utf8) ?? ""
        XCTAssertFalse(rawString.contains(secretMistral))
        XCTAssertFalse(rawString.contains(secretGitHub))

        // Simule une nouvelle version après mise à jour Sparkle
        let vaultAfterUpdate = LocalSecretVault(fileURL: fileURL, keyMaterial: "TEST-HW-UUID-ABC")
        XCTAssertEqual(vaultAfterUpdate.get(forKey: "mistralApiKey"), secretMistral)
        XCTAssertEqual(vaultAfterUpdate.get(forKey: "githubFeedbackToken"), secretGitHub)

        // Une autre machine ne peut pas déchiffrer le coffre
        let otherMacVault = LocalSecretVault(fileURL: fileURL, keyMaterial: "OTHER-MAC-UUID-XYZ")
        XCTAssertNil(otherMacVault.get(forKey: "mistralApiKey"))

        // Suppression propre
        try vaultAfterUpdate.remove(forKey: "mistralApiKey")
        XCTAssertNil(vaultAfterUpdate.get(forKey: "mistralApiKey"))
        XCTAssertEqual(vaultAfterUpdate.get(forKey: "githubFeedbackToken"), secretGitHub)
        try vaultAfterUpdate.remove(forKey: "githubFeedbackToken")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
    #endif

    func testProgressionSepareNotesLyceeEtScoresQuizEntrainement() {
        let store = AppStore(defaults: suite)
        store.recordHomework(HomeworkRecord(
            date: Date(),
            title: "Devoir 1",
            grade: 9.0,
            pageCount: 3,
            summary: "Annotations prof",
            conversationID: nil
        ))
        store.recordHomework(HomeworkRecord(
            date: Date(),
            title: "Devoir 2",
            grade: 12.0,
            pageCount: 3,
            summary: "En progrès",
            conversationID: nil
        ))
        store.addSession(objectif: "Quiz", competence: "Problématiser", note: 14.0, bilan: "Bien")
        store.addSession(objectif: "Plan", competence: "Argumenter", note: 15.0, bilan: "Solide")

        XCTAssertEqual(store.schoolGrades.count, 2)
        XCTAssertEqual(store.practiceGrades.count, 2)
        XCTAssertEqual(store.schoolAverage ?? -1, 10.5, accuracy: 0.001)
        XCTAssertEqual(store.practiceAverage ?? -1, 14.5, accuracy: 0.001)

        // Vérifie aussi l'ouverture/fermeture des widgets extensibles (#59)
        XCTAssertNil(store.expandedWidget)
        store.openWidget(.coach)
        XCTAssertEqual(store.expandedWidget, .coach)
        store.openWidget(nil)
        XCTAssertNil(store.expandedWidget)
    }

    // MARK: - Correctifs v1.1.3 (issue #63)

    func testVoxtralEstActiveParDefautQuandCleMistralPresenteEtRespecteChoixManuel() {
        let store = AppStore(defaults: suite)
        XCTAssertEqual(store.settings.tts, "mac")
        XCTAssertFalse(store.settings.ttsUserChosen)

        // Sans clé API : reste sur la voix Mac
        store.applyDefaultVoiceForAPIKey(hasAPIKey: false)
        XCTAssertEqual(store.settings.tts, "mac")

        // Dès qu'une clé Mistral est présente : bascule automatiquement sur Voxtral et persiste
        store.applyDefaultVoiceForAPIKey(hasAPIKey: true)
        XCTAssertEqual(store.settings.tts, "voxtral")
        let reloaded = AppStore(defaults: suite)
        XCTAssertEqual(reloaded.settings.tts, "voxtral")

        // Si l'élève choisit explicitement la voix du Mac dans Réglages, on respecte son choix
        reloaded.settings.tts = "mac"
        reloaded.settings.ttsUserChosen = true
        reloaded.saveSettings()
        reloaded.applyDefaultVoiceForAPIKey(hasAPIKey: true)
        XCTAssertEqual(reloaded.settings.tts, "mac")
    }

    func testSuppressionHistoriquePersisteApresRelanceEtSansResurrectionDuChat() throws {
        let store = AppStore(defaults: suite)
        let msg1 = [
            ChatMessage(role: .user, text: "Question 1 sur Kant"),
            ChatMessage(role: .assistant, text: "Réponse 1")
        ]
        let msg2 = [
            ChatMessage(role: .user, text: "Question 2 sur Rousseau"),
            ChatMessage(role: .assistant, text: "Réponse 2")
        ]
        store.chat = msg1
        store.saveChat()
        let firstID = try XCTUnwrap(store.activeConversationID)

        store.startNewConversation()
        store.chat = msg2
        store.saveChat()
        let secondID = try XCTUnwrap(store.activeConversationID)
        XCTAssertEqual(store.conversations.count, 2)

        // Supprimer un fil d'arrière-plan + le fil actif même si activeConversationID est désynchronisé
        store.deleteConversation(firstID)
        store.activeConversationID = nil
        store.deleteConversation(secondID)

        XCTAssertTrue(store.conversations.isEmpty)
        XCTAssertTrue(store.chat.isEmpty)

        // Après relance complète (simulant une mise à jour Sparkle) : aucune résurrection !
        let afterUpdate = AppStore(defaults: suite)
        XCTAssertTrue(afterUpdate.conversations.isEmpty, "les fils supprimés ne doivent jamais revenir après relance/mise à jour")
        XCTAssertTrue(afterUpdate.chat.isEmpty)
    }

    @MainActor
    func testToastFlottantSAfficheEtSeFermeProprement() {
        let store = AppStore(defaults: suite)
        XCTAssertNil(store.activeToast)
        store.showToast("Conversation copiée", subtitle: "Prête à coller", icon: "doc.on.doc.fill", style: .success, duration: 5.0)
        XCTAssertEqual(store.activeToast?.title, "Conversation copiée")
        XCTAssertEqual(store.activeToast?.subtitle, "Prête à coller")
        XCTAssertEqual(store.activeToast?.style, .success)
        store.dismissToast()
        XCTAssertNil(store.activeToast)
    }

    // MARK: - Atelier ciblé HLP (#65) & Prépabac HLP (Hatier)

    func testBanqueAnnalesOfficielleCouvreLesSixThemesEtSelectionneSansRepetition() {
        XCTAssertGreaterThanOrEqual(ANNALES_BAC_HLP.count, 25, "la banque Phase 1 doit contenir au moins 25 annales officielles")
        let uniqueCodes = Set(ANNALES_BAC_HLP.map(\.code))
        XCTAssertEqual(uniqueCodes.count, ANNALES_BAC_HLP.count, "chaque annale doit avoir un code stable unique")

        for theme in THEMES {
            let papers = AnnalesBank.papers(for: theme)
            XCTAssertGreaterThanOrEqual(papers.count, 3, "le thème « \(theme) » doit avoir au moins 3 annales officielles")
        }

        let first = AnnalesBank.selectFreshPaper(
            for: .problematisation,
            preferredTheme: "Les expressions de la sensibilité",
            excluding: []
        )
        let second = AnnalesBank.selectFreshPaper(
            for: .problematisation,
            preferredTheme: "Les expressions de la sensibilité",
            excluding: [first.code]
        )
        XCTAssertNotEqual(first.code, second.code, "la sélection doit proposer une annale neuve (transfert sans répétition)")
    }

    func testRadarMaitriseDetecteFaiblesseEtProgresseSurLAnnee() {
        let hw = HomeworkRecord(
            date: Date(),
            title: "Devoir synthétique sensibilité",
            grade: 10.5,
            pageCount: 2,
            summary: "Problématique trop générale et exemples non reliés à la thèse.",
            conversationID: nil
        )
        var profile = SkillMasteryProfile.bootstrap(from: [hw], sessions: [], conversations: [])
        XCTAssertEqual(profile.entries.count, HLPSkill.allCases.count)
        XCTAssertEqual(profile.entry(for: .problematisation).level, .aRenforcer)
        XCTAssertNotNil(profile.entry(for: .problematisation).latestAnchor)
        XCTAssertTrue([.problematisation, .lienExempleThese].contains(profile.prioritySkill))

        // Progression vers En progrès puis Solide après des ateliers réussis
        profile.update(.problematisation, score: 13.0, anchor: nil)
        XCTAssertEqual(profile.entry(for: .problematisation).level, .enProgres)
        profile.update(.problematisation, score: 15.0, anchor: nil)
        profile.update(.problematisation, score: 15.5, anchor: nil)
        XCTAssertEqual(profile.entry(for: .problematisation).level, .solide)
    }

    func testDetectionCorrigePrepabacEtGardeAntiSpoiler() {
        let cours = "Fiche méthode : problématiser un sujet d'essai HLP. Étape 1 : repérer les mots-clés."
        let corrige = "Sujet guidé — Corrigé expliqué : Proposition de plan en trois mouvements."
        XCTAssertFalse(AtelierEngine.detectContainsModelAnswer(cours))
        XCTAssertTrue(AtelierEngine.detectContainsModelAnswer(corrige))

        let session = AtelierEngine.buildProposal(profile: .empty())
        let lockedAttachment = AtelierPrepabacAttachment(
            sourceLabel: "Prépabac HLP (Hatier) p. 92",
            extractedText: corrige,
            pageCount: 2,
            containsModelAnswer: true
        )
        let lessonPrompt = AtelierEngine.buildPrepabacLessonPrompt(session: session, attachment: lockedAttachment)
        XCTAssertTrue(lessonPrompt.contains("NE RÉVÈLE JAMAIS"), "un corrigé scanné doit rester caché pendant la préparation")

        var withPrep = session
        withPrep.prepabacAttachment = lockedAttachment
        withPrep.draftText = "Voici ma tentative de problématique et de plan argumenté."
        let markingPrompt = AtelierEngine.buildMarkingPrompt(session: withPrep)
        XCTAssertTrue(markingPrompt.contains("CORRIGÉ EXPLIQUÉ"), "en phase 4 le Coach peut comparer la copie au corrigé Prépabac")
    }

    func testEvaluationAtelierJSONEtRepliHorsLigne() throws {
        let json = """
        {
          "indicativeScore": 14.3,
          "whatWorked": ["Tension bien posée", "Exemple littéraire analysé"],
          "whatToFix": ["Transition I→II à préciser"],
          "stepByStepWalkthrough": "Très beau progrès sur la problématisation.",
          "nextMethodStep": "Toujours annoncer la limite de la partie I avant la partie II.",
          "prepabacComparison": "Tu as bien repris la distinction clé de la fiche Prépabac."
        }
        """
        let parsed = try XCTUnwrap(AtelierEngine.parseEvaluationJSON(json))
        XCTAssertEqual(parsed.indicativeScore, 14.5, accuracy: 0.01)
        XCTAssertEqual(parsed.whatWorked.count, 2)
        XCTAssertEqual(parsed.prepabacComparison, "Tu as bien repris la distinction clé de la fiche Prépabac.")

        var session = AtelierEngine.buildProposal(profile: .empty())
        session.draftText = String(repeating: "argumentation ", count: 100)
        let fallback = AtelierEngine.buildFallbackEvaluation(session: session, skillEntry: SkillMasteryProfile.empty().entry(for: session.skill))
        XCTAssertEqual(fallback.indicativeScore, 12.5, accuracy: 0.01)
    }

    @MainActor
    func testCycleCompletAtelierSepareNotesEntrainementEtNotesLycee() async throws {
        let prevOverride = APIMode.override
        defer { APIMode.override = prevOverride }
        let fake = FakeCoachAPI()
        fake.chatReply = """
        {
          "indicativeScore": 14.5,
          "whatWorked": ["Bonne tension problématique"],
          "whatToFix": ["Relier plus nettement l'exemple à la thèse"],
          "stepByStepWalkthrough": "Solide progression par rapport à la copie précédente.",
          "nextMethodStep": "Appliquer la boucle AEI à chaque référence.",
          "prepabacComparison": "Cohérent avec la fiche méthode Prépabac."
        }
        """
        APIMode.override = fake

        let store = AppStore(defaults: suite)
        // 1. Note officielle du lycée (10/20)
        store.recordHomework(HomeworkRecord(
            date: Date(),
            title: "Copie lycée synthétique",
            grade: 10.0,
            pageCount: 2,
            summary: "Problématique à resserrer.",
            conversationID: nil
        ))
        XCTAssertEqual(store.schoolGrades.count, 1)
        XCTAssertEqual(store.practiceGrades.count, 0)

        // 2. Lancement d'un Atelier ciblé + attachement d'un extrait Prépabac enregistré
        let firstAtelier = store.startTargetedAtelier(for: .problematisation, openSessionWidget: true)
        XCTAssertEqual(store.expandedWidget, .session)
        let extrait = ManuelExtrait(date: Date(), source: "Prépabac HLP Hatier — Méthode", texte: "Fiche méthode problématisation + Corrigé expliqué.")
        await store.attachSavedExtraitToAtelier(extrait)
        XCTAssertEqual(store.activeAtelier?.prepabacAttachment?.containsModelAnswer, true)

        // 3. Production + correction notée (/20 entraînement)
        store.updateActiveAtelierDraft("D'un côté la littérature éduque nos émotions, mais d'un autre côté elle échappe à toute morale utilitaire.")
        let eval = await store.markActiveAtelier()
        XCTAssertEqual(eval?.indicativeScore, 14.5)
        XCTAssertEqual(store.sessionTimer.phase, .autoEvaluation)

        // 4. Bilan & clôture : la note 14.5 va dans Quiz & entraînements, JAMAIS dans Notes lycée !
        store.completeActiveAtelier(bilan: "Toujours poser le paradoxe avant d'annoncer mon plan.")
        XCTAssertNil(store.activeAtelier)
        XCTAssertEqual(store.schoolGrades.count, 1, "les notes lycée ne doivent pas être mélangées avec les notes d'atelier")
        XCTAssertEqual(store.schoolGrades.first?.grade, 10.0)
        XCTAssertEqual(store.practiceGrades.count, 1)
        XCTAssertEqual(store.practiceGrades.first?.grade, 14.5)
        XCTAssertTrue(store.completedAtelierAnnaleCodes.contains(firstAtelier.annale.code))
        XCTAssertTrue(store.reward.isPresented, "la récompense croquettes F12 doit célébrer la fin de l'atelier")

        // 5. Persistance & sujet neuf au prochain atelier
        let reloaded = AppStore(defaults: suite)
        XCTAssertTrue(reloaded.completedAtelierAnnaleCodes.contains(firstAtelier.annale.code))
        let secondAtelier = reloaded.startTargetedAtelier(for: .problematisation, openSessionWidget: false)
        XCTAssertNotEqual(secondAtelier.annale.code, firstAtelier.annale.code, "le prochain atelier doit proposer une annale neuve")
    }

    func testPromptSystemeInviteProactivementAuPrepabacHatier() {
        XCTAssertTrue(SYS_PROMPT.contains("Prépabac HLP Terminale"))
        XCTAssertTrue(SYS_PROMPT.contains("Hatier"))
        XCTAssertTrue(SYS_PROMPT.contains("corrigé expliqué"))
        XCTAssertTrue(SYS_PROMPT.contains("NE LE DÉVOILE JAMAIS"))
    }

    // MARK: - Sommaire Prépabac HLP (Hatier) (#66)

    func testSommairePrepabacCouvreSixChapitresEt36FichesAvecPagesExactes() {
        XCTAssertEqual(PrepabacIndex.chapters.count, 6)
        let courseFicheNumbers = PrepabacIndex.chapters.flatMap { $0.fiches.map(\.numero) }
        let methodFicheNumbers = PrepabacIndex.methodesBac.map(\.numero)
        XCTAssertEqual(courseFicheNumbers + methodFicheNumbers, Array(1...36))

        // Vérifie les pages exactes du sommaire photographié
        XCTAssertEqual(PrepabacIndex.chapters[0].pageMemoVisuel, 20)
        XCTAssertEqual(PrepabacIndex.chapters[0].pageExercicesSujets, 22)
        XCTAssertEqual(PrepabacIndex.chapters[0].pageCorriges, 29)
        XCTAssertEqual(PrepabacIndex.chapters[1].pageMemoVisuel, 50)
        XCTAssertEqual(PrepabacIndex.chapters[2].pageMemoVisuel, 80)
        XCTAssertEqual(PrepabacIndex.chapters[3].pageMemoVisuel, 110)
        XCTAssertEqual(PrepabacIndex.chapters[4].pageMemoVisuel, 140)
        XCTAssertEqual(PrepabacIndex.chapters[5].pageMemoVisuel, 170)
        XCTAssertEqual(PrepabacIndex.ficheMethodeInterpretation.page, 188)
        XCTAssertEqual(PrepabacIndex.ficheMethodeEssai.page, 190)

        for theme in THEMES {
            let ch = PrepabacIndex.chapter(forTheme: theme)
            XCTAssertEqual(ch.theme, theme)
            XCTAssertNotNil(ch.oeuvreCle)
        }
    }

    func testRecommandationPrepabacProposePagesExactesSelonThemeEtExercice() {
        let recEssai = PrepabacIndex.recommend(
            forTheme: "Histoire et violence",
            skill: .problematisation,
            exercisePart: .essai,
            questionText: "Wisława Szymborska — Peut-on conserver son humanité face à l'inhumain ?"
        )
        XCTAssertEqual(recEssai.chapter.numero, 5)
        XCTAssertEqual(recEssai.methodeFiche.page, 190)
        XCTAssertEqual(recEssai.pageMemoVisuel, 140)
        XCTAssertEqual(recEssai.pageExercicesSujets, 142)
        XCTAssertEqual(recEssai.pageCorriges, 150)
        XCTAssertTrue(recEssai.topFiches.contains { $0.numero == 26 && $0.page == 134 })
        XCTAssertTrue(recEssai.atelierPromptText.contains("p. 190"))
        XCTAssertTrue(recEssai.atelierPromptText.contains("p. 140"))

        let recInterp = PrepabacIndex.recommend(
            forTheme: "Les métamorphoses du moi",
            skill: .interpretationFine,
            exercisePart: .interpretation,
            questionText: "Nietzsche — pourquoi sommes-nous étrangers à nous-mêmes ?"
        )
        XCTAssertEqual(recInterp.chapter.numero, 3)
        XCTAssertEqual(recInterp.methodeFiche.page, 188)
        XCTAssertTrue(recInterp.topFiches.contains { $0.numero == 15 && $0.page == 74 })
    }

    func testContexteCoachPrepabacInjectePagesSeulementQuandPertinent() {
        // Ne pollue pas une courte demande conversationnelle générique
        XCTAssertNil(PrepabacIndex.contextForCoachMessage("Comment j’améliore le deuxième ?", currentTheme: THEMES[1]))
        XCTAssertNil(PrepabacIndex.contextForCoachMessage("Le deuxième argument.", currentTheme: THEMES[1]))

        // Cible précisément le bon chapitre & les pages exactes sur une question HLP
        let ctxArendt = PrepabacIndex.contextForCoachMessage("Peux-tu m'aider sur Hannah Arendt et la violence ?", currentTheme: THEMES[1])
        XCTAssertNotNil(ctxArendt)
        XCTAssertTrue(ctxArendt?.contains("Chapitre 5") == true)
        XCTAssertTrue(ctxArendt?.contains("p. 138") == true)
        XCTAssertTrue(ctxArendt?.contains("p. 140") == true)

        let ctxMethode = PrepabacIndex.contextForCoachMessage("Comment réussir une question d'interprétation dans mon Prépabac ?", currentTheme: "Les expressions de la sensibilité")
        XCTAssertNotNil(ctxMethode)
        XCTAssertTrue(ctxMethode?.contains("p. 188") == true)
        XCTAssertTrue(ctxMethode?.contains("p. 50") == true)
    }

    func testBaliseAtelierCoachExtraiteEtMasqueeEnVoixEtCopie() throws {
        let raw = """
        Tu pourrais travailler le Chapitre 5 (Histoire et violence — Mémo visuel p. 140) de ton Prépabac. Veux-tu que je te prépare un Atelier de 45 min ?
        [ATELIER:problematisation|Histoire et violence]
        """
        let parsed = separerCorpsEtAtelier(raw)
        XCTAssertFalse(parsed.corps.contains("[ATELIER"))
        let suggestion = try XCTUnwrap(parsed.suggestion)
        XCTAssertEqual(suggestion.skill, .problematisation)
        XCTAssertEqual(suggestion.chapter.numero, 5)
        XCTAssertEqual(suggestion.theme, "Histoire et violence")

        // Jamais lu à voix haute ni copié dans les notes
        let vocal = nettoyerPourLaVoix(raw)
        XCTAssertFalse(vocal.contains("ATELIER"))
        let copied = formatCoachAnswerForCopy(ChatMessage(role: .assistant, text: raw))
        XCTAssertFalse(copied.contains("ATELIER"))

        // Le prompt système intériorise en permanence les 6 chapitres + méthodes p. 188 / 190
        XCTAssertTrue(SYS_PROMPT.contains("Mémo visuel p. 20"))
        XCTAssertTrue(SYS_PROMPT.contains("Mémo visuel p. 140"))
        XCTAssertTrue(SYS_PROMPT.contains("p. 188"))
        XCTAssertTrue(SYS_PROMPT.contains("p. 190"))
    }

    func testDeveloppementAbreviationsFrancaisesPourLaVoixEtDecoupeurFlux() {
        let brut = "Regarde ton Prépabac p. 10–29 (Ch. 1), surtout la fiche 36 p. 190 et le mémo visuel p. 20. Sur le cheminement (p. 2-3) : « à nuancer » (×2) → Priorité n° 1 : expérience vs transmission au XXe siècle (ex. Rousseau, 45 min, 10 pts, etc.)."
        let vocal = nettoyerPourLaVoix(brut)

        XCTAssertTrue(vocal.contains("pages 10 à 29"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("chapitre 1"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("page 190"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("page 20"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("pages 2 à 3"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("deux fois"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("numéro 1"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("expérience face à transmission"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("vingtième siècle"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("par exemple Rousseau"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("45 minutes"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("10 points"), "got: \(vocal)")
        XCTAssertTrue(vocal.contains("et cetera"), "got: \(vocal)")
        XCTAssertFalse(vocal.contains(" p."), "aucun « p. » brut ne doit atteindre la synthèse vocale : \(vocal)")
        XCTAssertFalse(vocal.contains("→"), "aucune flèche brute ne doit rester : \(vocal)")

        // Le découpeur en streaming ne doit JAMAIS couper une phrase sur « p. » avant le numéro de page !
        var decoupeur = DecoupeurFluxParole()
        let morceaux = [
            "Pour travailler ta problématisation, regarde ton Prépabac p.",
            " 20 et la fiche 36 p.",
            " 190 pour préparer ton essai."
        ]
        var emis: [String] = []
        for m in morceaux {
            emis.append(contentsOf: decoupeur.ajouter(m))
        }
        emis.append(contentsOf: decoupeur.terminer())
        let joint = emis.joined(separator: " ")
        XCTAssertTrue(joint.contains("page 20"), "le flux streaming doit garder « p. 20 » intact → « page 20 » : \(joint)")
        XCTAssertTrue(joint.contains("page 190"), "le flux streaming doit garder « p. 190 » intact → « page 190 » : \(joint)")
    }

    func testReglageProfesseurHLPPersisteEtEstTransmisAuCoach() async throws {
        // Décodage tolérant d'anciens réglages sans `professeurHLP`
        let oldJSON = Data(#"{"confort":false,"tts":"voxtral","mode":"texte"}"#.utf8)
        let decoded = try JSONDecoder().decode(Settings.self, from: oldJSON)
        XCTAssertEqual(decoded.professeurHLP, "")

        let prevOverride = APIMode.override
        defer { APIMode.override = prevOverride }
        let fake = FakeCoachAPI()
        fake.chatReply = "D'accord, regardons ce qu'attend Madame Martin."
        APIMode.override = fake

        let store = AppStore(defaults: suite)
        store.settings.mode = "texte"
        store.settings.professeurHLP = "Mme Martin (philosophie)"
        store.saveSettings()

        let reloaded = AppStore(defaults: suite)
        XCTAssertEqual(reloaded.settings.professeurHLP, "Mme Martin (philosophie)")

        reloaded.sendChat("Que veut dire cette remarque sur ma copie ?")
        for _ in 0..<40 where reloaded.chatSending {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let sent = fake.derniersMessages?.map(\.text).joined(separator: "\n") ?? ""
        XCTAssertTrue(sent.contains("Mme Martin (philosophie)"), "le nom du professeur doit être transmis au contexte privé du Coach")
    }

    func testSommairePrepabacPhiloCompletEtPagesExactes() {
        XCTAssertEqual(NOTIONS_PHILO.count, 17)
        XCTAssertEqual(PrepabacPhiloIndex.chapters.count, 17)

        // 51 fiches de cours numérotées 1...51 sans trou
        let allFiches = PrepabacPhiloIndex.chapters.flatMap(\.fiches)
        XCTAssertEqual(allFiches.count, 51)
        XCTAssertEqual(allFiches.map(\.numero), Array(1...51))

        // 20 pages méthodes (3 outils du bac + 10 dissertation + 7 explication de texte)
        XCTAssertEqual(PrepabacPhiloIndex.outilsBac.count, 3)
        XCTAssertEqual(PrepabacPhiloIndex.methodesDissertation.count, 10)
        XCTAssertEqual(PrepabacPhiloIndex.methodesExplication.count, 7)

        // Vérifications ponctuelles des pages exactes du Sommaire photographié
        let art = PrepabacPhiloIndex.chapter(forNotion: "L'art")
        XCTAssertEqual(art.numero, 1)
        XCTAssertEqual(art.pageMemoVisuel, 12)
        XCTAssertEqual(art.pageExercicesSujets, 20)
        XCTAssertEqual(art.pageCorriges, 23)

        let devoir = PrepabacPhiloIndex.chapter(forNotion: "Le devoir")
        XCTAssertEqual(devoir.numero, 4)
        XCTAssertEqual(devoir.pageMemoVisuel, 64)
        XCTAssertEqual(devoir.pageExercicesSujets, 72)
        XCTAssertEqual(devoir.pageCorriges, 76)

        let etat = PrepabacPhiloIndex.chapter(forNotion: "L'État")
        XCTAssertEqual(etat.numero, 5)
        XCTAssertEqual(etat.pageMemoVisuel, 82)
        XCTAssertEqual(etat.pageExercicesSujets, 90)
        XCTAssertEqual(etat.pageCorriges, 94)

        let liberte = PrepabacPhiloIndex.chapter(forNotion: "La liberté")
        XCTAssertEqual(liberte.numero, 9)
        XCTAssertEqual(liberte.pageMemoVisuel, 152)
        XCTAssertEqual(liberte.pageExercicesSujets, 160)
        XCTAssertEqual(liberte.pageCorriges, 164)

        let verite = PrepabacPhiloIndex.chapter(forNotion: "La vérité")
        XCTAssertEqual(verite.numero, 17)
        XCTAssertEqual(verite.pageMemoVisuel, 290)
        XCTAssertEqual(verite.pageExercicesSujets, 298)
        XCTAssertEqual(verite.pageCorriges, 302)

        XCTAssertEqual(PrepabacPhiloIndex.outilsBac.map(\.page), [306, 308, 310])

        // Le prompt système Philo détaille les numéros de Fiches (1–51) pour éviter toute confusion Ch. 17 ↔ Fiche 17 (#88)
        XCTAssertTrue(SYS_PROMPT_PHILO.contains("Ch. 17 La vérité (Mémo p. 290 · Fiches 49–51 p. 292–296"))
        XCTAssertTrue(SYS_PROMPT_PHILO.contains("Ch. 3 La conscience (Mémo p. 46 · Fiches 7–9 p. 48–52"))

        // Contexte Coach bi-notions : injecte les fiches exactes des 2 notions pertinentes (ex. conscience + vérité)
        let ctx = PrepabacPhiloIndex.contextForCoachMessage(
            "Dissertation sur la conscience, le cogito, la vérité et l'opinion",
            currentNotion: "La vérité"
        )
        XCTAssertNotNil(ctx)
        XCTAssertTrue(ctx?.contains("Fiche 49") == true && ctx?.contains("p. 292") == true)
        XCTAssertTrue(ctx?.contains("Fiche 7") == true && ctx?.contains("p. 48") == true)
    }

    func testAnnalesBacPhiloCouvrentLes17NotionsEtSelectionnentSansRepetition() {
        XCTAssertGreaterThanOrEqual(ANNALES_BAC_PHILO.count, 20)
        let coveredNotions = Set(ANNALES_BAC_PHILO.map(\.entree))
        for notion in NOTIONS_PHILO {
            XCTAssertTrue(coveredNotions.contains(notion), "Notion manquante dans ANNALES_BAC_PHILO : \(notion)")
        }
        let codes = ANNALES_BAC_PHILO.map(\.code)
        XCTAssertEqual(codes.count, Set(codes).count, "Chaque sujet Philo doit avoir un code unique")
        XCTAssertTrue(ANNALES_BAC_PHILO.allSatisfy { $0.subject == .philo })

        let first = AnnalesBank.selectFreshPaper(for: .problematisation, subject: .philo, preferredTheme: "La liberté", excluding: [])
        XCTAssertEqual(first.subject, .philo)
        XCTAssertEqual(first.entree, "La liberté")

        let second = AnnalesBank.selectFreshPaper(for: .problematisation, subject: .philo, preferredTheme: "La liberté", excluding: [first.code])
        XCTAssertEqual(second.subject, .philo)
        XCTAssertNotEqual(second.code, first.code)
    }

    @MainActor
    func testModePhiloBasculePromptSystemeProfesseurAtelierEtBalise() async throws {
        // Décodage tolérant d'anciens réglages sans champs Philo
        let legacy = Data(#"{"confort":false,"tts":"voxtral","mode":"texte"}"#.utf8)
        let decoded = try JSONDecoder().decode(Settings.self, from: legacy)
        XCTAssertEqual(decoded.activeSubject, .hlp)
        XCTAssertEqual(decoded.professeurPhilo, "")
        XCTAssertEqual(decoded.manuelPhilo, "")
        XCTAssertEqual(decoded.notionPhilo, "La vérité")

        let prevOverride = APIMode.override
        defer { APIMode.override = prevOverride }
        let fake = FakeCoachAPI()
        fake.chatReply = "En Philosophie, commence par définir la liberté puis pose la tension avec le déterminisme.\n[ATELIER:problematisation|La liberté]"
        APIMode.override = fake

        let store = AppStore(defaults: suite)
        store.settings.mode = "texte"
        store.settings.professeurHLP = "Mme Littérature"
        store.settings.professeurPhilo = "M. Socrate"
        store.switchSubject(to: .philo)
        XCTAssertEqual(store.settings.activeSubject, .philo)
        XCTAssertEqual(store.activeToast?.title, "Mode Philo activé")

        // Envoi d'une question en Mode Philo : doit utiliser subject == .philo, professeurPhilo (et pas professeurHLP)
        store.sendChat("Comment problématiser une dissertation sur la liberté ?")
        for _ in 0..<40 where store.chatSending {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(fake.dernierSubject, .philo)
        let sent = fake.derniersMessages?.map(\.text).joined(separator: "\n") ?? ""
        XCTAssertTrue(sent.contains("M. Socrate"), "le professeur de Philo doit être transmis en Mode Philo")
        XCTAssertFalse(sent.contains("Mme Littérature"), "le professeur d'HLP ne doit pas polluer le Mode Philo")
        XCTAssertTrue(sent.contains("p. 152") || sent.contains("p. 306"), "le sommaire Prépabac Philo doit être injecté : \(sent)")

        // Vérification que buildMessages sélectionne SYS_PROMPT_PHILO en Mode Philo
        let philoMsgs = MistralClient.buildMessages(history: [ChatMessage(role: .user, text: "Test")], subject: .philo)
        XCTAssertEqual(philoMsgs.first?.content, SYS_PROMPT_PHILO)
        let hlpMsgs = MistralClient.buildMessages(history: [ChatMessage(role: .user, text: "Test")], subject: .hlp)
        XCTAssertEqual(hlpMsgs.first?.content, SYS_PROMPT)

        // Parsing de la balise [ATELIER:problematisation|La liberté] en Mode Philo
        let parsed = separerCorpsEtAtelier(fake.chatReply, defaultSubject: .philo)
        let suggestion = try XCTUnwrap(parsed.suggestion)
        XCTAssertEqual(suggestion.subject, .philo)
        XCTAssertEqual(suggestion.chapter.numero, 9)
        XCTAssertEqual(suggestion.chapter.pageMemoVisuel, 152)

        // Lancement d'un Atelier Philo
        let atelier = store.startTargetedAtelier(for: .problematisation, subject: .philo, theme: "La liberté", openSessionWidget: false)
        XCTAssertEqual(atelier.subject, .philo)
        XCTAssertEqual(atelier.annale.subject, .philo)
        XCTAssertEqual(atelier.annale.entree, "La liberté")
        XCTAssertEqual(atelier.exercisePart.shortLabel(for: .philo), "Plan dialectique")
        XCTAssertEqual(AtelierExercisePart.essai.shortLabel(for: .philo), "Dissertation")
        XCTAssertEqual(AtelierExercisePart.interpretation.shortLabel(for: .philo), "Explication")
        XCTAssertTrue(atelier.prepabacPrompt.contains("p. 152"))
    }

    @MainActor
    func testBasculerModeFiltreNotesObservationsConversationsEtAteliersParMatiere() async {
        let store = AppStore(defaults: suite)
        store.settings.mode = "texte"

        // Données HLP : 1 copie lycée (11/20), 1 séance quiz (13/20), 1 atelier HLP avec brouillon
        store.recordHomework(HomeworkRecord(
            subject: .hlp,
            date: Date(),
            title: "Devoir HLP sensibilité",
            grade: 11.0,
            pageCount: 2,
            summary: "Bonnes références littéraires",
            conversationID: nil
        ))
        store.addSession(objectif: "Plan HLP", competence: "Problématique", note: 13.0, bilan: "Bon progrès", subject: .hlp)
        _ = store.startTargetedAtelier(for: .problematisation, subject: .hlp, theme: "Histoire et violence", openSessionWidget: false)
        store.updateActiveAtelierDraft("Brouillon HLP en cours")
        await store.refreshCoachObservation(for: .hlp)

        XCTAssertEqual(store.schoolGrades.count, 1)
        XCTAssertEqual(store.schoolAverage ?? -1, 11.0, accuracy: 0.001)
        XCTAssertEqual(store.practiceGrades.count, 1)
        XCTAssertEqual(store.practiceAverage ?? -1, 13.0, accuracy: 0.001)
        XCTAssertNotNil(store.coachObservation)
        XCTAssertEqual(store.activeAtelier?.subject, .hlp)
        XCTAssertEqual(store.activeAtelier?.draftText, "Brouillon HLP en cours")

        // Bascule en Mode Philo : AUCUNE note HLP, aucune observation HLP, aucun atelier HLP ne doivent fuiter !
        store.switchSubject(to: .philo)
        XCTAssertTrue(store.schoolGrades.isEmpty, "Mode Philo ne doit pas afficher les notes lycée HLP")
        XCTAssertNil(store.schoolAverage)
        XCTAssertTrue(store.practiceGrades.isEmpty, "Mode Philo ne doit pas afficher les quiz HLP")
        XCTAssertNil(store.practiceAverage)
        XCTAssertNil(store.coachObservation, "Mode Philo vierge ne doit pas afficher l'observation HLP")
        XCTAssertNil(store.activeAtelier, "Mode Philo vierge ne doit pas afficher l'atelier HLP")

        // Ajout de données Philo : 1 copie lycée (14.5/20), 1 séance quiz (15/20), 1 atelier Philo indépendant
        store.recordHomework(HomeworkRecord(
            subject: .philo,
            date: Date(),
            title: "Dissertation liberté",
            grade: 14.5,
            pageCount: 4,
            summary: "Bonne tension conceptuelle",
            conversationID: nil
        ))
        store.addSession(objectif: "Plan dialectique", competence: "Plan", note: 15.0, bilan: "Repères précis", subject: .philo)
        _ = store.startTargetedAtelier(for: .transitions, subject: .philo, theme: "La vérité", openSessionWidget: false)
        store.updateActiveAtelierDraft("Brouillon Philo en cours")
        await store.refreshCoachObservation(for: .philo)

        XCTAssertEqual(store.schoolGrades.count, 1)
        XCTAssertEqual(store.schoolAverage ?? -1, 14.5, accuracy: 0.001)
        XCTAssertEqual(store.practiceAverage ?? -1, 15.0, accuracy: 0.001)
        XCTAssertNotNil(store.coachObservation)
        XCTAssertEqual(store.activeAtelier?.subject, .philo)
        XCTAssertEqual(store.activeAtelier?.draftText, "Brouillon Philo en cours")

        // Retour en Mode HLP : les notes, l'observation et le brouillon HLP sont tous intacts !
        store.switchSubject(to: .hlp)
        XCTAssertEqual(store.schoolAverage ?? -1, 11.0, accuracy: 0.001)
        XCTAssertEqual(store.practiceAverage ?? -1, 13.0, accuracy: 0.001)
        XCTAssertEqual(store.activeAtelier?.subject, .hlp)
        XCTAssertEqual(store.activeAtelier?.draftText, "Brouillon HLP en cours")

        // Isolation stricte du fil de discussion actif lors de la bascule Mode HLP ↔ Mode Philo (#88)
        store.chat = [
            ChatMessage(role: .user, text: "Analyse mon devoir HLP"),
            ChatMessage(role: .assistant, text: "Prépabac HLP : Fiche 1 (dès p. 10), Fiche 36 (p. 190).")
        ]
        store.saveChat()
        XCTAssertEqual(store.chat.count, 2)

        store.switchSubject(to: .philo)
        XCTAssertTrue(store.chat.isEmpty, "Basculer en Mode Philo ne doit JAMAIS conserver un fil HLP actif dans le chat")

        // Même si le modèle émettait par erreur un thème HLP dans [ATELIER:...], Mode Philo reste strictement en Philo (#88)
        let parsedPhilo = separerCorpsEtAtelier(
            "Conseil Philo\n[ATELIER:problematisation|Éducation, transmission et émancipation]",
            defaultSubject: .philo
        )
        XCTAssertEqual(parsedPhilo.suggestion?.subject, .philo)

        // Retour en Mode HLP : le fil HLP sauvegardé est restauré sans perte
        store.switchSubject(to: .hlp)
        XCTAssertEqual(store.chat.count, 2)
        XCTAssertTrue(store.chat.last?.text.contains("Fiche 36") == true)

        // Persistance complète après relance
        let reloaded = AppStore(defaults: suite)
        XCTAssertEqual(reloaded.schoolAverage(for: .hlp) ?? -1, 11.0, accuracy: 0.001)
        XCTAssertEqual(reloaded.schoolAverage(for: .philo) ?? -1, 14.5, accuracy: 0.001)
        XCTAssertEqual(reloaded.activeAteliers[BacSubject.hlp.rawValue]?.draftText, "Brouillon HLP en cours")
        XCTAssertEqual(reloaded.activeAteliers[BacSubject.philo.rawValue]?.draftText, "Brouillon Philo en cours")
    }

    // MARK: - Atelier guidé pas à pas mené par le Coach & plages multi-pages Prépabac (#75)

    func testPrepabacMultiPageRangesEtConsigneComplete() throws {
        // Les puces Prépabac affichent honnêtement la page de départ (« dès p. 42 ») sans jamais supposer à tort 2 pages (#78).
        let rec = PrepabacIndex.recommend(
            forTheme: "Les expressions de la sensibilité",
            skill: .problematisation,
            exercisePart: .essai,
            questionText: "Nos sentiments sont-ils partageables ? Condorcet"
        )
        let f8Pill = try XCTUnwrap(rec.quickPills.first { $0.pageLabel == "dès p. 42" })
        XCTAssertTrue(f8Pill.label.contains("Fiche 8"))
        XCTAssertTrue(rec.atelierPromptText.contains("dès p. 42"))
        XCTAssertTrue(rec.atelierPromptText.contains("au moins la page indiquée"))
        XCTAssertTrue(rec.atelierPromptText.contains("pages suivantes"))
        XCTAssertFalse(rec.atelierPromptText.contains("2 pages"), "ne doit pas présumer systématiquement 2 pages")

        // Ch. 1 Philo — page de départ honnête également
        let recPhilo = PrepabacPhiloIndex.recommend(forNotion: "L'art", skill: .problematisation, exercisePart: .essai)
        XCTAssertTrue(recPhilo.quickPills.contains { $0.pageLabel == "dès p. 12" })
        XCTAssertTrue(recPhilo.quickPills.contains { $0.pageLabel == "dès p. 14" })
    }

    func testAtelierSanitizeSupprimeBalisesChatEtChoixMorts() {
        let polluted = """
        1. Limites du langage : Bergson distingue le mot figé de l'émotion vécue.
        2. Sympathie : Rousseau montre le partage sensible.
        Souhaites-tu que j'aille plus dans le détail ?
        [ATELIER:problematisation|Les expressions de la sensibilité]
        • A | Approfondir les exemples littéraires
        • B | Travailler la structure type de l'essai
        • C | Faire un quiz éclair
        """
        let clean = AtelierEngine.sanitizeUtilityText(polluted)
        XCTAssertFalse(clean.contains("[ATELIER:"), "aucune balise [ATELIER:...] ne doit fuiter : \(clean)")
        XCTAssertFalse(clean.contains("Souhaites-tu"), "aucune question de clôture chat ne doit fuiter : \(clean)")
        XCTAssertFalse(clean.contains("A |"), "aucune puce A | morte ne doit fuiter : \(clean)")
        XCTAssertTrue(clean.contains("Bergson"))
    }

    @MainActor
    func testAtelierGuidePasAPasRemplitFeuillePreparationEtUtiliseChatDirect() async throws {
        let fake = FakeCoachAPI()
        APIMode.override = fake
        defer { APIMode.override = nil }

        let store = AppStore(defaults: suite)
        _ = store.startTargetedAtelier(for: .problematisation, subject: .hlp, theme: "Les expressions de la sensibilité", openSessionWidget: true)
        XCTAssertEqual(store.activeAtelier?.currentStep, .preparer)

        // Étape 1 : attachement Prépabac via chatDirect (sans SYS_PROMPT)
        fake.chatReply = """
        {
          "takeaways": [
            "Bergson montre que le langage simplifie les nuances affectives.",
            "La littérature dépasse les étiquettes par le style et l'image."
          ],
          "goldenRule": "Pose toujours une tension Oui / Mais / Donc avant ton plan.",
          "firstWarmupQuestion": "Selon toi, pourquoi les mots ordinaires trahissent-ils parfois nos sentiments ?"
        }
        """
        let extrait = ManuelExtrait(date: Date(), source: "Prépabac HLP — Fiche 8 (p. 42–43)", texte: "Bergson et Rousseau sur le partage des sentiments.")
        await store.attachSavedExtraitToAtelier(extrait)
        XCTAssertEqual(fake.dernierSystemPromptDirect, AtelierEngine.prepabacSystemPrompt, "la synthèse Prépabac doit passer par chatDirect sans SYS_PROMPT")
        XCTAssertEqual(store.activeAtelier?.prepabacSummary?.takeaways.count, 2)
        XCTAssertTrue(store.activeAtelier?.prepabacSummary?.goldenRule.contains("Oui / Mais / Donc") == true)

        // Étape 2 : démarrage avec le Coach -> message d'ouverture automatique personnalisé
        store.setActiveAtelierStep(.reflechir, autoStartTimer: false)
        XCTAssertEqual(store.activeAtelier?.currentStep, .reflechir)
        let opening = try XCTUnwrap(store.activeAtelier?.turns(for: .reflechir).first)
        XCTAssertEqual(opening.role, .assistant)
        XCTAssertTrue(opening.text.contains("trahissent-ils"), "la Q1 doit reprendre la question d'ouverture tirée du Prépabac")

        // Réponse de Claudia -> le Coach remplit automatiquement sa feuille de préparation
        fake.chatReply = """
        {
          "coachReply": "Super intuition ! Je l'ai notée dans ta problématique. Quels deux auteurs veux-tu mobiliser ?",
          "prepUpdate": {
            "problematique": "Si la littérature éduque nos émotions par l'empathie, elle se heurte pourtant aux limites du langage.",
            "axes": "I. Éduquer par l'empathie / II. Limites du langage / III. Le style comme dépassement",
            "exemples": null
          },
          "readyToWrite": true
        }
        """
        await store.sendAtelierCoachMessage("La littérature nous fait ressentir ce que vivent les autres, mais les mots restent parfois trop simples.")
        XCTAssertTrue(fake.dernierSystemPromptDirect?.contains("étape 2") == true)
        XCTAssertTrue(store.activeAtelier?.prepNotes.problematique.contains("empathie") == true)
        XCTAssertTrue(store.activeAtelier?.prepNotes.axes.contains("I.") == true)
        XCTAssertEqual(store.activeAtelier?.readyToWriteSuggested, true)

        // Étape 3 : rédaction calme + demande d'un indice discret
        store.setActiveAtelierStep(.rediger)
        store.updateActiveAtelierDraft("La littérature sensibilise le lecteur en l'ouvrant à d'autres expériences humaines, même si le langage peine à dire l'intime.")
        fake.chatReply = "Pense à relier ton idée sur l'intime à un auteur précis comme Bergson ou Woolf."
        await store.requestAtelierHint()
        XCTAssertEqual(store.activeAtelier?.turns(for: .rediger).last?.text, "Pense à relier ton idée sur l'intime à un auteur précis comme Bergson ou Woolf.")

        // Étape 4 : correction via chatDirect -> passage auto en .debriefer + micro-exercice d'ouverture + réponse live
        fake.chatReply = """
        {
          "indicativeScore": 14.0,
          "whatWorked": ["Bonne tension initiale sur les limites du langage"],
          "whatToFix": ["Ajoute un exemple littéraire analysé dans ton II"],
          "stepByStepWalkthrough": "Très bonne progression sur la problématisation.",
          "nextMethodStep": "Toujours expliciter le lien entre ton exemple et la tension.",
          "prepabacComparison": "Tu mobilises bien la distinction langage ordinaire / style de la Fiche 8."
        }
        """
        let eval = await store.markActiveAtelier()
        XCTAssertEqual(eval?.indicativeScore, 14.0)
        XCTAssertEqual(fake.dernierSystemPromptDirect, AtelierEngine.markingSystemPrompt, "la correction doit passer par chatDirect sans SYS_PROMPT")
        XCTAssertEqual(store.activeAtelier?.currentStep, .debriefer)
        XCTAssertEqual(store.activeAtelier?.turns(for: .debriefer).count, 1, "le micro-exercice d'ouverture doit être prêt immédiatement")

        fake.chatReply = "Exactement ! Avec Virginia Woolf, ton lien exemple-thèse gagne tout de suite en précision."
        await store.sendAtelierCoachMessage("Dans Les Vagues, Woolf montre le flux des émotions au-delà du discours ordinaire.")
        XCTAssertEqual(store.activeAtelier?.turns(for: .debriefer).count, 3)
    }

    func testAtelierSessionDecodeAncienFormatSansNouveauxChamps() throws {
        // Simule un AtelierSession sauvegardé avant v1.4 (sans currentStep, prepNotes, coachTurns, writingMode)
        let annale = AnnalesBank.allPapers(for: .hlp)[0]
        let legacyDict: [String: Any] = [
            "id": UUID().uuidString,
            "subject": "hlp",
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "skill": "problematisation",
            "exercisePart": "essai",
            "annale": try JSONSerialization.jsonObject(with: JSONEncoder().encode(annale)),
            "rappelSummary": "Rappel test",
            "prepabacPrompt": "Prompt test"
        ]
        let data = try JSONSerialization.data(withJSONObject: legacyDict)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AtelierSession.self, from: data)
        XCTAssertEqual(decoded.currentStep, .preparer)
        XCTAssertEqual(decoded.writingMode, .clavier)
        XCTAssertTrue(decoded.prepNotes.isEmpty)
        XCTAssertTrue(decoded.coachTurns.isEmpty)
    }

    func testCleanStep1BriefNettoieAncienRappelAvecMarkdownEtMargeOCR() {
        let annale = AnnalesBank.allPapers(for: .hlp)[0]
        let anchor = SkillMemoryAnchor(
            date: Date(),
            sourceTitle: "Devoir corrigé (3 pages)",
            whatWorked: "Idées de départ repérées.",
            whatSlipped: "- `[Page 1 — marge gauche, ligne 6]` → **« simple mais »**",
            agreedMethod: "Partir du paradoxe du sujet puis formuler une question tendue."
        )
        let polluted = AtelierSession(
            subject: .hlp,
            skill: .problematisation,
            exercisePart: .essai,
            annale: annale,
            memoryAnchor: anchor,
            rappelSummary: "Rappel : Ce qui t'avait freinée : - `[Page 1 — marge gauche, ligne 6]` → **« simple mais »**",
            prepabacPrompt: "Prompt"
        )
        let brief = polluted.cleanStep1Brief
        XCTAssertFalse(brief.contains("`"), "aucun backtick brut dans le brief : \(brief)")
        XCTAssertFalse(brief.contains("**"), "aucune étoile markdown dans le brief : \(brief)")
        XCTAssertFalse(brief.contains("marge gauche"), "aucun repère OCR de marge dans le brief : \(brief)")
        XCTAssertTrue(brief.contains("Devoir corrigé (3 pages)"))
        XCTAssertFalse(polluted.whyThisAtelier.isEmpty)
        XCTAssertFalse(polluted.learningOutcome.isEmpty)
        XCTAssertTrue(AtelierEngine.buildWarmupSystemPrompt(session: polluted).contains("N'A PAS le texte"))
        XCTAssertEqual(AtelierStep.debriefer.shortTitle, "Corriger")
    }

    // MARK: - Fiabilité TTS anti-coupures / anti-hallucinations & Priorité Méthode (#79)

    func testTTSNeCoupeJamaisSurReferencesLitterairesEtElimineHallucinations() {
        let reponseAvecReferences = """
        Ta problématique pose une vraie tension — bravo !

        **Références :** Rousseau et Virginia Woolf montrent comment la littérature dépasse les mots ordinaires…
        I. D'abord, la littérature éduque à l'empathie.
        II. Ensuite, le langage résiste à l'intime.

        Sources :
        - BO spécial n° 4 : https://www.education.gouv.fr/bo/
        """

        // 1. Streaming : « Références : » en milieu de réponse NE doit PAS couper la suite !
        var decoupeur = DecoupeurFluxParole()
        var segmentsStream: [String] = []
        for morceau in reponseAvecReferences.components(separatedBy: "\n") {
            segmentsStream.append(contentsOf: decoupeur.ajouter(morceau + "\n"))
        }
        segmentsStream.append(contentsOf: decoupeur.terminer())
        let jointStream = segmentsStream.joined(separator: " ")

        XCTAssertTrue(jointStream.contains("Rousseau"), "« Références : » ne doit jamais couper la lecture vocale : \(jointStream)")
        XCTAssertTrue(jointStream.contains("Première partie"), "I. doit être développé pour éviter une lecture robotique : \(jointStream)")
        XCTAssertTrue(jointStream.contains("Deuxième partie"), "II. doit être développé : \(jointStream)")
        XCTAssertFalse(jointStream.contains("education.gouv"), "la section finale Sources : doit toujours rester muette")
        XCTAssertFalse(jointStream.contains("…"), "aucune ellipse nue « … » ne doit être envoyée à Voxtral")
        XCTAssertFalse(jointStream.contains("—"), "aucun tiret cadratin nu ne doit être envoyé à Voxtral")

        // 2. Chaque segment TTS doit se terminer par une ponctuation finale propre (anti-hallucination de fin)
        let segments = texteParlable(reponseAvecReferences)
        XCTAssertFalse(segments.isEmpty)
        for seg in segments {
            XCTAssertTrue(".!?".contains(seg.last!), "chaque segment TTS doit avoir une ponctuation finale nette : \(seg)")
        }

        // 3. Rejet des micro-fragments purement ponctués
        XCTAssertNil(preparerSegmentPourTTS("…"))
        XCTAssertNil(preparerSegmentPourTTS("—"))
        XCTAssertNil(preparerSegmentPourTTS("1."))
    }

    func testPromptsIntegrentPrioriteMethodeEtProblematisationOfficielle() {
        XCTAssertTrue(SYS_PROMPT.contains("PROBLÉMATISER"), "SYS_PROMPT HLP doit prioriser la problématisation")
        XCTAssertTrue(SYS_PROMPT.contains("5 piliers officiels"))
        XCTAssertTrue(SYS_PROMPT.contains("micro-exercice"))

        XCTAssertTrue(SYS_PROMPT_PHILO.contains("PROBLÉMATISER"), "SYS_PROMPT_PHILO doit prioriser la problématisation")
        XCTAssertTrue(SYS_PROMPT_PHILO.contains("5 piliers officiels"))
        XCTAssertTrue(SYS_PROMPT_PHILO.contains("repères officiels"))

        let profile = SkillMasteryProfile.empty()
        XCTAssertTrue(profile.promptSummaryForCoach.contains("Problématisation"), "le radar doit rappeler la vigilance Problématisation tant qu'elle n'est pas Solide")
    }

    // MARK: - Décodage audio MP3/WAV → PCM 24 kHz mono & pipeline séquentiel (#82)

    func testDecodeAudioToPCM24kMonoResampleWAVProprementEtIgnoreOctetsInvalides() throws {
        // 1. Génère un vrai fichier WAV 44,1 kHz stéréo de 0,2 s (sinusoïde 440 Hz)
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("coachhlp-test-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44_100, channels: 2, interleaved: false)!
        let frameCount: AVAudioFrameCount = 8_820 // 0,2 s à 44,1 kHz
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let ch0 = buffer.floatChannelData![0]
        let ch1 = buffer.floatChannelData![1]
        for i in 0..<Int(frameCount) {
            let s = Float(sin(2.0 * Double.pi * 440.0 * Double(i) / 44_100.0)) * 0.4
            ch0[i] = s
            ch1[i] = s
        }
        do {
            let file = try AVAudioFile(forWriting: tmpURL, settings: format.settings)
            try file.write(from: buffer)
        }

        let wavData = try Data(contentsOf: tmpURL)
        let decoded = try XCTUnwrap(SpeechService.decodeAudioToPCM24kMono(wavData))
        // 0,2 s à 24 kHz = 4 800 échantillons (tolérance de rééchantillonnage ±300)
        XCTAssertGreaterThan(decoded.count, 4_500)
        XCTAssertLessThan(decoded.count, 5_100)
        XCTAssertTrue(decoded.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
        XCTAssertGreaterThan(decoded.map { abs($0) }.max() ?? 0, 0.1)

        // 2. Des octets factices ou trop courts renvoient nil proprement (repli AVAudioPlayer)
        XCTAssertNil(SpeechService.decodeAudioToPCM24kMono(Data("fake-mp3".utf8)))
        XCTAssertNil(SpeechService.decodeAudioToPCM24kMono(Data(repeating: 0xAB, count: 256)))
    }

    // MARK: - Lecture fiable de la note (/20), transition 15/20 (+ bonus 16–19) & zoom en-tête (#83)

    func testExtractionNoteSupporteLaTeXQuartsDePointEtIgnoreLesObjectifs() {
        XCTAssertEqual(extractGradeOutOf20(from: "Note détectée : **11,5/20**") ?? -1, 11.5, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "Note détectée : 10,5") ?? -1, 10.5, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: #"Note du devoir : $\frac{11,5}{20}$"#) ?? -1, 11.5, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: #"\frac{12}{20}"#) ?? -1, 12.0, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "Copie notée 11,25/20 par le professeur") ?? -1, 11.25, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "J'ai eu 12 sur 20 à mon essai") ?? -1, 12.0, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "Objectif 15/20 — Note détectée : 11/20") ?? -1, 11.0, accuracy: 0.001)
        XCTAssertEqual(extractGradeOutOf20(from: "Pourquoi tu as eu 10,5/20 plutôt que 15/20") ?? -1, 10.5, accuracy: 0.001)

        // Ne doit JAMAIS confondre la note cible avec la note obtenue, ni lire un /10 comme /20
        XCTAssertNil(extractGradeOutOf20(from: "Aide-moi à viser 15/20 sur ce devoir"))
        XCTAssertNil(extractGradeOutOf20(from: "Objectif 15/20, puis entre 16 et 19/20"))
        XCTAssertNil(extractGradeOutOf20(from: "Note : 5/10 sur la première partie"))

        XCTAssertEqual(formatGradeOutOf20(11.0), "11/20")
        XCTAssertEqual(formatGradeOutOf20(11.5), "11,5/20")
        XCTAssertEqual(formatGradeOutOf20(11.25), "11,25/20")
    }

    func testDocumentPackagerGenereZoomEnTetePage1Uniquement() {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        func pngData(width: Int, height: Int) -> Data {
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.setFillColor(red: 0.9, green: 0.9, blue: 0.95, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let img = ctx.makeImage()!
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            return data as Data
        }
        let p1 = pngData(width: 1600, height: 2200)
        let p2 = pngData(width: 1600, height: 2200)
        let doc = DocumentPackager.packageRawItems([("Page 1", p1), ("Page 2", p2)])!
        let inputs = DocumentPackager.visionPageInputs(from: doc)
        XCTAssertEqual(inputs.count, 2)
        XCTAssertNotNil(inputs[0].topHeaderJPEG, "La Page 1 doit inclure un zoom couleur sur l'en-tête supérieur pour lire la note (#83)")
        XCTAssertNil(inputs[1].topHeaderJPEG, "Les pages suivantes n'ajoutent pas de crop en-tête superflu")
    }

    @MainActor
    func testSendHomeworkInjecteTransitionNote15EtCompleteNoteAuTourSuivant() async {
        let fake = FakeCoachAPI()
        fake.chatReply = "Analyse complète."
        APIMode.override = fake
        defer { APIMode.override = nil }
        let store = AppStore(defaults: suite)
        store.settings.mode = "texte"

        func waitUntil(_ cond: () -> Bool) async {
            let deadline = Date().addingTimeInterval(3)
            while !cond() && Date() < deadline {
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
        }

        // 1. Devoir avec note détectée dans les annotations Vision -> injectée dans le prompt + bridge 15/20 + bonus 16-19
        let ocrWithGrade = MultiPageOCRResult(
            documentText: "Texte de la copie.",
            teacherAnnotations: "Note détectée : 11,5/20\n[Page 1 — marge gauche] → « Problématique trop plate »",
            pageCount: 2,
            engine: .mistralHybrid,
            warning: nil
        )
        store.sendHomework(userNote: "Aide-moi à viser 15/20", ocrResult: ocrWithGrade)
        await waitUntil { !(fake.derniersMessages ?? []).isEmpty && !store.chatSending }
        let capturedPrompt = fake.derniersMessages?.last?.text ?? ""
        XCTAssertEqual(store.homeworkRecords.first?.grade ?? -1, 11.5, accuracy: 0.001, "Doit ignorer « viser 15/20 » et lire la vraie note 11,5/20")
        XCTAssertTrue(capturedPrompt.contains("Pourquoi tu as eu 11,5/20 plutôt que 15/20"))
        XCTAssertTrue(capturedPrompt.contains("16–19/20"))

        // 2. Devoir sans note détectée puis note annoncée par l'élève au tour suivant -> complétion rétroactive
        store.startNewConversation()
        let ocrWithoutGrade = MultiPageOCRResult(
            documentText: "Texte de la copie sans note visible.",
            teacherAnnotations: "[Page 1 — marge gauche] → « Bonne piste »",
            pageCount: 1,
            engine: .mistralHybrid,
            warning: nil
        )
        store.sendHomework(userNote: "", ocrResult: ocrWithoutGrade)
        await waitUntil { !store.chatSending }
        XCTAssertNil(store.homeworkRecords.first?.grade)

        store.sendChat("J'ai eu 12,5 sur 20 à ce devoir.")
        await waitUntil { !store.chatSending }
        XCTAssertEqual(store.homeworkRecords.first?.grade ?? -1, 12.5, accuracy: 0.001, "La note donnée au tour suivant doit mettre à jour le HomeworkRecord (#83)")
    }

    func testLecteurDedieNoteManuscriteCropsNatifJSONEtPropagationOCR() async {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        func pngData(width: Int, height: Int) -> Data {
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let img = ctx.makeImage()!
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            return data as Data
        }

        let p1 = pngData(width: 1600, height: 2200)
        let p2 = pngData(width: 1600, height: 2200)
        let doc = DocumentPackager.packageRawItems([("Page 1", p1), ("Page 2", p2)])!

        // 1. Détecte la vraie Page 1 même quand les photos arrivent dans le désordre et produit ses 5 zooms (tiers supérieur gauche/centre/droite + 16–35 % + vue entière) (#88)
        let crops = DocumentPackager.gradeBoxCrops(from: doc, pageDrafts: ["Page 2 sur 4", "Page 1 sur 4 DST de HLP"])
        XCTAssertEqual(crops.count, 5)
        XCTAssertTrue(crops[0].label.contains("Photo 2") && crops[0].label.contains("tiers supérieur gauche"), "La vraie Page 1 (Photo 2) doit être prioritaire : \(crops[0].label)")
        XCTAssertTrue(crops[1].label.contains("Photo 2") && crops[1].label.contains("tiers supérieur centre"))
        XCTAssertTrue(crops[2].label.contains("Photo 2") && crops[2].label.contains("tiers supérieur droit"))
        XCTAssertTrue(crops[3].label.contains("Photo 2") && crops[3].label.contains("16–35 %"))
        XCTAssertTrue(crops[4].label.contains("Photo 2") && crops[4].label.contains("vue entière"))
        let candidates = DocumentPackager.gradeCandidatePageIndices(for: doc, pageDrafts: ["Page 2 sur 4", "Page 1 sur 4 DST de HLP"])
        XCTAssertEqual(candidates, [1, 0])

        // 2. Parsing JSON robuste (nombre, chaîne virgule, bloc markdown, null, hors plage)
        let parsed1 = MistralClient.parseGradeReadingJSON(#"{"grade": 10.5, "raw": "10,5/20", "location": "haut-gauche page 1", "confidence": "high"}"#)
        XCTAssertEqual(parsed1?.grade ?? -1, 10.5, accuracy: 0.001)
        XCTAssertEqual(parsed1?.location, "haut-gauche page 1")

        let parsed2 = MistralClient.parseGradeReadingJSON("```json\n{\"grade\": \"11,25\", \"raw\": \"11,25/20\", \"location\": \"bas page 3\", \"confidence\": \"medium\"}\n```")
        XCTAssertEqual(parsed2?.grade ?? -1, 11.25, accuracy: 0.001)

        XCTAssertNil(MistralClient.parseGradeReadingJSON(#"{"grade": null, "raw": "", "location": "", "confidence": "none"}"#))
        XCTAssertNil(MistralClient.parseGradeReadingJSON(#"{"grade": 24, "raw": "24/20", "location": "", "confidence": "low"}"#))

        // 3. Propagation directe dans MultiPageOCRResult et en-tête des annotations Vision
        let fake = FakeCoachAPI()
        fake.ocrReply = "### Page 1\nTexte de la copie.\n\n---\n\n### Page 2\nSuite de la copie."
        fake.handwritingReply = "[Page 1 — marge gauche] → « Problématique à préciser »"
        fake.detectedGradeReply = DetectedGradeReading(grade: 10.5, raw: "10,5/20", location: "haut-droit page 1", confidence: "high")
        APIMode.override = fake
        defer { APIMode.override = nil }

        let result = await OCRService.extractDocument(doc, mode: "mistral", apiKey: "test", analyzeHandwriting: true)
        XCTAssertEqual(fake.dernierGradeCropCount, 5)
        XCTAssertEqual(result.detectedGrade ?? -1, 10.5, accuracy: 0.001)
        XCTAssertTrue(result.teacherAnnotations.contains("Note détectée : 10,5/20"))

        // 4. Vérification factuelle stricte (#85) présente dans HLP, Philo et Atelier
        XCTAssertTrue(SYS_PROMPT.contains("erreur factuelle manifeste"))
        XCTAssertTrue(SYS_PROMPT_PHILO.contains("erreur factuelle manifeste"))
        XCTAssertTrue(AtelierEngine.markingSystemPrompt.contains("erreurs factuelles manifestes"))
    }

    func testVoteMajoritaireEtZoomsCoinsPourChiffreNuDeNote() async {
        // 1. Zooms extrêmes des coins haut (gauche / centre-gauche / droite) produits par page (#89)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        func pngData(width: Int, height: Int) -> Data {
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let img = ctx.makeImage()!
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            return data as Data
        }
        let doc = DocumentPackager.packageRawItems([("Page 1", pngData(width: 1600, height: 2200))])!
        let corners = DocumentPackager.gradeCornerCropsForSinglePage(doc.pages[0], pageNumber: 1)
        XCTAssertEqual(corners.count, 3)
        XCTAssertTrue(corners[0].label.contains("coin haut gauche"), corners[0].label)
        XCTAssertTrue(corners[1].label.contains("coin haut centre-gauche"), corners[1].label)
        XCTAssertTrue(corners[2].label.contains("coin haut droite"), corners[2].label)
        XCTAssertTrue(corners.allSatisfy { !$0.jpeg.isEmpty })

        // 2. Fraction explicite vs chiffre nu
        XCTAssertTrue(OCRService.isExplicitGradeFraction("11,5/20"))
        XCTAssertTrue(OCRService.isExplicitGradeFraction("9 sur 20"))
        XCTAssertFalse(OCRService.isExplicitGradeFraction("9"))
        XCTAssertFalse(OCRService.isExplicitGradeFraction(""))

        // 3. Vote majoritaire : la majorité stricte bat une confiance isolée plus haute
        let nine = DetectedGradeReading(grade: 9, raw: "9", location: "haut-gauche page 1", confidence: "medium")
        let five = DetectedGradeReading(grade: 5, raw: "5", location: "haut-gauche page 1", confidence: "high")
        let nineHigh = DetectedGradeReading(grade: 9, raw: "9", location: "haut-gauche page 1", confidence: "high")
        XCTAssertEqual(OCRService.majorityGradeVote([five, nine, nineHigh])?.grade ?? -1, 9.0, accuracy: 0.001, "9 gagne 2 à 1 malgré le « high » isolé de 5 (#89)")
        XCTAssertEqual(OCRService.majorityGradeVote([nine])?.grade ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(OCRService.majorityGradeVote([five])?.grade ?? -1, 5.0, accuracy: 0.001)
        XCTAssertEqual(OCRService.majorityGradeVote([five, nine])?.grade ?? -1, 5.0, accuracy: 0.001, "À défaut de majorité stricte, la confiance la plus haute l'emporte")
        XCTAssertNil(OCRService.majorityGradeVote([]))

        let fakeCrop = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let pageCrops = [(pageNumber: 1, crops: [("Photo 1 — large", fakeCrop)])]
        let cornerCrops = [(pageNumber: 1, crops: [("coin gauche", fakeCrop), ("coin droit", fakeCrop)])]

        // 4. Fraction explicite « high » -> un seul appel, sortie immédiate (pas de vote inutile)
        let fake1 = FakeCoachAPI()
        fake1.detectedGradeReplies = [DetectedGradeReading(grade: 10.5, raw: "10,5/20", location: "haut-droit", confidence: "high")]
        let r1 = await OCRService.runPerPageGradeDetection(client: fake1, perPageCrops: pageCrops, perPageCornerCrops: cornerCrops)
        XCTAssertEqual(r1?.grade ?? -1, 10.5, accuracy: 0.001)
        XCTAssertEqual(fake1.gradeCallCount, 1)

        // 5. Chiffre nu « high » trompeur (5) confirmé par zooms coins (9, 9) -> vote corrige en 9 en 3 appels
        let fake2 = FakeCoachAPI()
        fake2.detectedGradeReplies = [five, nineHigh, nine]
        let r2 = await OCRService.runPerPageGradeDetection(client: fake2, perPageCrops: pageCrops, perPageCornerCrops: cornerCrops)
        XCTAssertEqual(r2?.grade ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(fake2.gradeCallCount, 3)
        XCTAssertEqual(fake2.gradeCropCounts, [1, 2, 2], "1 lecture large + 2 lectures zooms de coins")

        // 6. Lectures coins en échec (nil) -> repli sur la lecture large de la page prioritaire
        let fake3 = FakeCoachAPI()
        fake3.detectedGradeReplies = [nine, nil, nil]
        let r3 = await OCRService.runPerPageGradeDetection(client: fake3, perPageCrops: pageCrops, perPageCornerCrops: cornerCrops)
        XCTAssertEqual(r3?.grade ?? -1, 9.0, accuracy: 0.001)
    }

    func testMigrationLarge4EtVerrouillageFrancaisVoxtral() throws {
        // 1. Toute préférence sauvegardée sur mistral-medium-latest ou voice_592 migre automatiquement (#86 / #87)
        let oldJSON = Data(#"{"model":"mistral-medium-latest","voxtralVoice":"voice_592","tts":"voxtral","mode":"vocal"}"#.utf8)
        let decoded = try JSONDecoder().decode(Settings.self, from: oldJSON)
        XCTAssertEqual(decoded.model, "mistral-large-4-0")
        XCTAssertEqual(decoded.voxtralVoice, "fr_marie_neutral")

        // 2. Nettoyage vocal anti-dérive anglaise : zéro émoji, OCR/PDF/feedback francisés, plages /20 fluides
        let brut = "⚠️ Note absente de l'OCR ! Pour viser 16-19/20, regarde ton feedback dans le PDF."
        let propre = nettoyerPourLaVoix(brut)
        XCTAssertFalse(propre.contains("⚠️"))
        XCTAssertFalse(propre.contains("OCR"))
        XCTAssertFalse(propre.contains("PDF"))
        XCTAssertFalse(propre.lowercased().contains("feedback"))
        XCTAssertTrue(propre.contains("la lecture de la copie"), "l'OCR doit être lu en français : \(propre)")
        XCTAssertTrue(propre.contains("16 à 19 sur 20"), "16-19/20 doit être lu en français : \(propre)")

        // 3. Audit TTS complet (#88) : bloc citation (`> - ...`), demi-cadratin `16–19/20`, plages d'années, filets `---`, `&`, `(?)`, `_italique_`, `[illisible]`
        let encadre = """
        ### Pourquoi tu as eu 9/20 plutôt que 15/20

        > Attention — erreurs factuelles à corriger tout de suite :
        > - **Bel Ami** n'est pas d'**Émile Zola** mais de **Guy de Maupassant** (1885).
        > - **L'Encyclopédie** n'est pas de **Descartes** mais de **Diderot et D'Alembert** (1751-1772).

        ---

        > Bonus 16–19/20 : travaille _Cours & entraînement_ (~15 min) sans [illisible] (?) ni #1.
        """
        let propreEncadre = nettoyerPourLaVoix(encadre)
        XCTAssertFalse(propreEncadre.contains(">"), "Aucun chevron Markdown ne doit atteindre Voxtral : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains(" - "), "Aucune puce imbriquée ne doit atteindre Voxtral : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains("---"), "Aucun filet horizontal ne doit atteindre Voxtral : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains("&"), "L'esperluette doit être lue « et » : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains("(?)"), "(?) ne doit jamais atteindre Voxtral : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains("["), "Aucun crochet ne doit atteindre Voxtral : \(propreEncadre)")
        XCTAssertFalse(propreEncadre.contains("#"), "Aucun # ne doit atteindre Voxtral : \(propreEncadre)")
        XCTAssertTrue(propreEncadre.contains("9 sur 20"), "got: \(propreEncadre)")
        XCTAssertTrue(propreEncadre.contains("16 à 19 sur 20"), "Le demi-cadratin 16–19/20 doit devenir « 16 à 19 sur 20 » : \(propreEncadre)")
        XCTAssertTrue(propreEncadre.contains("1751 à 1772"), "Les plages d'années doivent être lues « à » : \(propreEncadre)")
        XCTAssertTrue(propreEncadre.contains("Cours et entraînement"), "got: \(propreEncadre)")
        XCTAssertTrue(propreEncadre.contains("environ 15 minutes"), "got: \(propreEncadre)")
    }

    func testMarkdownBlockParserTransformeUnMurDeTexteEnSectionsEtEncadres() {
        let wallOfText = """
        Ce qui fonctionne déjà bien
        Ta référence à Platon dans la République est juste.
        Annotations clés de ton professeur
        Il note « pas de problème philosophique ».
        Pourquoi ta copie n'est pas encore à 15/20
        Attention, erreurs factuelles à corriger tout de suite : Gargantua est de Rabelais, pas de Flaubert. Et pour dépasser 15/20 (16-19/20), les copies d'excellence posent un paradoxe initial net.
        Priorité n° 1 pour atteindre 15/20
        Travaille la problématisation page 74.
        Souhaites-tu que j'aille plus dans le détail ?
        """
        let blocks = MarkdownBlockParser.parse(wallOfText)
        let headings = blocks.compactMap { block -> String? in
            if case .heading(_, _, let t) = block { return t }
            return nil
        }
        XCTAssertEqual(headings.count, 4, "Les 4 titres de section doivent être promus même sans '#' ni ligne vide : \(headings)")
        let callouts = blocks.compactMap { block -> String? in
            if case .blockquote(_, let q) = block { return q }
            return nil
        }
        XCTAssertEqual(callouts.count, 2, "L'alerte erreurs factuelles et le bonus 16-19/20 doivent devenir 2 encadrés distincts : \(callouts)")
    }

    @MainActor
    func testDepartageNoteDistinctEtCorrectionManuelleRapide() async {
        // 1. Payload de départage distinct (2 coins naturels + vue entière) (#90)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil, width: 1600, height: 2200, bitsPerComponent: 8, bytesPerRow: 1600 * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 2200))
        let img = ctx.makeImage()!
        let pngData = NSMutableData()
        let dest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        let doc = DocumentPackager.packageRawItems([("Page 1", pngData as Data)])!

        let tieCrops = DocumentPackager.gradeTieBreakerCropsForSinglePage(doc.pages[0], pageNumber: 1)
        XCTAssertEqual(tieCrops.count, 3)
        XCTAssertTrue(tieCrops[0].label.contains("départage coin haut gauche"), tieCrops[0].label)
        XCTAssertTrue(tieCrops[1].label.contains("départage coin haut droite"), tieCrops[1].label)
        XCTAssertTrue(tieCrops[2].label.contains("vue entière"), tieCrops[2].label)

        // 2. Vote non biaisé : large=9 vs coins=8 -> le 3e appel utilise le payload de départage distinct (3 images), PAS coins (2 images)
        let fakeCrop = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let wideCrops = [(pageNumber: 1, crops: [("large", fakeCrop)])]
        let cornerCrops = [(pageNumber: 1, crops: [("coin G", fakeCrop), ("coin D", fakeCrop)])]
        let tieBreakerCrops = [(pageNumber: 1, crops: [("tie G", fakeCrop), ("tie D", fakeCrop), ("tie full", fakeCrop)])]
        let fakeVote = FakeCoachAPI()
        fakeVote.detectedGradeReplies = [
            DetectedGradeReading(grade: 9, raw: "9", location: "haut-gauche", confidence: "high"),
            DetectedGradeReading(grade: 8, raw: "8", location: "haut-gauche", confidence: "high"),
            DetectedGradeReading(grade: 9, raw: "9", location: "haut-gauche", confidence: "high")
        ]
        let winner = await OCRService.runPerPageGradeDetection(
            client: fakeVote,
            perPageCrops: wideCrops,
            perPageCornerCrops: cornerCrops,
            perPageTieBreakerCrops: tieBreakerCrops
        )
        XCTAssertEqual(winner?.grade ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(fakeVote.gradeCropCounts, [1, 2, 3], "Le 3e avis doit utiliser le payload de départage distinct (3 images)")

        // 3. Parsing de la note saisie manuellement (optionnel)
        XCTAssertEqual(parseManualGradeInput("9") ?? -1, 9.0, accuracy: 0.001)
        XCTAssertEqual(parseManualGradeInput("11,5") ?? -1, 11.5, accuracy: 0.001)
        XCTAssertEqual(parseManualGradeInput("13.25/20") ?? -1, 13.25, accuracy: 0.001)
        XCTAssertEqual(parseManualGradeInput("14 sur 20") ?? -1, 14.0, accuracy: 0.001)
        XCTAssertNil(parseManualGradeInput(""))
        XCTAssertNil(parseManualGradeInput("25"))
        XCTAssertNil(parseManualGradeInput("-2"))
        XCTAssertNil(parseManualGradeInput("abc"))

        // 4. Note manuelle avant envoi : court-circuite la détection Vision et enregistre directement 9/20
        let suite = "coachHLP.tests.manualGrade.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let fakeAPI = FakeCoachAPI()
        fakeAPI.ocrReply = "Texte de copie de test."
        fakeAPI.handwritingReply = "Simple reprise du sujet."
        fakeAPI.detectedGradeReply = DetectedGradeReading(grade: 5, raw: "5", location: "haut-gauche", confidence: "high")
        fakeAPI.chatReply = "Analyse calée sur 9/20."
        APIMode.override = fakeAPI
        defer {
            APIMode.override = nil
            defaults.removePersistentDomain(forName: suite)
        }

        func waitUntil(_ cond: () -> Bool) async {
            let deadline = Date().addingTimeInterval(3)
            while !cond() && Date() < deadline {
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
        }

        let store = AppStore(defaults: defaults)
        store.settings.mode = "texte"
        store.pendingHomeworkPages = doc.pages
        store.pendingHomeworkGradeText = "9"
        let sent = await store.submitPendingHomework(userNote: "")
        XCTAssertTrue(sent)
        await waitUntil { !store.chatSending }
        XCTAssertEqual(fakeAPI.gradeCallCount, 0, "La détection Vision de note doit être ignorée quand l'élève a saisi sa note")
        XCTAssertEqual(store.homeworkRecords.first?.grade ?? -1, 9.0, accuracy: 0.001)
        XCTAssertTrue(store.pendingHomeworkGradeText.isEmpty)
        XCTAssertTrue((fakeAPI.derniersMessages ?? []).contains { $0.text.contains("Note relevée sur la copie : 9/20") })

        // 5. Correction rapide en 1 clic (pastille « Corriger la note »)
        store.correctLatestHomeworkGrade(10.5)
        await waitUntil { !store.chatSending }
        XCTAssertEqual(store.homeworkRecords.first?.grade ?? -1, 10.5, accuracy: 0.001)
        XCTAssertEqual(store.activeToast?.title, "Note mise à jour : 10,5/20")
        XCTAssertTrue(fakeAPI.derniersMessages?.last?.text.contains("10,5/20") ?? false)
    }
}
