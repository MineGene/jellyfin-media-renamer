import Foundation
import RenamerCore
import Testing

@testable import JellyfinMediaRenamer

/// The main window's list model on dummy files and stored TMDB responses.
@MainActor
struct MediaListTests {
    @Test func sortsAndSearches() async throws {
        let (list, _) = try await loaded()
        #expect(list.rows.map(\.newName).allSatisfy { !$0.isEmpty })
        list.sortOrder = [KeyPathComparator(\Row.newName, comparator: .localizedStandard)]
        #expect(list.rows.first?.newName == "Doctor Who (2005) S01E01 Rose.mkv")
        list.sortOrder = [
            KeyPathComparator(\Row.newName, comparator: .localizedStandard, order: .reverse)
        ]
        #expect(list.rows.first?.name == "The.Matrix.1999.1080p.mkv")
        #expect(list.rows(matching: " matrix ").map(\.name) == ["The.Matrix.1999.1080p.mkv"])
        #expect(list.rows(matching: "S01E02").count == 2)
        #expect(list.rows(matching: "Rose").count == 1)
        #expect(list.rows(matching: "").count == 4)
    }

    @Test func flagsCollisionsAndKeepsOne() async throws {
        let (list, _) = try await loaded()
        let ids = Dictionary(uniqueKeysWithValues: list.rows.map { ($0.name, $0.id) })
        let matrix = try #require(ids["The.Matrix.1999.1080p.mkv"])
        let plain = try #require(ids["Doctor Who (2005) S01E02.mkv"])
        let hd = try #require(ids["doctor.who.2005.s01e02.1080p.mkv"])
        #expect(list.conflicts[matrix] == .inLibrary("The Matrix (1999) [tmdbid-603].mkv"))
        #expect(list.conflicts[plain] == .duplicate([hd]))
        #expect(list.conflicts[hd] == .duplicate([plain]))
        #expect(!list.canKeepBoth([plain]))
        #expect(list.canKeepBoth([hd]))
        list.keepOnly(plain)
        try await settle { list.conflicts.count == 1 }
        #expect(list.rows.count == 3)
        #expect(list.conflicts[plain] == nil)
    }

    @Test func keepBothAddsVersion() async throws {
        let (list, _) = try await loaded()
        let hd = try #require(list.rows.first { $0.name == "doctor.who.2005.s01e02.1080p.mkv" })
        list.keepBoth([hd.id])
        #expect(list.plannedPath(hd.id)?.hasSuffix("World - 1080p.mkv") == true)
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
        let (list, _) = try await loaded()
        let ids = Dictionary(uniqueKeysWithValues: list.rows.map { ($0.name, $0.id) })
        let plain = try #require(ids["Doctor Who (2005) S01E02.mkv"])
        let hd = try #require(ids["doctor.who.2005.s01e02.1080p.mkv"])
        let matrix = try #require(ids["The.Matrix.1999.1080p.mkv"])
        #expect(list.copies(of: plain) == [plain, hd])
        let library = try #require(list.copies(of: matrix).last)
        #expect(library.lastPathComponent == "The Matrix (1999) [tmdbid-603].mkv")
        #expect(FileManager.default.fileExists(atPath: library.path))
        await list.loadDetails([matrix, library])
        #expect(list.details[library]?.size == 0)
        #expect(list.details[matrix]?.codec == nil)
        list.clear()
        #expect(list.details.isEmpty)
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

    static let files = [
        "Doctor.Who.2005.S01E01.720p.mkv", "Doctor Who (2005) S01E02.mkv",
        "doctor.who.2005.s01e02.1080p.mkv", "The.Matrix.1999.1080p.mkv",
        "Movies/The Matrix (1999) [tmdbid-603]/The Matrix (1999) [tmdbid-603].mkv",
    ]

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

    /// A list with `files` dropped in, matched and checked for conflicts.
    private func loaded() async throws -> (MediaList, Fixture) {
        let fixture = try Fixture(files: Self.files, tmdb: Self.tmdb())
        let list = MediaList(client: fixture.client)
        list.add([fixture.downloads], movies: fixture.movies, shows: fixture.shows) { _ in }
        try await settle { list.matching == 0 && list.rows.count == 4 && list.conflicts.count == 3 }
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
