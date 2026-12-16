import Foundation

/// 统一的时间展示工具（原生 RelativeDateTimeFormatter / Date.FormatStyle）。
enum DateFormatting {

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale.current
        return formatter
    }()

    static func relativeText(from date: Date?) -> String {
        guard let date else { return "时间未知" }
        let now = Date()
        // RelativeDateTimeFormatter 对 ±1 秒内的差值会返回「0 秒后」，
        // 这里把一分钟内（或异常的未来时间）统一收敛为「刚刚」。
        if date.timeIntervalSince(now) > -60 {
            return "刚刚"
        }
        return relative.localizedString(for: date, relativeTo: now)
    }
}
