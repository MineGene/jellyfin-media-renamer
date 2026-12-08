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
    /// Rows that would land on a taken episode or movie; `status(_:)` says how each is settled.
    private(set) var conflicts: [URL: Collision] = [:]
    /// Version labels the project owner chose with Keep Both.
    private(set) var versions: [URL: String] = [:]
    /// File details for the inspector, read on demand; memory only.
    private(set) var details: [URL: MediaDetails] = [:]
    /// Duplicates that lost: each set-aside copy and the copy kept instead. They leave the
    /// table; Apply handles them per Settings > Duplicates.
    private(set) var setAside: [URL: Kept] = [:]
    /// Rows better than their library copy, with the deciding rule, until Replace or Keep Both.
    private(set) var better: [URL: String] = [:]
    /// Rows chosen to replace their library copy; Apply handles that copy like a set-aside one.
    private(set) var replacing: Set<URL> = []
    /// Why Apply couldn't move a row, until it is applied again.
    private(set) var failures: [URL: String] = [:]
    /// Rows Undo just put back, for the table to select.
    private(set) var restored: Set<URL> = []
    /// What the last Apply or Undo did, for the bottom bar.
    private(set) var result: String?
    /// Ready rows the project owner unticked; Apply leaves them in place.
    private(set) var unticked: Set<URL> = []
    /// Settings > Duplicates; a change picks again, except copies the project owner chose.
    var preferences = CopyPreferences() {
        didSet {
            guard preferences != oldValue else { return }
            setAside = setAside.filter(\.value.chosen)
            better.removeAll()
            checkConflicts()
        }
    }
    /// Activity Log lines.
    @ObservationIgnored var note: @MainActor (String) -> Void = { _ in }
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

    /// Rows in the table (set-aside duplicates leave it) whose current, detected or new name
    /// contains `query`; all of them when it is empty.
    func rows(matching query: String) -> [Row] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let rows = rows.filter { setAside[$0.id] == nil }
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
        result = nil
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
        unticked.subtract(ids)
        setAside = setAside.filter { !ids.contains($0.key) && !ids.contains($0.value.url) }
        replacing.subtract(ids)
        failures = failures.filter { !ids.contains($0.key) }
        checkConflicts()
    }

    /// Where a row goes in the table. Apply moves only `.ready` rows.
    func status(_ id: URL) -> Status {
        if setAside[id] != nil { return .setAside }
        if failures[id] != nil { return .attention("Couldn't move") }
        switch matches[id] {
        case .notFound: return .attention("No match found")
        case .unauthorized: return .attention("Token rejected")
        case .failed: return .attention("Lookup failed")
        case .matched, nil: break
        }
        switch conflicts[id] {
        case .duplicate:
            let compared = copies(of: id).allSatisfy { details[$0] != nil }
            return .attention(compared ? "Copies can't be told apart" : "Comparing copies…")
        case .inLibrary where !replacing.contains(id):
            return .attention(better[id] == nil ? "Comparing copies…" : "Library copy is worse")
        case .inLibrary, nil:
            return .ready
        }
    }

    /// The copy kept among `id`'s copies and why; nil while nothing is kept.
    func kept(among id: URL) -> Kept? {
        if let kept = setAside[id] { return kept }
        if let loser = setAside.values.first(where: { $0.url == id }) {
            return Kept(url: id, reason: loser.reason, chosen: loser.chosen)
        }
        if replacing.contains(id) { return Kept(url: id, reason: "Your choice", chosen: true) }
        return better[id].map { Kept(url: id, reason: $0) }
    }

    /// Keeps `copy` instead of the other `copies`: listed ones are set aside, a library copy
    /// is replaced.
    func keep(_ copy: URL, among copies: [URL]) {
        let listed = Set(rows.map(\.id))
        for other in copies where other != copy && listed.contains(other) {
            setAside[other] = Kept(url: copy, reason: "Your choice", chosen: true)
            replacing.remove(other)
        }
        if listed.contains(copy) {
            setAside[copy] = nil
            better[copy] = nil
            if copies.contains(where: { !listed.contains($0) }) { replacing.insert(copy) }
        }
        note("Kept \(copy.lastPathComponent) over its other copies (your choice)")
        checkConflicts()
    }

    /// Keeps flagged rows next to the taken file as Jellyfin versions named by resolution.
    func keepBoth(_ ids: Set<URL>) {
        for id in ids where conflicts[id] != nil {
            guard let row = rows.first(where: { $0.id == id }), let label = row.item.parsed.quality
            else { continue }
            versions[id] = label
            better[id] = nil
        }
        refreshNames()
        checkConflicts()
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
        setAside.removeAll()
        better.removeAll()
        replacing.removeAll()
        failures.removeAll()
        unticked.removeAll()
        result = nil
        matching = 0
        generation += 1
    }

    /// Ticked rows among `ids`, or all ticked rows when `ids` is nil.
    func applicable(_ ids: Set<URL>?) -> [Row] {
        rows.filter { (ids?.contains($0.id) ?? true) && isTicked($0.id) }
    }

    /// Ready rows start ticked; Needs Attention rows can't be ticked until fixed.
    func isTicked(_ id: URL) -> Bool {
        status(id) == .ready && !unticked.contains(id)
    }

    func tick(_ ids: some Sequence<URL>, _ on: Bool) {
        if on { unticked.subtract(ids) } else { unticked.formUnion(ids) }
    }

    /// The common parent of `rows`' folders that the sandbox can't list (single dropped files),
    /// so subtitles next to them can't be found until the project owner allows access.
    func folderNeedingAccess(_ rows: [Row]) -> URL? {
        let folders = Set(rows.map { $0.id.deletingLastPathComponent() }).filter {
            Self.listing($0) == nil
        }
        guard var common = folders.first else { return nil }
        for folder in folders {
            while !folder.pathComponents.starts(with: common.pathComponents) {
                common = common.deletingLastPathComponent()
            }
        }
        return common
    }

    /// Moves the Ready rows among `ids` (all when nil) into the library with their subtitles,
    /// handles the copies set aside for them per Settings > Duplicates and registers one undo
    /// step. Rows that can't move go to Needs Attention with the system's reason.
    func apply(_ ids: Set<URL>?, duplicates: URL?, undoManager: UndoManager?) {
        var mover = FileMover()
        var done = Set<URL>()
        var moved = 0
        for row in applicable(ids) {
            guard case .matched(let match) = matches[row.id], let path = plannedPath(row.id),
                let root = match.isEpisode ? shows : movies
            else { continue }
            let target = root.appending(path: path)
            do {
                if replacing.contains(row.id), case .inLibrary(let name) = conflicts[row.id],
                    let copy = libraryCopy(row.id, name: name)
                {
                    try handleLoser(copy, &mover, duplicates, replacing: true)
                }
                try mover.move(FileMove(source: row.id, destination: target))
                failures[row.id] = nil
            } catch {
                failures[row.id] = error.localizedDescription
                note("Couldn't move \(row.name): \(error.localizedDescription)")
                continue
            }
            note("Moved \(row.id.path) to \(target.path)")
            for subtitle in Self.sidecars(of: row.id) ?? row.item.subtitles {
                let name = JellyfinPath.subtitle(
                    subtitle.lastPathComponent, oldVideo: row.name,
                    newVideo: target.lastPathComponent)
                let destination = target.deletingLastPathComponent().appending(path: name)
                do {
                    try mover.move(FileMove(source: subtitle, destination: destination))
                } catch {
                    let reason = error.localizedDescription
                    note("Couldn't move \(subtitle.lastPathComponent): \(reason)")
                }
            }
            done.insert(row.id)
            moved += 1
        }
        let listed = Set(rows.map(\.id))
        let losers = setAside.filter { _, kept in
            done.contains(kept.url) || (ids == nil && !listed.contains(kept.url))
        }
        for loser in losers.keys.sorted(by: { $0.path < $1.path }) {
            do {
                try handleLoser(loser, &mover, duplicates)
                done.insert(loser)
            } catch {
                note("Couldn't set aside \(loser.lastPathComponent): \(error.localizedDescription)")
            }
        }
        let removed = rows.filter { done.contains($0.id) }
        let aside = setAside.filter { done.contains($0.key) }
        let replaced = replacing.intersection(done)
        rows.removeAll { done.contains($0.id) }
        setAside = setAside.filter { !done.contains($0.key) }
        replacing.subtract(done)
        result = "Moved \(moved) \(moved == 1 ? "file" : "files")"
        note(result ?? "")
        if let undoManager, !removed.isEmpty {
            let batch = mover
            let name = "Apply \(moved) \(moved == 1 ? "File" : "Files")"
            undoManager.beginUndoGrouping()
            defer { undoManager.endUndoGrouping() }
            undoManager.registerUndo(withTarget: self) { list in
                list.undo(batch, removed, aside, replaced)
                undoManager.registerUndo(withTarget: list) {
                    $0.apply(ids, duplicates: duplicates, undoManager: undoManager)
                }
                undoManager.setActionName(name)
            }
            undoManager.setActionName(name)
        }
        checkConflicts()
    }

    /// A losing copy and its subtitles: left in place, moved to the Duplicates folder or trashed.
    /// A replaced library copy always makes way: to the Duplicates folder if set, else the Trash.
    private func handleLoser(
        _ url: URL, _ mover: inout FileMover, _ folder: URL?, replacing: Bool = false
    ) throws {
        let files = [url] + (Self.sidecars(of: url) ?? [])
        var losers = preferences.losers
        if replacing { losers = folder == nil ? .trash : .moveToFolder }
        switch losers {
        case .leave:
            return
        case .trash:
            for file in files { try mover.trash(file) }
            note("Moved \(url.path) to the Trash")
        case .moveToFolder:
            guard let folder else { return note("No Duplicates folder set; left \(url.path)") }
            for file in files {
                let destination = folder.appending(path: file.lastPathComponent)
                try mover.move(FileMove(source: file, destination: destination))
            }
            note("Moved \(url.path) to \(folder.path)")
        }
    }

    /// Puts an Apply back: files move back (those changed since are skipped and logged), rows
    /// return to the list and are selected.
    private func undo(
        _ batch: FileMover, _ removed: [Row], _ aside: [URL: Kept], _ replaced: Set<URL>
    ) {
        var batch = batch
        let skipped = batch.undo()
        let lost = Set(skipped.map(\.source))
        for move in skipped {
            note("Couldn't undo \(move.source.lastPathComponent): moved or replaced since Apply")
        }
        let back = removed.filter { !lost.contains($0.id) }
        rows = (rows + back).sorted(using: sortOrder)
        setAside.merge(aside.filter { !lost.contains($0.key) }) { $1 }
        replacing.formUnion(replaced)
        restored = Set(back.map(\.id)).subtracting(aside.keys)
        let skips = skipped.isEmpty ? "" : ", \(skipped.count) skipped (see Activity Log)"
        result = "Moved \(back.count) back" + skips
        note("Undo: " + (result ?? ""))
        checkConflicts()
    }

    /// Subtitles next to `video`, or nil when the sandbox can't list its folder.
    private static func sidecars(of video: URL) -> [URL]? {
        listing(video.deletingLastPathComponent()).map { Sidecars.matching(video, among: $0) }
    }

    private static func listing(_ folder: URL) -> [URL]? {
        try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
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

    /// The kept copy first, then the copies set aside for it, then what it still clashes with:
    /// listed duplicates or the copy in the library.
    func copies(of id: URL) -> [URL] {
        let kept = setAside[id]?.url ?? id
        let losers = setAside.filter { $0.value.url == kept }.keys
        var copies = [kept] + losers.sorted { $0.path < $1.path }
        switch conflicts[kept] {
        case .duplicate(let others): copies += others
        case .inLibrary(let name): copies += libraryCopy(kept, name: name).map { [$0] } ?? []
        case nil: break
        }
        return copies.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func libraryCopy(_ id: URL, name: String) -> URL? {
        guard case .matched(let match) = matches[id], let path = plannedPath(id),
            let root = match.isEpisode ? shows : movies
        else { return nil }
        let folder = (path as NSString).deletingLastPathComponent
        return root.appending(path: folder).appending(path: name)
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
        let size = try? item.video.resourceValues(forKeys: [.fileSizeKey]).fileSize
        return Row(item: item, newName: newName(item.id), size: Int64(size ?? 0))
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
            guard setAside[row.id] == nil, case .matched(let match) = matches[row.id],
                let path = plannedPath(row.id)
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
                await resolve(check)
            }
        }
    }

    /// Picks the best copy of each clash once the copies' details are read. Listed losers and
    /// incoming copies no better than the library one are set aside; a better incoming copy
    /// waits for Replace or Keep Both.
    private func resolve(_ check: Int) async {
        let open = conflicts.keys.filter { better[$0] == nil && !replacing.contains($0) }
        await loadDetails(open.flatMap(copies(of:)))
        guard check == conflictCheck else { return }
        var done = Set<URL>()
        var changed = false
        for id in open.sorted(by: { $0.path < $1.path }) where !done.contains(id) {
            let library = if case .inLibrary = conflicts[id] { true } else { false }
            // Copies the project owner set aside stay aside; an incoming copy only meets the
            // library copy.
            var copies = self.copies(of: id).filter { setAside[$0]?.chosen != true }
            if library, let last = copies.last { copies = [id, last] }
            done.formUnion(copies)
            let all = copies.compactMap { details[$0] }
            guard copies.count > 1, all.count == copies.count else { continue }
            guard let pick = BestCopy.pick(all, preferences) else {
                if library {
                    changed = markSetAside(id, for: copies[1], "Not better") || changed
                }
                continue
            }
            let kept = copies[pick.index]
            let reason = Self.describe(pick.reason)
            if library && kept == id {
                better[id] = reason
                continue
            }
            for copy in copies where copy != kept {
                changed = markSetAside(copy, for: kept, reason) || changed
            }
        }
        if changed { checkConflicts() }
    }

    private func markSetAside(_ copy: URL, for kept: URL, _ reason: String) -> Bool {
        guard setAside[copy]?.url != kept, rows.contains(where: { $0.id == copy }) else {
            return false
        }
        setAside[copy] = Kept(url: kept, reason: reason)
        note("Set aside \(copy.lastPathComponent): kept \(kept.lastPathComponent) (\(reason))")
        return true
    }

    private static func describe(_ reason: BestCopy.Reason) -> String {
        switch reason {
        case .deviceLimits: "Fits device limits"
        case .rule(let rule): rule.title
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
    var size: Int64 = 0

    var id: URL { item.id }
    var name: String { item.name }
    var detected: String { item.detected }
    var subtitleCount: Int { item.subtitleCount }
}

/// A duplicate's kept copy and why: the first rule that told the copies apart, or the project
/// owner's choice.
struct Kept: Equatable {
    var url: URL
    var reason: String
    var chosen = false
}

enum Status: Equatable {
    case ready
    case setAside
    case attention(String)

    var needsAttention: Bool { if case .attention = self { true } else { false } }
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
