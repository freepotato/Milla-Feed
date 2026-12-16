import Foundation
import Observation
import MillaCore

/// 每日新闻：数据源为热摸爽首页榜单与「正在升温」。
///
/// 刷新规则（产品要求）：每次打开页面都在后台抓取一次，先展示本地缓存保证
/// 可立即浏览，抓取完成后直接替换前台内容。
@MainActor
@Observable
final class DailyNewsViewModel {

    /// 顶部分类芯片（"综合" + 各大类）。
    struct Category: Identifiable, Equatable {
        let key: String
        let label: String
        var id: String { key }
    }

    /// 默认分类："综合"。
    static let combinedKey = "combined"

    /// 每个分类最多展示的条目数。
    static let maxEntriesPerCategory = 30

    /// 分类条目少于该值时视为返回不完整，用首页榜单同分类条目补齐。
    private static let minimumCategoryEntries = 5

    /// 最短刷新间隔。接口 `cache-control: max-age=30`，站点要求实时页缓存 60 秒，
    /// 因此切 Tab / 回前台等高频触发都复用当前数据。
    private static let minimumRefreshInterval: TimeInterval = 60

    private(set) var categories: [Category] = []
    private(set) var fetchedAt: Date?
    private(set) var emptyMessage: String?
    private(set) var rising: [RemoShuangRanked.Rising] = []
    var selectedCategoryKey = DailyNewsViewModel.combinedKey {
        didSet {
            guard oldValue != selectedCategoryKey else { return }
            Task { await loadCategoryIfNeeded(selectedCategoryKey) }
        }
    }
    var isRefreshing = false

    private var entriesByCategory: [String: [RemoShuangRanked.Entry]] = [:]
    /// 首页第一页原始条目，用于给分类条目补齐多来源。
    private var rankedItems: [RemoShuangRanked.Item] = []
    private var loadingCategories: Set<String> = []
    private var categoryRefreshedAt: [String: Date] = [:]
    private let service: RemoShuangNewsService

    /// 上一次成功刷新的客户端时刻，用于 60 秒节流。
    private var lastRefreshAt: Date?

    init(service: RemoShuangNewsService = RemoShuangNewsService()) {
        self.service = service
    }

    // MARK: - 加载

    /// 进入页面时调用：先恢复上次缓存，再在后台刷新。
    func load() async {
        presentStored()
        await refresh()
    }

    /// 每次打开页面都抓一次；60 秒内重复触发（切 Tab、回前台）直接复用当前数据。
    /// 用户手动下拉刷新传 `force: true`，绕过节流。
    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        if !force, let last = lastRefreshAt,
           Date().timeIntervalSince(last) < Self.minimumRefreshInterval {
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        emptyMessage = nil

        async let risingTask = service.fetchRising(force: force)

        do {
            let snapshot = try await service.fetchRanked(force: force)
            guard snapshot.available else {
                emptyMessage = "热榜暂时不可用，稍后再试。"
                return
            }
            let risingItems = (try? await risingTask) ?? rising
            // 头部时间显示"本机实际刷新的时刻"，而不是后端快照的生成时间。
            applyRanked(
                items: snapshot.items,
                rising: risingItems,
                fetchedAt: Date(),
                persist: true
            )
            // 下拉停留在哪个分类，就同时强制刷新哪个分类，不能仍展示旧分类缓存。
            if selectedCategoryKey != Self.combinedKey {
                await loadCategoryIfNeeded(selectedCategoryKey, force: true)
            }
            lastRefreshAt = Date()
        } catch {
            // 首页接口失败时，当前分类仍尝试独立更新。
            if selectedCategoryKey != Self.combinedKey {
                await loadCategoryIfNeeded(selectedCategoryKey, force: true)
            }
            // 官方兜底：昨天 / 今天冻结的每日早报（/daily/<日期>.md）
            if let fallback = await service.fetchDailyFallback() {
                let risingItems = (try? await risingTask) ?? rising
                applyRanked(
                    items: fallback.items,
                    rising: risingItems,
                    fetchedAt: Date(),
                    persist: false
                )
                lastRefreshAt = Date()
                return
            }
            // 有缓存就继续展示旧内容，只在完全空页时提示失败
            if categories.isEmpty, let stored = storedDigest() {
                present(stored)
            } else if categories.isEmpty {
                emptyMessage = "抓取失败，请检查网络后重试。"
            }
        }
    }

    // MARK: - 分类切换

    func selectCategory(_ key: String) {
        selectedCategoryKey = key
    }

    /// 按分类键取对应条目（TabView 分页直接使用，不依赖当前选中状态）。
    func events(for categoryKey: String) -> [RemoShuangRanked.Entry] {
        entriesByCategory[categoryKey] ?? []
    }

    /// 分类首次进入 / 强制刷新时给页面显示局部加载态。
    func isLoading(_ categoryKey: String) -> Bool {
        loadingCategories.contains(categoryKey)
    }

    // MARK: - 应用数据

    private func applyRanked(
        items: [RemoShuangRanked.Item],
        rising newRising: [RemoShuangRanked.Rising],
        fetchedAt: Date,
        persist: Bool
    ) {
        rankedItems = items
        entriesByCategory[Self.combinedKey] = Array(
            RemoShuangRanked.entries(from: items, category: nil)
                .prefix(Self.maxEntriesPerCategory)
        )
        rising = newRising
        // 分类与网站保持一致，不再取决于当前全站榜单里恰好出现哪些分类。
        categories = [Category(key: Self.combinedKey, label: "综合")]
            + RemoShuangRanked.siteCategoryOrder.map { Category(key: $0, label: $0) }
        self.fetchedAt = fetchedAt
        if persist {
            saveDigest()
        }
        if entriesByCategory[Self.combinedKey]?.isEmpty != false {
            emptyMessage = "热榜暂时没有内容，稍后再试试。"
        }
    }

    /// 分类页首次出现时调用：还没有内容就补一次加载，
    /// 避免缓存里只有一个空的分类键时页面一直空白。
    func ensureCategoryLoaded(_ key: String) async {
        guard key != Self.combinedKey else { return }
        guard entriesByCategory[key]?.isEmpty != false else { return }
        await loadCategoryIfNeeded(key)
    }

    /// 分类页按需加载：网站分类接口每次返回完整分类榜（通常 40 条），
    /// 不再从全站前几百条里过滤出寥寥几条。
    private func loadCategoryIfNeeded(_ key: String, force: Bool = false) async {
        guard key != Self.combinedKey, !loadingCategories.contains(key) else { return }
        if !force, entriesByCategory[key] != nil,
           let last = categoryRefreshedAt[key],
           Date().timeIntervalSince(last) < Self.minimumRefreshInterval {
            return
        }

        loadingCategories.insert(key)
        defer { loadingCategories.remove(key) }

        do {
            let items = try await service.fetchCategory(
                key,
                rankedItems: rankedItems,
                force: force
            )
            entriesByCategory[key] = Array(
                Self.resolveEntries(
                    from: items,
                    categoryKey: key,
                    rankedItems: rankedItems
                )
                .prefix(Self.maxEntriesPerCategory)
            )
            categoryRefreshedAt[key] = Date()
            if selectedCategoryKey == key {
                fetchedAt = Date()
                emptyMessage = nil
            }
            saveDigest()
        } catch {
            // 本次失败时用首页榜单同分类条目兜底，别让整页只剩一两条或空白。
            if entriesByCategory[key]?.isEmpty != false {
                let fallback = Self.resolveEntries(
                    from: [],
                    categoryKey: key,
                    rankedItems: rankedItems
                )
                if !fallback.isEmpty {
                    entriesByCategory[key] = Array(
                        fallback.prefix(Self.maxEntriesPerCategory)
                    )
                    saveDigest()
                }
            }
            if selectedCategoryKey == key, entriesByCategory[key]?.isEmpty != false {
                emptyMessage = "分类抓取失败，请稍后重试。"
            }
        }
    }

    /// 分类条目不足时用首页榜单里同分类的条目补齐（标题去重），
    /// 保证分类页不会因为接口返回不完整而只剩零星几条。
    private static func resolveEntries(
        from items: [RemoShuangRanked.Item],
        categoryKey: String,
        rankedItems: [RemoShuangRanked.Item]
    ) -> [RemoShuangRanked.Entry] {
        let primary = RemoShuangRanked.entries(from: items, category: nil)
        guard primary.count < minimumCategoryEntries else { return primary }

        let titleKey: (RemoShuangRanked.Entry) -> String = {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var seen = Set(primary.map(titleKey))
        var merged = primary
        for entry in RemoShuangRanked.entries(from: rankedItems, category: categoryKey)
        where seen.insert(titleKey(entry)).inserted {
            merged.append(entry)
            if merged.count >= maxEntriesPerCategory { break }
        }
        return merged
    }

    // MARK: - 持久化

    private struct Digest: Codable {
        var fetchedAt: Date
        var labels: [String]
        var entries: [String: [RemoShuangRanked.Entry]]
        var rising: [RemoShuangRanked.Rising]
    }

    private static let defaultsKey = "dailyNews.rankedLatest.v5"

    private func presentStored() {
        guard categories.isEmpty, let digest = storedDigest() else { return }
        present(digest)
    }

    private func present(_ digest: Digest) {
        let limit = Self.maxEntriesPerCategory
        entriesByCategory = digest.entries.mapValues { Array($0.prefix(limit)) }
        rising = digest.rising
        fetchedAt = digest.fetchedAt
        categories = [Category(key: Self.combinedKey, label: "综合")]
            + digest.labels.map { Category(key: $0, label: $0) }
        if !categories.contains(where: { $0.key == selectedCategoryKey }) {
            selectedCategoryKey = Self.combinedKey
        }
    }

    private func storedDigest() -> Digest? {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey) else {
            return nil
        }
        return try? JSONDecoder().decode(Digest.self, from: data)
    }

    private func saveDigest() {
        let digest = Digest(
            fetchedAt: fetchedAt ?? Date(),
            labels: categories.dropFirst().map(\.label),
            entries: entriesByCategory,
            rising: rising
        )
        if let data = try? JSONEncoder().encode(digest) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
