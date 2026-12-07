import Foundation
import Testing

@testable import RenamerCore

struct CollisionsTests {
    let show = LibraryTitle(name: "Show", year: 2010, tmdbID: 7)
    let film = LibraryTitle(name: "Film", year: 2010, tmdbID: 9)
    let shows = URL(filePath: "/Library/Shows")
    let movies = URL(filePath: "/Library/Movies")

    private func episode(_ number: Int, title: String? = nil, folders: [String] = []) -> String {
        JellyfinPath.episode(
            show, season: 1, episode: number, title: title, ext: "mkv", existingFolders: folders)
    }

    private func move(_ source: String, _ path: String, episode: Bool = true) -> PlannedMove {
        PlannedMove(source: URL(filePath: "/Downloads/\(source)"), path: path, isEpisode: episode)
    }

    /// Lists `files` (paths relative to the Shows or Movies folder) like a library on disk.
    private func library(_ files: [String]) -> (String, Bool) -> [URL] {
        { folder, isEpisode in
            files.filter { ($0 as NSString).deletingLastPathComponent == folder }
                .map { (isEpisode ? shows : movies).appending(path: $0) }
        }
    }

    @Test func sameEpisodeTwiceInTheListFlagsBoth() {
        let first = move("a.mkv", episode(2, title: "Pilot"))
        let second = move("b.mp4", episode(2))
        let other = move("c.mkv", episode(3))
        let found = Collisions.check([first, second, other], existing: library([]))
        #expect(found[first.source] == .duplicate([second.source]))
        #expect(found[second.source] == .duplicate([first.source]))
        #expect(found[other.source] == nil)
    }

    @Test func episodeAlreadyInLibraryUnderAnotherTitleIsFlagged() {
        let old = episode(2, title: "Old Title").replacing(".mkv", with: ".mp4")
        let planned = move("a.mkv", episode(2, title: "New Title"))
        let found = Collisions.check([planned], existing: library([old, episode(3)]))
        #expect(found[planned.source] == .inLibrary((old as NSString).lastPathComponent))
    }

    @Test func existingUntaggedShowFolderIsCheckedToo() {
        let existing = "Show (2010)/Season 01/Show (2010) S01E02.mkv"
        let path = episode(2, title: "Pilot", folders: ["Show (2010)"])
        #expect(path.hasPrefix("Show (2010)/Season 01/"))
        let planned = move("a.mkv", path)
        let found = Collisions.check([planned], existing: library([existing]))
        #expect(found[planned.source] == .inLibrary("Show (2010) S01E02.mkv"))
    }

    @Test func fileBeingRenamedInPlaceIsNotItsOwnCollision() {
        let current = episode(2, title: "Old Title")
        let source = shows.appending(path: current)
        let planned = PlannedMove(source: source, path: episode(2, title: "New"), isEpisode: true)
        #expect(Collisions.check([planned], existing: library([current])).isEmpty)
    }

    @Test func movieVersionsClashOnlyWithTheSameLabel() {
        let base = JellyfinPath.movie(film, ext: "mkv")
        let existing = Collisions.versioned(base, label: "1080p")
        let plain = move("a.mkv", base, episode: false)
        let uhd = move("b.mkv", Collisions.versioned(base, label: "2160p"), episode: false)
        let same = move("c.mkv", existing, episode: false)
        let found = Collisions.check([plain, uhd, same], existing: library([existing]))
        #expect(found[plain.source] != nil)
        #expect(found[uhd.source] == nil)
        #expect(found[same.source] == .inLibrary((existing as NSString).lastPathComponent))
    }

    @Test func partsAndSubtitlesAreNotCollisions() {
        let one = JellyfinPath.movie(film, ext: "mkv", part: 1)
        let two = move("b.mkv", JellyfinPath.movie(film, ext: "mkv", part: 2), episode: false)
        let sub = (one as NSString).deletingPathExtension + ".en.srt"
        let found = Collisions.check([two], existing: library([one, sub]))
        #expect(found.isEmpty)
    }

    @Test func versionedAddsSanitizedLabelBeforeExtension() {
        let path = Collisions.versioned("F/Film (2010).mkv", label: "Cut: 1")
        #expect(path == "F/Film (2010) - Cut - 1.mkv")
    }

    /// Applying only unflagged moves never replaces a file, on disk.
    @Test func applyingUnflaggedMovesNeverOverwrites() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "CollisionsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = root.appending(path: "Shows")
        func write(_ url: URL, _ text: String) throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let kept = library.appending(path: episode(1))
        try write(kept, "library")
        var moves: [PlannedMove] = []
        for (name, number) in [("a.mkv", 1), ("b.mkv", 2), ("c.mkv", 2), ("d.mkv", 3)] {
            let source = root.appending(path: "Downloads/\(name)")
            try write(source, name)
            moves.append(PlannedMove(source: source, path: episode(number), isEpisode: true))
        }
        let found = Collisions.check(moves) { folder, _ in
            let names = try? FileManager.default.contentsOfDirectory(
                at: library.appending(path: folder), includingPropertiesForKeys: nil)
            return names ?? []
        }
        #expect(Set(found.keys.map(\.lastPathComponent)) == ["a.mkv", "b.mkv", "c.mkv"])
        var mover = FileMover()
        for move in moves where found[move.source] == nil {
            try mover.move(
                FileMove(source: move.source, destination: library.appending(path: move.path)))
        }
        #expect(try String(contentsOf: kept, encoding: .utf8) == "library")
        #expect(mover.applied.count == 1)
        try FileManager.default.removeItem(at: root)
    }
}
