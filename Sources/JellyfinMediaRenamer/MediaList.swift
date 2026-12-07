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
    /// TMDB results by video; rows without one are still matching or not matched yet.
    private(set) var matches: [URL: MatchOutcome] = [:]
    private(set) var matching = 0
    private(set) var tokenProblem: TokenProblem?
    private var client: TMDBClient?
    private var generation = 0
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
            match(found.filter { !doneIDs.contains($0.id) || $0.parsed.isEpisode }, movies, shows)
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
        matches.removeAll()
        matching = 0
        generation += 1
    }

    /// Matches again with the new token whatever has no result or failed.
    func tokenChanged(movies: URL?, shows: URL?) {
        client = nil
        tokenProblem = nil
        generation += 1
        matching = 0
        matches = matches.filter { if case .matched = $0.value { true } else { false } }
        let candidates = rows + unchanged.filter(\.parsed.isEpisode)
        match(candidates.filter { matches[$0.id] == nil }, movies, shows)
    }

    /// Looks the items up on TMDB. Episodes in No change are checked for their episode title
    /// and come back to the list when it differs.
    private func match(_ items: [MediaItem], _ movies: URL?, _ shows: URL?) {
        guard !items.isEmpty, let client = makeClient() else { return }
        let matcher = Matcher(
            client: client, movieFolders: Self.folders(in: movies),
            showFolders: Self.folders(in: shows))
        let generation = generation
        matching += items.count
        Task {
            await matcher.match(items) { results in
                await self.receive(results, generation: generation, shows: shows)
            }
        }
    }

    private func receive(_ results: [URL: MatchOutcome], generation: Int, shows: URL?) {
        guard generation == self.generation else { return }
        matching -= results.count
        matches.merge(results) { $1 }
        if results.values.contains(.unauthorized) {
            tokenProblem = .rejected
        }
        let outdated = Set(
            unchanged.filter { item in
                guard case .matched(let match) = results[item.id] else { return false }
                return MediaScan.relativePath(item.video, under: shows) != match.path
            }.map(\.id))
        guard !outdated.isEmpty else { return }
        rows = (rows + unchanged.filter { outdated.contains($0.id) }).sorted(using: sortOrder)
        unchanged.removeAll { outdated.contains($0.id) }
    }

    /// Reads the token once per launch; reading may show one Keychain prompt per update.
    private func makeClient() -> TMDBClient? {
        if let client { return client }
        let store = TokenStore()
        guard store.hasToken, let token = try? store.read() else {
            tokenProblem = .missing
            return nil
        }
        client = TMDBClient(token: token)
        return client
    }

    private static func folders(in root: URL?) -> [String] {
        guard let root else { return [] }
        let names = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        return (names ?? []).filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }.map(\.lastPathComponent)
    }
}

enum TokenProblem {
    case missing
    case rejected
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
