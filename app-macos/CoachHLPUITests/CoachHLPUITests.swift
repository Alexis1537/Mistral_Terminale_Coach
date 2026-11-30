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
}
