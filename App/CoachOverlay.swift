import CoachCore
import SwiftUI

enum Palette {
    static let guide = Color(red: 1.0, green: 0.84, blue: 0.04)
    static let ready = Color(red: 0.20, green: 0.84, blue: 0.42)
}

extension CoachHint {
    var text: String {
        switch self {
        case .findSubject: return "Bir konuya doğrult"
        case .moveCloser: return "Yaklaş ya da zoom yap"
        case .moveBack: return "Biraz uzaklaş"
        case .turnLeft: return "Sola çevir"
        case .turnRight: return "Sağa çevir"
        case .tiltUp: return "Yukarı kaldır"
        case .tiltDown: return "Aşağı indir"
        case .level: return "Telefonu düzelt"
        case .good: return "Şimdi çek"
        }
    }

    var symbol: String {
        switch self {
        case .findSubject: return "viewfinder"
        case .moveCloser: return "plus.magnifyingglass"
        case .moveBack: return "minus.magnifyingglass"
        case .turnLeft: return "arrow.left"
        case .turnRight: return "arrow.right"
        case .tiltUp: return "arrow.up"
        case .tiltDown: return "arrow.down"
        case .level: return "level"
        case .good: return "checkmark.circle.fill"
        }
    }
}

/// Rule-of-thirds lines.
struct ThirdsGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 1...2 {
            let x = rect.minX + rect.width * CGFloat(index) / 3
            let y = rect.minY + rect.height * CGFloat(index) / 3
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

/// Four corner brackets marking where the subject is now.
struct CornerBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.2
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1)
        ]
        for (corner, horizontal, vertical) in corners {
            path.move(to: CGPoint(x: corner.x + arm * horizontal, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + arm * vertical))
        }
        return path
    }
}

/// Everything drawn over the visible picture area: grid, level, subject, target and the hint.
struct CoachOverlay: View {
    @ObservedObject var coach: CoachState
    @ObservedObject var level: LevelState

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let accent = coach.isAligned ? Palette.ready : Palette.guide
            ZStack {
                ThirdsGrid()
                    .stroke(Color.white.opacity(0.3), lineWidth: 0.5)

                levelLine(in: size)

                if let subject = coach.subject {
                    CornerBrackets()
                        .stroke(coach.isAligned ? Palette.ready : Color.white,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: max(subject.width * size.width, 12),
                               height: max(subject.height * size.height, 12))
                        .position(x: subject.midX * size.width, y: subject.midY * size.height)
                }

                if let target = coach.target {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(accent, lineWidth: 2.5)
                        .frame(width: max(target.width * size.width, 12),
                               height: max(target.height * size.height, 12))
                        .position(x: target.midX * size.width, y: target.midY * size.height)
                        .shadow(color: .black.opacity(0.35), radius: 2)
                }

                HintPill(hint: coach.hint, isAligned: coach.isAligned)
                    .fixedSize()
                    .rotationEffect(.degrees(Double(-90 * level.turns)))
                    .position(hintPosition(in: size))
            }
            .animation(.easeOut(duration: 0.16), value: coach.subject)
            .animation(.easeOut(duration: 0.16), value: coach.target)
            .animation(.easeInOut(duration: 0.2), value: coach.isAligned)
            .animation(.easeInOut(duration: 0.25), value: level.turns)
        }
        .clipped()
    }

    /// A fixed pair of marks plus a line that follows the real horizon.
    @ViewBuilder
    private func levelLine(in size: CGSize) -> some View {
        if let roll = level.roll, let tilt = level.tilt, abs(tilt) <= 15 {
            let isLevel = abs(tilt) <= 1.5
            let length = min(size.width, size.height) * 0.34
            let color = isLevel ? Palette.ready : Color.white.opacity(0.85)
            ZStack {
                HStack(spacing: length + 10) {
                    Capsule().fill(color).frame(width: 14, height: 2)
                    Capsule().fill(color).frame(width: 14, height: 2)
                }
                .rotationEffect(.degrees(Double(-90 * level.turns)))

                Capsule()
                    .fill(color)
                    .frame(width: length, height: 2)
                    .rotationEffect(.degrees(-roll))
            }
            .position(x: size.width / 2, y: size.height / 2)
        }
    }

    /// The hint sits at the edge that is "down" for the user, however the phone is held.
    private func hintPosition(in size: CGSize) -> CGPoint {
        let inset: CGFloat = 34
        switch level.turns {
        case 1: return CGPoint(x: size.width - inset, y: size.height / 2)
        case 2: return CGPoint(x: size.width / 2, y: inset)
        case 3: return CGPoint(x: inset, y: size.height / 2)
        default: return CGPoint(x: size.width / 2, y: size.height - inset)
        }
    }
}

struct HintPill: View {
    let hint: CoachHint
    let isAligned: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: hint.symbol)
                .font(.system(size: 15, weight: .semibold))
            Text(hint.text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(isAligned ? Color.black : Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(isAligned ? Palette.ready : Color.black.opacity(0.6))
        )
    }
}
