import Foundation
import Testing

@testable import RenamerCore

struct BestCopyTests {
    static func copy(
        _ height: Int, codec: String = "H.264", hdr: Bool = false, size: Int64 = 1_000,
        channels: Int = 2, subtitles: Int = 0
    ) -> MediaDetails {
        var details = MediaDetails()
        details.width = height * 16 / 9
        details.height = height
        details.codec = codec
        details.hdr = hdr
        details.size = size
        details.duration = 100
        details.audio = [AudioTrack(channels: channels, language: "eng")]
        details.subtitles = Array(repeating: SubtitleTrack(language: "eng"), count: subtitles)
        return details
    }

    /// `"1 resolution"`: index of the kept copy and the deciding rule.
    func best(_ copies: [MediaDetails], _ preferences: CopyPreferences) -> String? {
        guard let pick = BestCopy.pick(copies, preferences) else { return nil }
        switch pick.reason {
        case .deviceLimits: return "\(pick.index) limits"
        case .rule(let rule): return "\(pick.index) \(rule.rawValue)"
        }
    }

    @Test func defaultOrder() {
        let standard = CopyPreferences()
        let (c720, c1080) = (Self.copy(720), Self.copy(1080))
        #expect(best([c720, c1080], standard) == "1 resolution")
        let sdr = Self.copy(2160, size: 9_000)
        let hdr = Self.copy(2160, hdr: true)
        #expect(best([sdr, hdr], standard) == "1 hdr")
        let hevc = Self.copy(1080, codec: "HEVC")
        #expect(best([Self.copy(1080, size: 9_000), hevc], standard) == "1 codec")
        #expect(best([c1080, Self.copy(1080, size: 2_000)], standard) == "1 bitrate")
        #expect(best([Self.copy(1080, channels: 6), c1080], standard) == "0 channels")
        #expect(best([c1080, Self.copy(1080, subtitles: 1)], standard) == "1 subtitles")
        #expect(best([c1080, c1080], standard) == nil)
    }

    @Test func reorderedAndDisabledRules() {
        var preferences = CopyPreferences()
        preferences.rules.removeAll { $0.rule == .size }
        preferences.rules.insert(.init(rule: .size), at: 0)
        let small4K = Self.copy(2160, size: 1_000)
        let big1080 = Self.copy(1080, size: 5_000)
        #expect(best([small4K, big1080], preferences) == "1 size")
        preferences.rules[0].enabled = false
        preferences.rules[1].enabled = false
        #expect(best([small4K, big1080], preferences) == "1 bitrate")
    }

    @Test func deviceLimits() {
        var preferences = CopyPreferences()
        preferences.maxHeight = 1080
        let uhd = Self.copy(2160, codec: "HEVC", hdr: true)
        #expect(best([uhd, Self.copy(1080)], preferences) == "1 limits")
        #expect(best([uhd, Self.copy(2160)], preferences) == "0 hdr")
        preferences = CopyPreferences()
        preferences.avoidHDR = true
        #expect(best([uhd, Self.copy(720)], preferences) == "1 limits")
        preferences = CopyPreferences()
        preferences.avoidModernCodecs = true
        let avc = Self.copy(1080, codec: "H.264")
        #expect(best([Self.copy(1080, codec: "AV1"), avc], preferences) == "1 limits")
    }

    @Test func unknownValuesDontDecide() {
        let empty = MediaDetails()
        #expect(best([empty, empty], CopyPreferences()) == nil)
        var sized = empty
        sized.size = 10
        #expect(best([empty, sized], CopyPreferences()) == nil)
    }

    @Test func preferencesRoundTrip() throws {
        var preferences = CopyPreferences()
        preferences.maxHeight = 720
        preferences.losers = .trash
        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(CopyPreferences.self, from: data) == preferences)
    }
}
