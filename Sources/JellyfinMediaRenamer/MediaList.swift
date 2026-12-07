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
    /// Rows that would land on a taken episode or movie; Apply skips them.
    private(set) var conflicts: [URL: Collision] = [:]
    /// Version labels the project owner chose with Keep Both.
    private(set) var versions: [URL: String] = [:]
    /// File details for the inspector, read on demand; memory only.
    private(set) var details: [URL: MediaDetails] = [:]
    private var movies: URL?
    private var shows: URL?
    private var conflictCheck = 0
    private var client: TMDBClient?
    private var generation = 0
    /// Table sort order; new rows are sorted in. Name first by default.
    var sortOrder = [KeyPathComparator(\Row.name, comparator: .localizedStandard)] {
        didSet { rows.sort(using: sortOrder) }
    }

    /// `client` answers TMDB instead of the Keychain token, for tests.
    init(client: TMDBClient? = nil) {
        self.client = client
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
        self.movies = movies
        self.shows = shows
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
        checkConflicts()
    }

    /// Keeps flagged rows next to the taken file as Jellyfin versions named by resolution.
    func keepBoth(_ ids: Set<URL>) {
        for id in ids where conflicts[id] != nil {
            guard let row = rows.first(where: { $0.id == id }), let label = row.item.parsed.quality
            else { continue }
            versions[id] = label
        }
        refreshNames()
        checkConflicts()
    }

    /// Keeps this row and takes the other listed duplicates off the list; no file is touched.
    func keepOnly(_ id: URL) {
        guard case .duplicate(let others) = conflicts[id] else { return }
        remove(Set(others))
    }

    func canKeepBoth(_ ids: Set<URL>) -> Bool {
        rows.contains { row in
            ids.contains(row.id) && conflicts[row.id] != nil && row.item.parsed.quality != nil
        }
    }

    func clear() {
        rows.removeAll()
        unchanged.removeAll()
        matches.removeAll()
        conflicts.removeAll()
        versions.removeAll()
        details.removeAll()
        matching = 0
        generation += 1
    }

    /// Matches again with the new token whatever has no result or failed.
    func tokenChanged(movies: URL?, shows: URL?) {
        self.movies = movies
        self.shows = shows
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
        self.movies = movies
        self.shows = shows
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
            receive(results, generation: generation)
        }
    }

    /// The video and the files it clashes with: listed duplicates or the copy in the library.
    func copies(of id: URL) -> [URL] {
        switch conflicts[id] {
        case .duplicate(let others):
            return [id] + others
        case .inLibrary(let name):
            guard case .matched(let match) = matches[id], let path = plannedPath(id),
                let root = match.isEpisode ? shows : movies
            else { return [id] }
            let folder = (path as NSString).deletingLastPathComponent
            return [id, root.appending(path: folder).appending(path: name)]
        case nil:
            return [id]
        }
    }

    /// Reads details of files not read yet, with their subtitle sidecars.
    func loadDetails(_ urls: [URL]) async {
        for url in urls where details[url] == nil {
            let siblings = try? FileManager.default.contentsOfDirectory(
                at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            let subtitles = Sidecars.matching(url, among: siblings ?? [])
            details[url] = await MediaDetails.read(url, sidecars: subtitles)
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
                await self.receive(results, generation: generation)
            }
        }
    }

    private func makeMatcher(_ client: TMDBClient, _ movies: URL?, _ shows: URL?) -> Matcher {
        Matcher(
            client: client, movieFolders: Self.folders(in: movies),
            showFolders: Self.folders(in: shows))
    }

    private func receive(_ results: [URL: MatchOutcome], generation: Int) {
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
        let back = unchanged.filter { outdated.contains($0.id) }.map(row)
        rows = (rows + back).sorted(using: sortOrder)
        unchanged.removeAll { outdated.contains($0.id) }
        refreshNames()
        checkConflicts()
    }

    private func row(_ item: MediaItem) -> Row {
        Row(item: item, newName: newName(item.id))
    }

    /// Where the row goes, relative to the Movies or Shows folder, with any chosen version.
    func plannedPath(_ id: URL) -> String? {
        guard case .matched(let match) = matches[id] else { return nil }
        guard let label = versions[id] else { return match.path }
        return Collisions.versioned(match.path, label: label)
    }

    /// The New Name file name, or empty until matched so unmatched rows sort together.
    private func newName(_ id: URL) -> String {
        plannedPath(id).map { ($0 as NSString).lastPathComponent } ?? ""
    }

    private func refreshNames() {
        for index in rows.indices {
            rows[index].newName = newName(rows[index].id)
        }
    }

    /// Looks for taken targets off the main thread; only the latest check is kept.
    private func checkConflicts() {
        let moves = rows.compactMap { row -> PlannedMove? in
            guard case .matched(let match) = matches[row.id], let path = plannedPath(row.id)
            else { return nil }
            return PlannedMove(source: row.id, path: path, isEpisode: match.isEpisode)
        }
        let (movies, shows) = (movies, shows)
        conflictCheck += 1
        let check = conflictCheck
        Task {
            let found = await Task.detached {
                Collisions.check(moves) { folder, isEpisode in
                    guard let root = isEpisode ? shows : movies else { return [] }
                    let files = try? FileManager.default.contentsOfDirectory(
                        at: root.appending(path: folder, directoryHint: .isDirectory),
                        includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                    return files ?? []
                }
            }.value
            if check == conflictCheck {
                conflicts = found
            }
        }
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
