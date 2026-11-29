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
        XCTAssertTrue(app.navigationBars["Coach HLP — Terminale"].waitForExistence(timeout: 10))
        for titre in onglets {
            XCTAssertTrue(
                app.staticTexts[titre].firstMatch.waitForExistence(timeout: 5),
                "Onglet « \(titre) » introuvable dans la liste racine"
            )
        }
    }

    func testNavigationAllerRetourEnPile() throws {
        let app = XCUIApplication()
        app.launch()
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
}
