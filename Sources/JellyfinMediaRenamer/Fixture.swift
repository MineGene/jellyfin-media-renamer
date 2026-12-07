import Foundation
import RenamerCore

/// Test mode: dummy files and stored TMDB responses instead of the library and the network.
///
/// UI tests launch the app with `JMR_FIXTURE` = `{"files": [path], "tmdb": {path: response}}`.
/// Files under `Movies/` and `Shows/` start in the library; the rest are dropped in on launch.
/// A file is empty unless its path ends in `|bytes`, e.g. `Film.mkv|2000`.
/// TMDB requests are answered by path; unknown paths get 404.
struct Fixture {
    let root: URL
    let client: TMDBClient

    var movies: URL { root.appending(path: "Movies") }
    var shows: URL { root.appending(path: "Shows") }
    var downloads: URL { root.appending(path: "Downloads") }

    static let current = ProcessInfo.processInfo.environment["JMR_FIXTURE"].flatMap { text in
        try? Fixture(json: Data(text.utf8))
    }

    init(json: Data) throws {
        let object = try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]
        let tmdb = try (object["tmdb"] as? [String: Any] ?? [:]).mapValues {
            try JSONSerialization.data(withJSONObject: $0)
        }
        try self.init(files: object["files"] as? [String] ?? [], tmdb: tmdb)
        // Each run starts with the default table columns.
        UserDefaults.standard.removeObject(forKey: "tableColumns")
    }

    init(files: [String], tmdb: [String: Data]) throws {
        let manager = FileManager.default
        root = manager.temporaryDirectory.appending(path: "Fixture-\(UUID().uuidString)")
        for folder in ["Movies", "Shows", "Downloads"] {
            try manager.createDirectory(
                at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        for entry in files {
            let parts = entry.split(separator: "|")
            let file = String(parts[0])
            let inLibrary = file.hasPrefix("Movies/") || file.hasPrefix("Shows/")
            let url = root.appending(path: inLibrary ? file : "Downloads/\(file)")
            try manager.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: parts.count > 1 ? Int(parts[1]) ?? 0 : 0).write(to: url)
        }
        client = TMDBClient(token: "fixture", transport: { try Self.answer($0, from: tmdb) })
    }

    /// The stored response for the request's path, or 404.
    private static func answer(
        _ request: URLRequest, from tmdb: [String: Data]
    ) throws -> (Data, URLResponse) {
        guard let url = request.url else { throw TMDBClient.Failure.badResponse }
        let body = tmdb[url.path()]
        let status = body == nil ? 404 : 200
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        guard let response else { throw TMDBClient.Failure.badResponse }
        return (body ?? Data(), response)
    }
}
