import XCTest
@testable import MillaCore

final class RemoShuangRankedTests: XCTestCase {

    /// /api/ranked 真实字段的子集：接口顺序与热度顺序故意不一致，
    /// 用来证明 App 严格保持接口顺序、不再二次排序。
    private let rankedJSON = """
    {
      "success": true,
      "data": {
        "page": 1,
        "totalPages": 10,
        "items": [
          {
            "position": 1, "id": "r1", "title": "头条一号",
            "url": "https://example.com/1", "sourceName": "东方财富",
            "sourceCategory": "财经", "heatValue": 78030590,
            "heatLabel": "7803.1 万热度",
            "sources": [{"key": "eastmoney", "name": "东方财富"},
                        {"key": "cls", "name": "财联社"}]
          },
          {
            "position": 2, "id": "r2", "title": "头条二号",
            "url": "https://example.com/2", "sourceName": "中国新闻网",
            "sourceCategory": "新闻", "heatValue": 34110000,
            "heatLabel": "3411.0 万热度",
            "sources": [{"key": "chinanews", "name": "中国新闻网"}]
          },
          {
            "position": 3, "id": "r3", "title": "科技三条",
            "url": "https://example.com/3", "sourceName": "IT之家",
            "sourceCategory": "科技", "heatValue": 900000000,
            "heatLabel": "9.0 亿热度",
            "sources": [{"key": "ithome", "name": "IT之家"}]
          }
        ]
      }
    }
    """

    private let trendsJSON = """
    {
      "success": true,
      "available": true,
      "rising": [
        {
          "eventId": "ev_1", "title": "宇树科技发布上市后首份财报",
          "url": "https://m.163.com/a", "category": "新闻",
          "heat": 53640048, "velocity": 89.193, "sourceVelocity": 0.5,
          "trendScore": 12, "sourceCount": 2, "newSources": 1,
          "trendState": "rising",
          "firstSeenAt": "2026-10-28T11:27:53.000Z"
        }
      ]
    }
    """

    private func decodedPage() throws -> RemoShuangRanked.Page {
        try RemoShuangRanked.decodePage(from: Data(rankedJSON.utf8))
    }

    func testDecodePage() throws {
        let page = try decodedPage()
        XCTAssertEqual(page.page, 1)
        XCTAssertEqual(page.totalPages, 10)
        XCTAssertEqual(page.items.count, 3)
        XCTAssertEqual(page.items[0].id, "r1")
        XCTAssertEqual(page.items[0].sourceCount, 2)
        XCTAssertEqual(page.items[2].heatLabel, "9.0 亿热度")
    }

    /// 综合榜必须按 position 原样输出，不能按 heatValue 重排。
    func testCombinedKeepsAPISequence() throws {
        let entries = RemoShuangRanked.entries(from: try decodedPage().items, category: nil)
        XCTAssertEqual(entries.map(\.title), ["头条一号", "头条二号", "科技三条"])
        XCTAssertEqual(entries[0].sourceName, "东方财富")
        XCTAssertEqual(entries[0].sourceCount, 2)
        XCTAssertEqual(entries[0].link?.absoluteString, "https://example.com/1")
    }

    /// 接口的 id 是榜单快照标识（如 "r1"），会跨条目重复；
    /// Entry.id 必须唯一，否则列表会吞掉部分行。
    func testEntryIDsStayUniqueWhenAPIRepeatsIDs() {
        let items = [
            RemoShuangRanked.Item(
                position: 1, id: "r1", title: "甲", url: "https://example.com/1",
                sourceName: "来源", sourceCategory: "科技", heatValue: 1,
                heatLabel: "1 万热度", sources: []
            ),
            RemoShuangRanked.Item(
                position: 2, id: "r1", title: "乙", url: "https://example.com/2",
                sourceName: "来源", sourceCategory: "财经", heatValue: 2,
                heatLabel: "2 万热度", sources: []
            ),
        ]
        let entries = RemoShuangRanked.entries(from: items, category: nil)
        XCTAssertEqual(entries.map(\.title), ["甲", "乙"])
        XCTAssertEqual(Set(entries.map(\.id)).count, 2)
    }

    /// 分类页保留原顺序（position 3 的科技条目单独成页）。
    func testCategoryFilterKeepsSequence() throws {
        let items = try decodedPage().items
        XCTAssertEqual(
            RemoShuangRanked.entries(from: items, category: "科技").map(\.title),
            ["科技三条"]
        )
        XCTAssertEqual(
            RemoShuangRanked.entries(from: items, category: "新闻").map(\.title),
            ["头条二号"]
        )
    }

    func testCategoryLabelsFollowSiteOrder() throws {
        let items = try decodedPage().items
        // 与站点分类配置顺序一致；接口出现的分类全部保留
        XCTAssertEqual(RemoShuangRanked.categoryLabels(for: items), ["科技", "新闻", "财经"])
    }

    /// 分类接口的数组顺序就是网页顺序；多来源从首页同 URL 条目补齐。
    func testDecodeCategoryKeepsOrderAndMergesSources() throws {
        let json = """
        {
          "category": {"slug": "tech", "name": "科技"},
          "items": [
            {
              "id": "r1", "title": "分类第一条", "url": "https://example.com/1",
              "_sourceKey": "ithome", "_sourceName": "IT之家",
              "_sourceCategory": "科技", "_heatValue": 100, "_heatLabel": "100 热度"
            },
            {
              "id": "r2", "title": "分类第二条", "url": "https://example.com/2",
              "_sourceKey": "36kr", "_sourceName": "36氪",
              "_sourceCategory": "科技", "_heatValue": 90, "_heatLabel": "90 热度"
            }
          ]
        }
        """
        let ranked = RemoShuangRanked.Item(
            position: 1, id: "r9", title: "首页同条", url: "https://example.com/1",
            sourceKey: "ithome", sourceName: "IT之家", sourceCategory: "科技",
            heatValue: 100, heatLabel: "100 热度",
            sources: [
                .init(key: "ithome", name: "IT之家", url: "https://example.com/1"),
                .init(key: "weibo", name: "微博", url: "https://weibo.example.com/1"),
            ]
        )
        let decoded = try RemoShuangRanked.decodeCategory(from: Data(json.utf8), rankedItems: [ranked])
        XCTAssertEqual(decoded.name, "科技")
        let entries = RemoShuangRanked.entries(from: decoded.items, category: nil)
        XCTAssertEqual(entries.map(\.title), ["分类第一条", "分类第二条"])
        XCTAssertEqual(entries[0].sources.map(\.name), ["IT之家", "微博"])
        XCTAssertEqual(entries[1].sources.map(\.name), ["36氪"])
    }

    func testDecodeRising() throws {
        let rising = try RemoShuangRanked.decodeTrends(from: Data(trendsJSON.utf8))
        XCTAssertEqual(rising.count, 1)
        XCTAssertEqual(rising[0].title, "宇树科技发布上市后首份财报")
        XCTAssertEqual(rising[0].risePercent, 8919)
        XCTAssertEqual(rising[0].sourceCount, 2)
        XCTAssertEqual(rising[0].newSources, 1)
        XCTAssertNotNil(rising[0].firstSeenDate)
        XCTAssertEqual(rising[0].link?.host, "m.163.com")
    }

    /// 主来源在 sources 里可能不带链接，此时条目主链接就是它的直达链接，
    /// 不能让它在来源列表里消失（"今日头条 等 6 个来源" 点开却少了今日头条）。
    func testPrimarySourceFallsBackToItemLink() {
        let item = RemoShuangRanked.Item(
            position: 1,
            id: "r1",
            title: "甲",
            url: "https://toutiao.example.com/1",
            sourceKey: "toutiao",
            sourceName: "今日头条",
            sourceCategory: "新闻",
            heatValue: 1,
            heatLabel: "1 万热度",
            sources: [
                .init(key: "toutiao", name: "今日头条"), // 主来源不带链接
                .init(key: "weibo", name: "微博", url: "https://weibo.example.com/1"),
                .init(key: "163news", name: "网易新闻"), // 非主来源且无链接，无法打开
            ]
        )
        let entry = RemoShuangRanked.entries(from: [item], category: nil)[0]
        XCTAssertEqual(entry.sources.count, 2)
        XCTAssertEqual(entry.sources[0].name, "今日头条")
        XCTAssertEqual(entry.sources[0].url.absoluteString, "https://toutiao.example.com/1")
        XCTAssertEqual(entry.sources[1].name, "微博")
    }

    func testEntryCodableRoundTrip() throws {
        let entries = RemoShuangRanked.entries(from: try decodedPage().items, category: nil)
        let data = try JSONEncoder().encode(entries)
        let again = try JSONDecoder().decode([RemoShuangRanked.Entry].self, from: data)
        XCTAssertEqual(again, entries)
    }

    /// 官方冻结早报 Markdown 兜底：提取序号、标题、链接、来源、平台数与分类。
    func testParseDailyMarkdownFallback() {
        let markdown = """
        # 2026年10月31日早间新闻｜今日值得关注的 2 件事

        - 发布时间：2026/10/31 06:33:25（北京时间）

        ## 今日 TOP 30

        ### 国内新闻

        1. [头条一号](https://example.com/daily-1)  
           来源：量子位 · 2 个平台 · 分类：AI
           摘要一
        2. [头条二号](https://example.com/daily-2)  
           来源：新华网 / 新华社新闻 · 9 个平台 · 分类：新闻
           摘要二
        """

        let items = RemoShuangRanked.items(fromDailyMarkdown: markdown)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.map(\.position), [1, 2])
        XCTAssertEqual(items[0].title, "头条一号")
        XCTAssertEqual(items[0].url, "https://example.com/daily-1")
        XCTAssertEqual(items[0].sourceName, "量子位")
        XCTAssertEqual(items[0].sourceCategory, "AI")
        XCTAssertEqual(items[0].heatLabel, "2 个平台")
        XCTAssertEqual(items[1].sourceName, "新华网 / 新华社新闻")
        XCTAssertEqual(items[1].heatValue, 9)
        XCTAssertEqual(items[1].sourceCount, 1)
    }

    /// `/api/ranked` 顶层 available=false 时应被识别出来。
    func testDecodePageReportsAvailability() throws {
        let json = """
        {"success": true, "available": false,
         "data": {"page": 1, "totalPages": 1, "items": []}}
        """
        let response = try RemoShuangRanked.decodePageResponse(from: Data(json.utf8))
        XCTAssertFalse(response.available)
        XCTAssertEqual(response.page.items.count, 0)
    }

    /// 后端 generatedAt（ISO8601 带毫秒）可解析为 Date。
    func testGeneratedAtParses() throws {
        let json = """
        {"success": true, "available": true,
         "data": {"page": 1, "totalPages": 1,
                  "generatedAt": "2026-10-31T13:21:49.599Z", "items": []}}
        """
        let page = try RemoShuangRanked.decodePage(from: Data(json.utf8))
        XCTAssertNotNil(page.generatedDate)
    }
}
