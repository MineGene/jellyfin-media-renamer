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
        XCTAssertTrue(text(app, "· 3 need attention").waitForExistence(timeout: 5))
        let matrix = text(table, "The.Matrix.1999.1080p.mkv")
        let episode = text(table, "Doctor Who (2005) S01E02.mkv")
        header(table, "New Name").click()
        XCTAssertLessThan(episode.frame.minY, matrix.frame.minY)
        header(table, "New Name").click()
        XCTAssertLessThan(matrix.frame.minY, episode.frame.minY)
        snap(app, "Sorted by New Name, descending")
        let search = app.searchFields.firstMatch
        search.click()
        search.typeText("matrix")
        XCTAssertTrue(text(app, "· 1 shown").waitForExistence(timeout: 5))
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

    @MainActor func testKeepThisCopy() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        XCTAssertTrue(text(app, "· 3 need attention").waitForExistence(timeout: 5))
        snap(app, "Needs Attention and Ready")
        text(table, "Doctor Who (2005) S01E02.mkv").click()
        let inspector = openInspector(app)
        let listed = text(inspector, "Listed")
        XCTAssertTrue(listed.waitForExistence(timeout: 5), inspector.debugDescription)
        snap(app, "Copies that can't be told apart")
        inspector.buttons["Keep This Copy"].firstMatch.click()
        XCTAssertTrue(text(app, "· 1 need attention").waitForExistence(timeout: 5))
        let other = text(table, "doctor.who.2005.s01e02.1080p.mkv")
        XCTAssertTrue(other.waitForNonExistence(timeout: 5))
        snap(app, "Kept one copy, the other set aside")
    }

    @MainActor func testReplaceWorseLibraryCopy() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        XCTAssertTrue(text(table, "Library copy is worse").waitForExistence(timeout: 5))
        text(table, "The.Matrix.1999.1080p.mkv").click()
        let inspector = openInspector(app)
        let library = text(inspector, "In Library")
        XCTAssertTrue(library.waitForExistence(timeout: 5), inspector.debugDescription)
        XCTAssertTrue(inspector.descendants(matching: .any)["keptReason"].exists)
        snap(app, "Better than the library copy")
        inspector.buttons["Replace"].click()
        XCTAssertTrue(text(app, "· 2 need attention").waitForExistence(timeout: 5))
        snap(app, "Replace chosen")
    }

    @MainActor func testApplyAndUndo() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        XCTAssertTrue(text(app, "· 3 need attention").waitForExistence(timeout: 5))
        let rose = text(table, "Doctor Who (2005) S01E01 Rose.mkv")
        app.toolbars.buttons["apply"].click()
        XCTAssertTrue(text(app, "Moved 1 file").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(rose.waitForNonExistence(timeout: 5))
        snap(app, "Applied")
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        // The item reads plain "Undo" here; its "Apply 1 File" name is checked by hand.
        edit.menuItems["undo:"].click()
        XCTAssertTrue(rose.waitForExistence(timeout: 5), "Undo did not bring the row back")
        XCTAssertTrue(text(app, "Moved 1 back").exists)
        snap(app, "Undone")
    }

    /// Empty list: small drop zone. After Apply moves everything: "Moved 1 file" with Undo.
    @MainActor func testDropZone() throws {
        let app = try launch(files: ["Doctor.Who.2005.S01E01.720p.mkv"])
        let window = app.windows.firstMatch
        let listed = window.frame.size
        app.toolbars.buttons["apply"].click()
        let zone = app.descendants(matching: .any)["dropZone"].firstMatch
        XCTAssertTrue(text(app, "Moved 1 file").waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(zone.exists, "No drop zone after Apply")
        snap(app, "Drop zone after Apply")
        let deadline = Date.now.addingTimeInterval(5)
        while window.frame.width >= listed.width, Date.now < deadline {
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        }
        XCTAssertLessThan(window.frame.width, listed.width, "Window did not shrink")
        app.buttons["undo"].firstMatch.click()
        let rose = text(app.outlines["mediaTable"], "Doctor Who (2005) S01E01 Rose.mkv")
        XCTAssertTrue(rose.waitForExistence(timeout: 5), "Undo did not bring the row back")
        app.toolbars.buttons["Clear"].click()
        XCTAssertTrue(text(app, "Drop Downloads Here").waitForExistence(timeout: 5))
        snap(app, "Drop zone after Clear")
    }

    /// Apply is a visible toolbar button and a File menu item; checkboxes decide what it moves.
    @MainActor func testApplyFollowsCheckboxes() throws {
        let app = try launch()
        let table = app.outlines["mediaTable"]
        let apply = app.toolbars.buttons["apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(apply.isHittable, "Apply is not visible in the toolbar")
        XCTAssertEqual(apply.label, "Apply")
        assertFileMenu(app, has: "Apply")
        XCTAssertTrue(text(app, "1 file ready").exists, app.debugDescription)
        let box = table.checkBoxes["tickReady"].firstMatch
        XCTAssertTrue(box.exists, table.debugDescription)
        box.click()
        XCTAssertTrue(text(app, "0 files ready").waitForExistence(timeout: 5))
        XCTAssertFalse(apply.isEnabled, "Apply is enabled with nothing ticked")
        snap(app, "Nothing ticked")
        box.click()
        XCTAssertTrue(text(app, "1 file ready").waitForExistence(timeout: 5))
        XCTAssertTrue(apply.isEnabled)
    }

    @MainActor private func assertFileMenu(_ app: XCUIApplication, has title: String) {
        let file = app.menuBars.menuBarItems["File"]
        XCTAssertTrue(file.exists, "No File menu: \(app.menuBars.firstMatch.debugDescription)")
        file.click()
        let item = file.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5), file.debugDescription)
        XCTAssertTrue(item.isEnabled, "File > \(title) is disabled")
        snap(app, "File > \(title)")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor func testDuplicatesSettings() throws {
        let app = try launch()
        app.typeKey(",", modifierFlags: .command)
        app.toolbars.buttons["Duplicates"].firstMatch.click()
        let rule = app.checkBoxes["Larger file"]
        XCTAssertTrue(rule.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.radioButtons["Leave in Place"].exists)
        snap(app, "Settings > Duplicates")
    }

    /// Launching already lists the fixture's Downloads folder, which is an auto-load folder.
    @MainActor func testAutoLoadSettings() throws {
        let app = try launch()
        app.typeKey(",", modifierFlags: .command)
        app.toolbars.buttons["General"].firstMatch.click()
        let remove = app.buttons["removeAutoLoad"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["addAutoLoad"].exists)
        snap(app, "Settings > General with an auto-load folder")
        remove.click()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
        snap(app, "Auto-load folder removed")
    }

    @MainActor func testAboutShowsTMDBAttribution() throws {
        let app = try launch()
        app.menuBars.menuBarItems["Jellyfin Media Renamer"].click()
        app.menuItems["About Jellyfin Media Renamer"].click()
        let notice = app.staticTexts.containing(NSPredicate(format: "value CONTAINS 'TMDB API'"))
            .firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), app.debugDescription)
        snap(app, "About")
    }

    @MainActor private func openInspector(_ app: XCUIApplication) -> XCUIElement {
        app.toolbars.buttons["Fix Match"].click()
        let inspector = app.descendants(matching: .any)["fixMatch"]
        XCTAssertTrue(inspector.waitForExistence(timeout: 5), "Inspector did not open")
        return inspector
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
        "doctor.who.2005.s01e02.1080p.mkv", "The.Matrix.1999.1080p.mkv|100",
        "Movies/The Matrix (1999) [tmdbid-603]/The Matrix (1999) [tmdbid-603].mkv",
    ]

    /// Launches the app on the fixture files (empty unless `|bytes`) and waits until they are
    /// matched.
    @MainActor private func launch(files: [String] = SmokeTests.files) throws -> XCUIApplication {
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
            withJSONObject: ["files": files, "tmdb": tmdb])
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

    @MainActor private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
