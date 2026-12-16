import XCTest
@testable import MillaCore

final class AdaptiveQualityTests: XCTestCase {

    func testLowImpressionsKeepsBase() {
        XCTAssertEqual(
            AdaptiveQuality.adjust(base: 0.8, opens: 5, impressions: 4),
            0.8
        )
        XCTAssertEqual(
            AdaptiveQuality.adjust(base: 0.8, opens: 0, impressions: 0),
            0.8
        )
    }

    func testHighClickRateRaisesWithinCeiling() {
        let base = 0.8
        let adjusted = AdaptiveQuality.adjust(base: base, opens: 20, impressions: 20)
        XCTAssertGreaterThan(adjusted, base)
        XCTAssertLessThanOrEqual(adjusted, base + AdaptiveQuality.maxDrift)
    }

    func testLowClickRateLowersWithinFloor() {
        let base = 0.8
        let adjusted = AdaptiveQuality.adjust(base: base, opens: 0, impressions: 100)
        XCTAssertLessThan(adjusted, base)
        XCTAssertGreaterThanOrEqual(adjusted, base - AdaptiveQuality.maxDrift)
    }

    func testMonotonicInOpenRate() {
        let base = 0.6
        let low = AdaptiveQuality.adjust(base: base, opens: 2, impressions: 20)
        let mid = AdaptiveQuality.adjust(base: base, opens: 10, impressions: 20)
        let high = AdaptiveQuality.adjust(base: base, opens: 18, impressions: 20)
        XCTAssertLessThan(low, mid)
        XCTAssertLessThan(mid, high)
    }

    func testCustomPriorAndBounds() {
        let adjusted = AdaptiveQuality.adjust(
            base: 0.5,
            opens: 10,
            impressions: 10,
            prior: 0.5,
            strength: 0.1,
            minFloor: 0.4,
            maxCeil: 0.55
        )
        XCTAssertEqual(adjusted, 0.55, accuracy: 0.0001)
    }
}
