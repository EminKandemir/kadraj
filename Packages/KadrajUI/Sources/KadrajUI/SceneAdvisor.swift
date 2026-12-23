import CoreGraphics
import Foundation
import FoundationModels

// What the on-device model is asked to fill in. Choices are enums wherever possible,
// so the app can act on them without parsing free text.

@Generable
enum SceneCell {
    case topLeft
    case top
    case topRight
    case left
    case center
    case right
    case bottomLeft
    case bottom
    case bottomRight
}

@Generable
enum DistanceTip {
    case closer
    case farther
    case keep
}

@Generable
enum AngleTip {
    case lower
    case higher
    case moveLeft
    case moveRight
    case keep
}

@Generable
enum LightTip {
    case good
    case backlit
    case tooDark
    case tooBright
}

@Generable
struct SceneReading {
    @Guide(description: "The most photogenic subject in the frame, two or three words.")
    var subject: String

    @Guide(description: "Where that subject is in the frame.")
    var position: SceneCell

    @Guide(description: "Whether the photographer should get closer to the subject, move back, or keep the distance.")
    var distance: DistanceTip

    @Guide(description: "Whether the camera should go lower, go higher, step left, step right, or stay where it is.")
    var angle: AngleTip

    @Guide(description: "The light falling on the subject.")
    var light: LightTip

    @Guide(description: "One short sentence telling the photographer how to make this shot more striking.")
    var tip: String
}

/// One line of advice on the result card.
struct SceneLine: Equatable, Identifiable {
    let symbol: String
    let text: String

    var id: String { text }
}

/// The result of a scene reading, ready to show. Column and row address a 3 x 3 grid
/// over the upright picture (0 = left / top).
struct SceneCard: Equatable {
    var subject: String
    var column: Int
    var row: Int
    var lines: [SceneLine]
    var tip: String

    init(subject: String, column: Int, row: Int, lines: [SceneLine], tip: String) {
        self.subject = subject
        self.column = column
        self.row = row
        self.lines = lines
        self.tip = tip
    }

    init(_ reading: SceneReading) {
        let cell: (Int, Int)
        switch reading.position {
        case .topLeft: cell = (0, 0)
        case .top: cell = (1, 0)
        case .topRight: cell = (2, 0)
        case .left: cell = (0, 1)
        case .center: cell = (1, 1)
        case .right: cell = (2, 1)
        case .bottomLeft: cell = (0, 2)
        case .bottom: cell = (1, 2)
        case .bottomRight: cell = (2, 2)
        }

        var lines: [SceneLine] = []
        switch reading.distance {
        case .closer: lines.append(SceneLine(symbol: "plus.magnifyingglass", text: "Konuya yaklaş"))
        case .farther: lines.append(SceneLine(symbol: "minus.magnifyingglass", text: "Biraz uzaklaş"))
        case .keep: break
        }
        switch reading.angle {
        case .lower: lines.append(SceneLine(symbol: "arrow.down.to.line", text: "Kamerayı alçalt"))
        case .higher: lines.append(SceneLine(symbol: "arrow.up.to.line", text: "Kamerayı yükselt"))
        case .moveLeft: lines.append(SceneLine(symbol: "arrow.left", text: "Bir adım sola geç"))
        case .moveRight: lines.append(SceneLine(symbol: "arrow.right", text: "Bir adım sağa geç"))
        case .keep: break
        }
        switch reading.light {
        case .backlit: lines.append(SceneLine(symbol: "sun.max", text: "Işık arkadan geliyor"))
        case .tooDark: lines.append(SceneLine(symbol: "moon", text: "Konu karanlıkta kalıyor"))
        case .tooBright: lines.append(SceneLine(symbol: "sun.max.fill", text: "Işık çok sert"))
        case .good: break
        }

        self.init(subject: reading.subject.trimmingCharacters(in: .whitespacesAndNewlines),
                  column: cell.0,
                  row: cell.1,
                  lines: lines,
                  tip: reading.tip.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Reads a camera frame with Apple's on-device language model. Nothing leaves the phone.
enum SceneAdvisor {
    /// Nil when the model can be used; otherwise the reason to show the user.
    static func unavailableReason() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "Bu cihaz Apple Intelligence'ı desteklemiyor."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence kapalı. Ayarlar > Apple Intelligence ve Siri'den aç."
        case .unavailable(.modelNotReady):
            return "Apple modeli hazırlanıyor, indiriliyor olabilir. Biraz sonra yeniden dene."
        case .unavailable:
            return "Apple Intelligence kullanılamıyor. Ayarlar'dan açık olduğunu kontrol et."
        }
    }

    static func read(_ image: CGImage) async throws -> SceneCard {
        let turkish = SystemLanguageModel.default.supportsLocale(Locale(identifier: "tr_TR"))
        let language = turkish ? "Turkish" : "English"
        let instructions: String = "You are a photography coach looking through a phone camera before the photo is taken. "
            + "Judge the frame like a photographer: find the single most photogenic subject, say where it is in the frame, "
            + "and give practical advice on distance, camera position and light. "
            + "Write the subject and the tip in \(language). Keep the tip under fifteen words."
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(generating: SceneReading.self) {
            "Coach this shot."
            Attachment(image)
        }
        return SceneCard(response.content)
    }
}
