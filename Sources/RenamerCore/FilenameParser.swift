import Foundation

/// What a media filename says about itself before any TMDB lookup.
public struct ParsedName: Equatable, Sendable {
    public var title: String
    public var year: Int?
    public var season: Int?
    public var episode: Int?
    /// Last episode of a multi-episode file: `S01E01-E03` gives 3.
    public var lastEpisode: Int?
    /// Multi-part number from `CD2`, `Disc 2` or ` - part2`.
    public var part: Int?
    /// Resolution such as `1080p`, kept for the Jellyfin version suffix.
    public var quality: String?
    public var tmdbID: Int?

    public var isEpisode: Bool { season != nil }
}

/// Reads title, year, episode numbers, part, quality and TMDB id from a media filename.
public enum FilenameParser {
    /// Parses a file, taking the title from its folders when the name has none
    /// (`Show (2005)/Season 1/S01E02.mkv`).
    public static func parse(_ url: URL) -> ParsedName {
        var result = parse(url.lastPathComponent)
        var folder = url.deletingLastPathComponent()
        for _ in 0..<2 where result.title.isEmpty {
            let name = folder.lastPathComponent
            folder = folder.deletingLastPathComponent()
            if name.wholeMatch(of: seasonFolder) != nil || name == "/" {
                continue
            }
            let parsed = parse(name)
            result.title = parsed.title
            result.year = result.year ?? parsed.year
            result.tmdbID = result.tmdbID ?? parsed.tmdbID
        }
        return result
    }

    /// Parses a file name, with or without its video extension.
    public static func parse(_ fileName: String) -> ParsedName {
        var name = fileName
        let ext = name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        if name.contains("."), MediaFormats.video.contains(ext) {
            name = String(name.dropLast(ext.count + 1))
        }
        var result = ParsedName(title: "")
        if let match = name.firstMatch(of: rx(#/[\[{]tmdb(?:id)?[-=](\d+)[\]}]/#)) {
            result.tmdbID = Int(match.1)
            name.removeSubrange(match.range)
        }
        if let match = name.prefixMatch(of: #/\[[^\]]*\]/#) {
            name.removeSubrange(match.range)
        }
        name = name.replacing(#/_|\.(?! )/#, with: " ")
        name = name.replacing(#/ +/#, with: " ").trimmingCharacters(in: .whitespaces)

        var limit = findEpisode(name, &result) ?? name.endIndex
        if let tag = firstReleaseTag(in: name) {
            limit = min(limit, tag)
        }
        let disc = name.firstMatch(of: rx(#/\b(?:CD|Disc|Disk|DVD) ?(\d{1,2})\b/#))
        if let disc, disc.range.lowerBound > name.startIndex {
            result.part = Int(disc.1)
            limit = min(limit, disc.range.lowerBound)
        }

        var titleEnd = limit
        let maxYear = Calendar.current.component(.year, from: .now) + 1
        let years = name.matches(of: rx(#/\b(19\d{2}|20\d{2})\b/#)).filter { match in
            let start = match.range.lowerBound
            return start > name.startIndex && start < limit && Int(match.1) ?? 0 <= maxYear
        }
        if let year = years.last {
            result.year = Int(year.1)
            titleEnd = year.range.lowerBound
        }

        if result.part == nil {
            for match in name.matches(of: rx(#/\b(?:Part|Pt) ?(\d{1,2})\b/#)) {
                let start = match.range.lowerBound
                if start >= titleEnd || name[..<start].hasSuffix("- ") {
                    result.part = Int(match.1)
                    titleEnd = min(titleEnd, start)
                    break
                }
            }
        }

        if let match = name.firstMatch(of: rx(#/\b(2160|1080|720|576|480)[pi]\b/#)) {
            result.quality = "\(match.1)p"
        } else if name.contains(rx(#/\b(?:4K|UHD)\b/#)) {
            result.quality = "2160p"
        }

        let trim = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-([{,"))
        result.title = name[..<titleEnd].trimmingCharacters(in: trim)
        return result
    }

    /// Finds `S01E02`, `1x02` or `Season 1 Episode 2` and returns where it starts.
    private static func findEpisode(_ name: String, _ result: inout ParsedName) -> String.Index? {
        let standard = rx(#/\bS(\d{1,2}) ?E(\d{1,3})((?:-?E\d{1,3}|-\d{1,3})*)\b/#)
        let cross = rx(#/\b(\d{1,2})x(\d{2,3})(?:-(?:\d{1,2}x)?(\d{2,3}))?\b/#)
        let wordy = rx(#/\bSeason ?(\d{1,2}) ?Episode ?(\d{1,3})\b/#)
        var start: String.Index?
        var last: Int?
        if let match = name.firstMatch(of: standard) {
            result.season = Int(match.1)
            result.episode = Int(match.2)
            last = match.3.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) }
            start = match.range.lowerBound
        } else if let match = name.firstMatch(of: cross) {
            result.season = Int(match.1)
            result.episode = Int(match.2)
            last = match.3.flatMap { Int($0) }
            start = match.range.lowerBound
        } else if let match = name.firstMatch(of: wordy) {
            result.season = Int(match.1)
            result.episode = Int(match.2)
            start = match.range.lowerBound
        }
        if let last, let episode = result.episode, last > episode {
            result.lastEpisode = last
        }
        return start
    }

    /// Start of the first release tag (`BluRay`, `x264`, `WEB-DL`), which ends the title.
    private static func firstReleaseTag(in name: String) -> String.Index? {
        for match in name.matches(of: #/[\w-]+/#) where match.range.lowerBound > name.startIndex {
            let token = match.output.lowercased()
            let first = token.split(separator: "-").first.map(String.init) ?? token
            if releaseTags.contains(token.replacing("-", with: "")) || releaseTags.contains(first) {
                return match.range.lowerBound
            }
        }
        return nil
    }

    private static func rx<Output>(_ regex: Regex<Output>) -> Regex<Output> {
        regex.ignoresCase().wordBoundaryKind(.simple)
    }

    private static var seasonFolder: Regex<Substring> {
        rx(#/Season ?\d{1,2}|S\d{1,2}|Specials/#)
    }

    private static let releaseTags: Set<String> = [
        "10bit", "1080i", "1080p", "2160p", "480p", "4k", "576p", "720p", "aac", "ac3", "avc",
        "bdrip", "bluray", "brrip", "divx", "dts", "dvdrip", "extended", "h264", "h265", "hdr",
        "hdr10", "hdrip", "hdtv", "hevc", "imax", "proper", "remux", "repack", "uhd", "unrated",
        "webdl", "webrip", "x264", "x265", "xvid",
    ]
}
