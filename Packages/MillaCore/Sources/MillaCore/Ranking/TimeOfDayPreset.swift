import Foundation

/// 时段预设（Task 3.2）：按本地小时切换排序侧重，纯 `Calendar.hour` 判断。
///
/// 早晨偏时效、白天均衡、夜间偏深度；映射成可直接覆盖
/// `RankingConfiguration` 权重与半衰期的值。
public struct TimeOfDayPreset: Equatable, Sendable {

    public enum Kind: String, Sendable {
        case morning
        case daytime
        case evening
        case night

        public var title: String {
            switch self {
            case .morning: return "早晨（偏时效）"
            case .daytime: return "白天（均衡）"
            case .evening: return "夜间（偏深度）"
            case .night: return "深夜（偏深度）"
            }
        }
    }

    public let kind: Kind
    public let qualityWeight: Double
    public let recencyWeight: Double
    public let recencyHalfLifeHours: Double

    /// 小时 -> 预设。边界：6 点进入早晨，11 点进入白天，
    /// 18 点进入夜间（偏深度），0–5 点为深夜。
    public static func preset(for hour: Int) -> TimeOfDayPreset {
        let normalized = ((hour % 24) + 24) % 24
        switch normalized {
        case 6..<11:
            return TimeOfDayPreset(
                kind: .morning,
                qualityWeight: 0.45,
                recencyWeight: 0.55,
                recencyHalfLifeHours: 18
            )
        case 11..<18:
            return TimeOfDayPreset(
                kind: .daytime,
                qualityWeight: 0.6,
                recencyWeight: 0.4,
                recencyHalfLifeHours: 24
            )
        case 18..<24:
            return TimeOfDayPreset(
                kind: .evening,
                qualityWeight: 0.75,
                recencyWeight: 0.25,
                recencyHalfLifeHours: 48
            )
        default:
            return TimeOfDayPreset(
                kind: .night,
                qualityWeight: 0.7,
                recencyWeight: 0.3,
                recencyHalfLifeHours: 36
            )
        }
    }
}
