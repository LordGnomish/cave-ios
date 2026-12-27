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
        openDiagnostics(app)
        let roomPredicateTimeout: TimeInterval = 60
        let picker = app.staticTexts["fixture-scenario"].firstMatch
        guard picker.waitForExistence(timeout: 10) else {
            XCTFail("Fixture picker missing; snapshot may have been rejected"); return
        }
        let heading = app.staticTexts["Native room fixture"].firstMatch
        let freshness = app.descendants(matching:.any)["room-data-freshness"].firstMatch
        for (index, scenario) in cases.enumerated() {
            // Diagnostics opens with the first fixture already selected.
            if index > 0 {
                let target = app.buttons["fixture-select-\(index)"].firstMatch
                guard target.waitForExistence(timeout: 20) else {
                    XCTFail("Cannot select fixture: \(scenario.0)"); return
                }
                target.tap()
            }
            let scenarioSelected = expectation(for: NSPredicate(format: "label == %@", scenario.0), evaluatedWith: picker)
            wait(for: [scenarioSelected], timeout: roomPredicateTimeout)
            XCTAssertEqual(picker.label,scenario.0)
            let id = scenario.0.hasPrefix("Hue ") ? "cap-light" : "cap-temperature"
            let name = scenario.0.hasPrefix("Hue ") ? "Light" : "Temperature"
            let capability = app.descendants(matching:.any)["room-capability-\(id)"].firstMatch
            guard heading.waitForExistence(timeout: 20), capability.waitForExistence(timeout: 20) else {
                XCTFail("No validated fixture for \(scenario.0)"); return
            }
            XCTAssertFalse(app.descendants(matching:.any)["fixture-rejected"].exists)
            XCTAssertEqual(capability.label, name)
            assertValue(scenario.1, of:capability, scenario:scenario.0, timeout: roomPredicateTimeout)
            if scenario.2 {
                guard freshness.waitForExistence(timeout: 20) else { XCTFail("Missing stale-data banner"); return }
                assertValue("Stale data — values may be out of date.", of:freshness, scenario:scenario.0, timeout: roomPredicateTimeout)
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
        openDiagnostics(app)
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
    func testChargingNativeFixtures() {
        continueAfterFailure=false
        let app=XCUIApplication(bundleIdentifier:"cave.fixtures.Cave")
        app.launch()
        openDiagnostics(app)
        let link=app.descendants(matching:.any)["open-charging"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:20));link.tap()
        XCTAssertTrue(app.navigationBars["Charging"].waitForExistence(timeout:20))
        let picker=app.descendants(matching:.any)["charging-scenario"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:20))
        let rows=[("Nominal",["16 A","80 %","0 pp"]),("Idle zero limit",["0 A","80 %","0 pp"]),("Unverified charger",["Not reported","80 %","0 pp"]),("Valid zero SOC",["16 A","0 %","20 pp"]),("Missing SOC",["16 A","Not reported","Not reported"]),("Expired SOC",["16 A","Not reported","Not reported"]),("Wrong Tesla source",["16 A","Not reported","Not reported"]),("Charger fault",["Not reported","15 %","5 pp"]),("Both unknown",["Not reported","Not reported","Not reported"])]
        let ids=["allowed-current","usable-soc","reserve-deficit"]
        for (i,row) in rows.enumerated() {
            if i != 0 {
                picker.tap();let option=app.buttons[row.0].firstMatch
                XCTAssertTrue(option.waitForExistence(timeout:20));option.tap()
            }
            for (j,id) in ids.enumerated() {
                let card=app.descendants(matching:.any)["charging-card-\(id)"].firstMatch
                XCTAssertTrue(card.waitForExistence(timeout:20))
                assertValue(row.1[j],of:card,scenario:row.0)
            }
            XCTAssertFalse(app.descendants(matching:.any)["charging-rejected"].exists)
            XCTAssertEqual(app.switches.count,0)
        }
    }
    func testHemsShadowFixtures(){
        continueAfterFailure=false
        let app=XCUIApplication(bundleIdentifier:"cave.fixtures.Cave")
        app.launch()
        openDiagnostics(app)
        let link=app.descendants(matching:.any)["open-hems"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:20));link.tap()
        XCTAssertTrue(app.navigationBars["Energy plan"].waitForExistence(timeout:20))
        let picker=app.descendants(matching:.any)["hems-scenario"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:20))
        let interval=app.staticTexts["hems-interval"].firstMatch
        XCTAssertTrue(interval.waitForExistence(timeout:20));XCTAssertEqual(interval.label,"1872–2039 Wh")
        let labels=["Reserve constraint","Grid loss","Phase constraint","Manual hold","Stale observation","Writer loss"]
        for (i,name) in labels.enumerated(){
            picker.tap();let option=app.buttons[name].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout:20));option.tap()
            let denied=app.staticTexts["hems-bounds-unavailable"].firstMatch
            XCTAssertTrue(denied.waitForExistence(timeout:20));XCTAssertFalse(interval.exists)
            let status=app.staticTexts["hems-status"].firstMatch
            XCTAssertTrue(status.exists);XCTAssertEqual(status.label,i==0||i==2 ? "Physical phase or reserve constraint" : "Policy or safety precondition failed")
            XCTAssertEqual(app.switches.count,0)
        }
    }
    func testProductDashboardFirst() {
        continueAfterFailure=false
        let app=XCUIApplication(bundleIdentifier:"cave.fixtures.Cave")
        app.launch()
        XCTAssertTrue(app.descendants(matching:.any)["cave-logo"].firstMatch.waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts["Your home, in your hands"].waitForExistence(timeout:20))
        XCTAssertTrue(app.staticTexts["Local setup pending"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["energy-hero"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching:.any)["fixture-scenario"].exists)
        XCTAssertTrue(app.tabBars.buttons["Rooms"].exists)
        XCTAssertTrue(app.tabBars.buttons["Energy"].exists)
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
    }
    func testFloorPlanFromRooms() {
        continueAfterFailure=false
        let app=XCUIApplication(bundleIdentifier:"cave.fixtures.Cave");app.launch()
        let rooms=app.tabBars.buttons["Rooms"];XCTAssertTrue(rooms.waitForExistence(timeout:20));rooms.tap()
        let link=app.descendants(matching:.any)["open-floor-plan"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:20));link.tap()
        XCTAssertTrue(app.navigationBars["Digital twin"].waitForExistence(timeout:20))
        let alpha=app.buttons["twin-room-l1.alpha"].firstMatch
        XCTAssertTrue(alpha.waitForExistence(timeout:20));alpha.tap()
        let selected=app.staticTexts["twin-selected-room"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout:20));XCTAssertEqual(selected.label,"Example room Alpha")
    }
    private func openDiagnostics(_ app:XCUIApplication) {
        let settings=app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout:20));settings.tap()
        let link=app.descendants(matching:.any)["open-diagnostics"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout:20));link.tap()
        XCTAssertTrue(app.navigationBars["Diagnostics"].firstMatch.waitForExistence(timeout:20))
    }
    private func assertValue(_ expected:String, of element:XCUIElement, scenario:String, timeout: TimeInterval = 20) {
        let predicate = NSPredicate(format:"value == %@", expected)
        let updated = expectation(for:predicate,evaluatedWith:element)
        wait(for: [updated], timeout: timeout)
        XCTAssertEqual(element.value as? String,expected,"Incorrect accessible value for \(scenario)")
    }
}


