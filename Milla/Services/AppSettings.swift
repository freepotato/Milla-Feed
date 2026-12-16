import Foundation
import SwiftUI
import Observation
import MillaCore

/// 全局设置，持久化在 UserDefaults。
/// SwiftData 负责文章/订阅源数据，权重等轻量配置走 UserDefaults。
@Observable
final class AppSettings {

    // MARK: 排序权重（默认 quality 0.6 / recency 0.4）
    var qualityWeight: Double {
        didSet { defaults.set(qualityWeight, forKey: Keys.qualityWeight) }
    }
    var recencyWeight: Double {
        didSet { defaults.set(recencyWeight, forKey: Keys.recencyWeight) }
    }
    var recencyHalfLifeHours: Double {
        didSet { defaults.set(recencyHalfLifeHours, forKey: Keys.halfLife) }
    }
    var stochasticSampling: Bool {
        didSet { defaults.set(stochasticSampling, forKey: Keys.stochastic) }
    }
    /// 文章级质量分混合比例（0 = 只用源级质量分，旧行为）。
    var contentQualityMix: Double {
        didSet { defaults.set(contentQualityMix, forKey: Keys.contentQualityMix) }
    }
    /// 按时段自动调整排序侧重（早晨偏时效、夜间偏深度），默认关闭。
    var enableTimeOfDayPreset: Bool {
        didSet { defaults.set(enableTimeOfDayPreset, forKey: Keys.timeOfDayPreset) }
    }

    // MARK: 新订阅源默认参数
    var defaultDailyLimit: Int {
        didSet { defaults.set(defaultDailyLimit, forKey: Keys.defaultDailyLimit) }
    }
    var defaultSampleSize: Int {
        didSet { defaults.set(defaultSampleSize, forKey: Keys.defaultSampleSize) }
    }
    var defaultQualityScore: Double {
        didSet { defaults.set(defaultQualityScore, forKey: Keys.defaultQualityScore) }
    }

    // MARK: 外观
    var appearanceMode: AppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }
    var themeColorKey: String {
        didSet { defaults.set(themeColorKey, forKey: Keys.themeColor) }
    }
    /// 设置按钮靠左显示（适合左手操作），默认靠右。
    var settingsButtonOnLeft: Bool {
        didSet { defaults.set(settingsButtonOnLeft, forKey: Keys.settingsButtonLeft) }
    }

    /// 当前主题色，实时响应设置变化。
    var themeColor: Color {
        ThemeColor(persistedKey: themeColorKey).color
    }

    // MARK: 每日新闻
    /// 多来源条目点开方式：true = 直接用默认来源（标题下方显示的那个）打开；
    /// false = 弹出来源列表自己选。
    var newsOpenPrimarySourceDirectly: Bool {
        didSet { defaults.set(newsOpenPrimarySourceDirectly, forKey: Keys.newsOpenPrimary) }
    }

    // MARK: 排序重排
    /// 排序参数变化后自动重排已有内容，默认关闭
    /// （产品原则是"旧文章顺序不变"，只有用户显式开启才重排）。
    var rerankOnParameterChange: Bool {
        didSet { defaults.set(rerankOnParameterChange, forKey: Keys.rerankOnChange) }
    }
    /// 已经应用到时间线的排序参数签名。
    var rankingSignature: String? {
        didSet {
            if let rankingSignature {
                defaults.set(rankingSignature, forKey: Keys.rankingSignature)
            } else {
                defaults.removeObject(forKey: Keys.rankingSignature)
            }
        }
    }
    /// 设置页"立即重排一次"的一次性请求标记，由首页重建时消费。
    var rerankRequested: Bool {
        didSet { defaults.set(rerankRequested, forKey: Keys.rerankRequested) }
    }

    // MARK: 其他
    var refreshOnLaunch: Bool {
        didSet { defaults.set(refreshOnLaunch, forKey: Keys.refreshOnLaunch) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.qualityWeight = defaults.object(forKey: Keys.qualityWeight) as? Double ?? 0.6
        self.recencyWeight = defaults.object(forKey: Keys.recencyWeight) as? Double ?? 0.4
        self.recencyHalfLifeHours = defaults.object(forKey: Keys.halfLife) as? Double ?? 24
        self.stochasticSampling = defaults.object(forKey: Keys.stochastic) as? Bool ?? false
        self.contentQualityMix = defaults.object(forKey: Keys.contentQualityMix) as? Double ?? 0
        self.enableTimeOfDayPreset = defaults.object(forKey: Keys.timeOfDayPreset) as? Bool ?? false
        self.defaultDailyLimit = defaults.object(forKey: Keys.defaultDailyLimit) as? Int ?? 10
        self.defaultSampleSize = defaults.object(forKey: Keys.defaultSampleSize) as? Int ?? 2
        self.defaultQualityScore = defaults.object(forKey: Keys.defaultQualityScore) as? Double ?? 0.8
        self.appearanceMode = AppearanceMode(
            rawValue: defaults.string(forKey: Keys.appearanceMode) ?? ""
        ) ?? .system
        self.themeColorKey = defaults.string(forKey: Keys.themeColor) ?? ThemeColor.default.rawValue
        self.settingsButtonOnLeft = defaults.object(forKey: Keys.settingsButtonLeft) as? Bool ?? false
        self.newsOpenPrimarySourceDirectly = defaults.object(forKey: Keys.newsOpenPrimary) as? Bool ?? false
        self.rerankOnParameterChange = defaults.object(forKey: Keys.rerankOnChange) as? Bool ?? false
        self.rankingSignature = defaults.string(forKey: Keys.rankingSignature)
        self.rerankRequested = defaults.object(forKey: Keys.rerankRequested) as? Bool ?? false
        self.refreshOnLaunch = defaults.object(forKey: Keys.refreshOnLaunch) as? Bool ?? true
    }

    func makeRankingConfiguration() -> RankingConfiguration {
        RankingConfiguration(
            qualityWeight: qualityWeight,
            recencyWeight: recencyWeight,
            recencyHalfLifeHours: recencyHalfLifeHours,
            stochasticSampling: stochasticSampling,
            contentQualityMix: contentQualityMix
        )
    }

    private enum Keys {
        static let qualityWeight = "ranking.qualityWeight"
        static let recencyWeight = "ranking.recencyWeight"
        static let halfLife = "ranking.halfLifeHours"
        static let stochastic = "ranking.stochasticSampling"
        static let contentQualityMix = "ranking.contentQualityMix"
        static let timeOfDayPreset = "ranking.timeOfDayPreset"
        static let defaultDailyLimit = "feeds.defaultDailyLimit"
        static let defaultSampleSize = "feeds.defaultSampleSize"
        static let defaultQualityScore = "feeds.defaultQualityScore"
        static let appearanceMode = "appearance.mode"
        static let themeColor = "appearance.themeColor"
        static let settingsButtonLeft = "appearance.settingsButtonLeft"
        static let newsOpenPrimary = "news.openPrimarySourceDirectly"
        static let rerankOnChange = "ranking.rerankOnParameterChange"
        static let rankingSignature = "ranking.appliedSignature"
        static let rerankRequested = "ranking.rerankRequested"
        static let refreshOnLaunch = "feeds.refreshOnLaunch"
    }
}

/// 界面外观模式：跟随系统 / 浅色 / 深色。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    /// 传给 .preferredColorScheme 的值；跟随系统时为 nil。
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
