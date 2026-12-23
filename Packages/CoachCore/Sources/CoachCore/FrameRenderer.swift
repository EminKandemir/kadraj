import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// Outer frames added to the saved photo.
public enum FrameStyle: String, CaseIterable, Sendable, Identifiable {
    case none
    case white
    case paper
    case date

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "Yok"
        case .white: return "Beyaz"
        case .paper: return "Kağıt"
        case .date: return "Tarih"
        }
    }
}

public enum FrameRenderer {
    /// Returns the image with the frame applied. The result's extent starts at the origin.
    public static func render(_ image: CIImage,
                              style: FrameStyle,
                              date: Date = Date(),
                              timeZone: TimeZone = .current) -> CIImage {
        let photo = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX,
                                                            y: -image.extent.minY))
        let width = photo.extent.width
        let height = photo.extent.height
        let short = min(width, height)

        switch style {
        case .none:
            return photo

        case .white:
            let border = (short * 0.055).rounded()
            return mat(photo, side: border, top: border, bottom: border,
                       color: CIColor(red: 1, green: 1, blue: 1))

        case .paper:
            let border = (short * 0.05).rounded()
            let bottom = (short * 0.19).rounded()
            var result = mat(photo, side: border, top: border, bottom: bottom,
                             color: CIColor(red: 0.972, green: 0.957, blue: 0.925))
            let ink = CGColor(srgbRed: 0.33, green: 0.31, blue: 0.29, alpha: 1)
            if let caption = textImage(format(date, "dd.MM.yyyy", timeZone),
                                       fontName: "Menlo-Regular",
                                       size: short * 0.034,
                                       color: ink) {
                let x = ((result.extent.width - caption.extent.width) / 2).rounded()
                let y = ((bottom - caption.extent.height) / 2).rounded()
                result = caption.transformed(by: CGAffineTransform(translationX: x, y: y))
                    .composited(over: result)
            }
            return result.cropped(to: result.extent)

        case .date:
            let size = short * 0.036
            let orange = CGColor(srgbRed: 1.0, green: 0.56, blue: 0.14, alpha: 1)
            guard let stamp = textImage(format(date, "''yy MM dd", timeZone),
                                        fontName: "Menlo-Bold",
                                        size: size,
                                        color: orange) else {
                return photo
            }
            let inset = (short * 0.045).rounded()
            let x = (width - inset - stamp.extent.width).rounded()
            let placed = stamp.transformed(by: CGAffineTransform(translationX: x, y: inset))
            let glow = placed.applyingGaussianBlur(sigma: Double(size) * 0.16)
            return placed.composited(over: glow).composited(over: photo).cropped(to: photo.extent)
        }
    }

    private static func mat(_ photo: CIImage, side: CGFloat, top: CGFloat, bottom: CGFloat, color: CIColor) -> CIImage {
        let outer = CGRect(x: 0, y: 0,
                           width: photo.extent.width + side * 2,
                           height: photo.extent.height + top + bottom)
        let background = CIImage(color: color).cropped(to: outer)
        // Core Image has its origin at the bottom-left, so the bottom margin is the y offset.
        return photo.transformed(by: CGAffineTransform(translationX: side, y: bottom))
            .composited(over: background)
    }

    private static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// Draws one line of text with Core Text into a transparent bitmap.
    static func textImage(_ string: String, fontName: String, size: CGFloat, color: CGColor) -> CIImage? {
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): size * 0.06
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        let padding = ceil(size * 0.25)
        let pixelWidth = Int(ceil(bounds.width + padding * 2))
        let pixelHeight = Int(ceil(bounds.height + padding * 2))
        guard pixelWidth > 0, pixelHeight > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: pixelWidth,
                                      height: pixelHeight,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.textPosition = CGPoint(x: padding - bounds.minX, y: padding - bounds.minY)
        CTLineDraw(line, context)
        guard let rendered = context.makeImage() else { return nil }
        return CIImage(cgImage: rendered)
    }
}
