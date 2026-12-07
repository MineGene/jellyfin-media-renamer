import Foundation
import Testing

@testable import RenamerCore

struct MediaDetailsTests {
    @Test func readsMatroskaTracks() throws {
        let details = try #require(Matroska.parse(Data(Self.sample)))
        #expect(details.width == 3840)
        #expect(details.height == 2160)
        #expect(details.codec == "HEVC")
        #expect(details.hdr == true)
        #expect(
            details.audio == [
                AudioTrack(channels: 6, language: "eng"), AudioTrack(channels: 2, language: "fr"),
            ])
        #expect(
            details.subtitles == [
                SubtitleTrack(language: "en-AU"),
                SubtitleTrack(language: "eng", forced: true, sdh: false),
                SubtitleTrack(language: "eng", forced: false, sdh: true),
            ])
        #expect(details.duration == 3600)
    }

    @Test func rejectsOtherData() {
        #expect(Matroska.parse(Data()) == nil)
        #expect(Matroska.parse(Data("not a video".utf8)) == nil)
    }

    @Test func readsFileWithSidecars() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let video = folder.appending(path: "Film.mkv")
        try Data(Self.sample).write(to: video)
        let subs = ["Film.srt", "Film.de.forced.srt", "Film.en.sdh.srt"].map {
            folder.appending(path: $0)
        }
        let details = await MediaDetails.read(video, sidecars: subs)
        #expect(details.size == Int64(Self.sample.count))
        #expect(
            details.subtitles.suffix(3) == [
                SubtitleTrack(language: "und"), SubtitleTrack(language: "de", forced: true),
                SubtitleTrack(language: "en", sdh: true),
            ])
        #expect(details.bitrate == Self.sample.count * 8 / 3600)
    }

    @Test func unreadableFileKeepsSize() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mp4")
        try Data(count: 10).write(to: file)
        let details = await MediaDetails.read(file)
        #expect(details.size == 10)
        #expect(details.codec == nil)
        #expect(details.audio.isEmpty)
    }

    @Test func namesCodecs() {
        #expect(MediaDetails.codecName("hvc1") == "HEVC")
        #expect(MediaDetails.codecName("avc1") == "H.264")
        #expect(MediaDetails.codecName("V_MPEG4/ISO/AVC") == "H.264")
        #expect(MediaDetails.codecName("V_AV1") == "AV1")
        #expect(MediaDetails.codecName("apcn") == "ProRes")
        #expect(MediaDetails.codecName("V_THEORA") == "V_THEORA")
    }

    /// A Matroska header: 4K HEVC in PQ, English 5.1 and French stereo, en-AU, forced and SDH
    /// subtitles, one hour long, in a Segment of unknown size; tracks after the first Cluster
    /// are ignored.
    static let sample: [UInt8] = {
        let video = element(
            0xAE,
            element(0x83, uint(1)) + element(0x86, Array("V_MPEGH/ISO/HEVC".utf8))
                + element(
                    0xE0,
                    element(0xB0, uint(3840)) + element(0xBA, uint(2160))
                        + element(0x55B0, element(0x55BA, uint(16)))))
        let english = element(
            0xAE, element(0x83, uint(2)) + element(0xE1, element(0x9F, uint(6))))
        let french = element(
            0xAE,
            element(0x83, uint(2)) + element(0x22_B59C, Array("fre".utf8))
                + element(0x22_B59D, Array("fr".utf8)) + element(0xE1, element(0x9F, uint(2))))
        let subtitle = element(
            0xAE, element(0x83, uint(17)) + element(0x22_B59D, Array("en-AU".utf8)))
        let forced = element(0xAE, element(0x83, uint(17)) + element(0x55AA, uint(1)))
        let sdh = element(
            0xAE, element(0x83, uint(17)) + element(0x536E, Array("English SDH".utf8)))
        let duration = uint(Double(3_600_000).bitPattern)
        let info = element(
            0x1549_A966, element(0x2A_D7B1, uint(1_000_000)) + element(0x4489, duration))
        let tracks = element(0x1654_AE6B, video + english + french + subtitle + forced + sdh)
        let unknownSize: [UInt8] = [0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
        return element(0x1A45_DFA3, element(0x4282, Array("matroska".utf8)))
            + [0x18, 0x53, 0x80, 0x67] + unknownSize + element(0xEC, [0, 0]) + info + tracks
            + element(0x1F43_B675, element(0xE7, uint(0))) + element(0x1654_AE6B, english)
    }()

    /// ID bytes, an 8-byte size, then the body.
    static func element(_ id: UInt64, _ body: [UInt8]) -> [UInt8] {
        let idBytes = uint(id).drop { $0 == 0 }
        return idBytes + [0x01] + uint(UInt64(body.count)).dropFirst() + body
    }

    static func uint(_ value: UInt64) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian) { Array($0) }
    }
}
