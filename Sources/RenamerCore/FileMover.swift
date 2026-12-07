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

public enum FileMoveError: LocalizedError, Equatable {
    case destinationExists(URL)

    public var errorDescription: String? {
        switch self {
        case .destinationExists(let url): "“\(url.lastPathComponent)” already exists there."
        }
    }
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

    /// Moves `url` to the Trash; undo puts it back.
    public mutating func trash(_ url: URL) throws {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        if let trashed { applied.append(FileMove(source: url, destination: trashed as URL)) }
    }

    /// Moves files back newest first, then removes folders this mover created if they are empty.
    /// Files moved away since, or whose old place is taken, are skipped and returned.
    public mutating func undo(using moveItem: MoveItem = defaultMove) -> [FileMove] {
        var skipped: [FileMove] = []
        for item in applied.reversed() {
            do {
                guard exists(item.destination), !exists(item.source) else {
                    throw FileMoveError.destinationExists(item.source)
                }
                try moveItem(item.destination, item.source)
            } catch {
                skipped.append(item)
            }
        }
        applied.removeAll()
        for folder in createdFolders.reversed() where isEmpty(folder) {
            try? FileManager.default.removeItem(at: folder)
        }
        createdFolders.removeAll()
        return skipped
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
