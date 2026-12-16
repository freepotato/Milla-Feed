import Foundation

/// 排序参数的稳定签名。
///
/// 用途：判断"用户是否改过排序参数"。改动后可以显式触发一次全量重排，
/// 让新权重立即作用到已有内容上（默认关闭，由设置页开关控制）。
///
/// 签名只包含会影响排序结果的字段：质量/新鲜度权重、半衰期、随机抽样开关，
/// 以及每个订阅源的星级、侧重与启用状态。字段顺序固定，源按 ID 排序，
/// 因此同一组参数无论传入顺序如何都得到同一个字符串。
public enum RankingSignature {

    public static func make(
        config: RankingConfiguration,
        sources: [FeedSource]
    ) -> String {
        var parts = [
            "q=\(format(config.qualityWeight))",
            "r=\(format(config.recencyWeight))",
            "h=\(format(config.recencyHalfLifeHours))",
            "m=\(format(config.missingDateRecency))",
            "mix=\(format(config.contentQualityMix))",
            "s=\(config.stochasticSampling ? 1 : 0)"
        ]
        for source in sources.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            parts.append(
                "src=\(source.id.uuidString):\(format(source.qualityScore)):" +
                "\(source.focus.rawValue):\(source.isEnabled ? 1 : 0)"
            )
        }
        return parts.joined(separator: "|")
    }

    /// 保存的签名为空或与当前不一致时需要重排。
    public static func needsRebuild(saved: String?, current: String) -> Bool {
        guard let saved else { return true }
        return saved != current
    }

    /// 固定 4 位小数，避免浮点表示差异导致签名抖动。
    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}
