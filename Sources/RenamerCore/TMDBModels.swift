import Foundation

/// A movie from TMDB search results.
public struct TMDBMovie: Decodable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var originalTitle: String?
    public var releaseDate: String?
    public var popularity: Double?
    public var posterPath: String?

    public var year: Int? { TMDBDate.year(releaseDate) }
    public var libraryTitle: LibraryTitle {
        LibraryTitle(name: title, year: year, tmdbID: id, posterPath: posterPath)
    }
}

/// A TV series from TMDB search results.
public struct TMDBShow: Decodable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var originalName: String?
    public var firstAirDate: String?
    public var popularity: Double?
    public var posterPath: String?

    public var year: Int? { TMDBDate.year(firstAirDate) }
    public var libraryTitle: LibraryTitle {
        LibraryTitle(name: name, year: year, tmdbID: id, posterPath: posterPath)
    }
}

extension LibraryTitle {
    /// Small (92 px wide) poster from TMDB's image host, or nil without a poster.
    public var posterURL: URL? {
        posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w92\($0)") }
    }

    /// The title's page on the TMDB website, for checking a match in the browser.
    public func pageURL(tv: Bool) -> URL? {
        URL(string: "https://www.themoviedb.org/\(tv ? "tv" : "movie")/\(tmdbID)")
    }
}

/// One season of a series with its episode titles.
public struct TMDBSeason: Decodable, Equatable, Sendable {
    public var seasonNumber: Int
    public var episodes: [TMDBEpisode]

    public func episode(_ number: Int) -> TMDBEpisode? {
        episodes.first { $0.episodeNumber == number }
    }
}

public struct TMDBEpisode: Decodable, Equatable, Sendable {
    public var seasonNumber: Int
    public var episodeNumber: Int
    public var name: String
    public var airDate: String?
}

struct TMDBPage<Item: Decodable & Sendable>: Decodable, Sendable {
    var results: [Item]
}

enum TMDBDate {
    /// The year of a `yyyy-mm-dd` date. TMDB sends an empty string when the date is unknown.
    static func year(_ date: String?) -> Int? {
        guard let date, date.count >= 4 else { return nil }
        return Int(date.prefix(4))
    }
}
