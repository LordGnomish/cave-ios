import CryptoKit
import UIKit
import XCTest

/// Looks at the invented home on the screen, as somebody does who uses the app.
@MainActor
final class InventedHomeUITests: XCTestCase {
    private lazy var app = XCUIApplication()

    func testTilesOfTheHome() throws {
        app.launchArguments = ["-AppleLanguages", "(tr)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["7 lamba açık, 1 lambadan haber yok"].waitForExistence(timeout: 10))
        keepPicture("tr-home")
        print(app.debugDescription)
        try app.performAccessibilityAudit { issue in
            print("AUDIT", issue.auditType.rawValue, issue.compactDescription, issue.element?.label ?? "")
            return true
        }
    }

    func testWordsOfTheAppAreTheOnesOfThePanel() throws {
        app.launch()
        let file = try installed("home-words.json")
        print("INSTALLED", file.path, FileManager.default.isWritableFile(atPath: file.path))
        let sum = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(sum, "256e6af7ce036a91f5ae14ef8f4bf6b8e54e1a43ffd77be34c2a885ad936d67c")
    }

    /// A file of the app, where the simulator has put it. This test is an app too, and lies beside it.
    private func installed(_ name: String) throws -> URL {
        let apps = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("Cave.app/\(name)") }
        return try XCTUnwrap(files.first { FileManager.default.fileExists(atPath: $0.path) }, apps.path)
    }

    /// The workflow says in which folder it wants the pictures.
    private func keepPicture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let file = URL(fileURLWithPath: folder).appendingPathComponent("\(device)-\(name).png")
        XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: file))
    }
}
