import XCTest
@testable import MillaCore

final class TimeOfDayPresetTests: XCTestCase {

    func testMorningIsTimeliness() {
        for hour in 6...10 {
            let preset = TimeOfDayPreset.preset(for: hour)
            XCTAssertEqual(preset.kind, .morning, "\(hour) 点应为早晨")
            XCTAssertGreaterThan(preset.recencyWeight, preset.qualityWeight)
        }
    }

    func testDaytimeIsBalanced() {
        for hour in 11...17 {
            let preset = TimeOfDayPreset.preset(for: hour)
            XCTAssertEqual(preset.kind, .daytime, "\(hour) 点应为白天")
            XCTAssertEqual(preset.recencyHalfLifeHours, 24)
        }
    }

    func testEveningIsDepth() {
        for hour in 18...23 {
            let preset = TimeOfDayPreset.preset(for: hour)
            XCTAssertEqual(preset.kind, .evening, "\(hour) 点应为夜间")
            XCTAssertGreaterThan(preset.qualityWeight, preset.recencyWeight)
        }
    }

    func testLateNightIsDepth() {
        for hour in 0...5 {
            let preset = TimeOfDayPreset.preset(for: hour)
            XCTAssertEqual(preset.kind, .night, "\(hour) 点应为深夜")
            XCTAssertGreaterThan(preset.qualityWeight, preset.recencyWeight)
        }
    }

    func testBoundariesAndOutOfRangeHours() {
        XCTAssertEqual(TimeOfDayPreset.preset(for: 5).kind, .night)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 6).kind, .morning)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 10).kind, .morning)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 11).kind, .daytime)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 17).kind, .daytime)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 18).kind, .evening)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 23).kind, .evening)
        // 越界小时按 24 取模
        XCTAssertEqual(TimeOfDayPreset.preset(for: 24).kind, .night)
        XCTAssertEqual(TimeOfDayPreset.preset(for: 30).kind, .morning)
    }

    func testDeterministic() {
        XCTAssertEqual(
            TimeOfDayPreset.preset(for: 9),
            TimeOfDayPreset.preset(for: 9)
        )
    }
}
