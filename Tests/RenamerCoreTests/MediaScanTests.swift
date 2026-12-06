import Foundation
import Testing

@testable import RenamerCore

struct MediaScanTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "MediaScanTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func touch(_ paths: String...) throws {
        for path in paths {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
    }

    @Test func listsAllowlistedVideosWithSubtitles() async throws {
        try touch(
            "Show/Show.S01E01.mkv", "Show/Show.S01E01.en.srt", "Show/Show.S01E02.mp4",
            "Show/notes.txt", "Show/cover.jpg", "Show/.hidden.mkv", "Show/Show.S01E02.iso",
            "Film/Film.2010.mkv", "Film/Film.2010-trailer.mkv", "Film/Sample/Film.mkv",
            "Film/Extras/Making Of.mkv")
        let items = await MediaScan.scan([root])
        let names = items.map(\.video.lastPathComponent)
        #expect(names == ["Film.2010.mkv", "Show.S01E01.mkv", "Show.S01E02.mp4"])
        #expect(items[1].subtitles.map(\.lastPathComponent) == ["Show.S01E01.en.srt"])
        #expect(items[1].parsed.episode == 1)
    }

    @Test func skipsFilesAlreadyListed() async throws {
        try touch("A.mkv", "B.mkv")
        let first = await MediaScan.scan([root, root])
        #expect(first.count == 2)
        let again = await MediaScan.scan([root], skipping: Set(first.map(\.id)))
        #expect(again.isEmpty)
    }

    @Test func listsThreeThousandFilesQuickly() async throws {
        for show in 0..<30 {
            for episode in 1...100 {
                let name = String(format: "Show %d S01E%03d 1080p WEB-DL.mkv", show, episode)
                try touch("Show \(show)/\(name)")
            }
        }
        let start = ContinuousClock.now
        let items = await MediaScan.scan([root])
        let elapsed = ContinuousClock.now - start
        print("Listed \(items.count) files in \(elapsed)")
        #expect(items.count == 3000)
        #expect(elapsed < .seconds(5))
    }

    private func item(_ path: String, subtitles: [String] = []) -> MediaItem {
        let video = URL(filePath: "/Library/\(path)")
        let folder = video.deletingLastPathComponent()
        return MediaItem(
            video: video, subtitles: subtitles.map { folder.appending(path: $0) },
            parsed: FilenameParser.parse(video))
    }

    private func inPlace(_ item: MediaItem) -> Bool {
        MediaScan.isInPlace(
            item, movies: URL(filePath: "/Library/Movies"), shows: URL(filePath: "/Library/Shows"))
    }

    @Test(arguments: [
        "Movies/Inception (2010) [tmdbid-27205]/Inception (2010) [tmdbid-27205].mkv",
        "Movies/Inception (2010) [tmdbid-27205]/Inception (2010) [tmdbid-27205] - 1080p.mkv",
        "Movies/Kill Bill (2003) [tmdbid-24]/Kill Bill (2003) [tmdbid-24] - part1.mkv",
        "Shows/Doctor Who (2005) [tmdbid-57243]/Season 01/Doctor Who (2005) S01E02 Rose.mkv",
        "Shows/Doctor Who (2005) [tmdbid-57243]/Season 01/Doctor Who (2005) S01E02.mkv",
        "Shows/Doctor Who (2005) [tmdbid-57243]/Season 00/Doctor Who (2005) S00E01-E02.mkv",
    ])
    func noChange(path: String) {
        #expect(inPlace(item(path)))
    }

    @Test(arguments: [
        "Downloads/Inception (2010) [tmdbid-27205].mkv",
        "Movies/Inception (2010)/Inception (2010).mkv",
        "Movies/Inception (2010) [tmdbid-27205]/Inception (2010) [tmdbid-27205].MKV",
        "Movies/Inception (2010) [tmdbid-27205]/Inception.2010.1080p.mkv",
        "Shows/Doctor Who (2005)/Season 01/Doctor Who (2005) S01E02.mkv",
        "Shows/Doctor Who (2005) [tmdbid-57243]/Season 1/Doctor Who (2005) S01E02.mkv",
        "Shows/Doctor Who (2005) [tmdbid-57243]/Season 01/Doctor.Who.S01E02.mkv",
        "Movies/Doctor Who (2005) [tmdbid-57243]/Season 01/Doctor Who (2005) S01E02.mkv",
    ])
    func needsRename(path: String) {
        #expect(!inPlace(item(path)))
    }

    @Test func untidySubtitleNeedsRename() {
        let path = "Movies/Inception (2010) [tmdbid-27205]/Inception (2010) [tmdbid-27205].mkv"
        let tidy = "Inception (2010) [tmdbid-27205].en.forced.srt"
        let untidy = "Inception (2010) [tmdbid-27205].forced.EN.srt"
        #expect(inPlace(item(path, subtitles: [tidy])))
        #expect(!inPlace(item(path, subtitles: [untidy])))
    }
}
