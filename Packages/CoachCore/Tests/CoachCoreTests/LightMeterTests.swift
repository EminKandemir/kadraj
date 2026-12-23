import XCTest
@testable import CoachCore

final class LightMeterTests: XCTestCase {
    private func stats(mean: Double = 120, subject: Double? = nil, background: Double? = nil,
                       bright: Double = 0, dark: Double = 0) -> LumaStats {
        LumaStats(mean: mean, subjectMean: subject, backgroundMean: background, brightFraction: bright, darkFraction: dark)
    }

    func testEvenLightIsFine() {
        XCTAssertNil(LightMeter.issue(for: stats(mean: 120, subject: 110, background: 125)))
        XCTAssertNil(LightMeter.issue(for: stats(mean: 120)))
    }

    func testDarkSubjectOnBrightBackgroundIsBacklit() {
        XCTAssertEqual(LightMeter.issue(for: stats(mean: 170, subject: 60, background: 200)), .backlit)
    }

    func testDarkSubjectOnDarkBackgroundIsNotBacklit() {
        // Background below 120: a dim scene, not light from behind.
        XCTAssertNil(LightMeter.issue(for: stats(mean: 70, subject: 40, background: 80)))
    }

    func testSlightlyDarkerSubjectIsNotBacklit() {
        // 85 is above 60 % of 130 (78).
        XCTAssertNil(LightMeter.issue(for: stats(mean: 120, subject: 85, background: 130)))
    }

    func testVeryDarkScene() {
        XCTAssertEqual(LightMeter.issue(for: stats(mean: 20, dark: 0.7)), .tooDark)
    }

    func testBurntOutScene() {
        XCTAssertEqual(LightMeter.issue(for: stats(mean: 190, bright: 0.5)), .blownHighlights)
        XCTAssertNil(LightMeter.issue(for: stats(mean: 160, bright: 0.2)))
    }

    func testBacklitWinsOverBurntOut() {
        XCTAssertEqual(LightMeter.issue(for: stats(mean: 200, subject: 50, background: 230, bright: 0.5)), .backlit)
    }

    func testDebouncerWaitsBeforeShowingAndClearing() {
        var debouncer = LightDebouncer()
        XCTAssertNil(debouncer.update(.backlit))
        XCTAssertNil(debouncer.update(.backlit))
        XCTAssertEqual(debouncer.update(.backlit), .backlit)
        // One clean reading is not enough to clear it.
        XCTAssertEqual(debouncer.update(nil), .backlit)
        XCTAssertNil(debouncer.update(nil))
    }

    func testDebouncerIgnoresASingleBlip() {
        var debouncer = LightDebouncer()
        XCTAssertNil(debouncer.update(.tooDark))
        XCTAssertNil(debouncer.update(nil))
        XCTAssertNil(debouncer.update(.tooDark))
        XCTAssertNil(debouncer.update(.tooDark))
        XCTAssertEqual(debouncer.update(.tooDark), .tooDark)
    }

    func testDebouncerSwitchesIssueAfterStreak() {
        var debouncer = LightDebouncer()
        _ = debouncer.update(.backlit)
        _ = debouncer.update(.backlit)
        XCTAssertEqual(debouncer.update(.backlit), .backlit)
        XCTAssertEqual(debouncer.update(.tooDark), .backlit)
        XCTAssertEqual(debouncer.update(.tooDark), .backlit)
        XCTAssertEqual(debouncer.update(.tooDark), .tooDark)
    }
}
