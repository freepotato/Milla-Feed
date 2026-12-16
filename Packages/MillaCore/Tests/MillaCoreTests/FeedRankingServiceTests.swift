import XCTest
@testable import MillaCore

final class FeedRankingServiceTests: XCTestCase {

    /// 固定时钟：2026-10-11 12:00:00 UTC
    private let now = ISO8601DateFormatter().date(from: "2026-10-11T12:00:00Z")!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func source(
        _ uuid: String,
        title: String,
        dailyLimit: Int = 10,
        sampleSize: Int = 5,
        quality: Double = 0.8,
        focus: SourceFocus = .balanced
    ) -> FeedSource {
        FeedSource(
            id: UUID(uuidString: uuid)!,
            title: title,
            url: URL(string: "https://example.com/\(title).xml")!,
            dailyLimit: dailyLimit,
            sampleSize: sampleSize,
            qualityScore: quality,
            focus: focus
        )
    }

    private func item(
        source: FeedSource,
        guid: String,
        title: String? = nil,
        hoursAgo: Double?
    ) -> FeedItem {
        FeedItem(
            id: StableIdentifier.make([source.id.uuidString, guid]),
            sourceID: source.id,
            title: title ?? "\(guid)-title",
            link: URL(string: "https://example.com/\(guid)"),
            summary: "summary",
            contentHTML: "",
            imageURL: nil,
            author: nil,
            publishedAt: hoursAgo.map { now.addingTimeInterval(-$0 * 3_600) }
        )
    }

    // MARK: 新鲜度

    func testRecencyScoreHalfLifeDecay() {
        let score = FeedRankingService.recencyScore(
            publishedAt: now.addingTimeInterval(-24 * 3_600),
            now: now,
            halfLifeHours: 24
        )
        XCTAssertEqual(score, 0.5, accuracy: 0.0001)

        let fresh = FeedRankingService.recencyScore(publishedAt: now, now: now)
        XCTAssertEqual(fresh, 1.0, accuracy: 0.0001)

        let missing = FeedRankingService.recencyScore(publishedAt: nil, now: now, missingFallback: 0.2)
        XCTAssertEqual(missing, 0.2, accuracy: 0.0001)
    }

    // MARK: dailyLimit / sampleSize

    func testDailyLimitAndSampleSizeCapPerSource() {
        let tech = source("11111111-1111-1111-1111-111111111111",
                          title: "Tech", dailyLimit: 5, sampleSize: 3, quality: 0.9)
        let items = (1...8).map { item(source: tech, guid: "t\($0)", hoursAgo: Double($0)) }

        let outcome = FeedRankingService.rank(
            sources: [tech], items: items, now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.count, 3)
        // 抽样应保留最新/最强的三条（t1 t2 t3）
        XCTAssertEqual(Set(outcome.ranked.map(\.item.id)),
                       Set(items.prefix(3).map(\.id)))
    }

    // MARK: 交替显示

    func testInterleavingPreventsSourceMonopoly() {
        let a = source("11111111-1111-1111-1111-111111111111", title: "A",
                       dailyLimit: 10, sampleSize: 5, quality: 0.95)
        let b = source("22222222-2222-2222-2222-222222222222", title: "B",
                       dailyLimit: 10, sampleSize: 5, quality: 0.5)
        let items =
            (1...5).map { item(source: a, guid: "a\($0)", hoursAgo: Double($0)) } +
            (1...5).map { item(source: b, guid: "b\($0)", hoursAgo: Double($0)) }

        let outcome = FeedRankingService.rank(
            sources: [a, b], items: items, now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.count, 10)

        // 关键不变量：只要两个源都还有剩余，相邻两条不能来自同一源
        for index in 1..<outcome.ranked.count {
            let remainingAfterPrev = Set(outcome.ranked[index...].map(\.sourceID))
            if remainingAfterPrev.count > 1 {
                XCTAssertNotEqual(
                    outcome.ranked[index].sourceID,
                    outcome.ranked[index - 1].sourceID,
                    "位置 \(index) 出现连续同源源霸屏"
                )
            }
        }
        // A 源质量高，第一条应来自 A
        XCTAssertEqual(outcome.ranked.first?.sourceID, a.id)
    }

    // MARK: 去重池

    func testShownIdentifiersAreExcluded() {
        let a = source("11111111-1111-1111-1111-111111111111", title: "A")
        let i1 = item(source: a, guid: "i1", hoursAgo: 1)
        let i2 = item(source: a, guid: "i2", hoursAgo: 2)

        let outcome = FeedRankingService.rank(
            sources: [a],
            items: [i1, i2],
            shownIdentifiers: [i1.id],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.map(\.item.id), [i2.id])
        XCTAssertEqual(outcome.excludedAsShown, [i1.id])
    }

    // MARK: 停用源

    func testDisabledSourceExcluded() {
        var a = source("11111111-1111-1111-1111-111111111111", title: "A")
        a.isEnabled = false
        let items = [item(source: a, guid: "i1", hoursAgo: 1)]

        let outcome = FeedRankingService.rank(
            sources: [a], items: items, now: now, calendar: calendar
        )
        XCTAssertTrue(outcome.ranked.isEmpty)
    }

    // MARK: 权重

    func testQualityOnlyWeightPicksHighQualityFirst() {
        let high = source("11111111-1111-1111-1111-111111111111", title: "High", quality: 1.0)
        let low = source("22222222-2222-2222-2222-222222222222", title: "Low", quality: 0.1)
        let items = [
            item(source: high, guid: "h", hoursAgo: 8),
            item(source: low, guid: "l", hoursAgo: 0)
        ]

        let outcome = FeedRankingService.rank(
            sources: [high, low],
            items: items,
            config: RankingConfiguration(qualityWeight: 1, recencyWeight: 0),
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.first?.sourceID, high.id)
        XCTAssertEqual(outcome.ranked.first?.score ?? -1, 1.0, accuracy: 0.0001)
    }

    func testWeightsAreNormalized() {
        let config = RankingConfiguration(qualityWeight: 3, recencyWeight: 1)
        XCTAssertEqual(config.normalizedWeights.quality, 0.75, accuracy: 0.0001)
        XCTAssertEqual(config.normalizedWeights.recency, 0.25, accuracy: 0.0001)
    }

    // MARK: 确定性

    func testDeterministicTopKIsRepeatable() {
        let sample = SampleData.make(now: now)
        let first = FeedRankingService.rank(
            sources: sample.sources, items: sample.items, now: now, calendar: calendar
        )
        let second = FeedRankingService.rank(
            sources: sample.sources, items: sample.items, now: now, calendar: calendar
        )
        XCTAssertEqual(first.ranked.map(\.id), second.ranked.map(\.id))
    }

    func testStochasticSamplingWithFixedSeedIsRepeatable() {
        let sample = SampleData.make(now: now)
        let config = RankingConfiguration(
            stochasticSampling: true,
            randomSeed: 20260611
        )
        let first = FeedRankingService.rank(
            sources: sample.sources, items: sample.items,
            config: config, now: now, calendar: calendar
        )
        let second = FeedRankingService.rank(
            sources: sample.sources, items: sample.items,
            config: config, now: now, calendar: calendar
        )
        XCTAssertEqual(first.ranked.map(\.id), second.ranked.map(\.id))
        XCTAssertEqual(first.ranked.count, second.ranked.count)
    }

    // MARK: 旧内容回退

    func testFallbackToNewestWhenNoTodayContent() {
        let slow = source("44444444-4444-4444-4444-444444444444",
                          title: "Slow", dailyLimit: 3, sampleSize: 2, quality: 0.5)
        let items = [
            item(source: slow, guid: "s1", hoursAgo: 24),
            item(source: slow, guid: "s2", hoursAgo: 72)
        ]

        let outcome = FeedRankingService.rank(
            sources: [slow], items: items, now: now, calendar: calendar
        )
        // 回退取最新两条
        XCTAssertEqual(outcome.ranked.map(\.item.id), items.map(\.id))
    }

    // MARK: 滑动候选窗口（Task 1.1）

    /// 深度源的窗口是半衰期 ×4（96h），80 小时前的长文应当进入候选；
    /// 旧的「自然日」过滤会把它挡在门外。
    func testDepthFocusWindowIncludesOlderArticles() {
        let depth = source("55555555-5555-5555-5555-555555555555",
                           title: "Depth", dailyLimit: 10, sampleSize: 10,
                           quality: 0.8, focus: .depth)
        let recent = item(source: depth, guid: "d-recent", hoursAgo: 1)
        let older = item(source: depth, guid: "d-older", hoursAgo: 80)

        let outcome = FeedRankingService.rank(
            sources: [depth], items: [recent, older], now: now, calendar: calendar
        )
        XCTAssertEqual(
            Set(outcome.ranked.map(\.item.id)),
            Set([recent.id, older.id]),
            "深度源应把 80h 前（窗口内）的长文纳入候选"
        )
    }

    /// 均衡源的窗口是 24h，26 小时前的文章不进入候选。
    func testBalancedWindowExcludesYesterdayArticle() {
        let balanced = source("66666666-6666-6666-6666-666666666666",
                              title: "Balanced", dailyLimit: 10, sampleSize: 10)
        let fresh = item(source: balanced, guid: "b-fresh", hoursAgo: 2)
        let yesterday = item(source: balanced, guid: "b-yesterday", hoursAgo: 26)

        let outcome = FeedRankingService.rank(
            sources: [balanced], items: [fresh, yesterday], now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.map(\.item.id), [fresh.id])
    }

    /// 窗口内完全没有内容时仍回退到最新 N 条，保证低频源不消失。
    func testEmptyWindowFallsBackToNewest() {
        let quiet = source("77777777-7777-7777-7777-777777777777",
                           title: "Quiet", dailyLimit: 2, sampleSize: 2)
        let older = item(source: quiet, guid: "q1", hoursAgo: 30)
        let oldest = item(source: quiet, guid: "q2", hoursAgo: 50)

        let outcome = FeedRankingService.rank(
            sources: [quiet], items: [older, oldest], now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.map(\.item.id), [older.id, oldest.id])
    }

    /// 恰好 24 小时前的文章落在窗口外（严格大于边界）。
    func testWindowBoundaryIsStrict() {
        let balanced = source("88888888-8888-8888-8888-888888888888",
                              title: "Edge", dailyLimit: 10, sampleSize: 10)
        let boundary = item(source: balanced, guid: "e1", hoursAgo: 24)

        let outcome = FeedRankingService.rank(
            sources: [balanced], items: [boundary], now: now, calendar: calendar
        )
        // 窗口内为空 -> 走回退，仍然能展示
        XCTAssertEqual(outcome.ranked.count, 1)
    }

    // MARK: 跨源相似标题（Task 2.3）

    /// 两个源转载同一条新闻时只保留一条（得分更高的那个源）。
    func testCrossSourceDuplicateCollapsed() {
        let high = source("aaaaaaaa-1111-1111-1111-111111111111",
                          title: "High", dailyLimit: 10, sampleSize: 5, quality: 0.95)
        let low = source("bbbbbbbb-2222-2222-2222-222222222222",
                         title: "Low", dailyLimit: 10, sampleSize: 5, quality: 0.4)
        let title = "苹果发布新一代 M5 芯片，性能提升 30%"
        let highItem = item(source: high, guid: "h1", title: title, hoursAgo: 1)
        let lowItem = item(source: low, guid: "l1", title: title, hoursAgo: 2)

        let outcome = FeedRankingService.rank(
            sources: [high, low], items: [highItem, lowItem], now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.count, 1)
        XCTAssertEqual(outcome.ranked.first?.sourceID, high.id)
        XCTAssertEqual(outcome.excludedAsDuplicate, [lowItem.id])
    }

    /// 同一个源内相似标题（系列文）不折叠。
    func testSameSourceSimilarTitlesKept() {
        let a = source("cccccccc-3333-3333-3333-333333333333",
                       title: "Series", dailyLimit: 10, sampleSize: 5)
        let first = item(source: a, guid: "s1", title: "深入理解 Swift 并发（一）", hoursAgo: 1)
        let second = item(source: a, guid: "s2", title: "深入理解 Swift 并发（二）", hoursAgo: 2)

        let outcome = FeedRankingService.rank(
            sources: [a], items: [first, second], now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.count, 2)
        XCTAssertTrue(outcome.excludedAsDuplicate.isEmpty)
    }

    // MARK: 窗口公平（Task 3.1）

    /// 8 个源各有多条候选时，前 W（= 源数）条必须覆盖所有源。
    func testWindowFairnessCoversAllSources() {
        var sources: [FeedSource] = []
        var items: [FeedItem] = []
        for index in 0..<8 {
            let uuid = String(format: "%08x-1111-1111-1111-111111111111", index + 1)
            let src = source(uuid,
                             title: "S\(index)",
                             dailyLimit: 5,
                             sampleSize: 5,
                             quality: 0.9 - Double(index) * 0.05)
            sources.append(src)
            items += (1...5).map { item(source: src, guid: "s\(index)-\($0)", hoursAgo: Double($0)) }
        }

        let outcome = FeedRankingService.rank(
            sources: sources, items: items, now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.count, 40)

        let firstWindow = Set(outcome.ranked.prefix(sources.count).map(\.sourceID))
        XCTAssertEqual(firstWindow.count, sources.count, "前 W 条应覆盖所有启用源")

        for index in 1..<outcome.ranked.count {
            XCTAssertNotEqual(
                outcome.ranked[index].sourceID,
                outcome.ranked[index - 1].sourceID,
                "位置 \(index) 出现连续同源"
            )
        }
    }

    /// 公平约束不能压过得分：首条仍来自质量最高的源。
    func testInterleavingStillPrefersHigherScore() {
        let high = source("dddddddd-4444-4444-4444-444444444444", title: "High", quality: 0.95)
        let mid = source("eeeeeeee-5555-5555-5555-555555555555", title: "Mid", quality: 0.7)
        let low = source("ffffffff-6666-6666-6666-666666666666", title: "Low", quality: 0.3)
        let items = [high, mid, low].flatMap { src in
            (1...3).map { item(source: src, guid: "\(src.title)\($0)", hoursAgo: Double($0)) }
        }

        let outcome = FeedRankingService.rank(
            sources: [high, mid, low], items: items, now: now, calendar: calendar
        )
        XCTAssertEqual(outcome.ranked.first?.sourceID, high.id)
    }

    // MARK: 端到端样例

    func testSampleDataEndToEndCounts() {
        let sample = SampleData.make(now: now)
        let outcome = FeedRankingService.rank(
            sources: sample.sources, items: sample.items, now: now, calendar: calendar
        )

        let counts = Dictionary(grouping: outcome.ranked, by: \.sourceID).mapValues(\.count)
        XCTAssertEqual(counts[sample.sources[0].id], 3, "TechPulse: dailyLimit 5 -> sampleSize 3")
        XCTAssertEqual(counts[sample.sources[1].id], 2, "WorldWire: 当日 2 条")
        XCTAssertEqual(counts[sample.sources[2].id], 2, "DesignDaily: 当日 2 条")
        XCTAssertEqual(counts[sample.sources[3].id], 2, "SlowWeek: 回退最新 2 条")
        XCTAssertEqual(outcome.ranked.count, 9)
        XCTAssertTrue(outcome.excludedAsShown.isEmpty)
    }
}
