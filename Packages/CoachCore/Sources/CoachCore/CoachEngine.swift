import CoreGraphics
import Foundation

/// The single next step shown to the user. Directions describe how to move the camera.
public enum CoachHint: Sendable, Equatable {
    case findSubject
    case moveCloser
    case moveBack
    case turnLeft
    case turnRight
    case tiltUp
    case tiltDown
    case level
    case good
}

public struct Advice: Sendable, Equatable {
    public var hint: CoachHint
    /// Where the subject should sit, in upright normalized units. Nil when no placement applies.
    public var target: CGRect?
    public var isAligned: Bool
    /// The composition point chosen for this advice; fed back in to keep the choice stable.
    public var anchor: CGPoint?

    public init(hint: CoachHint, target: CGRect?, isAligned: Bool, anchor: CGPoint?) {
        self.hint = hint
        self.target = target
        self.isAligned = isAligned
        self.anchor = anchor
    }
}

/// Rule-based composition coach: rule of thirds, headroom for people, subject size and
/// a level horizon. All rects are upright and normalized with the origin at the top-left.
public struct CoachEngine: Sendable {
    public var enterTolerance: CGFloat = 0.05
    public var stayTolerance: CGFloat = 0.085
    public var enterLevel: Double = 1.5
    public var stayLevel: Double = 3.0
    /// Beyond this the tilt is treated as deliberate and ignored.
    public var maxLevel: Double = 15

    public init() {}

    public func advise(subject: Subject?, tilt: Double?, previous: Advice?) -> Advice {
        let wasAligned = previous?.isAligned ?? false
        let levelLimit = wasAligned ? stayLevel : enterLevel
        var levelOff = false
        if let tilt {
            let amount = abs(tilt)
            levelOff = amount > levelLimit && amount <= maxLevel
        }

        guard let subject else {
            return Advice(hint: levelOff ? .level : .findSubject, target: nil, isAligned: false, anchor: nil)
        }

        let r = subject.rect
        let touchesTop = r.minY < 0.02
        let touchesBottom = r.maxY > 0.98
        let touchesLeft = r.minX < 0.02
        let touchesRight = r.maxX > 0.98

        // A salient region covering most of the frame is a scene, not a subject: only the horizon matters.
        if subject.kind == .object, r.width * r.height > 0.6 {
            return Advice(hint: levelOff ? .level : .good, target: nil, isAligned: !levelOff, anchor: nil)
        }

        switch subject.kind {
        case .person:
            if touchesTop && touchesBottom {
                return Advice(hint: .moveBack, target: nil, isAligned: false, anchor: nil)
            }
            if r.height < 0.25 && !touchesTop && !touchesBottom {
                return Advice(hint: .moveCloser, target: nil, isAligned: false, anchor: nil)
            }
        case .face:
            if r.height > 0.62 {
                return Advice(hint: .moveBack, target: nil, isAligned: false, anchor: nil)
            }
        case .object:
            let edges = [touchesTop, touchesBottom, touchesLeft, touchesRight].filter { $0 }.count
            if edges >= 3 {
                return Advice(hint: .moveBack, target: nil, isAligned: false, anchor: nil)
            }
            if max(r.width, r.height) < 0.2 {
                return Advice(hint: .moveCloser, target: nil, isAligned: false, anchor: nil)
            }
        }

        let third: CGFloat = 1.0 / 3.0
        let previousAnchor = previous?.anchor

        var xChoices: [CGFloat] = [third, 2 * third]
        if r.width > 0.45 || abs(r.midX - 0.5) < 0.07 {
            xChoices.append(0.5)
        }
        let anchorX = Self.nearest(xChoices, to: r.midX, sticky: previousAnchor?.x)

        var anchorY: CGFloat
        var clampVertically = true
        switch subject.kind {
        case .person:
            if touchesBottom {
                // Half-body shot: keep the head near the top with a little headroom.
                anchorY = 0.1 + r.height / 2
                clampVertically = false
            } else {
                let headroom = min(max((1 - r.height) * 0.4, 0.06), 0.2)
                anchorY = headroom + r.height / 2
            }
        case .face:
            // Eyes sit about 40 % down the face box; put them on the upper third line.
            anchorY = max(third - 0.4 * r.height, 0.04) + r.height / 2
        case .object:
            var yChoices: [CGFloat] = [third, 2 * third]
            if r.height > 0.45 || abs(r.midY - 0.5) < 0.07 {
                yChoices.append(0.5)
            }
            anchorY = Self.nearest(yChoices, to: r.midY, sticky: previousAnchor?.y)
        }

        var centerX = anchorX
        var centerY = anchorY
        if r.width < 0.96 {
            centerX = min(max(centerX, r.width / 2 + 0.02), 1 - r.width / 2 - 0.02)
        }
        if clampVertically, r.height < 0.96 {
            centerY = min(max(centerY, r.height / 2 + 0.02), 1 - r.height / 2 - 0.02)
        }

        let target = CGRect(x: centerX - r.width / 2, y: centerY - r.height / 2, width: r.width, height: r.height)
        let anchor = CGPoint(x: anchorX, y: anchorY)
        let dx = centerX - r.midX
        let dy = centerY - r.midY
        let tolerance = wasAligned ? stayTolerance : enterTolerance

        if abs(dx) > tolerance || abs(dy) > tolerance {
            let hint: CoachHint
            if abs(dx) >= abs(dy) {
                // The subject has to move right in the frame, so the camera turns left.
                hint = dx > 0 ? .turnLeft : .turnRight
            } else {
                // The subject has to move down in the frame, so the camera tilts up.
                hint = dy > 0 ? .tiltUp : .tiltDown
            }
            return Advice(hint: hint, target: target, isAligned: false, anchor: anchor)
        }
        if levelOff {
            return Advice(hint: .level, target: target, isAligned: false, anchor: anchor)
        }
        return Advice(hint: .good, target: target, isAligned: true, anchor: anchor)
    }

    /// Picks the choice nearest to `value`. The previously chosen one gets a head start so
    /// the target does not jump between two lines when the subject sits between them.
    static func nearest(_ choices: [CGFloat], to value: CGFloat, sticky: CGFloat?) -> CGFloat {
        var best = choices[0]
        var bestCost = CGFloat.greatestFiniteMagnitude
        for choice in choices {
            var cost = abs(choice - value)
            if let sticky, abs(sticky - choice) < 0.0001 {
                cost -= 0.06
            }
            if cost < bestCost {
                bestCost = cost
                best = choice
            }
        }
        return best
    }
}

/// Steadies the detected subject between analysis frames and bridges short dropouts.
public struct SubjectSmoother: Sendable {
    public var alpha: CGFloat = 0.4
    public var holdTime: Double = 0.7

    private var current: Subject?
    private var lastSeen: Double = 0

    public init() {}

    public mutating func update(_ detection: Subject?, at time: Double) -> Subject? {
        guard let detection else {
            if current != nil, time - lastSeen > holdTime {
                current = nil
            }
            return current
        }
        lastSeen = time
        if let previous = current, previous.kind == detection.kind,
           Self.overlap(previous.rect, detection.rect) > 0.15 {
            let a = previous.rect
            let b = detection.rect
            let rect = CGRect(x: a.minX + (b.minX - a.minX) * alpha,
                              y: a.minY + (b.minY - a.minY) * alpha,
                              width: a.width + (b.width - a.width) * alpha,
                              height: a.height + (b.height - a.height) * alpha)
            current = Subject(rect: rect, kind: detection.kind)
        } else {
            current = detection
        }
        return current
    }

    /// Intersection over union.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        if intersection.isNull { return 0 }
        let shared = intersection.width * intersection.height
        let total = a.width * a.height + b.width * b.height - shared
        return total > 0 ? shared / total : 0
    }
}
