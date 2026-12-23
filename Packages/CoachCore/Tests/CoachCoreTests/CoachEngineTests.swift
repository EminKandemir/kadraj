import CoreGraphics
import XCTest
@testable import CoachCore

final class CoachEngineTests: XCTestCase {
    private let engine = CoachEngine()

    private func object(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Subject {
        Subject(rect: CGRect(x: x, y: y, width: w, height: h), kind: .object)
    }

    func testNoSubjectAsksForOne() {
        let advice = engine.advise(subject: nil, tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .findSubject)
        XCTAssertFalse(advice.isAligned)
        XCTAssertNil(advice.target)
    }

    func testNoSubjectButTiltedAsksForLevel() {
        XCTAssertEqual(engine.advise(subject: nil, tilt: 6, previous: nil).hint, .level)
    }

    func testObjectOnPowerPointIsGood() {
        // Centre at (1/3, 1/3).
        let advice = engine.advise(subject: object(1.0 / 3 - 0.15, 1.0 / 3 - 0.15, 0.3, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .good)
        XCTAssertTrue(advice.isAligned)
    }

    func testSubjectLeftOfLineTurnsCameraLeft() {
        // Centre x 0.2, nearest line 1/3: the subject must move right, so the camera turns left.
        let advice = engine.advise(subject: object(0.05, 1.0 / 3 - 0.15, 0.3, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .turnLeft)
        XCTAssertEqual(advice.target?.midX ?? 0, 1.0 / 3, accuracy: 0.001)
    }

    func testSubjectRightOfLineTurnsCameraRight() {
        // Centre x 0.8, nearest line 2/3.
        let advice = engine.advise(subject: object(0.65, 1.0 / 3 - 0.15, 0.3, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .turnRight)
    }

    func testSubjectAboveLineTiltsCameraUp() {
        // Centre y 0.2, nearest line 1/3: the subject must move down, so the camera tilts up.
        let advice = engine.advise(subject: object(1.0 / 3 - 0.15, 0.05, 0.3, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .tiltUp)
    }

    func testSubjectBelowLineTiltsCameraDown() {
        // Centre y 0.8, nearest line 2/3.
        let advice = engine.advise(subject: object(1.0 / 3 - 0.15, 0.65, 0.3, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(advice.hint, .tiltDown)
    }

    func testTinyObjectAsksToMoveCloser() {
        XCTAssertEqual(engine.advise(subject: object(0.4, 0.4, 0.1, 0.1), tilt: 0, previous: nil).hint, .moveCloser)
    }

    func testObjectCutOnThreeSidesAsksToMoveBack() {
        XCTAssertEqual(engine.advise(subject: object(0, 0, 1, 0.55), tilt: 0, previous: nil).hint, .moveBack)
    }

    func testSceneOnlyNeedsLevel() {
        let scene = object(0.05, 0.05, 0.9, 0.9)
        XCTAssertEqual(engine.advise(subject: scene, tilt: 0, previous: nil).hint, .good)
        XCTAssertEqual(engine.advise(subject: scene, tilt: 5, previous: nil).hint, .level)
    }

    func testTiltBlocksAlignmentAndLargeTiltIsIgnored() {
        let placed = object(1.0 / 3 - 0.15, 1.0 / 3 - 0.15, 0.3, 0.3)
        XCTAssertEqual(engine.advise(subject: placed, tilt: 4, previous: nil).hint, .level)
        XCTAssertEqual(engine.advise(subject: placed, tilt: 30, previous: nil).hint, .good)
        XCTAssertEqual(engine.advise(subject: placed, tilt: nil, previous: nil).hint, .good)
    }

    func testAlignmentHasHysteresis() {
        let placed = object(1.0 / 3 - 0.15, 1.0 / 3 - 0.15, 0.3, 0.3)
        let aligned = engine.advise(subject: placed, tilt: 0, previous: nil)
        // 0.07 off: outside the enter tolerance, inside the stay tolerance.
        let drifted = object(1.0 / 3 - 0.15 + 0.07, 1.0 / 3 - 0.15, 0.3, 0.3)
        XCTAssertFalse(engine.advise(subject: drifted, tilt: 0, previous: nil).isAligned)
        XCTAssertTrue(engine.advise(subject: drifted, tilt: 0, previous: aligned).isAligned)
        XCTAssertTrue(engine.advise(subject: placed, tilt: 2.5, previous: aligned).isAligned)
    }

    func testAnchorIsStickyBetweenLines() {
        // A wide subject (0.5) may sit on a third line or in the centre. Centre x 0.38: 1/3 is nearest.
        let first = engine.advise(subject: object(0.13, 0.2, 0.5, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(first.anchor?.x ?? 0, 1.0 / 3, accuracy: 0.001)
        // Centre x 0.43: the centre line is nearer (0.07 vs 0.097) but 1/3 keeps its head start.
        let second = engine.advise(subject: object(0.18, 0.2, 0.5, 0.3), tilt: 0, previous: first)
        XCTAssertEqual(second.anchor?.x ?? 0, 1.0 / 3, accuracy: 0.001)
        let fresh = engine.advise(subject: object(0.18, 0.2, 0.5, 0.3), tilt: 0, previous: nil)
        XCTAssertEqual(fresh.anchor?.x ?? 0, 0.5, accuracy: 0.001)
        // Centre x 0.47: far enough for the centre line to win.
        let third = engine.advise(subject: object(0.22, 0.2, 0.5, 0.3), tilt: 0, previous: second)
        XCTAssertEqual(third.anchor?.x ?? 0, 0.5, accuracy: 0.001)
    }

    func testPersonGetsHeadroom() {
        // Full body, 60 % tall: headroom (1 - 0.6) * 0.4 = 0.16.
        let person = Subject(rect: CGRect(x: 0.25, y: 0.3, width: 0.2, height: 0.6), kind: .person)
        let advice = engine.advise(subject: person, tilt: 0, previous: nil)
        XCTAssertEqual(advice.target?.minY ?? 0, 0.16, accuracy: 0.001)
        XCTAssertEqual(advice.hint, .tiltDown)
    }

    func testHalfBodyPersonKeepsHeadNearTop() {
        let person = Subject(rect: CGRect(x: 0.2, y: 0.35, width: 0.5, height: 0.65), kind: .person)
        let advice = engine.advise(subject: person, tilt: 0, previous: nil)
        XCTAssertEqual(advice.target?.minY ?? 0, 0.1, accuracy: 0.001)
    }

    func testPersonCutTopAndBottomMovesBack() {
        let person = Subject(rect: CGRect(x: 0.2, y: 0, width: 0.6, height: 1), kind: .person)
        XCTAssertEqual(engine.advise(subject: person, tilt: 0, previous: nil).hint, .moveBack)
    }

    func testSmallPersonMovesCloser() {
        let person = Subject(rect: CGRect(x: 0.4, y: 0.4, width: 0.08, height: 0.2), kind: .person)
        XCTAssertEqual(engine.advise(subject: person, tilt: 0, previous: nil).hint, .moveCloser)
    }

    func testFaceEyesOnUpperThird() {
        // Face 0.3 tall: top at 1/3 - 0.4 * 0.3 = 0.2133.
        let face = Subject(rect: CGRect(x: 1.0 / 3 - 0.1, y: 0.5, width: 0.2, height: 0.3), kind: .face)
        let advice = engine.advise(subject: face, tilt: 0, previous: nil)
        XCTAssertEqual(advice.target?.minY ?? 0, 1.0 / 3 - 0.12, accuracy: 0.001)
        XCTAssertEqual(advice.hint, .tiltDown)
    }

    func testHugeFaceMovesBack() {
        let face = Subject(rect: CGRect(x: 0.1, y: 0.1, width: 0.7, height: 0.7), kind: .face)
        XCTAssertEqual(engine.advise(subject: face, tilt: 0, previous: nil).hint, .moveBack)
    }

    func testSmootherBlendsAndHolds() {
        var smoother = SubjectSmoother()
        let a = Subject(rect: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2), kind: .object)
        let b = Subject(rect: CGRect(x: 0.25, y: 0.2, width: 0.2, height: 0.2), kind: .object)
        XCTAssertEqual(smoother.update(a, at: 0), a)
        let blended = smoother.update(b, at: 0.1)
        XCTAssertEqual(blended?.rect.minX ?? 0, 0.22, accuracy: 0.001)
        // A short dropout keeps the last subject, a long one clears it.
        XCTAssertNotNil(smoother.update(nil, at: 0.5))
        XCTAssertNil(smoother.update(nil, at: 1.0))
    }

    func testSmootherJumpsToFarSubject() {
        var smoother = SubjectSmoother()
        let a = Subject(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), kind: .object)
        let far = Subject(rect: CGRect(x: 0.7, y: 0.7, width: 0.2, height: 0.2), kind: .object)
        _ = smoother.update(a, at: 0)
        XCTAssertEqual(smoother.update(far, at: 0.1), far)
    }
}
