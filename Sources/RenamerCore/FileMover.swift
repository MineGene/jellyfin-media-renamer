import Foundation

/// One planned move of a file to a new path.
public struct FileMove: Equatable, Sendable {
    public var source: URL
    public var destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }
}

public enum FileMoveError: Error, Equatable {
    case destinationExists(URL)
}

/// Moves files, creating missing folders, never overwriting, and can put everything back.
public struct FileMover {
    public typealias MoveItem = @Sendable (URL, URL) throws -> Void

    public private(set) var applied: [FileMove] = []
    public private(set) var createdFolders: [URL] = []

    public init() {}

    public static let defaultMove: MoveItem = { source, destination in
        try FileManager.default.moveItem(at: source, to: destination)
    }

    public mutating func move(_ item: FileMove, using moveItem: MoveItem = defaultMove) throws {
        if exists(item.destination) { throw FileMoveError.destinationExists(item.destination) }
        try createFolders(item.destination.deletingLastPathComponent())
        try moveItem(item.source, item.destination)
        applied.append(item)
    }

    /// Moves files back newest first, then removes folders this mover created if they are empty.
    /// Stops at the first failure; what is left can be retried.
    public mutating func undo(using moveItem: MoveItem = defaultMove) throws {
        while let last = applied.last {
            if exists(last.source) { throw FileMoveError.destinationExists(last.source) }
            try moveItem(last.destination, last.source)
            applied.removeLast()
        }
        for folder in createdFolders.reversed() where isEmpty(folder) {
            try FileManager.default.removeItem(at: folder)
        }
        createdFolders.removeAll()
    }

    private mutating func createFolders(_ folder: URL) throws {
        var missing: [URL] = []
        var current = folder.standardizedFileURL
        while !exists(current) && current.path != "/" {
            missing.append(current)
            current = current.deletingLastPathComponent()
        }
        for folder in missing.reversed() {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            createdFolders.append(folder)
        }
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    private func isEmpty(_ folder: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? ["?"]
        return names.allSatisfy { $0 == ".DS_Store" }
    }
}

/// Subtitle sidecars belong to a video when they share its folder and base name,
/// for example `Film.mkv` with `Film.srt` or `Film.en.forced.srt`.
public enum Sidecars {
    public static func matching(_ video: URL, among files: [URL]) -> [URL] {
        let base = video.deletingPathExtension().lastPathComponent
        let folder = video.deletingLastPathComponent().standardizedFileURL
        return files.filter { file in
            MediaFormats.isSubtitle(file)
                && file.deletingLastPathComponent().standardizedFileURL == folder
                && (file.deletingPathExtension().lastPathComponent == base
                    || file.lastPathComponent.hasPrefix(base + "."))
        }
    }
}
