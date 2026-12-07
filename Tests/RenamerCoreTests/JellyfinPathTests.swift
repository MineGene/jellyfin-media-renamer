import Testing

@testable import RenamerCore

struct JellyfinPathTests {
    let inception = LibraryTitle(name: "Inception", year: 2010, tmdbID: 27205)
    let doctorWho = LibraryTitle(name: "Doctor Who", year: 2005, tmdbID: 57243)

    @Test func movie() {
        let path = JellyfinPath.movie(inception, ext: "MKV")
        #expect(path == "Inception (2010) [tmdbid-27205]/Inception (2010) [tmdbid-27205].mkv")
    }

    @Test func movieWithoutYear() {
        let movie = LibraryTitle(name: "Untitled", year: nil, tmdbID: 1)
        let path = JellyfinPath.movie(movie, ext: "mp4")
        #expect(path == "Untitled [tmdbid-1]/Untitled [tmdbid-1].mp4")
    }

    @Test func episode() {
        let path = JellyfinPath.episode(
            doctorWho, season: 1, episode: 2, title: "The End of the World", ext: "mkv")
        #expect(path.hasPrefix("Doctor Who (2005) [tmdbid-57243]/Season 01/"))
        #expect(path.hasSuffix("/Doctor Who (2005) S01E02 The End of the World.mkv"))
    }

    @Test func episodeWithoutTitle() {
        let path = JellyfinPath.episode(doctorWho, season: 3, episode: 10, ext: "mkv")
        #expect(path == "Doctor Who (2005) [tmdbid-57243]/Season 03/Doctor Who (2005) S03E10.mkv")
    }

    @Test func special() {
        let path = JellyfinPath.episode(
            doctorWho, season: 0, episode: 4, title: "The Christmas Invasion", ext: "mkv")
        #expect(path.hasSuffix("]/Season 00/Doctor Who (2005) S00E04 The Christmas Invasion.mkv"))
    }

    @Test func multiEpisode() {
        let path = JellyfinPath.episode(
            doctorWho, season: 1, episode: 1, lastEpisode: 2, title: "Rose", ext: "mkv")
        #expect(path.hasSuffix("/Season 01/Doctor Who (2005) S01E01-E02 Rose.mkv"))
    }

    @Test func multiPart() {
        let movie = JellyfinPath.movie(inception, ext: "avi", part: 1)
        #expect(movie.hasSuffix("/Inception (2010) [tmdbid-27205] - part1.avi"))
        let episode = JellyfinPath.episode(doctorWho, season: 1, episode: 1, ext: "mkv", part: 2)
        #expect(episode.hasSuffix("/Doctor Who (2005) S01E01 - part2.mkv"))
    }

    @Test func version() {
        let movie = JellyfinPath.movie(inception, ext: "mkv", version: "1080p")
        #expect(movie.hasSuffix("/Inception (2010) [tmdbid-27205] - 1080p.mkv"))
        let both = JellyfinPath.movie(inception, ext: "mkv", part: 2, version: "2160p")
        #expect(both.hasSuffix("/Inception (2010) [tmdbid-27205] - part2 - 2160p.mkv"))
        let episode = JellyfinPath.episode(
            doctorWho, season: 1, episode: 1, title: "Rose", ext: "mkv", version: "720p")
        #expect(episode.hasSuffix("/Doctor Who (2005) S01E01 Rose - 720p.mkv"))
    }

    @Test(arguments: [
        ("Mission: Impossible", "Mission - Impossible"),
        ("Re:Zero", "Re - Zero"),
        ("What If...?", "What If..."),
        ("<Face/Off>", "FaceOff"),
        (#"The "Best" | Worst * \ Case"#, "The Best Worst Case"),
        ("  Spaced   Out  ", "Spaced Out"),
        (".hack", "hack"),
    ])
    func sanitize(input: String, expected: String) {
        #expect(JellyfinPath.sanitize(input) == expected)
    }

    @Test func sanitizedEverywhere() {
        let movie = LibraryTitle(name: "Star Wars: Episode IV", year: 1977, tmdbID: 11)
        let path = JellyfinPath.movie(movie, ext: "mkv")
        let name = "Star Wars - Episode IV (1977) [tmdbid-11]"
        #expect(path == "\(name)/\(name).mkv")
        let episode = JellyfinPath.episode(
            doctorWho, season: 1, episode: 1, title: "Who? What/Where", ext: "mkv")
        #expect(episode.hasSuffix(" S01E01 Who WhatWhere.mkv"))
        let dotted = JellyfinPath.episode(
            doctorWho, season: 4, episode: 1, title: "W.W.D.D.", ext: "mkv")
        #expect(dotted.hasSuffix(" S04E01 W.W.D.D.mkv"))
    }

    @Test(arguments: [
        ("Inception.2010.1080p.srt", "Inception (2010).srt"),
        ("Inception.2010.1080p.en.srt", "Inception (2010).en.srt"),
        ("Inception.2010.1080p.EN.Forced.SRT", "Inception (2010).en.forced.srt"),
        ("Inception.2010.1080p.sdh.eng.srt", "Inception (2010).eng.sdh.srt"),
        ("Inception.2010.1080p.default.en.ass", "Inception (2010).en.default.ass"),
        ("Inception.2010.1080p.English.srt", "Inception (2010).english.srt"),
        ("Inception.pt-BR.forced.srt", "Inception (2010).pt-br.forced.srt"),
        ("subs.2010.1080p.srt", "Inception (2010).srt"),
    ])
    func subtitle(name: String, expected: String) {
        let folder = "Inception (2010) [tmdbid-27205]/"
        let path = JellyfinPath.subtitle(
            name, oldVideo: "Inception.2010.1080p.mkv", newVideo: folder + "Inception (2010).mkv")
        #expect(path == folder + expected)
    }

    @Test func subtitleFollowsEpisode() {
        let video = JellyfinPath.episode(
            doctorWho, season: 1, episode: 2, title: "Rose", ext: "mkv")
        let path = JellyfinPath.subtitle(
            "Doctor.Who.S01E02.en.srt", oldVideo: "Doctor.Who.S01E02.mkv", newVideo: video)
        #expect(path.hasSuffix("/Season 01/Doctor Who (2005) S01E02 Rose.en.srt"))
    }

    @Test func reusesExistingFolder() {
        let untagged = JellyfinPath.episode(
            doctorWho, season: 1, episode: 1, ext: "mkv", existingFolders: ["doctor who (2005)"])
        #expect(untagged == "doctor who (2005)/Season 01/Doctor Who (2005) S01E01.mkv")
        let tagged = JellyfinPath.movie(
            inception, ext: "mkv", existingFolders: ["Inception (2010) [tmdbid-27205]"])
        #expect(tagged.hasPrefix("Inception (2010) [tmdbid-27205]/"))
    }

    @Test func ignoresOtherFolders() {
        let folders = ["Doctor Who (1963)", "Doctor Who (2005) [tmdbid-999]", "Doctor Who"]
        let path = JellyfinPath.episode(
            doctorWho, season: 1, episode: 1, ext: "mkv", existingFolders: folders)
        #expect(path.hasPrefix("Doctor Who (2005) [tmdbid-57243]/"))
    }
}
