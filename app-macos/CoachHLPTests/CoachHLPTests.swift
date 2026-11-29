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
