import XCTest

final class ShioriUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFiveTabShellNavigationSmoke() throws {
        let app = XCUIApplication()
        app.launch()

        let expectedTabs = ["Library", "Updates", "History", "Browse", "More"]
        for title in expectedTabs {
            let tabButton = app.tabBars.buttons[title]
            XCTAssertTrue(tabButton.waitForExistence(timeout: 5), "Missing tab button: \(title)")
            tabButton.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "Missing navigation title: \(title)")
        }
    }
}
