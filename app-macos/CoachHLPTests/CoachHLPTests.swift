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
}
