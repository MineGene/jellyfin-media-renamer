import Foundation

/// Read-only TMDB API v3 client. Talks to api.themoviedb.org only.
///
/// Runs at most `maxConcurrent` requests at once and waits and retries when TMDB answers 429.
public actor TMDBClient {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    public enum Failure: Error, Equatable, Sendable {
        case unauthorized
        case notFound
        case rateLimited
        case http(Int)
        case badResponse
    }

    private let token: String
    private let language: String
    private let maxConcurrent: Int
    private let maxRetries: Int
    private let transport: Transport
    private let sleep: Sleep
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    public init(
        token: String, language: String = "en-AU", maxConcurrent: Int = 20, maxRetries: Int = 4,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) },
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.token = token
        self.language = language
        self.maxConcurrent = max(1, maxConcurrent)
        self.maxRetries = maxRetries
        self.transport = transport
        self.sleep = sleep
    }

    /// `search/movie`, in TMDB's relevance order.
    public func searchMovies(_ query: String, year: Int? = nil) async throws -> [TMDBMovie] {
        var items = [URLQueryItem(name: "query", value: query)]
        if let year {
            items.append(URLQueryItem(name: "year", value: String(year)))
        }
        return try await get("search/movie", items, as: TMDBPage<TMDBMovie>.self).results
    }

    /// `search/tv`, in TMDB's relevance order.
    public func searchShows(_ query: String, year: Int? = nil) async throws -> [TMDBShow] {
        var items = [URLQueryItem(name: "query", value: query)]
        if let year {
            items.append(URLQueryItem(name: "first_air_date_year", value: String(year)))
        }
        return try await get("search/tv", items, as: TMDBPage<TMDBShow>.self).results
    }

    /// `tv/{id}/season/{n}` with its episode titles.
    public func season(show id: Int, season: Int) async throws -> TMDBSeason {
        try await get("tv/\(id)/season/\(season)", [], as: TMDBSeason.self)
    }

    func get<T: Decodable & Sendable>(
        _ path: String, _ query: [URLQueryItem], as type: T.Type
    ) async throws -> T {
        await acquire()
        defer { release() }
        let request = try makeRequest(path, query)
        var attempt = 0
        while true {
            let (data, response) = try await transport(request)
            guard let http = response as? HTTPURLResponse else { throw Failure.badResponse }
            switch http.statusCode {
            case 200..<300:
                return try Self.decode(type, from: data)
            case 429 where attempt < maxRetries:
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                try await sleep(Self.retryDelay(retryAfter, attempt: attempt))
                attempt += 1
            case 429:
                throw Failure.rateLimited
            case 401:
                throw Failure.unauthorized
            case 404:
                throw Failure.notFound
            default:
                throw Failure.http(http.statusCode)
            }
        }
    }

    func makeRequest(_ path: String, _ query: [URLQueryItem]) throws -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.themoviedb.org"
        components.path = "/3/" + path
        let common = [
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "include_adult", value: "false"),
        ]
        components.queryItems = query + common
        guard let url = components.url else { throw Failure.badResponse }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    /// Honours `Retry-After` seconds (capped at 30), otherwise 1, 2, 4, 8 seconds.
    static func retryDelay(_ retryAfter: String?, attempt: Int) -> Duration {
        let text = retryAfter?.trimmingCharacters(in: .whitespaces) ?? ""
        if let seconds = Double(text), seconds >= 0 {
            return .seconds(min(seconds, 30))
        }
        return .seconds(1 << min(attempt, 5))
    }

    private func acquire() async {
        if running < maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot straight to the next waiter, so `running` never exceeds the limit.
    private func release() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}
