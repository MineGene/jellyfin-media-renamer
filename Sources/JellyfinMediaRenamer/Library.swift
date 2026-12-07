import Foundation
import Observation
import RenamerCore

/// A library folder the project owner picks in Settings.
enum LibraryFolder: String, CaseIterable, Identifiable {
    case movies = "Movies"
    case shows = "Shows"
    /// Where losing duplicates go when Settings > Duplicates says Move to Folder.
    case duplicates = "Duplicates"

    var id: Self { self }
    var bookmarkKey: String { "\(rawValue.lowercased())Bookmark" }
}

/// The folders from Settings, kept as security-scoped bookmarks, and the Activity Log.
@MainActor
@Observable
final class Library {
    private(set) var folders: [LibraryFolder: URL] = [:]
    /// Folders listed when the app opens (Settings > General), e.g. Downloads.
    private(set) var autoLoad: [URL] = []
    private(set) var log: [String] = []
    private static let autoLoadKey = "autoLoadBookmarks"

    init() {
        if let fixture = Fixture.current {
            folders = [.movies: fixture.movies, .shows: fixture.shows]
            autoLoad = [fixture.downloads]
        } else {
            LibraryFolder.allCases.forEach(restore)
            restoreAutoLoad()
        }
    }

    func addAutoLoad(_ url: URL) {
        guard !autoLoad.contains(url) else { return }
        _ = url.startAccessingSecurityScopedResource()
        autoLoad.append(url)
        saveAutoLoad()
        note("Auto-load folder added: \(url.path)")
    }

    func removeAutoLoad(_ url: URL) {
        autoLoad.removeAll { $0 == url }
        saveAutoLoad()
        note("Auto-load folder removed: \(url.path)")
    }

    private func saveAutoLoad() {
        guard Fixture.current == nil else { return }
        do {
            let bookmarks = try autoLoad.map {
                try $0.bookmarkData(
                    options: .withSecurityScope, includingResourceValuesForKeys: nil,
                    relativeTo: nil)
            }
            UserDefaults.standard.set(bookmarks, forKey: Self.autoLoadKey)
        } catch {
            note("Couldn't save the auto-load folders: \(error.localizedDescription)")
        }
    }

    private func restoreAutoLoad() {
        let bookmarks = UserDefaults.standard.array(forKey: Self.autoLoadKey) as? [Data] ?? []
        var refresh = false
        for data in bookmarks {
            do {
                var stale = false
                let url = try URL(
                    resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil,
                    bookmarkDataIsStale: &stale)
                _ = url.startAccessingSecurityScopedResource()
                autoLoad.append(url)
                refresh = refresh || stale
            } catch {
                note("Couldn't open an auto-load folder: \(error.localizedDescription)")
            }
        }
        if refresh { saveAutoLoad() }
    }

    func set(_ folder: LibraryFolder, to url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        do {
            let data = try url.bookmarkData(
                options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: folder.bookmarkKey)
            folders[folder] = url
            note("\(folder.rawValue) folder set to \(url.path)")
        } catch {
            note("Couldn't save the \(folder.rawValue) folder: \(error.localizedDescription)")
        }
    }

    private func restore(_ folder: LibraryFolder) {
        guard let data = UserDefaults.standard.data(forKey: folder.bookmarkKey) else { return }
        do {
            var stale = false
            let url = try URL(
                resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil,
                bookmarkDataIsStale: &stale)
            _ = url.startAccessingSecurityScopedResource()
            folders[folder] = url
            if stale { set(folder, to: url) }
        } catch {
            note("Couldn't open the \(folder.rawValue) folder: \(error.localizedDescription)")
        }
    }

    func note(_ line: String) {
        log.append(line)
    }
}
