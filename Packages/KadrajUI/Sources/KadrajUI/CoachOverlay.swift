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

                VStack(spacing: 6) {
                    if let light = coach.light {
                        LightPill(issue: light)
                    }
                    HintPill(hint: coach.hint, isAligned: coach.isAligned)
                }
                .fixedSize()
                .rotationEffect(.degrees(Double(-90 * level.turns)))
                .position(hintPosition(in: size))
            }
            .animation(.easeInOut(duration: 0.2), value: coach.light)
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
        let inset: CGFloat = coach.light == nil ? 34 : 54
        switch level.turns {
        case 1: return CGPoint(x: size.width - inset, y: size.height / 2)
        case 2: return CGPoint(x: size.width / 2, y: inset)
        case 3: return CGPoint(x: inset, y: size.height / 2)
        default: return CGPoint(x: size.width / 2, y: size.height - inset)
        }
    }
}

extension LightIssue {
    var text: String {
        switch self {
        case .backlit: return "Işık arkadan geliyor"
        case .tooDark: return "Ortam çok karanlık"
        case .blownHighlights: return "Parlak alan patlıyor"
        }
    }

    var symbol: String {
        switch self {
        case .backlit: return "sun.max.fill"
        case .tooDark: return "moon.fill"
        case .blownHighlights: return "sun.max.fill"
        }
    }
}

/// A light warning shown above the main hint.
struct LightPill: View {
    let issue: LightIssue

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: issue.symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(issue.text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.orange))
    }
}

/// The scan result: the highlighted part of the picture plus the advice card.
struct ScanOverlay: View {
    @ObservedObject var scan: ScanState
    @ObservedObject var level: LevelState
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                switch scan.phase {
                case .idle:
                    EmptyView()
                case .working:
                    StatusPill(text: "Sahne okunuyor…", showsSpinner: true)
                        .fixedSize()
                        .rotationEffect(.degrees(Double(-90 * level.turns)))
                        .position(edgePosition(in: size, inset: 40, atBottom: false))
                        .allowsHitTesting(false)
                case .failed(let text):
                    StatusPill(text: text, showsSpinner: false)
                        .fixedSize()
                        .rotationEffect(.degrees(Double(-90 * level.turns)))
                        .position(edgePosition(in: size, inset: 64, atBottom: false))
                        .onTapGesture(perform: onDismiss)
                case .result(let card):
                    let cell = Upright.screenRect(
                        CGRect(x: CGFloat(card.column) / 3, y: CGFloat(card.row) / 3, width: 1.0 / 3, height: 1.0 / 3),
                        turns: level.turns)
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.guide.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Palette.guide.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        )
                        .frame(width: cell.width * size.width - 6, height: cell.height * size.height - 6)
                        .position(x: cell.midX * size.width, y: cell.midY * size.height)
                        .allowsHitTesting(false)

                    // A subject in the top row would be hidden by the card, so the card moves down.
                    SceneCardView(card: card)
                        .fixedSize()
                        .rotationEffect(.degrees(Double(-90 * level.turns)))
                        .position(edgePosition(in: size, inset: card.row == 0 ? 176 : 104, atBottom: card.row == 0))
                        .onTapGesture(perform: onDismiss)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: scan.phase)
            .animation(.easeInOut(duration: 0.25), value: level.turns)
        }
    }

    /// A point near the edge that is "up" for the user (opposite the hint), or near the "down" edge.
    private func edgePosition(in size: CGSize, inset: CGFloat, atBottom: Bool) -> CGPoint {
        switch atBottom ? (level.turns + 2) % 4 : level.turns {
        case 1: return CGPoint(x: inset, y: size.height / 2)
        case 2: return CGPoint(x: size.width / 2, y: size.height - inset)
        case 3: return CGPoint(x: size.width - inset, y: size.height / 2)
        default: return CGPoint(x: size.width / 2, y: inset)
        }
    }
}

struct StatusPill: View {
    let text: String
    let showsSpinner: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showsSpinner {
                ProgressView()
                    .tint(.white)
            }
            Text(text)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        // The spinner line is short and hugs its text; a message gets a fixed width and wraps.
        .frame(width: showsSpinner ? nil : 280)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.7)))
    }
}

struct SceneCardView: View {
    let card: SceneCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.guide)
                Text(card.subject)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
            }
            if !card.tip.isEmpty {
                Text(card.tip)
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(card.lines) { line in
                HStack(spacing: 7) {
                    Image(systemName: line.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 18)
                    Text(line.text)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Palette.guide)
            }
        }
        .padding(14)
        .frame(width: 280, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.74))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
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
