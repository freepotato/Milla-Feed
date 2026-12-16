import SwiftUI

/// 颜色语义封装。基础色全部使用系统动态色，自动支持深色模式与 iOS 27 材质外观。
enum AppColors {

    /// Milla 默认品牌色（用户未自定义主题色时使用）。
    static let brand = Color(red: 0.35, green: 0.31, blue: 0.87)

    /// 卡片底色：浅色模式下近白，深色模式下近黑。
    static let cardBackground = Color(.secondarySystemGroupedBackground)

    static let screenBackground = Color(.systemGroupedBackground)

    static let primaryText = Color(.label)
    static let secondaryText = Color(.secondaryLabel)
    static let tertiaryText = Color(.tertiaryLabel)
}

/// 可选主题色：影响 Logo、选中态、强调控件等所有原品牌色位置。
enum ThemeColor: String, CaseIterable, Identifiable {

    case millaPurple
    case seaBlue
    case mintGreen
    case sunsetOrange
    case sakuraPink
    case graphite

    var id: String { rawValue }

    var name: String {
        switch self {
        case .millaPurple: return "Milla 紫"
        case .seaBlue: return "海蓝"
        case .mintGreen: return "薄荷绿"
        case .sunsetOrange: return "落日橙"
        case .sakuraPink: return "樱花粉"
        case .graphite: return "石墨"
        }
    }

    var color: Color {
        switch self {
        case .millaPurple: return Color(red: 0.35, green: 0.31, blue: 0.87)
        case .seaBlue: return Color(red: 0.10, green: 0.45, blue: 0.85)
        case .mintGreen: return Color(red: 0.10, green: 0.65, blue: 0.45)
        case .sunsetOrange: return Color(red: 0.95, green: 0.50, blue: 0.15)
        case .sakuraPink: return Color(red: 0.90, green: 0.40, blue: 0.55)
        case .graphite: return Color(red: 0.30, green: 0.30, blue: 0.35)
        }
    }

    /// 持久化 key，默认 Milla 紫。
    static var `default`: ThemeColor { .millaPurple }

    init(persistedKey: String?) {
        self = ThemeColor(rawValue: persistedKey ?? "") ?? .millaPurple
    }
}
