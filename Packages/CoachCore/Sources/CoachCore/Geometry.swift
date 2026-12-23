import CoreGraphics
import Foundation

/// What the detector believes the main subject is.
public enum SubjectKind: Sendable, Equatable {
    case person
    case face
    case object
}

/// A detected subject. `rect` is normalized (0...1) with the origin at the top-left corner.
public struct Subject: Sendable, Equatable {
    public var rect: CGRect
    public var kind: SubjectKind

    public init(rect: CGRect, kind: SubjectKind) {
        self.rect = rect
        self.kind = kind
    }
}

/// Converts between screen coordinates (the portrait-locked UI) and upright coordinates
/// (the picture as the user sees the world). `turns` counts the quarter turns the phone
/// is rotated clockwise from portrait.
public enum Upright {
    static func normalized(_ turns: Int) -> Int {
        ((turns % 4) + 4) % 4
    }

    /// Screen point -> upright point.
    public static func point(_ p: CGPoint, turns: Int) -> CGPoint {
        switch normalized(turns) {
        case 1: return CGPoint(x: 1 - p.y, y: p.x)
        case 2: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 3: return CGPoint(x: p.y, y: 1 - p.x)
        default: return p
        }
    }

    /// Upright point -> screen point.
    public static func screenPoint(_ p: CGPoint, turns: Int) -> CGPoint {
        point(p, turns: 4 - normalized(turns))
    }

    /// Screen rect -> upright rect.
    public static func rect(_ r: CGRect, turns: Int) -> CGRect {
        span(point(CGPoint(x: r.minX, y: r.minY), turns: turns),
             point(CGPoint(x: r.maxX, y: r.maxY), turns: turns))
    }

    /// Upright rect -> screen rect.
    public static func screenRect(_ r: CGRect, turns: Int) -> CGRect {
        span(screenPoint(CGPoint(x: r.minX, y: r.minY), turns: turns),
             screenPoint(CGPoint(x: r.maxX, y: r.maxY), turns: turns))
    }

    private static func span(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

/// How the phone is held, derived from gravity.
public struct DeviceAttitude: Sendable, Equatable {
    /// Quarter turns clockwise from portrait (0...3).
    public var turns: Int
    /// Degrees off level inside the current quarter. Nil while the phone lies flat.
    public var tilt: Double?
    /// Total clockwise rotation in degrees. Nil while the phone lies flat.
    public var roll: Double?

    public init(turns: Int, tilt: Double?, roll: Double?) {
        self.turns = turns
        self.tilt = tilt
        self.roll = roll
    }
}

public enum AttitudeMath {
    /// Gravity is given in the device frame: x to the right of the screen, y to its top,
    /// z out of the screen. The quarter only changes once the phone is well past the
    /// diagonal, so the guide does not flicker around 45 degrees.
    public static func attitude(gx: Double, gy: Double, gz: Double, previousTurns: Int) -> DeviceAttitude {
        let previous = Upright.normalized(previousTurns)
        if abs(gz) > 0.85 {
            return DeviceAttitude(turns: previous, tilt: nil, roll: nil)
        }
        let roll = atan2(gx, -gy) * 180 / .pi
        var turns = previous
        if abs(wrap(roll - Double(previous) * 90)) > 55 {
            turns = Upright.normalized(Int((roll / 90).rounded()))
        }
        return DeviceAttitude(turns: turns, tilt: wrap(roll - Double(turns) * 90), roll: roll)
    }

    static func wrap(_ degrees: Double) -> Double {
        var value = degrees.truncatingRemainder(dividingBy: 360)
        if value > 180 { value -= 360 }
        if value < -180 { value += 360 }
        return value
    }
}

/// Picture shapes the user can choose. Ratios are width / height with the phone in portrait.
public enum AspectOption: String, CaseIterable, Sendable, Identifiable {
    case threeFour
    case fourFive
    case square
    case nineSixteen

    public var id: String { rawValue }

    public var portraitRatio: CGFloat {
        switch self {
        case .threeFour: return 3.0 / 4.0
        case .fourFive: return 4.0 / 5.0
        case .square: return 1
        case .nineSixteen: return 9.0 / 16.0
        }
    }

    public var label: String {
        switch self {
        case .threeFour: return "3:4"
        case .fourFive: return "4:5"
        case .square: return "1:1"
        case .nineSixteen: return "9:16"
        }
    }
}

public enum CropMath {
    /// The centered part of a portrait frame (`sourceRatio`, the 3:4 sensor) that stays
    /// visible for a picture shape, in normalized units.
    public static func visibleRect(ratio: CGFloat, sourceRatio: CGFloat = 3.0 / 4.0) -> CGRect {
        if ratio >= sourceRatio {
            let height = sourceRatio / ratio
            return CGRect(x: 0, y: (1 - height) / 2, width: 1, height: height)
        }
        let width = ratio / sourceRatio
        return CGRect(x: (1 - width) / 2, y: 0, width: width, height: 1)
    }

    /// Re-expresses a full-frame rect in the units of the visible part, clipped to it.
    /// Returns nil when less than 30 % of the rect is visible.
    public static func normalize(_ rect: CGRect, in visible: CGRect) -> CGRect? {
        let clipped = rect.intersection(visible)
        guard !clipped.isNull, rect.width > 0, rect.height > 0, visible.width > 0, visible.height > 0 else {
            return nil
        }
        guard (clipped.width * clipped.height) / (rect.width * rect.height) >= 0.3 else { return nil }
        return CGRect(x: (clipped.minX - visible.minX) / visible.width,
                      y: (clipped.minY - visible.minY) / visible.height,
                      width: clipped.width / visible.width,
                      height: clipped.height / visible.height)
    }

    /// Centered pixel crop for an upright photo. A landscape photo gets the turned shape
    /// (3:4 becomes 4:3 and so on).
    public static func centerCrop(size: CGSize, option: AspectOption) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: size) }
        let landscape = size.width > size.height
        let target = landscape ? 1 / option.portraitRatio : option.portraitRatio
        var width = size.width
        var height = size.height
        if target > width / height {
            height = min((width / target).rounded(), size.height)
        } else {
            width = min((height * target).rounded(), size.width)
        }
        return CGRect(x: ((size.width - width) / 2).rounded(.down),
                      y: ((size.height - height) / 2).rounded(.down),
                      width: width,
                      height: height)
    }
}
