import Foundation

/// 标题相似度（Task 2.3）：中文按字符 bigram、英文按小写词集合，
/// 返回 Jaccard 系数（交集 / 并集）。零依赖，用于跨源转载去重。
public enum TitleSimilarity {

    public static func jaccard(_ lhs: String, _ rhs: String) -> Double {
        let a = tokens(lhs)
        let b = tokens(rhs)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        guard union > 0 else { return 0 }
        return Double(intersection) / Double(union)
    }

    /// 切词：ASCII 字母数字按词（小写）切；中日韩字符取字符 bigram
    /// （长度为 1 时退化为单字）。
    static func tokens(_ text: String) -> Set<String> {
        var result: Set<String> = []
        var latin = ""
        var cjkRun: [Character] = []

        func flushLatin() {
            if !latin.isEmpty {
                result.insert(latin.lowercased())
                latin = ""
            }
        }

        func flushCJK() {
            guard !cjkRun.isEmpty else { return }
            if cjkRun.count == 1 {
                result.insert(String(cjkRun[0]))
            } else {
                for index in 0..<(cjkRun.count - 1) {
                    result.insert(String(cjkRun[index...(index + 1)]))
                }
            }
            cjkRun.removeAll()
        }

        for scalar in text.unicodeScalars {
            if isCJK(scalar) {
                flushLatin()
                cjkRun.append(Character(scalar))
            } else if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                flushCJK()
                latin.unicodeScalars.append(scalar)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()
        return result
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3040...0x30FF, 0xAC00...0xD7AF:
            return true
        default:
            return false
        }
    }
}
