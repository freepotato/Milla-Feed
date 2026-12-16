import XCTest
@testable import MillaCore

final class ArticleQualityTests: XCTestCase {

    private func item(
        title: String = "一条长度合适的文章标题",
        content: String = "",
        summary: String = "",
        author: String? = "作者",
        image: Bool = false
    ) -> FeedItem {
        FeedItem(
            id: StableIdentifier.make([UUID().uuidString]),
            sourceID: UUID(),
            title: title,
            link: URL(string: "https://example.com/a"),
            summary: summary,
            contentHTML: content,
            imageURL: image ? URL(string: "https://example.com/a.jpg") : nil,
            author: author,
            publishedAt: Date()
        )
    }

    func testLongerBodyScoresHigher() {
        let short = item(content: "<p>很短的一段正文。</p>")
        let long = item(content: "<p>" + String(repeating: "长正文内容", count: 400) + "</p>")
        XCTAssertGreaterThan(ArticleQuality.score(item: long), ArticleQuality.score(item: short))
    }

    func testImageAndAuthorAddScore() {
        let plain = item(content: "<p>正文</p>", author: nil, image: false)
        let rich = item(content: "<p>正文</p>", author: "张三", image: true)
        XCTAssertGreaterThan(ArticleQuality.score(item: rich), ArticleQuality.score(item: plain))
    }

    func testScoreStaysWithinBounds() {
        let empty = item(title: "", content: "", summary: "", author: nil, image: false)
        let full = item(
            content: "<p>" + String(repeating: "长", count: 5_000) + "</p>",
            summary: String(repeating: "摘要", count: 60),
            image: true
        )
        let low = ArticleQuality.score(item: empty)
        let high = ArticleQuality.score(item: full)
        XCTAssertGreaterThanOrEqual(low, 0)
        XCTAssertLessThanOrEqual(high, 1)
        XCTAssertGreaterThan(high, low)
    }

    func testDeterministic() {
        let sample = item(content: "<p>同一篇文章</p>", summary: "摘要")
        XCTAssertEqual(
            ArticleQuality.score(item: sample),
            ArticleQuality.score(item: sample)
        )
    }

    /// mix = 0 时排序结果与改动前完全一致（旧行为不变）。
    func testMixZeroMatchesLegacy() {
        let source = FeedSource(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Legacy",
            url: URL(string: "https://example.com/legacy.xml")!,
            qualityScore: 0.8
        )
        let items = (1...4).map { index in
            FeedItem(
                id: StableIdentifier.make([source.id.uuidString, "i\(index)"]),
                sourceID: source.id,
                title: "文章 \(index)",
                link: URL(string: "https://example.com/\(index)"),
                summary: "摘要",
                contentHTML: "<p>正文 \(index)</p>",
                imageURL: nil,
                author: nil,
                publishedAt: Date().addingTimeInterval(-Double(index) * 3_600)
            )
        }
        let outcome = FeedRankingService.rank(
            sources: [source],
            items: items,
            config: RankingConfiguration(contentQualityMix: 0)
        )
        for ranked in outcome.ranked {
            XCTAssertEqual(ranked.qualityScore, 0.8, accuracy: 0.0001)
        }
    }
}
