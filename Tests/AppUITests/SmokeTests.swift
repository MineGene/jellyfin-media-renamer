import XCTest

/// Smoke tests: launch the bundled app (`scripts/bundle.sh`) on dummy files and stored TMDB
/// responses, click through the main actions and keep a screenshot of each step.
final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor func testSortAndSearch() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        header(table, "New Name").click()
        XCTAssertTrue(text(firstRow(table), "Doctor Who (2005) S01E01 Rose.mkv").exists)
        header(table, "New Name").click()
        XCTAssertTrue(text(firstRow(table), "The Matrix (1999) [tmdbid-603].mkv").exists)
        snap(app, "Sorted by New Name, descending")
        let search = app.searchFields.firstMatch
        search.click()
        search.typeText("matrix")
        XCTAssertTrue(text(app, "· 1 shown").waitForExistence(timeout: 5))
        XCTAssertEqual(table.outlineRows.count, 1)
        snap(app, "Search")
    }

    @MainActor func testFixMatchFromContextMenu() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        text(table, "Doctor.Who.2005.S01E01.720p.mkv").rightClick()
        app.menuItems["Fix Match…"].click()
        let inspector = app.descendants(matching: .any)["fixMatch"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 5), "Fix Match… did not open")
        snap(app, "Fix Match inspector")
        inspector.buttons["Use"].firstMatch.click()
        let classic = text(table, "Doctor Who (1963) S01E01.mkv")
        XCTAssertTrue(classic.waitForExistence(timeout: 5), "Use did not re-point the show")
        snap(app, "Re-pointed to Doctor Who (1963)")
    }

    @MainActor func testCollisionsKeepThisOne() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        XCTAssertTrue(text(app, "· 3 in conflict").waitForExistence(timeout: 5))
        text(table, "Doctor Who (2005) S01E02.mkv").rightClick()
        snap(app, "Duplicate menu")
        app.menuItems["Keep This One"].click()
        XCTAssertTrue(text(app, "· 1 in conflict").waitForExistence(timeout: 5))
        XCTAssertFalse(text(table, "doctor.who.2005.s01e02.1080p.mkv").exists)
        snap(app, "Kept one duplicate")
    }

    @MainActor func testInspectorComparesDuplicates() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        XCTAssertTrue(text(app, "· 3 in conflict").waitForExistence(timeout: 5))
        text(table, "Doctor Who (2005) S01E02.mkv").click()
        app.toolbars.buttons["Fix Match"].click()
        let inspector = app.descendants(matching: .any)["fixMatch"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 5), "Inspector did not open")
        let listed = text(inspector, "Listed")
        XCTAssertTrue(listed.waitForExistence(timeout: 5), inspector.debugDescription)
        // Empty fixture files: both copies read as zero bytes ("Zero KB" or "Zero kB").
        let sizes = inspector.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Zero'"))
        XCTAssertTrue(
            sizes.element(boundBy: 1).waitForExistence(timeout: 5), inspector.debugDescription)
        snap(app, "Duplicates compared in the inspector")
    }

    @MainActor func testColumnMenuHidesColumn() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        header(table, "Detected").rightClick()
        snap(app, "Column menu")
        app.menuItems["Detected"].click()
        XCTAssertTrue(table.buttons["Detected"].waitForNonExistence(timeout: 5))
        snap(app, "Detected column hidden")
    }

    private static let files = [
        "Doctor.Who.2005.S01E01.720p.mkv", "Doctor Who (2005) S01E02.mkv",
        "doctor.who.2005.s01e02.1080p.mkv", "The.Matrix.1999.1080p.mkv",
        "Movies/The Matrix (1999) [tmdbid-603]/The Matrix (1999) [tmdbid-603].mkv",
    ]

    /// Launches the app on the fixture files and waits until they are matched.
    @MainActor private func launch() throws -> XCUIApplication {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bundle = repo.appendingPathComponent("build/Jellyfin Media Renamer.app")
        let app = XCUIApplication(url: bundle)
        let fixtures = repo.appendingPathComponent("Tests/RenamerCoreTests/Fixtures")
        let names = [
            "/3/search/tv": "tmdb-search-tv", "/3/search/movie": "tmdb-search-movie",
            "/3/tv/57243/season/1": "tmdb-season",
        ]
        let tmdb = try names.mapValues { name in
            let url = fixtures.appendingPathComponent("\(name).json")
            // No posters, so nothing reaches the network.
            let text = try String(contentsOf: url, encoding: .utf8)
                .replacing(#/"poster_path": "[^"]*"/#, with: #""poster_path": null"#)
            return try JSONSerialization.jsonObject(with: Data(text.utf8))
        }
        let fixture = try JSONSerialization.data(
            withJSONObject: ["files": Self.files, "tmdb": tmdb])
        app.launchEnvironment["JMR_FIXTURE"] = String(decoding: fixture, as: UTF8.self)
        app.launch()
        addTeardownBlock { @MainActor in app.terminate() }
        let matched = text(app.outlines["mediaTable"], "Doctor Who (2005) S01E01 Rose.mkv")
        XCTAssertTrue(matched.waitForExistence(timeout: 15), app.debugDescription)
        snap(app, "Launched")
        return app
    }

    /// Column headers report not hittable, so they are clicked by position.
    @MainActor private func header(_ table: XCUIElement, _ title: String) -> XCUICoordinate {
        table.buttons[title].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    /// Static texts show their string as value, not label.
    @MainActor private func text(_ scope: XCUIElement, _ value: String) -> XCUIElement {
        scope.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", value, value))
            .firstMatch
    }

    @MainActor private func firstRow(_ table: XCUIElement) -> XCUIElement {
        table.outlineRows.element(boundBy: 0)
    }

    @MainActor private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
