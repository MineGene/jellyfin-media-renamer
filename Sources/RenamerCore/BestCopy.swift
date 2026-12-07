import Foundation

/// One way to tell copies of a video apart; the higher value wins.
public enum CopyRule: String, CaseIterable, Codable, Sendable {
    case resolution, hdr, codec, bitrate, channels, subtitles, size

    /// The Settings label and the reason the inspector gives for a kept copy.
    public var title: String {
        switch self {
        case .resolution: "Higher resolution"
        case .hdr: "HDR over SDR"
        case .codec: "HEVC or AV1 over H.264"
        case .bitrate: "Higher bitrate"
        case .channels: "More audio channels"
        case .subtitles: "Has subtitles"
        case .size: "Larger file"
        }
    }

    /// Nil when the file doesn't say, so the rule can't decide.
    func value(_ details: MediaDetails) -> Double? {
        switch self {
        case .resolution:
            details.width.flatMap { width in details.height.map { Double(width * $0) } }
        case .hdr: details.hdr.map { $0 ? 1 : 0 }
        case .codec: details.codec.map { BestCopy.isModern($0) ? 1 : 0 }
        case .bitrate: details.bitrate.map(Double.init)
        case .channels: details.audio.compactMap(\.channels).max().map(Double.init)
        case .subtitles: details.subtitles.isEmpty ? 0 : 1
        case .size: details.size.map(Double.init)
        }
    }
}

/// Settings > Duplicates: rule order with a checkbox each, device limits, losing copies.
public struct CopyPreferences: Codable, Equatable, Sendable {
    public struct Rule: Codable, Equatable, Sendable, Identifiable {
        public var rule: CopyRule
        public var enabled = true
        public var id: CopyRule { rule }
    }

    public enum Losers: String, Codable, Sendable, CaseIterable {
        case leave, moveToFolder, trash
    }

    public var rules = CopyRule.allCases.map { Rule(rule: $0) }
    /// Copies taller than this lose to any copy that fits; nil is no limit.
    public var maxHeight: Int?
    public var avoidModernCodecs = false
    public var avoidHDR = false
    public var losers = Losers.leave

    public init() {}
}

/// Picks the best of a video's copies: copies within the device limits first, then the first
/// enabled rule that tells the leaders apart.
public enum BestCopy {
    public enum Reason: Equatable, Sendable {
        case deviceLimits
        case rule(CopyRule)
    }

    public struct Pick: Equatable, Sendable {
        public var index: Int
        public var reason: Reason
    }

    /// The best copy and why, or nil when no limit or rule tells the copies apart.
    public static func pick(_ copies: [MediaDetails], _ preferences: CopyPreferences) -> Pick? {
        let fitting = copies.indices.filter { fits(copies[$0], preferences) }
        var leaders = fitting.isEmpty ? Array(copies.indices) : fitting
        if leaders.count == 1, copies.count > 1 {
            return Pick(index: leaders[0], reason: .deviceLimits)
        }
        for entry in preferences.rules where entry.enabled {
            let values = leaders.map { entry.rule.value(copies[$0]) }
            let known = values.compactMap { $0 }
            guard known.count == values.count, Set(known).count > 1, let best = known.max()
            else { continue }
            leaders = zip(leaders, known).filter { $0.1 == best }.map(\.0)
            if leaders.count == 1 { return Pick(index: leaders[0], reason: .rule(entry.rule)) }
        }
        return nil
    }

    static func isModern(_ codec: String) -> Bool { ["HEVC", "AV1"].contains(codec) }

    static func fits(_ details: MediaDetails, _ preferences: CopyPreferences) -> Bool {
        if let max = preferences.maxHeight, let height = details.height, height > max {
            return false
        }
        if preferences.avoidHDR, details.hdr == true { return false }
        if preferences.avoidModernCodecs, details.codec.map(isModern) == true { return false }
        return true
    }
}
