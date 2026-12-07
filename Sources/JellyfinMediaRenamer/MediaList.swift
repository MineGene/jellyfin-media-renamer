import Foundation
import Observation
import RenamerCore

/// The main window's rows: dropped videos, minus those already in place ("No change").
@MainActor
@Observable
final class MediaList {
    private(set) var rows: [Row] = []
    private(set) var unchanged: [MediaItem] = []
    private(set) var scanning = 0
    /// TMDB results by video; rows without one are still matching or not matched yet.
    private(set) var matches: [URL: MatchOutcome] = [:]
    private(set) var matching = 0
    private(set) var tokenProblem: TokenProblem?
    private var client: TMDBClient?
    private var generation = 0
    /// Table sort order; new rows are sorted in. Name first by default.
    var sortOrder = [KeyPathComparator(\Row.name, comparator: .localizedStandard)] {
        didSet { rows.sort(using: sortOrder) }
    }

    var isEmpty: Bool { rows.isEmpty && unchanged.isEmpty }

    /// Rows whose current, detected or new name contains `query`; all rows when it is empty.
    func rows(matching query: String) -> [Row] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return rows }
        return rows.filter { row in
            [row.name, row.detected, row.newName].contains { $0.localizedStandardContains(query) }
        }
    }

    func add(
        _ urls: [URL], movies: URL?, shows: URL?, note: @escaping @MainActor (String) -> Void
    ) {
        for url in urls {
            _ = url.startAccessingSecurityScopedResource()
        }
        let known = Set(rows.map(\.id) + unchanged.map(\.id))
        scanning += 1
        Task {
            let start = ContinuousClock.now
            var found = await MediaScan.scan(urls, skipping: known)
            let listed = Set(rows.map(\.id) + unchanged.map(\.id))
            found.removeAll { listed.contains($0.id) }
            let done = found.filter { MediaScan.isInPlace($0, movies: movies, shows: shows) }
            let doneIDs = Set(done.map(\.id))
            let fresh = found.filter { !doneIDs.contains($0.id) }.map(row)
            rows = (rows + fresh).sorted(using: sortOrder)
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
        let candidates = rows.map(\.item) + unchanged.filter(\.parsed.isEpisode)
        match(candidates.filter { matches[$0.id] == nil }, movies, shows)
    }

    /// The show or movie behind the selected rows, when they all belong to one.
    func group(of ids: Set<URL>) -> MatchGroup? {
        let keys = Set(rows.filter { ids.contains($0.id) }.map { Matcher.key($0.item) })
        guard keys.count == 1, let key = keys.first else { return nil }
        let items = rows.map(\.item).filter { Matcher.key($0) == key }
        let current = items.lazy.compactMap { item -> Match? in
            if case .matched(let match) = self.matches[item.id] { match } else { nil }
        }.first
        return MatchGroup(key: key, items: items, current: current)
    }

    /// Re-points every row of `group` to `title`; the old match joins the alternatives.
    func repoint(_ group: MatchGroup, to title: LibraryTitle, movies: URL?, shows: URL?) {
        guard let client = makeClient() else { return }
        let previous = group.current.map { [$0.title] + $0.alternatives } ?? []
        let alternatives = previous.filter { $0.tmdbID != title.tmdbID }
        let matcher = makeMatcher(client, movies, shows)
        let generation = generation
        matching += group.items.count
        for item in group.items {
            matches[item.id] = nil
        }
        Task {
            let results = await matcher.match(group.items, to: title, alternatives: alternatives)
            receive(results, generation: generation, shows: shows)
        }
    }

    /// Manual TMDB search for the inspector. Empty without a token.
    func search(_ query: String, tv: Bool) async throws -> [LibraryTitle] {
        guard let client = makeClient() else { return [] }
        return try await Matcher(client: client).search(query, tv: tv)
    }

    /// Looks the items up on TMDB. Episodes in No change are checked for their episode title
    /// and come back to the list when it differs.
    private func match(_ items: [MediaItem], _ movies: URL?, _ shows: URL?) {
        guard !items.isEmpty, let client = makeClient() else { return }
        let matcher = makeMatcher(client, movies, shows)
        let generation = generation
        matching += items.count
        Task {
            await matcher.match(items) { results in
                await self.receive(results, generation: generation, shows: shows)
            }
        }
    }

    private func makeMatcher(_ client: TMDBClient, _ movies: URL?, _ shows: URL?) -> Matcher {
        Matcher(
            client: client, movieFolders: Self.folders(in: movies),
            showFolders: Self.folders(in: shows))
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
        for index in rows.indices where results[rows[index].id] != nil {
            rows[index].newName = Self.newName(matches[rows[index].id])
        }
        let back = unchanged.filter { outdated.contains($0.id) }.map(row)
        rows = (rows + back).sorted(using: sortOrder)
        unchanged.removeAll { outdated.contains($0.id) }
    }

    private func row(_ item: MediaItem) -> Row {
        Row(item: item, newName: Self.newName(matches[item.id]))
    }

    /// The New Name file name, or empty until matched so unmatched rows sort together.
    private static func newName(_ outcome: MatchOutcome?) -> String {
        guard case .matched(let match) = outcome else { return "" }
        return (match.path as NSString).lastPathComponent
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

/// A table row: the video plus its New Name, stored so the column can sort.
struct Row: Identifiable {
    var item: MediaItem
    var newName = ""

    var id: URL { item.id }
    var name: String { item.name }
    var detected: String { item.detected }
    var subtitleCount: Int { item.subtitleCount }
}

/// Rows of one show or movie, fixed together in the inspector.
struct MatchGroup {
    var key: String
    var items: [MediaItem]
    var current: Match?

    var isEpisode: Bool { items.first?.parsed.isEpisode ?? false }
    var title: String { items.first?.parsed.title ?? "" }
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
