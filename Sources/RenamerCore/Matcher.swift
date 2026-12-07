import Foundation

/// The TMDB title a file was matched to, the other candidates and the file's new path.
public struct Match: Equatable, Sendable {
    public var title: LibraryTitle
    /// Other search results, best first, for fixing a wrong match.
    public var alternatives: [LibraryTitle]
    /// Path relative to the Movies or Shows folder.
    public var path: String
    public var isEpisode: Bool
}

public enum MatchOutcome: Equatable, Sendable {
    case matched(Match)
    case notFound
    case unauthorized
    case failed(String)
}

/// Matches files to TMDB: one search per show or movie, one season request per season.
/// Files whose name or folder has `[tmdbid-N]` skip the search.
public struct Matcher: Sendable {
    public var client: TMDBClient
    /// Folder names already in the Movies and Shows folders, reused by the path builder.
    public var movieFolders: [String]
    public var showFolders: [String]

    public init(client: TMDBClient, movieFolders: [String] = [], showFolders: [String] = []) {
        self.client = client
        self.movieFolders = movieFolders
        self.showFolders = showFolders
    }

    /// Reports each show's or movie's files as soon as they are matched.
    public func match(
        _ items: [MediaItem], report: @escaping @Sendable ([URL: MatchOutcome]) async -> Void
    ) async {
        let groups = Dictionary(grouping: items, by: Self.key)
        await withTaskGroup(of: Void.self) { group in
            for members in groups.values {
                group.addTask { await report(await resolve(members)) }
            }
        }
    }

    /// Re-points files to a title the project owner picked. `alternatives` stay on the match
    /// so the choice can be changed again.
    public func match(
        _ items: [MediaItem], to title: LibraryTitle, alternatives: [LibraryTitle]
    ) async -> [URL: MatchOutcome] {
        await outcomes(items) { try await build(items, title, alternatives) }
    }

    /// Manual search: TMDB results for `query`, best first. A trailing year narrows the search.
    public func search(_ query: String, tv: Bool) async throws -> [LibraryTitle] {
        var title = query.trimmingCharacters(in: .whitespaces)
        var year: Int?
        if let found = title.firstMatch(of: #/\s+\(?((?:19|20)\d\d)\)?$/#),
            found.range.lowerBound > title.startIndex
        {
            year = Int(found.1)
            title = String(title[..<found.range.lowerBound])
        }
        guard !title.isEmpty else { return [] }
        let found = try await search(title, year: year, tv: tv)
        return Self.rank(found, query: title, year: year)
    }

    /// Files of one show (or one movie) share a key, so they share one search.
    public static func key(_ item: MediaItem) -> String {
        let parsed = item.parsed
        let kind = parsed.isEpisode ? "tv" : "movie"
        if let id = parsed.tmdbID {
            return "\(kind):id:\(id)"
        }
        return "\(kind):\(normalize(parsed.title)):\(parsed.year.map(String.init) ?? "")"
    }

    func resolve(_ items: [MediaItem]) async -> [URL: MatchOutcome] {
        await outcomes(items) {
            guard let parsed = items.first?.parsed, let found = try await find(parsed) else {
                return fill(items, .notFound)
            }
            return try await build(items, found.best, found.others)
        }
    }

    private func build(
        _ items: [MediaItem], _ title: LibraryTitle, _ others: [LibraryTitle]
    ) async throws -> [URL: MatchOutcome] {
        if items.first?.parsed.isEpisode == true {
            return try await episodes(items, title, others)
        }
        return fill(items) { item in
            let path = JellyfinPath.movie(
                title, ext: item.video.pathExtension, part: item.parsed.part,
                existingFolders: movieFolders)
            return .matched(Match(title: title, alternatives: others, path: path, isEpisode: false))
        }
    }

    private func outcomes(
        _ items: [MediaItem], _ work: () async throws -> [URL: MatchOutcome]
    ) async -> [URL: MatchOutcome] {
        do {
            return try await work()
        } catch TMDBClient.Failure.unauthorized {
            return fill(items, .unauthorized)
        } catch {
            return fill(items, .failed(Self.describe(error)))
        }
    }

    func find(_ parsed: ParsedName) async throws -> (best: LibraryTitle, others: [LibraryTitle])? {
        guard !parsed.title.isEmpty else { return nil }
        if let id = parsed.tmdbID {
            return (LibraryTitle(name: parsed.title, year: parsed.year, tmdbID: id), [])
        }
        var found = try await search(parsed.title, year: parsed.year, tv: parsed.isEpisode)
        if found.isEmpty, parsed.year != nil {
            found = try await search(parsed.title, year: nil, tv: parsed.isEpisode)
        }
        let ranked = Self.rank(found, query: parsed.title, year: parsed.year)
        guard let best = ranked.first else { return nil }
        return (best, Array(ranked.dropFirst().prefix(9)))
    }

    func search(_ query: String, year: Int?, tv: Bool) async throws -> [Candidate] {
        if tv {
            return try await client.searchShows(query, year: year).map {
                Candidate(title: $0.libraryTitle, original: $0.originalName)
            }
        }
        return try await client.searchMovies(query, year: year).map {
            Candidate(title: $0.libraryTitle, original: $0.originalTitle)
        }
    }

    func episodes(
        _ items: [MediaItem], _ show: LibraryTitle, _ others: [LibraryTitle]
    ) async throws -> [URL: MatchOutcome] {
        let numbers = Set(items.compactMap(\.parsed.season))
        var seasons: [Int: TMDBSeason] = [:]
        try await withThrowingTaskGroup(of: (Int, TMDBSeason?).self) { group in
            for number in numbers {
                group.addTask {
                    do {
                        let season = try await client.season(show: show.tmdbID, season: number)
                        return (number, Optional(season))
                    } catch TMDBClient.Failure.notFound {
                        return (number, nil)
                    }
                }
            }
            for try await (number, season) in group {
                seasons[number] = season
            }
        }
        return fill(items) { item in
            let parsed = item.parsed
            guard let season = parsed.season, let episode = parsed.episode else { return .notFound }
            let path = JellyfinPath.episode(
                show, season: season, episode: episode, lastEpisode: parsed.lastEpisode,
                title: seasons[season]?.episode(episode)?.name, ext: item.video.pathExtension,
                part: parsed.part, existingFolders: showFolders)
            return .matched(Match(title: show, alternatives: others, path: path, isEpisode: true))
        }
    }

    struct Candidate: Sendable {
        var title: LibraryTitle
        var original: String?
    }

    /// Exact title (or original title) and same year rank first; ties keep TMDB's order.
    static func rank(_ candidates: [Candidate], query: String, year: Int?) -> [LibraryTitle] {
        let wanted = normalize(query)
        let scored = candidates.enumerated().map { index, candidate in
            var score = 0
            if normalize(candidate.title.name) == wanted
                || candidate.original.map(normalize) == wanted
            {
                score += 2
            }
            if let year, let found = candidate.title.year {
                score += found == year ? 2 : abs(found - year) == 1 ? 1 : 0
            }
            return (score: score, index: index, title: candidate.title)
        }
        return scored.sorted { ($0.score, -$0.index) > ($1.score, -$1.index) }.map(\.title)
    }

    /// Lowercase letters and digits only, accents folded, `&` read as `and`.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("&", with: "and")
            .filter { $0.isLetter || $0.isNumber }
    }

    static func describe(_ error: any Error) -> String {
        if let failure = error as? TMDBClient.Failure {
            return "TMDB error: \(failure)"
        }
        return error.localizedDescription
    }

    private func fill(_ items: [MediaItem], _ outcome: MatchOutcome) -> [URL: MatchOutcome] {
        fill(items) { _ in outcome }
    }

    private func fill(
        _ items: [MediaItem], _ outcome: (MediaItem) -> MatchOutcome
    ) -> [URL: MatchOutcome] {
        Dictionary(items.map { ($0.id, outcome($0)) }, uniquingKeysWith: { first, _ in first })
    }
}
