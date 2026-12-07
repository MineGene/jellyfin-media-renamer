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
    private(set) var log: [String] = []

    init() {
        if let fixture = Fixture.current {
            folders = [.movies: fixture.movies, .shows: fixture.shows]
        } else {
            LibraryFolder.allCases.forEach(restore)
        }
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
