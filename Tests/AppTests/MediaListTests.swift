import Foundation
import RenamerCore
import Testing

@testable import JellyfinMediaRenamer

/// The main window's list model on dummy files and stored TMDB responses.
@MainActor
struct MediaListTests {
    @Test func sortsAndSearches() async throws {
        let (list, _) = try await loaded(Self.equal)
        let matrix = id(list, Self.matrix)
        #expect(list.rows.map(\.newName).allSatisfy { !$0.isEmpty })
        list.sortOrder = [KeyPathComparator(\Row.newName, comparator: .localizedStandard)]
        #expect(list.rows.first?.newName == "Doctor Who (2005) S01E01 Rose.mkv")
        list.sortOrder = [
            KeyPathComparator(\Row.newName, comparator: .localizedStandard, order: .reverse)
        ]
        #expect(list.rows.first?.name == "The.Matrix.1999.1080p.mkv")
        #expect(list.rows(matching: "S01E02").count == 2)
        #expect(list.rows(matching: "Rose").count == 1)
        // The movie is no better than its library copy, so it leaves the table.
        try await settle { list.setAside[matrix] != nil }
        #expect(list.rows(matching: " matrix ").isEmpty)
        #expect(list.rows(matching: "").count == 3)
    }

    @Test func autoResolvesDuplicates() async throws {
        let (list, _) = try await loaded()
        let (plain, hd, matrix) = (id(list, Self.plain), id(list, Self.hd), id(list, Self.matrix))
        try await settle {
            list.setAside[plain] != nil && list.better[matrix] != nil && list.status(hd) == .ready
        }
        #expect(list.setAside[plain] == Kept(url: hd, reason: "Larger file"))
        #expect(list.status(plain) == .setAside)
        #expect(list.status(hd) == .ready)
        #expect(list.copies(of: plain) == [hd, plain])
        #expect(list.kept(among: plain)?.url == hd)
        #expect(list.status(matrix) == .attention("Library copy is worse"))
        // Replace: the incoming copy goes ahead; Apply handles the library copy.
        list.keep(matrix, among: list.copies(of: matrix))
        #expect(list.status(matrix) == .ready)
        #expect(list.replacing == [matrix])
        // Keep This Copy overrides the pick and survives a settings change.
        list.keep(plain, among: list.copies(of: hd))
        list.preferences.maxHeight = 720
        try await settle { list.status(plain) == .ready }
        #expect(list.setAside[hd] == Kept(url: plain, reason: "Your choice", chosen: true))
    }

    @Test func equalCopiesNeedAttention() async throws {
        let (list, _) = try await loaded(Self.equal)
        let (plain, hd, matrix) = (id(list, Self.plain), id(list, Self.hd), id(list, Self.matrix))
        try await settle { list.status(plain) == .attention("Copies can't be told apart") }
        #expect(list.status(hd) == .attention("Copies can't be told apart"))
        // A copy no better than the library one is set aside.
        try await settle { list.setAside[matrix]?.reason == "Not better" }
        #expect(!list.canKeepBoth([plain]))
        #expect(list.canKeepBoth([hd]))
        list.keepBoth([hd])
        #expect(list.plannedPath(hd)?.hasSuffix("World - 1080p.mkv") == true)
        // Unlabelled copies still clash with a labelled one, so only the 1080p copy is ready.
        try await settle { list.status(hd) == .ready }
    }

    @Test func turningOffTheDecidingRuleAsks() async throws {
        let (list, _) = try await loaded()
        let (plain, matrix) = (id(list, Self.plain), id(list, Self.matrix))
        try await settle { list.setAside[plain] != nil && list.better[matrix] != nil }
        list.preferences.rules[CopyRule.allCases.count - 1].enabled = false
        try await settle { list.status(plain) == .attention("Copies can't be told apart") }
        try await settle { list.setAside[matrix] != nil }
    }

    @Test func repointsWholeShow() async throws {
        let (list, fixture) = try await loaded()
        let ids = Set(list.rows.filter { $0.name.hasPrefix("Doctor.Who") }.map(\.id))
        let group = try #require(list.group(of: ids))
        #expect(group.items.count == 3)
        let classic = try #require(group.current?.alternatives.first)
        #expect(classic.tmdbID == 121)
        list.repoint(group, to: classic, movies: fixture.movies, shows: fixture.shows)
        try await settle {
            list.matching == 0 && list.rows.count { $0.newName.hasPrefix("Doctor Who (1963)") } == 3
        }
        #expect(list.group(of: ids)?.current?.alternatives.map(\.tmdbID) == [57243])
        #expect(list.rows.contains { $0.newName == "Doctor Who (1963) S01E01.mkv" })
    }

    @Test func comparesCopies() async throws {
        let (list, _) = try await loaded(Self.equal)
        let (plain, hd, matrix) = (id(list, Self.plain), id(list, Self.hd), id(list, Self.matrix))
        try await settle { list.setAside[matrix] != nil }
        #expect(list.copies(of: plain) == [plain, hd])
        let library = try #require(list.copies(of: matrix).first)
        #expect(library.lastPathComponent == "The Matrix (1999) [tmdbid-603].mkv")
        #expect(FileManager.default.fileExists(atPath: library.path))
        await list.loadDetails([matrix, library])
        #expect(list.details[library]?.size == 0)
        #expect(list.details[matrix]?.codec == nil)
        list.clear()
        #expect(list.details.isEmpty)
    }

    @Test func applyThenUndoRestoresTree() async throws {
        let (list, fixture) = try await loaded(Self.files + ["Doctor.Who.2005.S01E01.720p.en.srt"])
        let (plain, hd, matrix) = (id(list, Self.plain), id(list, Self.hd), id(list, Self.matrix))
        let rose = id(list, "Doctor.Who.2005.S01E01.720p.mkv")
        list.preferences.losers = .moveToFolder
        try await settle {
            list.setAside[plain] != nil && list.better[matrix] != nil && list.status(hd) == .ready
        }
        let duplicates = fixture.root.appending(path: "Duplicates")
        try FileManager.default.createDirectory(at: duplicates, withIntermediateDirectories: true)
        let before = tree(fixture.root)
        let target = fixture.shows.appending(path: try #require(list.plannedPath(rose)))
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        list.apply(nil, duplicates: duplicates, undoManager: undo)
        undo.endUndoGrouping()
        #expect(list.result == "Moved 2 files")
        #expect(FileManager.default.fileExists(atPath: target.path))
        let subtitle = target.deletingPathExtension().appendingPathExtension("en.srt")
        #expect(FileManager.default.fileExists(atPath: subtitle.path))
        #expect(FileManager.default.fileExists(atPath: duplicates.appending(path: Self.plain).path))
        #expect(list.rows.map(\.id) == [matrix])
        #expect(undo.undoActionName == "Apply 2 Files")

        undo.undo()
        #expect(tree(fixture.root) == before)
        #expect(list.restored == [rose, hd])
        #expect(list.status(plain) == .setAside)
        #expect(undo.redoActionName == "Apply 2 Files")

        undo.redo()
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(list.rows.map(\.id) == [matrix])
    }

    /// Same extension: the old copy goes to the Duplicates folder. Other extension: to the Trash.
    @Test(arguments: ["mkv", "mp4"]) func replaceMovesLibraryCopyAside(ext: String) async throws {
        let library = "Movies/The Matrix (1999) [tmdbid-603]/The Matrix (1999) [tmdbid-603].\(ext)"
        let files = Self.files.filter { !$0.hasPrefix("Movies/") } + [library]
        let (list, fixture) = try await loaded(files)
        let matrix = id(list, Self.matrix)
        try await settle { list.better[matrix] != nil }
        list.keep(matrix, among: list.copies(of: matrix))
        let old = fixture.root.appending(path: library)
        let target = fixture.movies.appending(path: try #require(list.plannedPath(matrix)))
        let duplicates = ext == "mkv" ? fixture.root.appending(path: "Duplicates") : nil
        if let duplicates {
            try FileManager.default.createDirectory(
                at: duplicates, withIntermediateDirectories: true)
        }
        let before = tree(fixture.root)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        list.apply([matrix], duplicates: duplicates, undoManager: undo)
        undo.endUndoGrouping()
        #expect(list.failures[matrix] == nil)
        #expect(list.result == "Moved 1 file")
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(FileManager.default.fileExists(atPath: old.path) == (ext == "mkv"))
        if let duplicates {
            let aside = duplicates.appending(path: old.lastPathComponent)
            #expect(FileManager.default.fileExists(atPath: aside.path))
        }
        undo.undo()
        #expect(tree(fixture.root) == before)
    }

    @Test func untickedRowStaysOnApply() async throws {
        let (list, _) = try await loaded()
        let (plain, hd, matrix) = (id(list, Self.plain), id(list, Self.hd), id(list, Self.matrix))
        let rose = id(list, "Doctor.Who.2005.S01E01.720p.mkv")
        try await settle {
            list.setAside[plain] != nil && list.better[matrix] != nil && list.status(hd) == .ready
        }
        #expect(list.isTicked(rose))
        #expect(!list.isTicked(matrix))
        list.tick([rose], false)
        #expect(list.applicable(nil).map(\.id) == [hd])
        list.apply(nil, duplicates: nil, undoManager: nil)
        #expect(list.result == "Moved 1 file")
        #expect(FileManager.default.fileExists(atPath: rose.path))
        #expect(list.rows.contains { $0.id == rose })
        list.tick([rose], true)
        #expect(list.applicable(nil).map(\.id) == [rose])
    }

    @Test func failedMoveNeedsAttention() async throws {
        let (list, fixture) = try await loaded()
        let rose = id(list, "Doctor.Who.2005.S01E01.720p.mkv")
        let target = fixture.shows.appending(path: try #require(list.plannedPath(rose)))
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: target)
        list.apply([rose], duplicates: nil, undoManager: nil)
        #expect(list.status(rose) == .attention("Couldn't move"))
        #expect(list.failures[rose]?.contains("already exists") == true)
        #expect(list.result == "Moved 0 files")
    }

    /// Every file and folder under `root`, relative and sorted.
    private func tree(_ root: URL) -> [String] {
        (FileManager.default.subpaths(atPath: root.path) ?? []).sorted()
    }

    @Test func describesTracks() {
        var details = MediaDetails()
        details.audio = [
            AudioTrack(channels: 2, language: "und"), AudioTrack(channels: 6, language: "eng"),
        ]
        details.subtitles = [
            SubtitleTrack(language: "eng"), SubtitleTrack(language: "en"),
            SubtitleTrack(language: "eng", forced: true), SubtitleTrack(language: "und"),
        ]
        let english = Locale.current.localizedString(forLanguageCode: "en") ?? "en"
        #expect(FileDetailsSection.value("Audio", details) == "Stereo\n5.1 · \(english)")
        #expect(
            FileDetailsSection.value("Subtitles", details)
                == "\(english), \(english) (Forced), Unknown")
    }

    static let plain = "Doctor Who (2005) S01E02.mkv"
    static let hd = "doctor.who.2005.s01e02.1080p.mkv"
    static let matrix = "The.Matrix.1999.1080p.mkv"

    /// Empty files: copies can't be told apart.
    static let equal = [
        "Doctor.Who.2005.S01E01.720p.mkv", plain, hd, matrix,
        "Movies/The Matrix (1999) [tmdbid-603]/The Matrix (1999) [tmdbid-603].mkv",
    ]

    /// The 1080p episode and the downloaded movie are larger than their other copies.
    static let files = equal.map { [hd, matrix].contains($0) ? "\($0)|2000" : $0 }

    private func id(_ list: MediaList, _ name: String) -> URL {
        list.rows.first { $0.name == name }!.id
    }

    /// The recorded TMDB responses of the core tests, by request path.
    static func tmdb() throws -> [String: Data] {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../RenamerCoreTests/Fixtures")
        let names = [
            "/3/search/tv": "tmdb-search-tv", "/3/search/movie": "tmdb-search-movie",
            "/3/tv/57243/season/1": "tmdb-season",
        ]
        return try names.mapValues { try Data(contentsOf: folder.appending(path: "\($0).json")) }
    }

    /// A list with `files` dropped in and matched.
    private func loaded(
        _ files: [String] = MediaListTests.files
    ) async throws -> (MediaList, Fixture) {
        let fixture = try Fixture(files: files, tmdb: Self.tmdb())
        let list = MediaList(client: fixture.client)
        list.add([fixture.downloads], movies: fixture.movies, shows: fixture.shows) { _ in }
        try await settle {
            list.matching == 0 && list.rows.count == 4 && !list.rows.contains { $0.newName.isEmpty }
        }
        return (list, fixture)
    }

    /// Waits up to 5 seconds for the list's background work to reach `done`.
    private func settle(_ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !done(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(done())
    }
}
