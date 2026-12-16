import Foundation

/// 文章级质量启发式（Task 2.1）。
///
/// 只使用 `FeedItem` 已有的本地字段，不联网、不调 AI：
/// 正文长度、封面、作者、标题长度、摘要长度。输出 0...1，
/// 用于打破"同一订阅源内质量分是常量"的天花板。
public enum ArticleQuality {

    /// 正文达到该字数即视为"长文满分"。
    private static let fullLengthChars = 2_000
    /// 低于该字数视为过短，正文分打对折。
    private static let thinLengthChars = 120

    // 权重合计 1.0
    private static let bodyWeight = 0.45
    private static let imageWeight = 0.15
    private static let authorWeight = 0.10
    private static let titleWeight = 0.15
    private static let summaryWeight = 0.15

    public static func score(item: FeedItem) -> Double {
        let bodyChars = HTMLText.plainText(
            from: item.contentHTML,
            maximumLength: fullLengthChars * 2
        ).count
        var body = min(1, Double(bodyChars) / Double(fullLengthChars))
        if bodyChars < thinLengthChars { body *= 0.5 }

        let image = item.imageURL == nil ? 0.0 : 1.0
        let author = (item.author?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? 1.0 : 0.0
        let title = titleScore(item.title)
        let summary = item.summary.trimmingCharacters(in: .whitespacesAndNewlines).count >= 40
            ? 1.0 : 0.0

        let total = body * bodyWeight
            + image * imageWeight
            + author * authorWeight
            + title * titleWeight
            + summary * summaryWeight
        return min(max(total, 0), 1)
    }

    /// 标题适中最佳：过短与过长都扣分（标题党/空标题）。
    private static func titleScore(_ title: String) -> Double {
        let length = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        switch length {
        case 8...40: return 1.0
        case 1..<8: return 0.4
        default: return length == 0 ? 0 : 0.5
        }
    }
}
