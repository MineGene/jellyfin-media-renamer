import Foundation
import Observation
import RenamerCore

/// The main window's rows: dropped videos, minus those already in place ("No change").
@MainActor
@Observable
final class MediaList {
    private(set) var rows: [MediaItem] = []
    private(set) var unchanged: [MediaItem] = []
    private(set) var scanning = 0
    /// Table sort order; new rows are sorted in. Name first by default.
    var sortOrder = [KeyPathComparator(\MediaItem.name, comparator: .localizedStandard)] {
        didSet { rows.sort(using: sortOrder) }
    }

    var isEmpty: Bool { rows.isEmpty && unchanged.isEmpty }

    func add(
        _ urls: [URL], movies: URL?, shows: URL?, note: @escaping @MainActor (String) -> Void
    ) {
        for url in urls {
            _ = url.startAccessingSecurityScopedResource()
        }
        let known = Set((rows + unchanged).map(\.id))
        scanning += 1
        Task {
            let start = ContinuousClock.now
            var found = await MediaScan.scan(urls, skipping: known)
            let listed = Set((rows + unchanged).map(\.id))
            found.removeAll { listed.contains($0.id) }
            let done = found.filter { MediaScan.isInPlace($0, movies: movies, shows: shows) }
            let doneIDs = Set(done.map(\.id))
            rows = (rows + found.filter { !doneIDs.contains($0.id) }).sorted(using: sortOrder)
            unchanged += done
            scanning -= 1
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            let time = String(format: "%.2f", seconds)
            note("Listed \(found.count) videos, \(done.count) No change, in \(time) s")
        }
    }

    func remove(_ ids: Set<URL>) {
        rows.removeAll { ids.contains($0.id) }
    }

    func clear() {
        rows.removeAll()
        unchanged.removeAll()
    }
}

extension MediaItem {
    var name: String { video.lastPathComponent }
    var subtitleCount: Int { subtitles.count }

    /// What the name says, for the Detected column: `Doctor Who · S01E02` or `Inception · 2010`.
    var detected: String {
        var text = parsed.title.isEmpty ? "Unknown" : parsed.title
        if let season = parsed.season, let episode = parsed.episode {
            text += String(format: " · S%02dE%02d", season, episode)
            if let last = parsed.lastEpisode {
                text += String(format: "-E%02d", last)
            }
        } else if let year = parsed.year {
            text += " · \(year)"
        }
        if let part = parsed.part {
            text += " · Part \(part)"
        }
        return text
    }
}
