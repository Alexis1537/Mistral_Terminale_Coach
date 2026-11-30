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
}
