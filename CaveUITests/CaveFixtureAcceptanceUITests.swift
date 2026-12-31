import XCTest

@MainActor
final class CaveFixtureAcceptanceUITests: XCTestCase {
    // A wait ends as soon as the thing is there. A hosted machine has needed four seconds for a single look, so five were too few.
    private let patience: TimeInterval = 30

    func testAllNativeFixtures() {
        let cases = [
            ("Measured", "Measured. 21 °C", false),
            ("Measured zero", "Measured. 0 °C", false),
            ("Estimated", "Estimated. 21 °C", false),
            ("Missing", "Missing. Not reported", false),
            ("Unsupported", "Unsupported. Not supported", false),
            ("Contradictory", "Conflicting readings. Value withheld", false),
            ("Expired", "Missing. Not reported", true)
        ]
        let app = XCUIApplication(bundleIdentifier: "cave.fixtures.Cave")
        app.launch()
        XCTAssertTrue(app.navigationBars["Cave Fixtures"].firstMatch.waitForExistence(timeout: patience))
        let picker = app.descendants(matching: .any)["fixture-scenario"].firstMatch
        guard picker.waitForExistence(timeout: patience) else {
            XCTFail("Fixture picker missing; snapshot may have been rejected"); return
        }
        let heading = app.staticTexts["Native room fixture"].firstMatch
        let temperature = app.descendants(matching: .any).matching(NSPredicate(format:"label == %@","Temperature")).firstMatch
        let freshness = app.descendants(matching: .any).matching(NSPredicate(format:"label == %@","Data freshness")).firstMatch
        for (index, scenario) in cases.enumerated() {
            if index != 0 {
                picker.tap()
                let option = app.buttons[scenario.0].firstMatch
                guard option.waitForExistence(timeout: patience) else {
                    XCTFail("Missing picker option: \(scenario.0)"); return
                }
                option.tap()
            }
            guard heading.waitForExistence(timeout: patience), temperature.waitForExistence(timeout: patience) else {
                XCTFail("No validated fixture for \(scenario.0)"); return
            }
            XCTAssertFalse(app.descendants(matching:.any)["fixture-rejected"].exists)
            assertValue(scenario.1, of:temperature, scenario:scenario.0)
            if scenario.2 {
                guard freshness.waitForExistence(timeout: patience) else { XCTFail("Missing stale-data banner"); return }
                assertValue("Stale data — values may be out of date.", of:freshness, scenario:scenario.0)
            } else {
                XCTAssertFalse(freshness.exists, "Unexpected stale-data banner for \(scenario.0)")
            }
        }
        XCTAssertEqual(app.switches.count, 0)
        XCTAssertEqual(app.textFields.count, 0)
    }
    private func assertValue(_ expected:String, of element:XCUIElement, scenario:String) {
        let predicate = NSPredicate(format:"value == %@", expected)
        let updated = expectation(for:predicate,evaluatedWith:element)
        wait(for:[updated],timeout:patience)
        XCTAssertEqual(element.value as? String,expected,"Incorrect accessible value for \(scenario)")
    }
}
