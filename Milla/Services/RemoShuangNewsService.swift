import Foundation
import MillaCore

/// 热摸爽主页客户端：
/// - `/api/ranked`：头条下方从 1 开始的编号榜单（分页，站点顺序即 `position`）；
/// - `/api/trends/home`：「正在升温」栏目。
///
/// 站点 robots.txt 把 `/api/` 列为 Disallow，且指南注明字段可能变动，
/// 因此这里额外准备了官方 Markdown 兜底（`/daily/<日期>.md`），
/// 并在请求里带上可识别的 User-Agent、限制并发以免被判为突发抓取。
struct RemoShuangNewsService: Sendable {

    /// 一次榜单快照：条目 + 后端生成时间 + 接口可用标记。
    struct Snapshot: Sendable {
        let items: [RemoShuangRanked.Item]
        let generatedAt: Date?
        let available: Bool
    }

    private static let rankedEndpoint = URL(string: "https://remoshuang.com/api/ranked")!
    private static let trendsEndpoint = URL(string: "https://remoshuang.com/api/trends/home")!
    private static let categoryEndpoint = "https://remoshuang.com/api/category/"
    private static let dailyEndpoint = "https://remoshuang.com/daily/"

    /// 兜底最多回看几天（当天的早报可能尚未发布）。
    private static let dailyFallbackDays = 3

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - 榜单

    /// 拉取首页榜单第一页（60 条，足够展示综合 TOP 30）。
    /// 分类不再从全站分页里过滤，而是按需请求 `/api/category/<slug>`。
    func fetchRanked(force: Bool = false) async throws -> Snapshot {
        let first = try await fetchPage(1, force: force)
        guard first.available else {
            return Snapshot(items: [], generatedAt: first.page.generatedDate, available: false)
        }
        return Snapshot(
            items: first.page.items.sorted { $0.position < $1.position },
            generatedAt: first.page.generatedDate,
            available: true
        )
    }

    /// 拉取网站分类页的原始顺序与内容；多来源信息从首页榜单按 URL 补齐。
    func fetchCategory(
        _ label: String,
        rankedItems: [RemoShuangRanked.Item],
        force: Bool = false
    ) async throws -> [RemoShuangRanked.Item] {
        guard let slug = RemoShuangRanked.siteCategorySlugs[label] else {
            return rankedItems.filter { $0.sourceCategory == label }
        }
        let url = URL(string: Self.categoryEndpoint + slug)!
        let data = try await fetch(
            url,
            referer: "https://remoshuang.com/c/\(slug)",
            force: force
        )
        return try RemoShuangRanked.decodeCategory(from: data, rankedItems: rankedItems).items
    }

    /// 拉取「正在升温」。
    func fetchRising(force: Bool = false) async throws -> [RemoShuangRanked.Rising] {
        let data = try await fetch(Self.trendsEndpoint, force: force)
        return try RemoShuangRanked.decodeTrends(from: data)
    }

    /// 官方兜底：最近几天的 `/daily/<日期>.md`（冻结早报，最多 30 条）。
    /// 全部取不到时返回 nil。
    func fetchDailyFallback() async -> Snapshot? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        var day = Date()
        for _ in 0..<Self.dailyFallbackDays {
            let url = URL(string: Self.dailyEndpoint + formatter.string(from: day) + ".md")!
            if let text = try? await fetchText(url) {
                let items = RemoShuangRanked.items(fromDailyMarkdown: text)
                if !items.isEmpty {
                    return Snapshot(
                        items: items,
                        generatedAt: publishDate(from: text),
                        available: true
                    )
                }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return nil
    }

    // MARK: - 请求

    private func fetchPage(
        _ page: Int,
        force: Bool
    ) async throws -> (page: RemoShuangRanked.Page, available: Bool) {
        var components = URLComponents(
            url: Self.rankedEndpoint,
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "page", value: String(page))]
        let data = try await fetch(components.url!, force: force)
        return try RemoShuangRanked.decodePageResponse(from: data)
    }

    private func fetch(
        _ url: URL,
        accept: String = "application/json",
        referer: String? = nil,
        force: Bool = false
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue(
            "Milla/0.1 (iOS; +https://github.com/freepotato/Milla-Feed)",
            forHTTPHeaderField: "User-Agent"
        )
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        request.timeoutInterval = 20
        // 手动下拉刷新绕过本地缓存，避免一直展示同一份协议缓存响应。
        request.cachePolicy = force ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
        if force {
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func fetchText(_ url: URL) async throws -> String {
        let data = try await fetch(url, accept: "text/markdown")
        guard let text = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        return text
    }

    /// 从早报头部提取「发布时间：2026/10/31 06:33:25（北京时间）」。
    private func publishDate(from text: String) -> Date? {
        guard let line = text
            .components(separatedBy: .newlines)
            .first(where: { $0.contains("发布时间：") }),
            let start = line.range(of: "发布时间：")?.upperBound,
            let end = line.range(of: "（", range: start..<line.endIndex)?.lowerBound
        else { return nil }

        let stamp = line[start..<end].trimmingCharacters(in: .whitespaces)
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return formatter.date(from: stamp)
    }
}
