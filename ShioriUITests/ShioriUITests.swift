import XCTest

final class ShioriUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFiveTabShellNavigationSmoke() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        let expectedTabs = ["Library", "Updates", "History", "Browse", "More"]
        for title in expectedTabs {
            let tabButton = app.tabBars.buttons[title]
            XCTAssertTrue(tabButton.waitForExistence(timeout: 5), "Missing tab button: \(title)")
            tabButton.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "Missing navigation title: \(title)")
        }
    }

    @MainActor
    func testMilestone1LibraryDetailCategoriesHistoryFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        let importButton = app.buttons["Import Sample Library"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.tap()

        let sampleCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paper Lantern Chronicles'")).firstMatch
        XCTAssertTrue(sampleCard.waitForExistence(timeout: 5))
        sampleCard.tap()

        let continueButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue' OR label == 'Start'")).firstMatch
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        continueButton.tap()

        let closeButton = app.buttons["Close"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        closeButton.tap()

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Paper Lantern Chronicles"].waitForExistence(timeout: 5))

        app.tabBars.buttons["More"].tap()
        app.buttons["Categories"].tap()
        XCTAssertTrue(app.navigationBars["Categories"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Reading"].waitForExistence(timeout: 5))
    }
}
