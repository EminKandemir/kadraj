import Foundation

/// Brightness figures sampled from one camera frame. Values are 8-bit luma (0...255).
public struct LumaStats: Sendable, Equatable {
    /// Average over the visible picture.
    public var mean: Double
    /// Average over the middle of the subject. Nil without a subject.
    public var subjectMean: Double?
    /// Average over everything outside the subject. Nil without a subject.
    public var backgroundMean: Double?
    /// Share of samples that are nearly white.
    public var brightFraction: Double
    /// Share of samples that are nearly black.
    public var darkFraction: Double

    public init(mean: Double, subjectMean: Double?, backgroundMean: Double?, brightFraction: Double, darkFraction: Double) {
        self.mean = mean
        self.subjectMean = subjectMean
        self.backgroundMean = backgroundMean
        self.brightFraction = brightFraction
        self.darkFraction = darkFraction
    }
}

public enum LightIssue: Sendable, Equatable {
    /// The subject is much darker than what is behind it.
    case backlit
    /// The whole scene is very dark.
    case tooDark
    /// A large part of the picture is burnt out.
    case blownHighlights
}

public enum LightMeter {
    public static func issue(for stats: LumaStats) -> LightIssue? {
        if let subject = stats.subjectMean, let background = stats.backgroundMean,
           background >= 120, subject < 90, subject <= background * 0.6 {
            return .backlit
        }
        if stats.mean < 38 {
            return .tooDark
        }
        if stats.brightFraction > 0.35 {
            return .blownHighlights
        }
        return nil
    }
}

/// Shows a light warning only after it has been seen a few times in a row, and
/// clears it only after it has been absent a few times, so it does not flicker.
public struct LightDebouncer: Sendable {
    public var showAfter = 3
    public var clearAfter = 2

    private var shown: LightIssue?
    private var candidate: LightIssue?
    private var streak = 0

    public init() {}

    public mutating func update(_ reading: LightIssue?) -> LightIssue? {
        if reading == candidate {
            streak += 1
        } else {
            candidate = reading
            streak = 1
        }
        if let reading, streak >= showAfter {
            shown = reading
        } else if reading == nil, streak >= clearAfter {
            shown = nil
        }
        return shown
    }
}
