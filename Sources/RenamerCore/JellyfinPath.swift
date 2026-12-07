import Foundation

/// A TMDB movie or series as it appears in a library folder name.
public struct LibraryTitle: Equatable, Sendable {
    public var name: String
    public var year: Int?
    public var tmdbID: Int
    /// TMDB poster image path such as `/abc.jpg`, for the Fix matches thumbnail.
    public var posterPath: String?

    public init(name: String, year: Int?, tmdbID: Int, posterPath: String? = nil) {
        self.name = name
        self.year = year
        self.tmdbID = tmdbID
        self.posterPath = posterPath
    }
}

/// Builds Jellyfin library paths, relative to the Movies or Shows folder.
public enum JellyfinPath {
    /// `Movies/Title (Year) [tmdbid-N]/Title (Year) [tmdbid-N] - part1 - 1080p.ext`
    public static func movie(
        _ movie: LibraryTitle, ext: String, part: Int? = nil, version: String? = nil,
        existingFolders: [String] = []
    ) -> String {
        let base = "\(nameAndYear(movie)) [tmdbid-\(movie.tmdbID)]"
        let folder = reuse(base, for: movie, in: existingFolders)
        return "\(folder)/\(base)\(suffix(part: part, version: version)).\(ext.lowercased())"
    }

    /// `Shows/Series (Year) [tmdbid-N]/Season 01/Series (Year) S01E02-E03 Title - part1.ext`
    public static func episode(
        _ series: LibraryTitle, season: Int, episode: Int, lastEpisode: Int? = nil,
        title: String? = nil, ext: String, part: Int? = nil, version: String? = nil,
        existingFolders: [String] = []
    ) -> String {
        let base = "\(nameAndYear(series)) [tmdbid-\(series.tmdbID)]"
        let folder = reuse(base, for: series, in: existingFolders)
        var name = "\(nameAndYear(series)) " + String(format: "S%02dE%02d", season, episode)
        if let lastEpisode, lastEpisode > episode {
            name += String(format: "-E%02d", lastEpisode)
        }
        // A trailing dot would double up with the extension: `W.W.D.D..mkv`.
        var episodeTitle = sanitize(title ?? "")
        while episodeTitle.hasSuffix(".") {
            episodeTitle.removeLast()
        }
        episodeTitle = episodeTitle.trimmingCharacters(in: .whitespaces)
        if !episodeTitle.isEmpty {
            name += " \(episodeTitle)"
        }
        name += suffix(part: part, version: version)
        let seasonFolder = String(format: "Season %02d", season)
        return "\(folder)/\(seasonFolder)/\(name).\(ext.lowercased())"
    }

    /// Renames a subtitle next to its video's new path, keeping language and flags:
    /// `Film.2010.en.forced.srt` for `Film.2010.mkv` moved to `F/Film (2010).mkv`
    /// gives `F/Film (2010).en.forced.srt`.
    public static func subtitle(_ name: String, oldVideo: String, newVideo: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        let stem = (name as NSString).deletingPathExtension
        let oldStem = (oldVideo as NSString).deletingPathExtension
        var tags: [Substring] = []
        if stem.lowercased().hasPrefix(oldStem.lowercased() + ".") {
            tags = stem.dropFirst(oldStem.count + 1).split(separator: ".")
        } else if stem.lowercased() != oldStem.lowercased() {
            let trailing = stem.split(separator: ".").dropFirst().reversed()
            tags = Array(trailing.prefix { isLanguage($0) || isFlag($0) }.reversed())
        }
        let languages = tags.filter { !isFlag($0) }.map { $0.lowercased() }
        let flags = flagOrder.filter { flag in tags.contains { $0.lowercased() == flag } }
        let base = (newVideo as NSString).deletingPathExtension
        return ([base] + languages + flags + [ext]).joined(separator: ".")
    }

    /// Removes characters Jellyfin and macOS paths reject: `:` becomes ` -`, `< > " / \ | ? *` go.
    public static func sanitize(_ text: String) -> String {
        var result = text.replacing(#/\s*:\s*/#, with: " - ")
        result.removeAll { "<>\"/\\|?*".contains($0) || $0.isNewline }
        result = result.replacing(#/\s+/#, with: " ").trimmingCharacters(in: .whitespaces)
        while result.hasPrefix(".") {
            result.removeFirst()
        }
        return result
    }

    /// `Title (Year)`, or just `Title` when TMDB has no year.
    static func nameAndYear(_ title: LibraryTitle) -> String {
        let name = sanitize(title.name)
        guard let year = title.year else { return name }
        return "\(name) (\(year))"
    }

    /// An existing folder for the same title and year is reused instead of making a second one.
    static func reuse(_ folder: String, for title: LibraryTitle, in existing: [String]) -> String {
        if existing.contains(folder) {
            return folder
        }
        let wanted = nameAndYear(title).lowercased()
        let matches = existing.filter { name in
            if let tag = name.firstMatch(of: #/\[tmdbid-(\d+)\]/#), Int(tag.1) != title.tmdbID {
                return false
            }
            return name.replacing(#/\s*\[tmdbid-\d+\]/#, with: "").lowercased() == wanted
        }
        return matches.sorted().first ?? folder
    }

    private static func suffix(part: Int?, version: String?) -> String {
        var text = ""
        if let part {
            text += " - part\(part)"
        }
        if let version = version.map(sanitize), !version.isEmpty {
            text += " - \(version)"
        }
        return text
    }

    private static func isFlag(_ tag: Substring) -> Bool {
        flagOrder.contains(tag.lowercased())
    }

    /// `en`, `eng`, `pt-BR` or `zh_Hans`.
    private static func isLanguage(_ tag: Substring) -> Bool {
        tag.wholeMatch(of: #/[A-Za-z]{2,3}(?:[-_][A-Za-z]{2,4})?/#) != nil
    }

    private static let flagOrder = ["default", "forced", "sdh", "cc", "foreign"]
}
