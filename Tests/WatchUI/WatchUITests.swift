import XCTest

final class WatchUITests: XCTestCase {
    @MainActor func testWatchEntryPoints() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-notificationsOn", "NO"]
        app.launch()
        let tabs = app.tabBars.firstMatch
        let watch = tabs.buttons["Watch"]
        XCTAssertTrue(watch.waitForExistence(timeout: 20))
        watch.tap()
        let filters = app.segmentedControls.firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        tabs.buttons["Home"].tap()
        let shortcut = app.buttons["home.watch"]
        for _ in 0..<4 {
            if shortcut.isHittable { break }
            app.swipeUp()
        }
        shortcut.tap()
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        filters.buttons["All sessions"].tap()
        filters.buttons["Grands Prix"].tap()
        XCTAssertEqual(app.state, .runningForeground)
        let race = app.buttons.matching(identifier: "watch.video").firstMatch
        guard race.waitForExistence(timeout: 22) else {
            XCTAssertEqual(app.state, .runningForeground)
            throw XCTSkip("No replay listings reachable on the simulator")
        }
        race.tap()
        let toggle = app.buttons["Map"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        XCTAssertTrue(app.buttons["Hide map"].waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["Hide map"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
    }
}
