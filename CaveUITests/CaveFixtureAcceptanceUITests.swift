import XCTest

@MainActor
final class CaveFixtureAcceptanceUITests: XCTestCase {
    func testAllNativeFixtures() {
        continueAfterFailure = false
        let cases = [
            ("Measured", "Measured. 21 °C", false),
            ("Measured zero", "Measured. 0 °C", false),
            ("Estimated", "Estimated. 21 °C", false),
            ("Missing", "Missing. Not reported", false),
            ("Unsupported", "Unsupported. Not supported", false),
            ("Contradictory", "Conflicting readings. Value withheld", false),
            ("Expired", "Missing. Not reported", true),
            ("Hue On", "Measured. On", false),
            ("Hue Off", "Measured. Off", false),
            ("Hue unknown", "Missing. Not reported", false)
        ]
        let app = XCUIApplication(bundleIdentifier: "cave.fixtures.Cave")
        app.launch()
        XCTAssertTrue(app.navigationBars["Cave"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching:.any)["cave-logo"].firstMatch.waitForExistence(timeout:20))
        let picker = app.descendants(matching: .any)["fixture-scenario"].firstMatch
        guard picker.waitForExistence(timeout: 10) else {
            XCTFail("Fixture picker missing; snapshot may have been rejected"); return
        }
        let heading = app.staticTexts["Native room fixture"].firstMatch
        let freshness = app.descendants(matching:.any)["room-data-freshness"].firstMatch
        for (index, scenario) in cases.enumerated() {
            if index != 0 {
                picker.tap()
                let option = app.buttons[scenario.0].firstMatch
                guard option.waitForExistence(timeout: 20) else {
                    XCTFail("Missing picker option: \(scenario.0)"); return
                }
                option.tap()
            }
            let id = scenario.0.hasPrefix("Hue ") ? "cap-light" : "cap-temperature"
            let name = scenario.0.hasPrefix("Hue ") ? "Light" : "Temperature"
            let capability = app.descendants(matching:.any)["room-capability-\(id)"].firstMatch
            guard heading.waitForExistence(timeout: 20), capability.waitForExistence(timeout: 20) else {
                XCTFail("No validated fixture for \(scenario.0)"); return
            }
            XCTAssertFalse(app.descendants(matching:.any)["fixture-rejected"].exists)
            XCTAssertEqual(capability.label, name)
            assertValue(scenario.1, of:capability, scenario:scenario.0)
            if scenario.2 {
                guard freshness.waitForExistence(timeout: 20) else { XCTFail("Missing stale-data banner"); return }
                assertValue("Stale data — values may be out of date.", of:freshness, scenario:scenario.0)
            } else {
                XCTAssertFalse(freshness.exists, "Unexpected stale-data banner for \(scenario.0)")
            }
        }
        XCTAssertEqual(app.switches.count, 0)
        XCTAssertEqual(app.textFields.count, 0)
    }
    func testDigitalTwinSyntheticNavigation() {
        let app=XCUIApplication(bundleIdentifier:"cave.fixtures.Cave")
        app.launch()
        let link=app.descendants(matching:.any)["open-digital-twin"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:10));link.tap()
        XCTAssertTrue(app.navigationBars["Digital twin"].waitForExistence(timeout:20))
        let alpha=app.buttons["twin-room-l1.alpha"].firstMatch
        XCTAssertTrue(alpha.waitForExistence(timeout:20));alpha.tap()
        let selected=app.staticTexts["twin-selected-room"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout:20));XCTAssertEqual(selected.label,"Example room Alpha")
        XCTAssertEqual(app.switches.count,0)
        XCTAssertEqual(app.textFields.count,0)
    }
    private func assertValue(_ expected:String, of element:XCUIElement, scenario:String) {
        let predicate = NSPredicate(format:"value == %@", expected)
        let updated = expectation(for:predicate,evaluatedWith:element)
        wait(for:[updated],timeout:20)
        XCTAssertEqual(element.value as? String,expected,"Incorrect accessible value for \(scenario)")
    }
}

