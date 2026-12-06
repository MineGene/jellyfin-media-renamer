import Foundation
import Testing

@testable import RenamerCore

struct MediaFormatsTests {
    @Test(arguments: ["Show.S01E01.mkv", "Film.MP4", "a.m2ts", "b.webm"])
    func acceptsVideo(_ name: String) {
        #expect(MediaFormats.isVideo(URL(filePath: "/tmp/\(name)")))
    }

    @Test(arguments: ["disc.iso", "poster.jpg", "movie.nfo", "link.strm", "noext"])
    func rejectsNonVideo(_ name: String) {
        #expect(!MediaFormats.isVideo(URL(filePath: "/tmp/\(name)")))
    }

    @Test(arguments: ["Film.en.srt", "Film.en.forced.ass", "Film.vtt"])
    func acceptsSubtitles(_ name: String) {
        #expect(MediaFormats.isSubtitle(URL(filePath: "/tmp/\(name)")))
    }
}
