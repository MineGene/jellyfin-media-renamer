import Foundation
import Testing

@testable import RenamerCore

struct FileMoverTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "FileMoverTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func touch(_ path: String) throws -> URL {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
        return url
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: path).path)
    }

    @Test func movesIntoNewFoldersAndUndoRestoresTree() throws {
        let video = try touch("Downloads/Show.S01E01.mkv")
        let sub = try touch("Downloads/Show.S01E01.en.srt")
        try FileManager.default.createDirectory(
            at: root.appending(path: "Library"), withIntermediateDirectories: true)
        let season = root.appending(path: "Library/Show (2026)/Season 01")

        var mover = FileMover()
        for file in [sub, video] {
            try mover.move(
                FileMove(source: file, destination: season.appending(path: file.lastPathComponent)))
        }
        #expect(exists("Library/Show (2026)/Season 01/Show.S01E01.mkv"))
        #expect(exists("Library/Show (2026)/Season 01/Show.S01E01.en.srt"))
        #expect(!exists("Downloads/Show.S01E01.mkv"))
        #expect(mover.createdFolders.count == 2)

        let skipped = mover.undo()
        #expect(skipped.isEmpty)
        #expect(exists("Downloads/Show.S01E01.mkv"))
        #expect(exists("Downloads/Show.S01E01.en.srt"))
        #expect(!exists("Library/Show (2026)"))
        #expect(exists("Library"))
        #expect(mover.applied.isEmpty)
    }

    @Test func neverOverwrites() throws {
        let source = try touch("a/Film.mkv")
        let taken = try touch("b/Film.mkv")
        var mover = FileMover()
        #expect(throws: FileMoveError.destinationExists(taken)) {
            try mover.move(FileMove(source: source, destination: taken))
        }
        #expect(exists("a/Film.mkv"))
        #expect(mover.applied.isEmpty)
    }

    @Test func undoKeepsFoldersThatGainedOtherFiles() throws {
        let video = try touch("in/Film.mkv")
        let target = root.appending(path: "out/Film (2026)/Film.mkv")
        var mover = FileMover()
        try mover.move(FileMove(source: video, destination: target))
        _ = try touch("out/Film (2026)/other.txt")
        let skipped = mover.undo()
        #expect(skipped.isEmpty)
        #expect(exists("in/Film.mkv"))
        #expect(exists("out/Film (2026)/other.txt"))
    }

    @Test func undoSkipsFilesChangedSince() throws {
        let moved = try touch("in/A.mkv")
        let gone = try touch("in/B.mkv")
        var mover = FileMover()
        let a = FileMove(source: moved, destination: root.appending(path: "out/A.mkv"))
        let b = FileMove(source: gone, destination: root.appending(path: "out/B.mkv"))
        try mover.move(a)
        try mover.move(b)
        try FileManager.default.removeItem(at: b.destination)
        _ = try touch("in/A.mkv")
        let skipped = mover.undo()
        #expect(skipped == [b, a])
        #expect(exists("out/A.mkv"))
    }

    @Test func trashIsUndone() throws {
        let file = try touch("in/Old.mkv")
        var mover = FileMover()
        try mover.trash(file)
        #expect(!exists("in/Old.mkv"))
        let skipped = mover.undo()
        #expect(skipped.isEmpty)
        #expect(exists("in/Old.mkv"))
    }

    @Test func findsSidecarsBySharedBaseName() {
        let video = URL(filePath: "/d/Film.mkv")
        let files = [
            "/d/Film.srt", "/d/Film.en.forced.srt", "/d/Film.mkv", "/d/Film 2.srt",
            "/d/Filmography.srt", "/other/Film.srt", "/d/Film.nfo",
        ].map { URL(filePath: $0) }
        let found = Sidecars.matching(video, among: files).map(\.lastPathComponent)
        #expect(found == ["Film.srt", "Film.en.forced.srt"])
    }
}
