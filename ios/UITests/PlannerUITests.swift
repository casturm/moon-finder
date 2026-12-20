import XCTest

final class PlannerUITests: XCTestCase {
    func testLaunchAndTimePreviewWithoutLocationPrompt() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["phase"].exists)
        let source = app.staticTexts["observer-source"]
        reveal(source, in: app)
        XCTAssertEqual(source.label, "Sample observer · Portland, Oregon")
        let timestamp = app.staticTexts["timestamp"].label
        XCTAssertTrue(app.buttons["Time controls"].isHittable)
        app.buttons["Time controls"].tap()
        let next = app.buttons["Next day"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        reveal(next, in: app)
        next.tap()
        app.buttons["Done"].tap()
        XCTAssertEqual(app.staticTexts["time-mode"].label, "Preview")
        XCTAssertNotEqual(app.staticTexts["timestamp"].label, timestamp)
        app.buttons["Now"].tap()
        XCTAssertEqual(app.staticTexts["time-mode"].label, "Live")
        XCTAssertEqual(app.staticTexts["timestamp"].label, timestamp)
    }

    func testObserverAndCompassAreAvailableFromMainScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()

        app.buttons["Observer map"].tap()
        XCTAssertTrue(app.navigationBars["Observer"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        let scrubber = app.descendants(matching: .any)["time-scrubber"]
        let initialFrame = scrubber.frame
        app.buttons["Find the Moon"].tap()
        XCTAssertTrue(app.navigationBars["Find the Moon"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Use my location"].isHittable)
        XCTAssertFalse(scrubber.isHittable)

        app.buttons["Done"].tap()
        XCTAssertTrue(scrubber.isHittable)
        XCTAssertEqual(scrubber.frame, initialFrame)
    }

    func testScrubberStaysInPlaceAcrossHorizon() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()

        let scrubber = app.descendants(matching: .any)["time-scrubber"]
        XCTAssertTrue(scrubber.isHittable)
        let horizon = app.descendants(matching: .any)["horizon-status"]
        let initiallyBelow = horizon.exists
        let initialFrame = scrubber.frame
        let start = scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 90, dy: 0))

        for _ in 0..<12 where horizon.exists == initiallyBelow {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertEqual(scrubber.frame, initialFrame)
        }
        XCTAssertNotEqual(horizon.exists, initiallyBelow)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.isHittable)
    }
}
