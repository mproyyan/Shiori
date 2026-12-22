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
            XCTAssertFalse(app.buttons["Import Sample Library"].exists)
        }
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["Browse Sources"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMilestone1LibraryDetailCategoriesHistoryFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory", "-ui-testing-seed-fixtures"]
        app.launch()

        let sampleCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paper Lantern Chronicles'")).firstMatch
        XCTAssertTrue(sampleCard.waitForExistence(timeout: 5))
        sampleCard.tap()

        let continueButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue' OR label == 'Start'")).firstMatch
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        continueButton.tap()

        // Tap center of the real reader canvas to reveal HUD and close button.
        let centerCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centerCoord.tap()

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

    @MainActor
    func testMilestone2ReaderNavigationAndSettingsFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory", "-ui-testing-seed-fixtures"]
        app.launch()

        let sampleCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paper Lantern Chronicles'")).firstMatch
        XCTAssertTrue(sampleCard.waitForExistence(timeout: 5))
        sampleCard.tap()

        let continueButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue' OR label == 'Start'")).firstMatch
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        continueButton.tap()

        // Reveal HUD via center tap.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let settingsButton = app.buttons["Reader Settings"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        XCTAssertTrue(app.navigationBars["Reader Settings"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        let closeButton = app.buttons["Close"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        closeButton.tap()

        XCTAssertTrue(app.navigationBars["Paper Lantern Chronicles"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMilestone5BrowseExtensionsAndReposFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 5))

        let extensionsSegment = app.segmentedControls.buttons["Extensions"]
        XCTAssertTrue(extensionsSegment.waitForExistence(timeout: 5))
        extensionsSegment.tap()
        XCTAssertTrue(app.switches["show-nsfw-toggle"].waitForExistence(timeout: 5))

        app.buttons["browse-repos-button"].tap()
        XCTAssertTrue(app.navigationBars["Extension Repositories"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No Extension Repositories"].waitForExistence(timeout: 5))

        app.buttons["add-repo-button"].tap()
        let urlField = app.textFields["repo-url-field"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://example.com/index.min.json")
        app.buttons["confirm-add-repo-button"].tap()

        XCTAssertTrue(app.alerts["Third-Party Extension Warning"].waitForExistence(timeout: 5))
        app.alerts["Third-Party Extension Warning"].buttons["Cancel"].tap()
        app.buttons["Cancel"].tap()

        // Confirm More -> Extension Repositories route also works.
        app.tabBars.buttons["More"].tap()
        app.buttons["Extension Repositories"].tap()
        XCTAssertTrue(app.navigationBars["Extension Repositories"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMilestone6BrowseGlobalSearchAndOfficialRepoQuickFillFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        app.tabBars.buttons["Browse"].tap()
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 5))

        // Open Global Search.
        app.buttons["browse-global-search-button"].tap()
        XCTAssertTrue(app.navigationBars["Global Search"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // Open Repositories -> Add -> Official Quick-Fill.
        app.buttons["browse-repos-button"].tap()
        XCTAssertTrue(app.navigationBars["Extension Repositories"].waitForExistence(timeout: 5))
        app.buttons["add-repo-button"].tap()
        let quickFill = app.buttons["use-official-repo-button"]
        XCTAssertTrue(quickFill.waitForExistence(timeout: 5))
        quickFill.tap()

        let urlField = app.textFields["repo-url-field"]
        XCTAssertEqual(urlField.value as? String, "https://mproyyan.github.io/Shiori-Extensions/index.min.json")

        app.buttons["confirm-add-repo-button"].tap()
        XCTAssertTrue(app.alerts["Third-Party Extension Warning"].waitForExistence(timeout: 5))
        app.alerts["Third-Party Extension Warning"].buttons["Cancel"].tap()
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testMilestone7UpdatesBackupTrackingAndDuplicatesNavigationFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        app.tabBars.buttons["Updates"].tap()
        XCTAssertTrue(app.navigationBars["Updates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No Recent Updates"].waitForExistence(timeout: 5))

        app.tabBars.buttons["More"].tap()
        app.buttons["Backup & Restore"].tap()
        XCTAssertTrue(app.navigationBars["Backup & Restore"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Tracking"].tap()
        XCTAssertTrue(app.navigationBars["Tracking"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["AniList"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["MyAnimeList"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Kitsu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["MangaUpdates"].waitForExistence(timeout: 5))

        app.buttons["tracker-connect-kitsu"].tap()
        XCTAssertTrue(app.navigationBars["Sign in to Kitsu"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Duplicate Finder"].tap()
        XCTAssertTrue(app.navigationBars["Duplicate Finder"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMilestone3DownloadsQueueAndStorageNavigationFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        app.tabBars.buttons["More"].tap()
        app.buttons["Downloads"].tap()
        XCTAssertTrue(app.navigationBars["Downloads"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No Downloads Queued"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Download Storage"].tap()
        XCTAssertTrue(app.navigationBars["Download Storage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No Downloaded Chapters"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMilestone9DiagnosticsScreenAndIntegrityCheckFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory"]
        app.launch()

        app.tabBars.buttons["More"].tap()
        let diagnosticsButton = app.buttons["Diagnostics"]
        if !diagnosticsButton.waitForExistence(timeout: 3) || !diagnosticsButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(diagnosticsButton.waitForExistence(timeout: 5))
        diagnosticsButton.tap()
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 5))

        let checkButton = app.buttons["Run Integrity Check"]
        XCTAssertTrue(checkButton.waitForExistence(timeout: 5))
        checkButton.tap()

        XCTAssertTrue(app.alerts["Diagnostics"].waitForExistence(timeout: 5))
        app.alerts["Diagnostics"].buttons["OK"].tap()
        let healthy = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Healthy (ok)'")).firstMatch
        XCTAssertTrue(healthy.waitForExistence(timeout: 5))
    }

    @MainActor
    func testMigrateTabAndMangaDetailMigrateFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-in-memory", "-ui-testing-seed-fixtures"]
        app.launch()

        // Browse -> Migrate segment lists library sources.
        app.tabBars.buttons["Browse"].tap()
        let migrateSegment = app.segmentedControls.buttons["Migrate"]
        XCTAssertTrue(migrateSegment.waitForExistence(timeout: 5))
        migrateSegment.tap()
        XCTAssertTrue(app.staticTexts["Library Sources"].waitForExistence(timeout: 5))

        // Library -> Manga Detail -> Migrate button opens Migrate Manga screen.
        app.tabBars.buttons["Library"].tap()
        let sampleCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paper Lantern Chronicles'")).firstMatch
        XCTAssertTrue(sampleCard.waitForExistence(timeout: 5))
        sampleCard.tap()

        let migrateButton = app.buttons["manga-detail-migrate-button"]
        XCTAssertTrue(migrateButton.waitForExistence(timeout: 5))
        migrateButton.tap()
        XCTAssertTrue(app.navigationBars["Migrate Manga"].waitForExistence(timeout: 5))
    }
}
