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

/// Temporary spike: proves a sandboxed, ad-hoc signed build can move dropped videos and their
/// subtitles into a bookmarked library folder and back. Replaced by the main window later.
@MainActor
@Observable
final class SandboxSpike {
    private(set) var folders: [LibraryFolder: URL] = [:]
    private(set) var dropped: [URL] = []
    private(set) var log: [String] = []
    private var mover = FileMover()

    var canUndo: Bool { !mover.applied.isEmpty }

    init() {
        if let fixture = Fixture.current {
            folders = [.movies: fixture.movies, .shows: fixture.shows]
        } else {
            LibraryFolder.allCases.forEach(restore)
        }
    }

    func set(_ folder: LibraryFolder, to url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            let data = try url.bookmarkData(
                options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: folder.bookmarkKey)
            folders[folder] = url
            note("\(folder.rawValue) folder set to \(url.path) (scope \(scoped), bookmark saved)")
        } catch {
            note("FAILED to save bookmark: \(error.localizedDescription)")
        }
    }

    private func restore(_ folder: LibraryFolder) {
        guard let data = UserDefaults.standard.data(forKey: folder.bookmarkKey) else { return }
        do {
            var stale = false
            let url = try URL(
                resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil,
                bookmarkDataIsStale: &stale)
            let scoped = url.startAccessingSecurityScopedResource()
            folders[folder] = url
            note("\(folder.rawValue) restored: \(url.path) (scope \(scoped), stale \(stale))")
            if stale { set(folder, to: url) }
        } catch {
            note("FAILED to restore bookmark: \(error.localizedDescription)")
        }
    }

    func add(_ urls: [URL]) {
        for url in urls where !dropped.contains(url) {
            let scoped = url.startAccessingSecurityScopedResource()
            dropped.append(url)
            note("Added \(url.path) (scope \(scoped))")
        }
    }

    func clear() {
        dropped.removeAll()
    }

    /// The spike files everything as a test show in the Shows folder.
    func moveIntoLibrary() {
        guard let shows = folders[.shows] else { return note("Choose a Shows folder first.") }
        let season = shows.appending(
            path: "Sandbox Test (2026)/Season 01", directoryHint: .isDirectory)
        for video in dropped.flatMap(videos(in:)) {
            moveSidecars(of: video, into: season)
            move(video, into: season)
        }
        dropped.removeAll()
    }

    func undo() {
        do {
            try mover.undo()
            note("Undo done: files moved back, created folders removed")
        } catch {
            note("Undo FAILED: \(error.localizedDescription)")
        }
    }

    private func videos(in url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
            return MediaFormats.isVideo(url) ? [url] : []
        }
        let files = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return (files?.allObjects as? [URL] ?? []).filter(MediaFormats.isVideo)
    }

    /// Lists the video's folder when the sandbox allows it (a dropped folder). Otherwise falls
    /// back to related items, which only cover `Film.srt` style names, not `Film.en.srt`.
    private func moveSidecars(of video: URL, into folder: URL) {
        let parent = video.deletingLastPathComponent()
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: parent, includingPropertiesForKeys: nil)
            for sidecar in Sidecars.matching(video, among: files) { move(sidecar, into: folder) }
        } catch {
            note("Cannot list \(parent.path), trying related items: \(error.localizedDescription)")
            for ext in MediaFormats.subtitle.sorted() {
                let sidecar = video.deletingPathExtension().appendingPathExtension(ext)
                moveRelated(sidecar, primary: video, into: folder)
            }
        }
    }

    private func moveRelated(_ sidecar: URL, primary: URL, into folder: URL) {
        let presenter = RelatedItemPresenter(primary: primary, related: sidecar)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { NSFileCoordinator.removeFilePresenter(presenter) }
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: presenter).coordinate(
            writingItemAt: sidecar, options: .forMoving, error: &coordinationError
        ) { url in
            if FileManager.default.fileExists(atPath: url.path) { move(url, into: folder) }
        }
        if let coordinationError {
            note("FAILED related item \(sidecar.lastPathComponent): \(coordinationError)")
        }
    }

    private func move(_ source: URL, into folder: URL) {
        let destination = folder.appending(path: source.lastPathComponent)
        let item = FileMove(source: source, destination: destination)
        do {
            try mover.move(item)
            note("Moved \(source.path) to \(item.destination.path)")
        } catch {
            note("FAILED \(source.lastPathComponent): \(error.localizedDescription)")
        }
    }

    func note(_ line: String) {
        log.append(line)
    }
}

/// Lets the sandbox grant access to a subtitle next to a video the user dropped
/// (needs NSIsRelatedItemType for subtitles in Info.plist).
final class RelatedItemPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let primaryPresentedItemURL: URL?
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue.main

    init(primary: URL, related: URL) {
        primaryPresentedItemURL = primary
        presentedItemURL = related
    }
}
