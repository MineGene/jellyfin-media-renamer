import RenamerCore
import SwiftUI

/// Inspector section with what the selected video holds, side by side with its duplicates.
struct FileDetailsSection: View {
    let list: MediaList
    let id: URL

    var body: some View {
        let copies = list.copies(of: id)
        Section(copies.count > 1 ? "Compare Copies" : "File Details") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                if copies.count > 1 {
                    GridRow {
                        Text(verbatim: "")
                        ForEach(copies, id: \.self) { url in
                            Text(label(url)).bold().help(url.path)
                        }
                    }
                }
                ForEach(Self.titles, id: \.self) { title in
                    GridRow {
                        Text(title).foregroundStyle(.secondary)
                        ForEach(copies, id: \.self) { url in
                            Text(list.details[url].map { Self.value(title, $0) } ?? "…")
                        }
                    }
                }
            }
            .font(.callout)
            .textSelection(.enabled)
        }
        .task(id: copies) { await list.loadDetails(copies) }
    }

    private func label(_ url: URL) -> String {
        if url == id { return "This File" }
        return list.rows.contains { $0.id == url } ? "Listed" : "In Library"
    }

    static let titles = [
        "Resolution", "Video", "Dynamic Range", "Audio", "Subtitles", "Runtime", "Size", "Bitrate",
    ]

    static func value(_ title: String, _ details: MediaDetails) -> String {
        let none = "—"
        switch title {
        case "Resolution":
            guard let width = details.width, let height = details.height else { return none }
            return "\(width) × \(height)"
        case "Video":
            return details.codec ?? none
        case "Dynamic Range":
            return details.hdr.map { $0 ? "HDR" : "SDR" } ?? none
        case "Audio":
            let tracks = details.audio.map { "\(channels($0.channels)) \(language($0.language))" }
            return tracks.isEmpty ? none : tracks.joined(separator: "\n")
        case "Subtitles":
            let languages = details.subtitles.map(language)
            return languages.isEmpty ? none : languages.joined(separator: ", ")
        case "Runtime":
            guard let duration = details.duration else { return none }
            return Duration.seconds(duration).formatted(
                .units(allowed: [.hours, .minutes], width: .abbreviated))
        case "Size":
            return details.size?.formatted(.byteCount(style: .file)) ?? none
        case "Bitrate":
            guard let bitrate = details.bitrate else { return none }
            let megabits = Double(bitrate) / 1_000_000
            return megabits.formatted(.number.precision(.fractionLength(1))) + " Mb/s"
        default:
            return none
        }
    }

    private static func channels(_ count: Int?) -> String {
        switch count {
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        case let count?: "\(count) ch"
        case nil: "Audio"
        }
    }

    /// `eng`, `en` and `en-AU` read as English; unknown codes stay as they are.
    private static func language(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }
}
