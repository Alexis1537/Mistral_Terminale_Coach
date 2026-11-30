import XCTest
#if canImport(XCUIAutomation)
import XCUIAutomation
#endif

final class CoachHLPUITests: XCTestCase {

    // Les 9 onglets de l'app (labels exacts de l'enum Onglet).
    private let onglets = [
        "Session", "Coach", "Analyser un devoir", "Carnet de bord",
        "Planning", "Méthode", "Manuels & photos", "Ressources", "Réglages"
    ]

    func testLaListeRacineAfficheTousLesOnglets() throws {
        let app = XCUIApplication()
        app.launch()
        ramenerListeRacine(app)
        XCTAssertTrue(app.navigationBars["Coach HLP — Terminale"].waitForExistence(timeout: 10))
        for titre in onglets {
            XCTAssertTrue(
                app.staticTexts[titre].firstMatch.waitForExistence(timeout: 5),
                "Onglet « \(titre) » introuvable dans la liste racine"
            )
        }
    }

    // F11 : au premier lancement sans planning enregistré, l'app ouvre le Planning
    // automatiquement. Ce petit utilitaire ramène la vue à la liste racine quoi qu'il arrive.
    private func ramenerListeRacine(_ app: XCUIApplication) {
        let boutonRetour = app.navigationBars.buttons.firstMatch
        if boutonRetour.waitForExistence(timeout: 5) {
            boutonRetour.tap()
        }
    }

    func testNavigationAllerRetourEnPile() throws {
        let app = XCUIApplication()
        app.launch()
        ramenerListeRacine(app)
        XCTAssertTrue(app.staticTexts["Coach"].firstMatch.waitForExistence(timeout: 10))

        app.staticTexts["Coach"].firstMatch.tap()
        // Après le tap, la pile affiche un bouton retour dans la barre de navigation.
        XCTAssertTrue(app.navigationBars.buttons.count > 0, "pas de bouton retour après navigation vers Coach")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Session"].firstMatch.waitForExistence(timeout: 5),
            "le retour à la liste racine a échoué"
        )
    }

    // F12 — récompense de fin de bloc (issue #14) : la vue s'ouvre avec l'argument
    // de lancement dédié (on ne fait pas attendre 45 minutes au test).
    func testLaRecompenseDeFinDeBlocAfficheLaMascotteEtSeFerme() throws {
        let app = XCUIApplication()
        app.launchArguments += ["UITEST_RECOMPENSE"]
        app.launch()

        let fermer = app.buttons["recompense.fermer"]
        XCTAssertTrue(fermer.waitForExistence(timeout: 10), "bouton « Retour à la session » introuvable")
        XCTAssertTrue(app.staticTexts["Bloc terminé !"].exists, "titre de la récompense absent")
        XCTAssertTrue(
            app.descendants(matching: .any)["recompense.mascotte"].firstMatch.exists,
            "mascotte du chat absente de la vue récompense"
        )

        fermer.tap()
        let disparue = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: fermer
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [disparue], timeout: 5), .completed,
            "la récompense ne se ferme pas"
        )
        XCTAssertTrue(
            app.staticTexts["Bonjour, rêveuse !"].waitForExistence(timeout: 5),
            "fermer la récompense ne ramène pas à l'onglet Session"
        )
    }

    // --- Vérification des interactions, API fictive (brief #33, ticket #36) ---

    private func lancerAvecAPIFictive() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["COACHHLP_FAKE_API"] = "1"
        app.launchArguments.append("-uitest-onboarding-done") // F11 : pas d'onboarding pendant les tests
        app.launch()
        return app
    }

    private func allerA(_ onglet: String, app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts[onglet].firstMatch.waitForExistence(timeout: 10), "onglet « \(onglet) » introuvable")
        app.staticTexts[onglet].firstMatch.tap()
    }

    private func aucuneErreur(_ app: XCUIApplication, _ message: String) {
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Erreur'")).firstMatch.exists,
            message
        )
    }

    // --- Tests restaurés après merge (brief #33 + voix #42) ---

    func testCoachEnvoyerProduitUneReponseSansErreur() throws {
        let app = lancerAvecAPIFictive()
        allerA("Coach", app: app)
        let champ = app.textViews.firstMatch
        XCTAssertTrue(champ.waitForExistence(timeout: 5), "le champ de saisie du chat doit exister")
        champ.tap()
        champ.typeText("Bonjour")
        app.buttons["Envoyer"].tap()
        XCTAssertTrue(
            app.staticTexts["Réponse fictive du coach (test)."].waitForExistence(timeout: 10),
            "la réponse du coach doit apparaître dans le chat"
        )
        aucuneErreur(app, "aucune bannière d'erreur ne doit apparaître après Envoyer")
    }

    func testCoachPuceQuizEnvoieLePromptSansErreur() throws {
        let app = lancerAvecAPIFictive()
        allerA("Coach", app: app)
        XCTAssertTrue(app.buttons["Fais-moi un quiz"].waitForExistence(timeout: 5))
        app.buttons["Fais-moi un quiz"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Mode quiz'")).firstMatch.waitForExistence(timeout: 10),
            "le prompt du quiz doit apparaître comme message envoyé"
        )
        XCTAssertTrue(app.staticTexts["Réponse fictive du coach (test)."].waitForExistence(timeout: 10))
        aucuneErreur(app, "aucune bannière d'erreur ne doit apparaître après la puce quiz")
    }

    func testSessionDemarrerLanceLeTimer() throws {
        let app = lancerAvecAPIFictive()
        if !app.buttons["Démarrer"].waitForExistence(timeout: 3) {
            allerA("Session", app: app)
        }
        app.buttons["Démarrer"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5), "le timer doit être en cours (bouton « Pause »)")
    }

    func testDevoirGenererLePromptRemplitLaZone() throws {
        let app = lancerAvecAPIFictive()
        allerA("Analyser un devoir", app: app)
        XCTAssertTrue(app.buttons["Générer le prompt"].waitForExistence(timeout: 5))
        app.buttons["Générer le prompt"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Analyse ce devoir'")).firstMatch.waitForExistence(timeout: 5),
            "le prompt généré doit s'afficher dans la zone d'analyse"
        )
    }

    func testCarnetToutEffacerDemandeConfirmation() throws {
        let app = lancerAvecAPIFictive()
        allerA("Carnet de bord", app: app)
        XCTAssertTrue(app.buttons["Tout effacer"].waitForExistence(timeout: 5))
        app.buttons["Tout effacer"].tap()
        XCTAssertTrue(app.buttons["Effacer"].waitForExistence(timeout: 5), "l'alerte de confirmation doit apparaître")
        app.buttons["Annuler"].tap()
        XCTAssertTrue(app.buttons["Tout effacer"].waitForExistence(timeout: 5), "après Annuler, le carnet est intact")
    }

    func testPlanningToucherUnJourOuvreLaFeuille() throws {
        let app = lancerAvecAPIFictive()
        allerA("Planning", app: app)
        let jour = app.buttons.matching(NSPredicate(format: "label CONTAINS 'LUN'")).firstMatch
        XCTAssertTrue(jour.waitForExistence(timeout: 5), "les jours de la semaine doivent être touchables")
        jour.tap()
        XCTAssertTrue(app.buttons["Enregistrer"].waitForExistence(timeout: 5), "la feuille d'édition du jour doit s'ouvrir")
    }

    func testManuelsAfficheChoisirUnePhoto() throws {
        let app = lancerAvecAPIFictive()
        allerA("Manuels & photos", app: app)
        XCTAssertTrue(app.buttons["Choisir une photo"].waitForExistence(timeout: 5), "le bouton d'import photo doit exister")
    }

    func testRessourcesAfficheLesSourcesEtLeursLiens() throws {
        let app = lancerAvecAPIFictive()
        allerA("Ressources", app: app)
        XCTAssertTrue(app.staticTexts["Ressources ouvertes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.links.firstMatch.waitForExistence(timeout: 5), "les liens des sources doivent être présents")
    }

    func testCoachConversationVocaleToggleDemarreEtArrete() throws {
        // Brief #38 / ticket #41 : le toggle démarre la boucle (source fictive avec
        // COACHHLP_FAKE_API=1), un énoncé simulé part dans le chat, la réponse fictive
        // arrive, le second tap arrête la boucle.
        let app = lancerAvecAPIFictive()
        allerA("Coach", app: app)
        let toggle = app.buttons["voiceToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "le bouton « Conversation vocale » doit exister dans l'onglet Coach")

        toggle.tap()
        let indicateur = app.descendants(matching: .any).matching(identifier: "voiceState").firstMatch
        XCTAssertTrue(indicateur.waitForExistence(timeout: 5), "l'indicateur d'état (listening/thinking/speaking) doit apparaître après le premier tap")
        XCTAssertTrue(
            app.staticTexts["Bonjour coach"].firstMatch.waitForExistence(timeout: 10),
            "l'énoncé simulé doit apparaître dans le log de chat"
        )
        XCTAssertTrue(
            app.staticTexts["Réponse fictive du coach (test)."].firstMatch.waitForExistence(timeout: 10),
            "la réponse du coach doit apparaître dans le log de chat"
        )
        aucuneErreur(app, "aucune bannière d'erreur ne doit apparaître pendant la conversation vocale fictive")

        app.buttons["voiceToggle"].tap()
        XCTAssertFalse(
            indicateur.waitForExistence(timeout: 3),
            "l'indicateur d'état doit disparaître après le second tap (boucle arrêtée)"
        )
    }

    func testReglagesVerifierLaCleRenvoieValide() throws {
        let app = lancerAvecAPIFictive()
        allerA("Réglages", app: app)
        let champ = app.secureTextFields.firstMatch
        XCTAssertTrue(champ.waitForExistence(timeout: 5), "le champ de clé API doit exister")
        champ.tap()
        champ.typeText("sk-test-fictif")
        app.buttons["Vérifier la clé"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Clé valide'")).firstMatch.waitForExistence(timeout: 10),
            "la vérification de la clé doit répondre « Clé valide » (API fictive)"
        )
    }
}
