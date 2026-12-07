import RenamerCore
import SwiftUI

/// Inspector section with what the selected video holds, side by side with its duplicates:
/// the kept copy has a checkmark and the deciding rule; Keep This Copy overrides.
struct FileDetailsSection: View {
    let list: MediaList
    let id: URL

    var body: some View {
        let copies = list.copies(of: id)
        let kept = list.kept(among: id)
        Section(copies.count > 1 ? "Compare Copies" : "File Details") {
            if copies.count > 1, let kept {
                LabeledContent("Kept", value: "\(kept.reason) (\(label(kept.url)))")
                    .accessibilityIdentifier("keptReason")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                if copies.count > 1 {
                    GridRow {
                        Text(verbatim: "")
                        ForEach(copies, id: \.self) { url in
                            if kept?.url == url {
                                Label(label(url), systemImage: "checkmark").bold().help(url.path)
                            } else {
                                Text(label(url)).bold().help(url.path)
                            }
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
                if copies.count > 1 {
                    GridRow {
                        Text(verbatim: "")
                        ForEach(copies, id: \.self) { url in
                            // A better incoming copy waits for Replace even though it is the pick.
                            if kept?.url != url || list.better[url] != nil {
                                Button(keepTitle(url, copies)) { list.keep(url, among: copies) }
                            }
                        }
                    }
                }
            }
            .font(.callout)
            .textSelection(.enabled)
            if list.canKeepBoth([id]) {
                Button("Keep Both as Versions") { list.keepBoth([id]) }
            }
        }
        .task(id: copies) { await list.loadDetails(copies) }
    }

    /// Keeping a listed copy over a library copy replaces the library copy when applied.
    private func keepTitle(_ url: URL, _ copies: [URL]) -> String {
        let listed = Set(list.rows.map(\.id))
        return listed.contains(url) && !copies.allSatisfy(listed.contains)
            ? "Replace" : "Keep This Copy"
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
            // `5.1 · English`, or just `Stereo` when the track names no language.
            let tracks = details.audio.map { track in
                let parts = [channels(track.channels), language(track.language)].compactMap { $0 }
                return parts.isEmpty ? "Unknown" : parts.joined(separator: " · ")
            }
            return tracks.isEmpty ? none : tracks.joined(separator: "\n")
        case "Subtitles":
            // Each kind once: `English, English (Forced), English (SDH)`.
            var seen = Set<String>()
            let tracks = details.subtitles.map(subtitle).filter { seen.insert($0).inserted }
            return tracks.isEmpty ? none : tracks.joined(separator: ", ")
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

    private static func channels(_ count: Int?) -> String? {
        switch count {
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        case let count?: "\(count) ch"
        case nil: nil
        }
    }

    private static func subtitle(_ track: SubtitleTrack) -> String {
        let name = language(track.language) ?? "Unknown"
        if track.forced { return "\(name) (Forced)" }
        if track.sdh { return "\(name) (SDH)" }
        return name
    }

    /// `eng`, `en` and `en-AU` read as English; nil when the file names no language.
    private static func language(_ code: String) -> String? {
        guard !code.isEmpty, code != "und" else { return nil }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }
}
