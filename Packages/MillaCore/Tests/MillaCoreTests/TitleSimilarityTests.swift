import XCTest
@testable import MillaCore

final class TitleSimilarityTests: XCTestCase {

    func testIdenticalTitlesScoreOne() {
        XCTAssertEqual(
            TitleSimilarity.jaccard("苹果发布新一代芯片", "苹果发布新一代芯片"),
            1.0,
            accuracy: 0.0001
        )
    }

    func testDifferentTitlesScoreNearZero() {
        let score = TitleSimilarity.jaccard("苹果发布新一代芯片", "央行下调存款准备金率")
        XCTAssertLessThan(score, 0.2)
    }

    func testChineseBigramsDetectRepostedTitle() {
        // 转载通常只差前缀/后缀
        let score = TitleSimilarity.jaccard(
            "苹果发布新一代 M5 芯片",
            "苹果发布新一代 M5 芯片，性能提升 30%"
        )
        XCTAssertGreaterThanOrEqual(score, 0.5)
    }

    func testEnglishTitlesUseWordSet() {
        XCTAssertEqual(
            TitleSimilarity.jaccard("Apple unveils new chip", "apple unveils new chip"),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertLessThan(
            TitleSimilarity.jaccard("Apple unveils new chip", "Central bank cuts rates"),
            0.2
        )
    }

    func testEmptyTitlesAreNotSimilar() {
        XCTAssertEqual(TitleSimilarity.jaccard("", "任意标题"), 0)
        XCTAssertEqual(TitleSimilarity.jaccard("", ""), 0)
    }
}
