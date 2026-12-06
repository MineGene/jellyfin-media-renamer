import Foundation

/// File extensions the app loads. Jellyfin-playable single-file containers only;
/// disc images and placeholders are ignored.
public enum MediaFormats {
    public static let video: Set<String> = [
        "3gp", "asf", "avi", "divx", "flv", "m2ts", "m4v", "mk3d", "mkv", "mov",
        "mp4", "mpeg", "mpg", "mts", "ogv", "ts", "webm", "wmv", "xvid",
    ]

    public static let subtitle: Set<String> = [
        "ass", "smi", "srt", "ssa", "sub", "sup", "vtt",
    ]

    public static func isVideo(_ url: URL) -> Bool {
        video.contains(url.pathExtension.lowercased())
    }

    public static func isSubtitle(_ url: URL) -> Bool {
        subtitle.contains(url.pathExtension.lowercased())
    }
}
