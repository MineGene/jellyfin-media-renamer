import Foundation
import Testing

@testable import RenamerCore

struct FilenameParserTests {
    /// `Fixtures/filenames.json` maps file names to a one-line summary of what should be parsed.
    @Test func fixtureNames() throws {
        let resources = try #require(Bundle.module.resourceURL)
        let url = resources.appending(path: "Fixtures/filenames.json")
        let fixtures = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        #expect(fixtures.count >= 50)
        for (name, expected) in fixtures {
            #expect(summary(FilenameParser.parse(name)) == expected, "\(name)")
        }
    }

    @Test func titleFromShowFolder() {
        let url = URL(filePath: "/in/Doctor Who (2005) [tmdbid-57243]/Season 1/S01E02.mkv")
        let parsed = FilenameParser.parse(url)
        #expect(summary(parsed) == "Doctor Who (2005) S01E02 [tmdbid-57243]")
        #expect(parsed.isEpisode)
    }

    @Test func titleSkipsSpecialsFolder() {
        let parsed = FilenameParser.parse(URL(filePath: "/in/Planet.Earth.II/Specials/S00E01.mkv"))
        #expect(summary(parsed) == "Planet Earth II S00E01")
    }

    @Test func fileTitleWinsOverFolder() {
        let parsed = FilenameParser.parse(URL(filePath: "/in/Downloads/Lost.1x04.mkv"))
        #expect(parsed.title == "Lost")
    }

    private func summary(_ parsed: ParsedName) -> String {
        var text = parsed.title
        if let year = parsed.year {
            text += " (\(year))"
        }
        if let season = parsed.season, let episode = parsed.episode {
            text += String(format: " S%02dE%02d", season, episode)
            if let last = parsed.lastEpisode {
                text += String(format: "-E%02d", last)
            }
        }
        if let part = parsed.part {
            text += " part\(part)"
        }
        if let quality = parsed.quality {
            text += " \(quality)"
        }
        if let id = parsed.tmdbID {
            text += " [tmdbid-\(id)]"
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
