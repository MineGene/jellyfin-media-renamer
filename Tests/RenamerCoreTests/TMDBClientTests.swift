import Foundation
import Synchronization
import Testing

@testable import RenamerCore

struct TMDBClientTests {
    @Test func searchMoviesDecodesAndSendsQuery() async throws {
        let fake = FakeTMDB(fixture: "tmdb-search-movie")
        let movies = try await fake.client().searchMovies("The Matrix", year: 1999)
        #expect(movies.map(\.id) == [603, 684731])
        let matrix = LibraryTitle(name: "The Matrix", year: 1999, tmdbID: 603, posterPath: "/b.jpg")
        #expect(movies[0].libraryTitle == matrix)
        #expect(movies[1].year == nil)
        #expect(movies[1].libraryTitle.posterURL == nil)
        let poster = matrix.posterURL?.absoluteString
        #expect(poster == "https://image.tmdb.org/t/p/w92/b.jpg")
        #expect(matrix.pageURL(tv: false)?.absoluteString == "https://www.themoviedb.org/movie/603")

        let request = try #require(fake.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        let url = try #require(request.url)
        #expect(url.host() == "api.themoviedb.org")
        #expect(url.path() == "/3/search/movie")
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = try #require(components?.queryItems)
        #expect(query.contains(URLQueryItem(name: "query", value: "The Matrix")))
        #expect(query.contains(URLQueryItem(name: "year", value: "1999")))
        #expect(query.contains(URLQueryItem(name: "language", value: "en-AU")))
    }

    @Test func searchShowsDecodes() async throws {
        let fake = FakeTMDB(fixture: "tmdb-search-tv")
        let shows = try await fake.client().searchShows("Doctor Who", year: 2005)
        #expect(shows.map(\.libraryTitle.year) == [2005, 1963])
        let who = LibraryTitle(name: "Doctor Who", year: 2005, tmdbID: 57243, posterPath: "/d.jpg")
        #expect(shows[0].libraryTitle == who)
        #expect(who.pageURL(tv: true)?.absoluteString == "https://www.themoviedb.org/tv/57243")
        let url = try #require(fake.requests.first?.url)
        #expect(url.path() == "/3/search/tv")
        #expect(url.query()?.contains("first_air_date_year=2005") == true)
    }

    @Test func seasonDecodesEpisodeTitles() async throws {
        let fake = FakeTMDB(fixture: "tmdb-season")
        let season = try await fake.client().season(show: 57243, season: 1)
        #expect(season.seasonNumber == 1)
        #expect(season.episode(2)?.name == "The End of the World")
        #expect(season.episode(3)?.airDate == nil)
        #expect(season.episode(9) == nil)
        #expect(fake.requests.first?.url?.path() == "/3/tv/57243/season/1")
    }

    @Test func retriesAfter429UsingRetryAfter() async throws {
        let fake = FakeTMDB(fixture: "tmdb-search-movie", statuses: [429, 429, 200])
        let movies = try await fake.client().searchMovies("The Matrix")
        #expect(movies.count == 2)
        #expect(fake.requests.count == 3)
        #expect(fake.sleeps == [.seconds(2), .seconds(2)])
    }

    @Test func givesUpAfterMaxRetries() async throws {
        let fake = FakeTMDB(fixture: "tmdb-search-movie", statuses: Array(repeating: 429, count: 9))
        await #expect(throws: TMDBClient.Failure.rateLimited) {
            try await fake.client(maxRetries: 2).searchMovies("x")
        }
        #expect(fake.requests.count == 3)
    }

    @Test(arguments: [
        (401, TMDBClient.Failure.unauthorized),
        (404, TMDBClient.Failure.notFound),
        (500, TMDBClient.Failure.http(500)),
    ])
    func mapsErrors(_ status: Int, _ failure: TMDBClient.Failure) async throws {
        let fake = FakeTMDB(fixture: "tmdb-season", statuses: [status])
        await #expect(throws: failure) {
            try await fake.client().season(show: 1, season: 1)
        }
    }

    @Test func backoffWithoutRetryAfter() {
        #expect(TMDBClient.retryDelay(nil, attempt: 0) == .seconds(1))
        #expect(TMDBClient.retryDelay("bad", attempt: 3) == .seconds(8))
        #expect(TMDBClient.retryDelay(" 120 ", attempt: 0) == .seconds(30))
    }

    @Test func limitsConcurrentRequests() async throws {
        let fake = FakeTMDB(fixture: "tmdb-season", delay: .milliseconds(5))
        let client = fake.client(maxConcurrent: 3)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for show in 1...30 {
                group.addTask { _ = try await client.season(show: show, season: 1) }
            }
            try await group.waitForAll()
        }
        #expect(fake.requests.count == 30)
        #expect(fake.peak == 3)
    }
}

/// Serves one fixture with scripted status codes and records requests, sleeps and concurrency.
private final class FakeTMDB: Sendable {
    private struct State {
        var statuses: [Int]
        var requests: [URLRequest] = []
        var sleeps: [Duration] = []
        var inFlight = 0
        var peak = 0
    }

    private let body: Data
    private let delay: Duration?
    private let state: Mutex<State>

    init(fixture: String, statuses: [Int] = [], delay: Duration? = nil) {
        let url = Bundle.module.resourceURL?.appending(path: "Fixtures/\(fixture).json")
        body = url.flatMap { try? Data(contentsOf: $0) } ?? Data()
        self.delay = delay
        state = Mutex(State(statuses: statuses))
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }
    var sleeps: [Duration] { state.withLock { $0.sleeps } }
    var peak: Int { state.withLock { $0.peak } }

    func client(maxConcurrent: Int = 20, maxRetries: Int = 4) -> TMDBClient {
        TMDBClient(
            token: "secret", maxConcurrent: maxConcurrent, maxRetries: maxRetries,
            transport: { try await self.respond($0) },
            sleep: { duration in self.state.withLock { $0.sleeps.append(duration) } })
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let status = state.withLock { state in
            state.requests.append(request)
            state.inFlight += 1
            state.peak = max(state.peak, state.inFlight)
            return state.statuses.isEmpty ? 200 : state.statuses.removeFirst()
        }
        if let delay {
            try await Task.sleep(for: delay)
        }
        state.withLock { $0.inFlight -= 1 }
        let headers = status == 429 ? ["Retry-After": "2"] : [:]
        let response = HTTPURLResponse(
            url: request.url ?? URL(filePath: "/"), statusCode: status, httpVersion: nil,
            headerFields: headers)
        return (status == 200 ? body : Data(), response ?? URLResponse())
    }
}
