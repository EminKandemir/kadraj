import CoreGraphics
import XCTest
@testable import CoachCore

final class GeometryTests: XCTestCase {
    private func assertRect(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.minX, b.minX, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(a.minY, b.minY, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(a.width, b.width, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 0.0001, file: file, line: line)
    }

    func testUprightPointForClockwiseTurn() {
        // Phone turned clockwise: the screen's left edge is the top of the picture.
        let p = Upright.point(CGPoint(x: 0, y: 0.5), turns: 1)
        XCTAssertEqual(p.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p.y, 0, accuracy: 0.0001)
    }

    func testUprightPointForCounterClockwiseTurn() {
        // Phone turned counter-clockwise: the screen's right edge is the top of the picture.
        let p = Upright.point(CGPoint(x: 1, y: 0.5), turns: 3)
        XCTAssertEqual(p.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p.y, 0, accuracy: 0.0001)
    }

    func testRectRoundTripForEveryTurn() {
        let rect = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.5)
        for turns in 0..<4 {
            assertRect(Upright.screenRect(Upright.rect(rect, turns: turns), turns: turns), rect)
        }
    }

    func testRectSwapsSidesInLandscape() {
        let upright = Upright.rect(CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.5), turns: 1)
        XCTAssertEqual(upright.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(upright.height, 0.3, accuracy: 0.0001)
    }

    func testAttitudeInEachQuarter() {
        XCTAssertEqual(AttitudeMath.attitude(gx: 0, gy: -1, gz: 0, previousTurns: 0).turns, 0)
        XCTAssertEqual(AttitudeMath.attitude(gx: 1, gy: 0, gz: 0, previousTurns: 0).turns, 1)
        XCTAssertEqual(AttitudeMath.attitude(gx: 0, gy: 1, gz: 0, previousTurns: 0).turns, 2)
        XCTAssertEqual(AttitudeMath.attitude(gx: -1, gy: 0, gz: 0, previousTurns: 0).turns, 3)
    }

    func testAttitudeTilt() {
        // Rotated 5 degrees clockwise from portrait.
        let radians = 5.0 * Double.pi / 180
        let attitude = AttitudeMath.attitude(gx: sin(radians), gy: -cos(radians), gz: 0, previousTurns: 0)
        XCTAssertEqual(attitude.turns, 0)
        XCTAssertEqual(attitude.tilt ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(attitude.roll ?? 0, 5, accuracy: 0.001)
    }

    func testAttitudeKeepsQuarterNearDiagonal() {
        // 50 degrees is past the diagonal but inside the 55 degree hold.
        let radians = 50.0 * Double.pi / 180
        let held = AttitudeMath.attitude(gx: sin(radians), gy: -cos(radians), gz: 0, previousTurns: 0)
        XCTAssertEqual(held.turns, 0)
        let far = 60.0 * Double.pi / 180
        XCTAssertEqual(AttitudeMath.attitude(gx: sin(far), gy: -cos(far), gz: 0, previousTurns: 0).turns, 1)
    }

    func testAttitudeFlatKeepsTurnsAndDropsTilt() {
        let attitude = AttitudeMath.attitude(gx: 0.1, gy: 0.1, gz: -0.99, previousTurns: 3)
        XCTAssertEqual(attitude.turns, 3)
        XCTAssertNil(attitude.tilt)
        XCTAssertNil(attitude.roll)
    }

    func testVisibleRect() {
        assertRect(CropMath.visibleRect(ratio: 3.0 / 4.0), CGRect(x: 0, y: 0, width: 1, height: 1))
        assertRect(CropMath.visibleRect(ratio: 1), CGRect(x: 0, y: 0.125, width: 1, height: 0.75))
        assertRect(CropMath.visibleRect(ratio: 4.0 / 5.0), CGRect(x: 0, y: 0.03125, width: 1, height: 0.9375))
        assertRect(CropMath.visibleRect(ratio: 9.0 / 16.0), CGRect(x: 0.125, y: 0, width: 0.75, height: 1))
    }

    func testNormalizeIntoVisibleRect() {
        let visible = CropMath.visibleRect(ratio: 1)
        let rect = CropMath.normalize(CGRect(x: 0.2, y: 0.5, width: 0.2, height: 0.15), in: visible)
        XCTAssertNotNil(rect)
        assertRect(rect ?? .zero, CGRect(x: 0.2, y: 0.5, width: 0.2, height: 0.2))
        // Almost entirely in the hidden band above the square.
        XCTAssertNil(CropMath.normalize(CGRect(x: 0.2, y: 0, width: 0.2, height: 0.13), in: visible))
    }

    func testCenterCropPortrait() {
        let size = CGSize(width: 3000, height: 4000)
        assertRect(CropMath.centerCrop(size: size, option: .threeFour), CGRect(x: 0, y: 0, width: 3000, height: 4000))
        assertRect(CropMath.centerCrop(size: size, option: .square), CGRect(x: 0, y: 500, width: 3000, height: 3000))
        assertRect(CropMath.centerCrop(size: size, option: .fourFive), CGRect(x: 0, y: 125, width: 3000, height: 3750))
        assertRect(CropMath.centerCrop(size: size, option: .nineSixteen), CGRect(x: 375, y: 0, width: 2250, height: 4000))
    }

    func testCenterCropLandscapeTurnsTheShape() {
        let size = CGSize(width: 4000, height: 3000)
        assertRect(CropMath.centerCrop(size: size, option: .threeFour), CGRect(x: 0, y: 0, width: 4000, height: 3000))
        assertRect(CropMath.centerCrop(size: size, option: .nineSixteen), CGRect(x: 0, y: 375, width: 4000, height: 2250))
        assertRect(CropMath.centerCrop(size: size, option: .fourFive), CGRect(x: 125, y: 0, width: 3750, height: 3000))
    }
}
