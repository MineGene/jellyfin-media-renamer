import AVFoundation
import Foundation

/// What a video file holds, read locally from its headers. Unknown values are nil.
public struct MediaDetails: Equatable, Sendable {
    public var width: Int?
    public var height: Int?
    /// Display name such as `HEVC`, `H.264` or `AV1`.
    public var codec: String?
    public var hdr: Bool?
    public var audio: [AudioTrack] = []
    /// Embedded subtitle tracks, then sidecar files.
    public var subtitles: [SubtitleTrack] = []
    public var duration: Double?
    public var size: Int64?

    public init() {}

    /// Average bits per second over the whole file.
    public var bitrate: Int? {
        guard let size, let duration, duration > 0 else { return nil }
        return Int(Double(size) * 8 / duration)
    }

    /// Reads `video` (Matroska headers, else AVFoundation) and the languages of its sidecars.
    public static func read(_ video: URL, sidecars: [URL] = []) async -> MediaDetails {
        let ext = video.pathExtension.lowercased()
        var details = MediaDetails()
        if ["mkv", "mk3d", "webm"].contains(ext) {
            details = Matroska.read(video) ?? details
        } else {
            details = await asset(video)
        }
        let values = try? video.resourceValues(forKeys: [.fileSizeKey])
        details.size = values?.fileSize.map(Int64.init)
        details.subtitles += sidecars.map { sidecar($0, video: video) }
        return details
    }

    /// `Film.en.forced.srt` next to `Film.mkv` is forced English; `Film.srt` has no language.
    static func sidecar(_ file: URL, video: URL) -> SubtitleTrack {
        let base = video.deletingPathExtension().lastPathComponent
        let rest = file.deletingPathExtension().lastPathComponent.dropFirst(base.count)
        let tags = rest.lowercased().split(separator: ".")
        let flags = ["forced", "sdh", "cc", "default"]
        return SubtitleTrack(
            language: tags.first { !flags.contains(String($0)) }.map(String.init) ?? "und",
            forced: tags.contains("forced"), sdh: tags.contains("sdh") || tags.contains("cc"))
    }

    /// Codec display name for an MP4 four-character code or a Matroska codec ID.
    static func codecName(_ code: String) -> String {
        switch code {
        case "hvc1", "hev1", "dvh1", "dvhe", "V_MPEGH/ISO/HEVC": "HEVC"
        case "avc1", "avc3", "V_MPEG4/ISO/AVC": "H.264"
        case "av01", "V_AV1": "AV1"
        case "vp09", "V_VP9": "VP9"
        case "V_VP8": "VP8"
        case "mp4v", "V_MPEG4/ISO/ASP", "V_MPEG4/ISO/SP": "MPEG-4"
        case "V_MPEG2": "MPEG-2"
        default: code.hasPrefix("ap") ? "ProRes" : code
        }
    }

    private static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func asset(_ url: URL) async -> MediaDetails {
        var details = MediaDetails()
        let asset = AVURLAsset(url: url)
        details.duration = (try? await asset.load(.duration))?.seconds
        let tracks = (try? await asset.load(.tracks)) ?? []
        for track in tracks {
            let formats = (try? await track.load(.formatDescriptions)) ?? []
            let language = (try? await track.load(.extendedLanguageTag)) ?? "und"
            switch track.mediaType {
            case .video where details.codec == nil:
                let size = try? await track.load(.naturalSize)
                details.width = size.map { Int($0.width) }
                details.height = size.map { Int($0.height) }
                details.codec = formats.first.map { codecName(fourCC($0.mediaSubType.rawValue)) }
                let traits = (try? await track.load(.mediaCharacteristics)) ?? []
                details.hdr = traits.contains(.containsHDRVideo)
            case .audio:
                let channels = formats.first?.audioStreamBasicDescription?.mChannelsPerFrame
                details.audio.append(
                    AudioTrack(channels: channels.map(Int.init), language: language))
            case .subtitle, .closedCaption:
                let traits = (try? await track.load(.mediaCharacteristics)) ?? []
                details.subtitles.append(
                    SubtitleTrack(
                        language: language, forced: traits.contains(.containsOnlyForcedSubtitles),
                        sdh: track.mediaType == .closedCaption
                            || traits.contains(.describesMusicAndSoundForAccessibility)))
            default: break
            }
        }
        return details
    }
}

public struct SubtitleTrack: Equatable, Sendable {
    /// ISO 639 or BCP 47 code; `und` when the file names none.
    public var language: String
    public var forced = false
    /// Subtitles for the deaf and hard of hearing, or closed captions.
    public var sdh = false

    public init(language: String, forced: Bool = false, sdh: Bool = false) {
        self.language = language
        self.forced = forced
        self.sdh = sdh
    }
}

public struct AudioTrack: Equatable, Sendable {
    public var channels: Int?
    /// ISO 639 or BCP 47 code; `und` when the file names none.
    public var language: String

    public init(channels: Int?, language: String) {
        self.channels = channels
        self.language = language
    }
}

/// Reads track headers from the start of a Matroska file, which AVFoundation can't open.
enum Matroska {
    static func read(_ url: URL) -> MediaDetails? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        return (try? file.read(upToCount: 2 << 20)).flatMap(parse)
    }

    /// Parses EBML header, Segment Info and Tracks; stops at the first Cluster.
    static func parse(_ data: Data) -> MediaDetails? {
        var reader = Reader(data: data)
        guard let header = reader.next(), header.id == 0x1A45_DFA3 else { return nil }
        reader.skip(header)
        guard reader.next()?.id == 0x1853_8067 else { return nil }
        var details = MediaDetails()
        var scale = 1_000_000.0
        var duration: Double?
        while let element = reader.next(), element.id != 0x1F43_B675 {
            switch element.id {
            case 0x1549_A966:  // Info
                for child in reader.children(of: element) {
                    if child.id == 0x2A_D7B1 { scale = Double(reader.uint(child)) }
                    if child.id == 0x4489 { duration = reader.float(child) }
                }
            case 0x1654_AE6B:  // Tracks
                for entry in reader.children(of: element) where entry.id == 0xAE {
                    track(entry, &reader, into: &details)
                }
            default:
                reader.skip(element)
            }
        }
        details.duration = duration.map { $0 * scale / 1_000_000_000 }
        return details
    }

    private static func track(
        _ entry: Reader.Element, _ reader: inout Reader, into details: inout MediaDetails
    ) {
        var type: UInt64 = 0
        var codec = ""
        var legacy = "eng"
        var bcp47: String?
        var width: Int?
        var height: Int?
        var transfer: UInt64?
        var channels: Int?
        var forced = false
        var sdh = false
        for child in reader.children(of: entry) {
            switch child.id {
            case 0x83: type = reader.uint(child)
            case 0x86: codec = reader.string(child)
            case 0x22_B59C: legacy = reader.string(child)
            case 0x22_B59D: bcp47 = reader.string(child)
            case 0x55AA: forced = reader.uint(child) == 1
            case 0x55AB: sdh = reader.uint(child) == 1
            case 0x536E:  // Name, often the only place that says Forced or SDH
                let name = reader.string(child).lowercased()
                forced = forced || name.contains("forced")
                sdh = sdh || name.contains("sdh")
            case 0xE0:  // Video
                for video in reader.children(of: child) {
                    if video.id == 0xB0 { width = Int(reader.uint(video)) }
                    if video.id == 0xBA { height = Int(reader.uint(video)) }
                    if video.id == 0x55B0 {  // Colour
                        for colour in reader.children(of: video) where colour.id == 0x55BA {
                            transfer = reader.uint(colour)
                        }
                    }
                }
            case 0xE1:  // Audio
                for audio in reader.children(of: child) where audio.id == 0x9F {
                    channels = Int(reader.uint(audio))
                }
            default: break
            }
        }
        let language = bcp47 ?? legacy
        switch type {
        case 1 where details.codec == nil:
            details.codec = MediaDetails.codecName(codec)
            details.width = width
            details.height = height
            // PQ (16) and HLG (18) transfer functions are HDR.
            details.hdr = transfer == 16 || transfer == 18
        case 2: details.audio.append(AudioTrack(channels: channels, language: language))
        case 17:
            details.subtitles.append(SubtitleTrack(language: language, forced: forced, sdh: sdh))
        default: break
        }
    }

    /// EBML element reader over a buffer; stops cleanly at the end of the data.
    struct Reader {
        struct Element {
            var id: UInt64
            var start: Int
            var end: Int
        }

        let data: Data
        var offset: Int

        init(data: Data) {
            self.data = data
            offset = data.startIndex
        }

        /// The next element header; its body starts at `offset`.
        mutating func next(within end: Int? = nil) -> Element? {
            let limit = end ?? data.endIndex
            guard offset < limit, let id = vint(keepMarker: true),
                let size = vint(keepMarker: false)
            else { return nil }
            let end = size.isUnknown ? limit : min(offset + Int(clamping: size.value), limit)
            return Element(id: id.value, start: offset, end: end)
        }

        mutating func skip(_ element: Element) { offset = element.end }

        mutating func children(of element: Element) -> [Element] {
            offset = element.start
            var result: [Element] = []
            while let child = next(within: element.end) {
                result.append(child)
                offset = child.end
            }
            offset = element.end
            return result
        }

        func uint(_ element: Element) -> UInt64 {
            data[element.start..<element.end].prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
        }

        func float(_ element: Element) -> Double? {
            let bits = uint(element)
            switch element.end - element.start {
            case 4: return Double(Float(bitPattern: UInt32(bits)))
            case 8: return Double(bitPattern: bits)
            default: return nil
            }
        }

        func string(_ element: Element) -> String {
            let bytes = data[element.start..<element.end].prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }

        private mutating func vint(keepMarker: Bool) -> (value: UInt64, isUnknown: Bool)? {
            guard offset < data.endIndex else { return nil }
            let first = data[offset]
            let length = first.leadingZeroBitCount + 1
            guard length <= 8, offset + length <= data.endIndex else { return nil }
            var value = UInt64(keepMarker ? first : first & (0xFF >> length))
            var allOnes = value == UInt64(0xFF >> length)
            for byte in data[(offset + 1)..<(offset + length)] {
                value = value << 8 | UInt64(byte)
                allOnes = allOnes && byte == 0xFF
            }
            offset += length
            return (value, !keepMarker && allOnes)
        }
    }
}
