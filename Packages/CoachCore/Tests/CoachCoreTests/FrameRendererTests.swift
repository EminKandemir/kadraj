import CoreGraphics
import CoreImage
import XCTest
@testable import CoachCore

final class FrameRendererTests: XCTestCase {
    /// 23 December 2026, 12:00 UTC.
    private let date = Date(timeIntervalSince1970: 1_798_027_200)
    private let utc = TimeZone(identifier: "UTC")!

    private func sample(width: CGFloat, height: CGFloat) -> CIImage {
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let sky = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: 0, y: height),
            "inputColor0": CIColor(red: 0.93, green: 0.62, blue: 0.36),
            "inputColor1": CIColor(red: 0.16, green: 0.32, blue: 0.62)
        ])!.outputImage!.cropped(to: rect)
        let ground = CIImage(color: CIColor(red: 0.10, green: 0.14, blue: 0.12))
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height * 0.3))
        let subject = CIImage(color: CIColor(red: 0.92, green: 0.90, blue: 0.84))
            .cropped(to: CGRect(x: width * 0.28, y: height * 0.2, width: width * 0.12, height: height * 0.4))
        return subject.composited(over: ground).composited(over: sky)
    }

    func testNoneKeepsTheSize() {
        let out = FrameRenderer.render(sample(width: 1200, height: 1600), style: .none, date: date, timeZone: utc)
        XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 1200, height: 1600))
    }

    func testOffsetInputIsMovedToTheOrigin() {
        let shifted = sample(width: 1200, height: 1600).transformed(by: CGAffineTransform(translationX: 300, y: 500))
        let out = FrameRenderer.render(shifted, style: .none, date: date, timeZone: utc)
        XCTAssertEqual(out.extent.origin, .zero)
    }

    func testWhiteAddsAnEvenBorder() {
        // 5.5 % of the short side (1200) = 66 on every side.
        let out = FrameRenderer.render(sample(width: 1200, height: 1600), style: .white, date: date, timeZone: utc)
        XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 1332, height: 1732))
    }

    func testPaperHasAWideBottomMargin() {
        // Sides and top 5 % (60), bottom 19 % (228).
        let out = FrameRenderer.render(sample(width: 1200, height: 1600), style: .paper, date: date, timeZone: utc)
        XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 1320, height: 1888))
    }

    func testDateStampKeepsTheSize() {
        let out = FrameRenderer.render(sample(width: 1600, height: 1200), style: .date, date: date, timeZone: utc)
        XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 1600, height: 1200))
    }

    func testTextImageHasContent() {
        let text = FrameRenderer.textImage("'26 12 23", fontName: "Menlo-Bold", size: 40,
                                           color: CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1))
        XCTAssertNotNil(text)
        XCTAssertGreaterThan(text?.extent.width ?? 0, 150)
        XCTAssertGreaterThan(text?.extent.height ?? 0, 30)
    }

    /// Writes one PNG per style when KADRAJ_RENDER_DIR is set, so the look can be checked by eye.
    func testWriteSamples() throws {
        guard let directory = ProcessInfo.processInfo.environment["KADRAJ_RENDER_DIR"], !directory.isEmpty else {
            throw XCTSkip("KADRAJ_RENDER_DIR is not set")
        }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = CIContext()
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let shapes: [(String, CGFloat, CGFloat)] = [("dikey", 1200, 1600), ("yatay", 1600, 1200), ("kare", 1200, 1200)]
        for (name, width, height) in shapes {
            for style in FrameStyle.allCases {
                let out = FrameRenderer.render(sample(width: width, height: height), style: style, date: date, timeZone: utc)
                let url = folder.appendingPathComponent("\(name)-\(style.rawValue).png")
                try context.writePNGRepresentation(of: out, to: url, format: .RGBA8, colorSpace: colorSpace)
            }
        }
    }
}
