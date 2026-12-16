import Foundation

/// 热摸爽首页榜单（https://remoshuang.com/api/ranked）与「正在升温」
/// （https://remoshuang.com/api/trends/home）的响应模型。
///
/// 首页编号列表的顺序完全由接口 `position` 决定（站点就是按这个顺序渲染，
/// 热度也已是后端排好的结果），App 不再二次排序，保证与网页一致。
public enum RemoShuangRanked {

    public struct SourceRef: Codable, Sendable, Equatable {
        public let key: String
        public let name: String
        /// 该来源下的报道标题（部分平台不提供）。
        public let title: String?
        /// 该来源下的直达链接（部分平台不提供）。
        public let url: String?

        public var link: URL? { url.flatMap(URL.init(string:)) }

        public init(key: String, name: String, title: String? = nil, url: String? = nil) {
            self.key = key
            self.name = name
            self.title = title
            self.url = url
        }
    }

    public struct Item: Codable, Sendable, Identifiable {
        public let position: Int
        public let id: String
        public let title: String
        public let url: String
        /// 主来源的平台 key（如 "toutiao"）。主来源在 sources 里可能不带链接，
        /// 此时条目的 `url` 就是它的直达链接。
        public let sourceKey: String?
        public let sourceName: String
        public let sourceCategory: String?
        public let heatValue: Double
        public let heatLabel: String
        public let sources: [SourceRef]

        public var sourceCount: Int { max(sources.count, 1) }
        public var link: URL? { URL(string: url) }

        public init(
            position: Int,
            id: String,
            title: String,
            url: String,
            sourceKey: String? = nil,
            sourceName: String,
            sourceCategory: String?,
            heatValue: Double,
            heatLabel: String,
            sources: [SourceRef]
        ) {
            self.position = position
            self.id = id
            self.title = title
            self.url = url
            self.sourceKey = sourceKey
            self.sourceName = sourceName
            self.sourceCategory = sourceCategory
            self.heatValue = heatValue
            self.heatLabel = heatLabel
            self.sources = sources
        }
    }

    public struct Page: Decodable {
        public let page: Int
        public let totalPages: Int
        /// 后端生成时间（ISO8601，可能带毫秒）。头部用它展示真实的数据时间。
        public let generatedAt: String?
        public let items: [Item]

        public var generatedDate: Date? {
            guard let generatedAt else { return nil }
            return RemoShuangRanked.isoDate(generatedAt)
        }
    }

    private struct Envelope: Decodable {
        let available: Bool?
        let data: Page
    }

    /// 解析 ISO8601 时间（兼容带 / 不带毫秒）。
    public static func isoDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    /// 解码一页榜单：{"available":true,"data":{"page":1,"totalPages":10,"items":[...]}}。
    /// `available` 位于顶层，缺失时按可用处理。
    public static func decodePageResponse(
        from data: Data
    ) throws -> (page: Page, available: Bool) {
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        return (envelope.data, envelope.available ?? true)
    }

    /// 只取分页部分。
    public static func decodePage(from data: Data) throws -> Page {
        try decodePageResponse(from: data).page
    }

    private struct CategoryEnvelope: Decodable {
        let category: CategoryInfo
        let items: [CategoryItem]
    }

    private struct CategoryInfo: Decodable {
        let name: String
    }

    private struct CategoryItem: Decodable {
        let id: String
        let title: String
        let url: String
        let _sourceKey: String?
        let _sourceName: String?
        let _sourceCategory: String?
        let _heatValue: Double?
        let _heatLabel: String?
    }

    /// 解码分类页 `/api/category/<slug>`。数组顺序就是网页展示顺序；
    /// 分类条目本身不带多来源，按 URL 从首页榜单补齐已有的来源信息。
    public static func decodeCategory(
        from data: Data,
        rankedItems: [Item]
    ) throws -> (name: String, items: [Item]) {
        let envelope = try JSONDecoder().decode(CategoryEnvelope.self, from: data)
        let rankedByURL = Dictionary(
            rankedItems.map { ($0.url, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let items = envelope.items.enumerated().map { index, item in
            let ranked = rankedByURL[item.url]
            return Item(
                position: index + 1,
                id: item.id,
                title: item.title,
                url: item.url,
                sourceKey: item._sourceKey ?? ranked?.sourceKey,
                sourceName: item._sourceName ?? ranked?.sourceName ?? "未知来源",
                sourceCategory: item._sourceCategory ?? ranked?.sourceCategory,
                heatValue: item._heatValue ?? ranked?.heatValue ?? 0,
                heatLabel: item._heatLabel ?? ranked?.heatLabel ?? "",
                sources: ranked?.sources ?? []
            )
        }
        return (envelope.category.name, items)
    }

    /// 条目的可选查看来源（按平台拆分，只保留带直达链接的）。
    public struct SourceLink: Codable, Sendable, Equatable, Identifiable {
        public let key: String
        public let name: String
        public let url: URL

        public init(key: String, name: String, url: URL) {
            self.key = key
            self.name = name
            self.url = url
        }

        public var id: String { key }
    }

    /// UI 直接展示的扁平条目（可持久化缓存）。
    public struct Entry: Codable, Sendable, Identifiable, Equatable {
        public let id: String
        public let title: String
        public let link: URL?
        /// 热度原文，如 "7803.1 万热度"。
        public let heat: String
        public let sourceName: String
        /// 报道该条目的来源数量（"等 N 个来源"）。
        public let sourceCount: Int
        /// 可选查看的来源列表；多于 1 个时 UI 提供选择。
        public let sources: [SourceLink]

        public init(
            id: String,
            title: String,
            link: URL?,
            heat: String,
            sourceName: String,
            sourceCount: Int,
            sources: [SourceLink]
        ) {
            self.id = id
            self.title = title
            self.link = link
            self.heat = heat
            self.sourceName = sourceName
            self.sourceCount = sourceCount
            self.sources = sources
        }
    }

    /// 站点分类导航顺序（与网页分类配置一致，不含推广性质的「优惠」）。
    public static let siteCategoryOrder = [
        "科技", "AI", "编程", "新闻", "财经", "社区", "知识", "娱乐",
        "阅读", "游戏", "汽车", "生活", "外国媒体", "体育", "健康", "设计", "教育", "发现机会"
    ]

    /// 分类中文名 → 站点 slug。分类页内容来自 `/api/category/<slug>`。
    public static let siteCategorySlugs = [
        "科技": "tech", "AI": "ai", "编程": "dev", "新闻": "news",
        "财经": "finance", "社区": "community", "知识": "knowledge",
        "娱乐": "entertainment", "阅读": "reading", "游戏": "game",
        "汽车": "auto", "生活": "life", "外国媒体": "world", "体育": "sports",
        "健康": "health", "设计": "design", "教育": "education",
        "发现机会": "opportunities"
    ]

    /// 分类导航：按站点顺序排列，只保留榜单里实际出现的分类。
    public static func categoryLabels(for items: [Item]) -> [String] {
        let present = Set(items.compactMap(\.sourceCategory).filter { !$0.isEmpty })
        let ordered = siteCategoryOrder.filter { present.contains($0) }
        let extras = present
            .subtracting(siteCategoryOrder)
            .subtracting(["其他"])
            .sorted()
        return ordered + extras
    }

    /// 组装条目：保持接口顺序（`position` 升序）。
    /// - `category == nil` → 综合榜，即网页头条下方从 1 开始的完整列表；
    /// - 指定分类 → 只保留该分类，顺序不变。
    public static func entries(from items: [Item], category: String?) -> [Entry] {
        items
            .filter { category == nil || $0.sourceCategory == category }
            .sorted { $0.position < $1.position }
            .map { item in
                // 可选查看来源：只保留能定位到链接的。
                // 主来源在 sources 里常常不带链接，此时条目主链接就是它的直达链接。
                var links = item.sources.compactMap { ref -> SourceLink? in
                    let url = ref.link
                        ?? (ref.key == item.sourceKey || ref.name == item.sourceName
                            ? item.link
                            : nil)
                    guard let url else { return nil }
                    return SourceLink(key: ref.key, name: ref.name, url: url)
                }
                if links.isEmpty, let main = item.link {
                    links = [SourceLink(key: "main", name: item.sourceName, url: main)]
                }
                return Entry(
                    // 接口的 id 是榜单快照标识（如 "r1"），会跨条目重复，
                    // 叠加 position 才能保证 ForEach 的 id 唯一。
                    id: "\(item.id)#\(item.position)",
                    title: item.title,
                    link: item.link,
                    heat: item.heatLabel,
                    sourceName: item.sourceName,
                    sourceCount: item.sourceCount,
                    sources: links
                )
            }
    }

    // MARK: - 官方冻结快照兜底

    /// 每日早报解析过程中的可变草稿。
    private struct DailyDraft {
        var title: String
        var url: String
        var sourceName = "热摸爽"
        var category: String?
        var platforms = 0
    }

    /// 解析官方每日早报 Markdown（`/daily/<YYYY-MM-DD>.md`）。
    ///
    /// 仅在 `/api/ranked` 不可用时兜底：提取序号、标题、链接、首个来源、
    /// 平台数与分类；热度位置改填平台数（官方页面本就只给平台数）。
    public static func items(fromDailyMarkdown text: String) -> [Item] {
        var drafts: [DailyDraft] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            // 条目行：`1. [标题](链接)`
            if line.first?.isNumber == true,
               let open = line.firstIndex(of: "["),
               let close = line.range(of: "](", range: open..<line.endIndex),
               let end = line.range(of: ")", range: close.upperBound..<line.endIndex) {
                let title = String(line[line.index(after: open)..<close.lowerBound])
                let url = String(line[close.upperBound..<end.lowerBound])
                if url.hasPrefix("http") {
                    drafts.append(DailyDraft(title: title, url: url))
                    continue
                }
            }

            // 元信息行：`来源：量子位 · 2 个平台 · 分类：AI`
            guard !drafts.isEmpty, line.hasPrefix("来源：") else { continue }
            let parts = line
                .dropFirst("来源：".count)
                .components(separatedBy: " · ")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if let first = parts.first, !first.isEmpty {
                drafts[drafts.count - 1].sourceName = first
            }
            for part in parts {
                if part.hasSuffix("个平台") {
                    drafts[drafts.count - 1].platforms = Int(part.prefix { $0.isNumber }) ?? 0
                } else if part.hasPrefix("分类：") {
                    drafts[drafts.count - 1].category = String(part.dropFirst("分类：".count))
                }
            }
        }

        return drafts.enumerated().map { index, draft in
            Item(
                position: index + 1,
                id: "daily#\(index + 1)",
                title: draft.title,
                url: draft.url,
                sourceName: draft.sourceName,
                sourceCategory: draft.category,
                heatValue: Double(draft.platforms),
                heatLabel: draft.platforms > 1 ? "\(draft.platforms) 个平台" : "",
                sources: [SourceRef(key: "daily", name: draft.sourceName)]
            )
        }
    }

    // MARK: - 正在升温

    public struct Rising: Codable, Sendable, Identifiable, Equatable {
        public let eventId: String
        public let title: String
        public let url: String
        /// 升温速率：89.193 表示 ↑8919%。
        public let velocity: Double
        public let sourceCount: Int
        public let newSources: Int
        public let firstSeenAt: String?
        public let category: String?

        public var id: String { eventId }
        public var link: URL? { URL(string: url) }
        /// 展示用升温百分比，如 "8919%"。
        public var risePercent: Int { Int((velocity * 100).rounded()) }
        /// 首次出现时间（ISO8601，可能带毫秒）。
        public var firstSeenDate: Date? {
            guard let firstSeenAt else { return nil }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: firstSeenAt)
        }

        public init(
            eventId: String,
            title: String,
            url: String,
            velocity: Double,
            sourceCount: Int,
            newSources: Int,
            firstSeenAt: String?,
            category: String?
        ) {
            self.eventId = eventId
            self.title = title
            self.url = url
            self.velocity = velocity
            self.sourceCount = sourceCount
            self.newSources = newSources
            self.firstSeenAt = firstSeenAt
            self.category = category
        }
    }

    private struct TrendsEnvelope: Decodable {
        let available: Bool?
        let rising: [Rising]
    }

    /// 解码「正在升温」：{"available":true,"rising":[...]}。
    public static func decodeTrends(from data: Data) throws -> [Rising] {
        let envelope = try JSONDecoder().decode(TrendsEnvelope.self, from: data)
        return envelope.rising
    }
}
