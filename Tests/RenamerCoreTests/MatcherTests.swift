import Foundation
import Synchronization
import Testing

@testable import RenamerCore

struct MatcherTests {
    @Test func oneSearchPerShowAndOneRequestPerSeason() async throws {
        let router = Router([
            "/3/search/tv": "tmdb-search-tv", "/3/tv/57243/season/1": "tmdb-season",
        ])
        let items = [
            item("/in/Doctor.Who.2005.S01E01.720p.mkv"),
            item("/in/Doctor Who (2005) S01E02.mkv"),
            item("/in/doctor.who.2005.s01e03-e04.mkv"),
        ]
        let results = await router.match(items, showFolders: ["Doctor Who (2005)"])
        #expect(router.paths == ["/3/search/tv", "/3/tv/57243/season/1"])
        let match = try #require(results[items[1].id]?.match)
        let episode = "Doctor Who (2005) S01E02 The End of the World.mkv"
        #expect(match.path == "Doctor Who (2005)/Season 01/\(episode)")
        #expect(match.alternatives.map(\.tmdbID) == [121])
        #expect(results[items[0].id]?.match?.path.hasSuffix("S01E01 Rose.mkv") == true)
        let double = results[items[2].id]?.match?.path
        #expect(double?.hasSuffix("S01E03-E04 The Unquiet Dead.mkv") == true)
    }

    @Test func taggedFilesSkipSearchAndMissingSeasonKeepsNoTitle() async throws {
        let router = Router([:])
        let tagged = item("/lib/Doctor Who (2005) [tmdbid-57243]/Season 09/S09E01.mkv")
        let results = await router.match([tagged])
        #expect(router.paths == ["/3/tv/57243/season/9"])
        let path = try #require(results[tagged.id]?.match?.path)
        let folder = "Doctor Who (2005) [tmdbid-57243]/Season 09"
        #expect(path == "\(folder)/Doctor Who (2005) S09E01.mkv")
    }

    @Test func movieMatchesBestResultWithPart() async throws {
        let router = Router(["/3/search/movie": "tmdb-search-movie"])
        let film = item("/in/The.Matrix.1999.1080p.BluRay.CD2.mkv")
        let results = await router.match([film])
        let match = try #require(results[film.id]?.match)
        let base = "The Matrix (1999) [tmdbid-603]"
        #expect(match.path == "\(base)/\(base) - part2.mkv")
        #expect(match.isEpisode == false)
    }

    @Test func outcomesForNoResultsUnknownTitleAndBadToken() async {
        let empty = Router(["/3/search/movie": "tmdb-search-empty"])
        let film = item("/in/Nothing Like This 2020.mkv")
        let unknown = item("/S01E01.mkv")
        let results = await empty.match([film, unknown])
        #expect(results[film.id] == .notFound)
        #expect(results[unknown.id] == .notFound)
        #expect(empty.paths == ["/3/search/movie", "/3/search/movie"])

        let rejected = Router([:], status: 401)
        #expect(await rejected.match([film])[film.id] == .unauthorized)
    }

    @Test func repointKeepsAlternativesAndFetchesNewSeason() async throws {
        let router = Router(["/3/tv/121/season/1": "tmdb-season"])
        let episode = item("/in/Doctor.Who.S01E02.mkv")
        let classic = LibraryTitle(name: "Doctor Who", year: 1963, tmdbID: 121)
        let modern = LibraryTitle(name: "Doctor Who", year: 2005, tmdbID: 57243)
        let results = await router.matcher().match([episode], to: classic, alternatives: [modern])
        let match = try #require(results[episode.id]?.match)
        #expect(router.paths == ["/3/tv/121/season/1"])
        let file = "Doctor Who (1963) S01E02 The End of the World.mkv"
        #expect(match.path == "Doctor Who (1963) [tmdbid-121]/Season 01/\(file)")
        #expect(match.alternatives == [modern])

        let film = item("/in/Matrix.mkv")
        let matrix = LibraryTitle(name: "The Matrix", year: 1999, tmdbID: 603)
        let movie = await router.matcher().match([film], to: matrix, alternatives: [])
        let base = "The Matrix (1999) [tmdbid-603]"
        #expect(movie[film.id]?.match?.path == "\(base)/\(base).mkv")
    }

    @Test func manualSearchReadsTrailingYear() async throws {
        let router = Router(["/3/search/tv": "tmdb-search-tv"])
        let shows = try await router.matcher().search(" Doctor Who (1963) ", tv: true)
        #expect(shows.map(\.tmdbID) == [121, 57243])
        #expect(try await router.matcher().search("1917", tv: true).count == 2)
        #expect(try await router.matcher().search("  ", tv: true).isEmpty)
        #expect(router.paths == ["/3/search/tv", "/3/search/tv"])
    }

    @Test func rankPrefersExactTitleAndYear() {
        let candidates = [
            Matcher.Candidate(title: LibraryTitle(name: "Dune: Part Two", year: 2024, tmdbID: 1)),
            Matcher.Candidate(title: LibraryTitle(name: "Dune", year: 1984, tmdbID: 2)),
            Matcher.Candidate(title: LibraryTitle(name: "Dune", year: 2021, tmdbID: 3)),
            Matcher.Candidate(title: LibraryTitle(name: "Dűne", year: nil, tmdbID: 4)),
        ]
        #expect(Matcher.rank(candidates, query: "dune", year: 2021).map(\.tmdbID) == [3, 2, 4, 1])
        #expect(Matcher.rank(candidates, query: "Dune", year: nil).map(\.tmdbID) == [2, 3, 4, 1])
        #expect(Matcher.normalize("Law & Order: SVU") == "lawandordersvu")
    }

    @Test func groupsByShowNotEpisode() {
        let first = Matcher.key(item("/in/Show.Name.S01E01.mkv"))
        #expect(first == Matcher.key(item("/in/show name S02E05.mkv")))
        #expect(first != Matcher.key(item("/in/Show Name (2010).mkv")))
    }

    private func item(_ path: String) -> MediaItem {
        let url = URL(filePath: path)
        return MediaItem(video: url, subtitles: [], parsed: FilenameParser.parse(url))
    }
}

extension MatchOutcome {
    fileprivate var match: Match? {
        if case .matched(let match) = self { match } else { nil }
    }
}

/// Serves a fixture per request path (404 for unknown paths) and records the paths asked for.
private final class Router: Sendable {
    private let fixtures: [String: String]
    private let status: Int
    private let asked = Mutex<[String]>([])
    private let found = Mutex<[URL: MatchOutcome]>([:])

    init(_ fixtures: [String: String], status: Int = 200) {
        self.fixtures = fixtures
        self.status = status
    }

    var paths: [String] { asked.withLock { $0 } }

    func matcher(showFolders: [String] = []) -> Matcher {
        let client = TMDBClient(token: "t", transport: { try self.respond($0) }, sleep: { _ in })
        return Matcher(client: client, showFolders: showFolders)
    }

    func match(_ items: [MediaItem], showFolders: [String] = []) async -> [URL: MatchOutcome] {
        await matcher(showFolders: showFolders).match(items) { results in
            self.found.withLock { $0.merge(results) { $1 } }
        }
        return found.withLock { $0 }
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        asked.withLock { $0.append(url.path()) }
        let name = fixtures[url.path()]
        let file = name.flatMap {
            Bundle.module.resourceURL?.appending(path: "Fixtures/\($0).json")
        }
        let body = file.flatMap { try? Data(contentsOf: $0) }
        let code = status != 200 ? status : body == nil ? 404 : 200
        let response = HTTPURLResponse(
            url: url, statusCode: code, httpVersion: nil, headerFields: [:])
        return (body ?? Data(), response ?? URLResponse())
    }
}
