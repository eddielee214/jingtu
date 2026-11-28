import Foundation

/// OCR 出来的一行文字(纯数据，不带 Vision 对象，可以在规则引擎里随便传)
nonisolated struct TextLine: Sendable {
    let index: Int
    let text: String
    /// 归一化坐标，左上原点
    let rect: CGRect

    var ns: NSString { text as NSString }
}

/// 规则引擎找到的一个文字片段
nonisolated struct TextHit: Sendable {
    let line: Int
    /// 在该行文字里的 UTF-16 范围(NSString 坐标)，只覆盖敏感部分本身
    let range: NSRange
    let kind: SensitiveKind
    let confidence: Confidence
    let reason: String

    var priority: Int {
        let base: Int = switch kind.category {
        case .otp, .credential: 50
        case .identity: 42
        case .finance: 40
        case .contact: 30
        case .network: 25
        case .logistics: 20
        case .custom: 15
        case .face, .code: 10
        }
        return base + (confidence == .high ? 5 : 0)
    }
}

/// NSRegularExpression 的薄包装。NSRegularExpression 本身线程安全，可以做成静态常量。
nonisolated struct Rx: @unchecked Sendable {
    let re: NSRegularExpression

    init(_ pattern: String, caseInsensitive: Bool = false) {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        do {
            re = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            fatalError("正则写错了: \(pattern) — \(error)")
        }
    }

    func matches(_ s: String) -> [NSTextCheckingResult] {
        re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    func firstMatch(_ s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    func hasMatch(_ s: String) -> Bool { firstMatch(s) != nil }
}

nonisolated extension NSTextCheckingResult {
    /// 取第 group 组，没匹配上就返回 nil
    func rangeIfFound(_ group: Int) -> NSRange? {
        guard group < numberOfRanges else { return nil }
        let r = range(at: group)
        return r.location == NSNotFound || r.length == 0 ? nil : r
    }
}

nonisolated extension NSString {
    func sub(_ r: NSRange) -> String { substring(with: r) }

    /// r 前面 n 个字符(不足就到开头)
    func before(_ r: NSRange, _ n: Int) -> String {
        let start = max(0, r.location - n)
        return substring(with: NSRange(location: start, length: r.location - start))
    }

    /// r 后面 n 个字符
    func after(_ r: NSRange, _ n: Int) -> String {
        let end = min(length, r.location + r.length + n)
        let loc = r.location + r.length
        return substring(with: NSRange(location: loc, length: end - loc))
    }
}

/// 去掉两端空白后的范围
nonisolated func trimmedRange(_ r: NSRange, in s: NSString) -> NSRange? {
    var start = r.location, end = r.location + r.length
    let ws = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "：:，,。;；\"'“”「」"))
    while start < end, let u = Unicode.Scalar(s.character(at: start)), ws.contains(u) { start += 1 }
    while end > start, let u = Unicode.Scalar(s.character(at: end - 1)), ws.contains(u) { end -= 1 }
    return end > start ? NSRange(location: start, length: end - start) : nil
}
