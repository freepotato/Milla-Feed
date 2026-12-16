import Foundation

/// 点击反馈驱动的质量分微调（Task 2.2）。
///
/// 用本地累计的"打开数 / 曝光数"微调源级质量分，不上传、不联网。
/// 曝光不足时保持原值（冷启动保护），调整幅度被上下限夹住防止漂移。
public enum AdaptiveQuality {

    /// 低于该曝光数不做调整（样本太小，噪声大）。
    public static let minImpressions = 5
    /// 默认调整强度。
    public static let strength = 0.3
    /// 默认允许偏离基准的最大幅度。
    public static let maxDrift = 0.15

    public static func adjust(
        base: Double,
        opens: Int,
        impressions: Int,
        prior: Double? = nil,
        strength: Double = AdaptiveQuality.strength,
        minFloor: Double? = nil,
        maxCeil: Double? = nil
    ) -> Double {
        guard impressions >= minImpressions else { return base }

        let ctr = Double(max(0, opens)) / Double(max(1, impressions))
        let reference = prior ?? base
        let floor = minFloor ?? (base - maxDrift)
        let ceil = maxCeil ?? (base + maxDrift)
        let adjusted = base + strength * (ctr - reference)
        return min(max(adjusted, floor), ceil)
    }
}
