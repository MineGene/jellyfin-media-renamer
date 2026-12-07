import Foundation

/// A move the list plans: a video and its new path relative to the Movies or Shows folder.
public struct PlannedMove: Equatable, Sendable {
    public var source: URL
    public var path: String
    public var isEpisode: Bool

    public init(source: URL, path: String, isEpisode: Bool) {
        self.source = source
        self.path = path
        self.isEpisode = isEpisode
    }
}

/// Why a planned move must not run as it is.
public enum Collision: Equatable, Sendable {
    /// Other listed videos would become the same episode or movie.
    case duplicate([URL])
    /// The library already holds this episode or movie, under this file name.
    case inLibrary(String)
}

/// Finds planned moves onto an episode or movie that is already taken, so nothing is overwritten.
/// Titles and extensions don't matter: `S01E02 Pilot.mkv` and `S01E02.mp4` are one episode.
/// A move with a version label (` - 1080p`) only clashes with the same label.
public enum Collisions {
    /// `existing` lists the files in a folder given relative to the Movies or Shows folder.
    /// Files that are themselves listed for a move are not counted as existing.
    public static func check(
        _ moves: [PlannedMove], existing: (_ folder: String, _ isEpisode: Bool) -> [URL]
    ) -> [URL: Collision] {
        let sources = Set(moves.map(\.source.standardizedFileURL))
        let identities = moves.map { Identity($0.path, isEpisode: $0.isEpisode) }
        let byBase = Dictionary(grouping: moves.indices) { identities[$0].base }
        var listings: [String: [URL]] = [:]
        var result: [URL: Collision] = [:]
        for (index, move) in moves.enumerated() {
            let identity = identities[index]
            let others = byBase[identity.base, default: []].filter {
                $0 != index && moves[$0].source != move.source
                    && identity.clashes(with: identities[$0])
            }
            if !others.isEmpty {
                result[move.source] = .duplicate(others.map { moves[$0].source })
                continue
            }
            let folder = (move.path as NSString).deletingLastPathComponent
            let key = "\(move.isEpisode)|\(folder.lowercased())"
            let files =
                listings[key]
                ?? existing(folder, move.isEpisode).filter {
                    MediaFormats.isVideo($0) && !sources.contains($0.standardizedFileURL)
                }
            listings[key] = files
            let hit = files.first { file in
                let path = "\(folder)/\(file.lastPathComponent)"
                return identity.clashes(with: Identity(path, isEpisode: move.isEpisode))
            }
            if let hit {
                result[move.source] = .inLibrary(hit.lastPathComponent)
            }
        }
        return result
    }

    /// Adds a Jellyfin version label: `Film (2010).mkv` becomes `Film (2010) - 1080p.mkv`.
    public static func versioned(_ path: String, label: String) -> String {
        let ext = (path as NSString).pathExtension
        let stem = (path as NSString).deletingPathExtension
        return "\(stem) - \(JellyfinPath.sanitize(label)).\(ext)"
    }

    /// One episode (season, episode, part) or movie (part) in one folder, plus its version.
    struct Identity: Equatable {
        var base: String
        var version: String?

        init(_ path: String, isEpisode: Bool) {
            let folder = (path as NSString).deletingLastPathComponent.lowercased()
            let parsed = FilenameParser.parse((path as NSString).lastPathComponent)
            let part = parsed.part.map(String.init) ?? ""
            if isEpisode {
                let season = parsed.season.map(String.init) ?? "?"
                let episode = parsed.episode.map(String.init) ?? path.lowercased()
                base = "\(folder)|s\(season)e\(episode)|\(part)"
            } else {
                base = "\(folder)|\(part)"
            }
            version = parsed.quality
        }

        /// Same episode or movie, unless this one carries a different version label.
        func clashes(with other: Identity) -> Bool {
            base == other.base && (version == nil || version == other.version)
        }
    }
}
let   badLint=1
