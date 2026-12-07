import Foundation

/// A video found in a drop, with its subtitle sidecars and what its name says.
public struct MediaItem: Identifiable, Equatable, Sendable {
    public var video: URL
    public var subtitles: [URL]
    public var parsed: ParsedName

    public var id: URL { video }
}

/// Turns dropped files and folders into list rows, fast enough for a whole library.
public enum MediaScan {
    /// Lists allowlisted videos with their subtitles, sorted by path. Hidden files, packages,
    /// extras (trailers, samples) and videos in `known` are skipped.
    public static func scan(_ urls: [URL], skipping known: Set<URL> = []) async -> [MediaItem] {
        let (videos, subtitles) = collect(urls)
        let byFolder = Dictionary(grouping: subtitles) { $0.deletingLastPathComponent() }
        let fresh = videos.filter { !known.contains($0) }
        let items = await withTaskGroup(of: [MediaItem].self) { group in
            for start in stride(from: 0, to: fresh.count, by: 200) {
                let chunk = Array(fresh[start..<min(start + 200, fresh.count)])
                group.addTask {
                    chunk.map { video in
                        let siblings = byFolder[video.deletingLastPathComponent()] ?? []
                        return MediaItem(
                            video: video, subtitles: Sidecars.matching(video, among: siblings),
                            parsed: FilenameParser.parse(video))
                    }
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        return items.sorted {
            $0.video.path.localizedStandardCompare($1.video.path) == .orderedAscending
        }
    }

    /// Every video and subtitle in the drop, each once.
    static func collect(_ urls: [URL]) -> (videos: [URL], subtitles: [URL]) {
        var videos = Set<URL>()
        var subtitles = Set<URL>()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        for url in urls {
            var files = [url]
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                files = []
                let walker = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = walker?.nextObject() as? URL {
                    let values = try? file.resourceValues(forKeys: Set(keys))
                    if values?.isDirectory == true, isExtrasFolder(file.lastPathComponent) {
                        walker?.skipDescendants()
                    } else if values?.isRegularFile == true {
                        files.append(file)
                    }
                }
            }
            for file in files.map(\.standardizedFileURL) {
                if MediaFormats.isVideo(file), !isExtra(file) {
                    videos.insert(file)
                } else if MediaFormats.isSubtitle(file) {
                    subtitles.insert(file)
                }
            }
        }
        return (Array(videos), Array(subtitles))
    }

    /// True when the item already sits where Jellyfin naming puts it, with tidy subtitle names.
    /// Needs the `[tmdbid-N]` tag on the movie or show folder. Episode titles are not checked.
    public static func isInPlace(_ item: MediaItem, movies: URL?, shows: URL?) -> Bool {
        let parsed = item.parsed
        let ext = item.video.pathExtension
        guard ext == ext.lowercased(),
            let relative = relativePath(item.video, under: parsed.isEpisode ? shows : movies),
            item.subtitles.allSatisfy({ isTidy($0, of: item.video) })
        else { return false }
        let parts = relative.split(separator: "/").map(String.init)
        if let season = parsed.season, let episode = parsed.episode {
            guard parts.count == 3 else { return false }
            let show = FilenameParser.parse(parts[0])
            guard let id = show.tmdbID else { return false }
            let built = JellyfinPath.episode(
                LibraryTitle(name: show.title, year: show.year, tmdbID: id), season: season,
                episode: episode, lastEpisode: parsed.lastEpisode, ext: ext, part: parsed.part)
            let stem = (relative as NSString).deletingPathExtension
            let builtStem = (built as NSString).deletingPathExtension
            return relative == built || stem.hasPrefix(builtStem + " ")
        }
        guard parts.count == 2, let id = parsed.tmdbID else { return false }
        let movie = LibraryTitle(name: parsed.title, year: parsed.year, tmdbID: id)
        return [nil, parsed.quality].contains { version in
            relative == JellyfinPath.movie(movie, ext: ext, part: parsed.part, version: version)
        }
    }

    public static func relativePath(_ url: URL, under root: URL?) -> String? {
        guard let root else { return nil }
        var base = root.standardizedFileURL.path(percentEncoded: false)
        if !base.hasSuffix("/") { base += "/" }
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : nil
    }

    private static func isTidy(_ subtitle: URL, of video: URL) -> Bool {
        let name = subtitle.lastPathComponent
        let videoName = video.lastPathComponent
        return JellyfinPath.subtitle(name, oldVideo: videoName, newVideo: videoName) == name
    }

    /// Jellyfin extras folders; their videos are not renamed.
    static func isExtrasFolder(_ name: String) -> Bool {
        extrasFolders.contains(name.lowercased())
    }

    /// `Film-trailer.mkv`, `Film.sample.mkv` or `sample.mkv`.
    static func isExtra(_ url: URL) -> Bool {
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        return stem == "sample" || stem.contains(#/[-._ ](trailer|sample|featurette)$/#)
    }

    private static let extrasFolders: Set<String> = [
        "behind the scenes", "deleted scenes", "extras", "featurettes", "interviews", "sample",
        "samples", "shorts", "trailers",
    ]
}
