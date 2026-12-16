import XCTest
@testable import MillaCore

final class RankingSignatureTests: XCTestCase {

    private func source(
        _ uuid: String,
        quality: Double = 0.8,
        focus: SourceFocus = .balanced
    ) -> FeedSource {
        FeedSource(
            id: UUID(uuidString: uuid)!,
            title: "Source \(uuid.suffix(1))",
            url: URL(string: "https://example.com/\(uuid).xml")!,
            qualityScore: quality,
            focus: focus
        )
    }

    private let a = "11111111-1111-1111-1111-111111111111"
    private let b = "22222222-2222-2222-2222-222222222222"

    /// 同一配置、同一源集合：签名必须稳定（不随顺序、日期变化）。
    func testSignatureIsStable() {
        let config = RankingConfiguration.default
        let first = RankingSignature.make(
            config: config,
            sources: [source(a), source(b)]
        )
        let second = RankingSignature.make(
            config: config,
            sources: [source(b), source(a)]
        )
        XCTAssertEqual(first, second)
    }

    /// 改权重 / 半衰期 / 星级 / 侧重都会改变签名。
    func testSignatureChangesWithWeights() {
        let base = RankingSignature.make(
            config: RankingConfiguration.default,
            sources: [source(a)]
        )
        let heavierQuality = RankingSignature.make(
            config: RankingConfiguration(qualityWeight: 0.7, recencyWeight: 0.3),
            sources: [source(a)]
        )
        XCTAssertNotEqual(base, heavierQuality)

        let longerHalfLife = RankingSignature.make(
            config: RankingConfiguration(recencyHalfLifeHours: 48),
            sources: [source(a)]
        )
        XCTAssertNotEqual(base, longerHalfLife)
    }

    func testSignatureChangesWithSources() {
        let config = RankingConfiguration.default
        let base = RankingSignature.make(config: config, sources: [source(a)])

        let higherQuality = RankingSignature.make(
            config: config,
            sources: [source(a, quality: 0.95)]
        )
        XCTAssertNotEqual(base, higherQuality)

        let deeper = RankingSignature.make(
            config: config,
            sources: [source(a, focus: .depth)]
        )
        XCTAssertNotEqual(base, deeper)

        let added = RankingSignature.make(config: config, sources: [source(a), source(b)])
        XCTAssertNotEqual(base, added)
    }

    func testNeedsRebuild() {
        XCTAssertTrue(RankingSignature.needsRebuild(saved: nil, current: "x"))
        XCTAssertTrue(RankingSignature.needsRebuild(saved: "x", current: "y"))
        XCTAssertFalse(RankingSignature.needsRebuild(saved: "x", current: "x"))
    }
}
