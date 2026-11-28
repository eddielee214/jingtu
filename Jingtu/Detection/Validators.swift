import Darwin
import Foundation

/// 各类号码的格式校验。规则引擎先用正则找候选，再用这里的算法确认，减少误判。
nonisolated enum Validators {
    static func digits(_ s: String) -> String { s.filter(\.isASCIIDigit) }

    /// 中国大陆 18 位身份证：地区码首位、出生日期合法、末位校验码(GB 11643)
    static func chinaID(_ raw: String) -> Bool {
        let s = raw.filter { !$0.isWhitespace }.uppercased()
        guard s.count == 18 else { return false }
        let chars = Array(s)
        guard chars[0] != "0", chars[0...16].allSatisfy(\.isASCIIDigit) else { return false }
        let year = Int(String(chars[6...9])) ?? 0
        let month = Int(String(chars[10...11])) ?? 0
        let day = Int(String(chars[12...13])) ?? 0
        guard (1900...2099).contains(year), (1...12).contains(month), (1...daysIn(month, year)).contains(day) else { return false }
        return chars[17] == chinaIDCheckDigit(String(chars[0...16]))
    }

    static func chinaIDCheckDigit(_ first17: String) -> Character {
        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        let codes = Array("10X98765432")
        let sum = zip(first17.compactMap(\.wholeNumberValue), weights).reduce(0) { $0 + $1.0 * $1.1 }
        return codes[sum % 11]
    }

    private static func daysIn(_ month: Int, _ year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// 中国大陆手机号：11 位，1 开头，第二位 3–9(可带 +86)
    static func chinaMobile(_ raw: String) -> Bool {
        var d = digits(raw)
        if d.count == 13, d.hasPrefix("86") { d.removeFirst(2) }
        guard d.count == 11, d.first == "1", let second = d.dropFirst().first?.wholeNumberValue else { return false }
        return (3...9).contains(second)
    }

    /// 银行卡 / 信用卡的 Luhn 校验
    static func luhn(_ raw: String) -> Bool {
        let d = digits(raw).compactMap(\.wholeNumberValue)
        guard (13...19).contains(d.count), Set(d).count > 1 else { return false }
        var sum = 0
        for (i, digit) in d.reversed().enumerated() {
            var v = digit
            if i % 2 == 1 { v *= 2; if v > 9 { v -= 9 } }
            sum += v
        }
        return sum % 10 == 0
    }

    /// IBAN mod-97
    static func iban(_ raw: String) -> Bool {
        let s = raw.filter { !$0.isWhitespace }.uppercased()
        guard (15...34).contains(s.count) else { return false }
        let rearranged = s.dropFirst(4) + s.prefix(4)
        var remainder = 0
        for c in rearranged {
            guard let v = c.isASCIIDigit ? c.wholeNumberValue : (c.isASCIILetter ? Int(c.asciiValue! - 55) : nil) else { return false }
            for digit in String(v) {
                remainder = (remainder * 10 + digit.wholeNumberValue!) % 97
            }
        }
        return remainder == 1
    }

    static func ipv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for p in parts {
            guard (1...3).contains(p.count), p.allSatisfy(\.isASCIIDigit), let v = Int(p), v <= 255 else { return false }
            if p.count > 1, p.first == "0" { return false }
        }
        return s != "0.0.0.0"
    }

    static func ipv6(_ s: String) -> Bool {
        guard s.filter({ $0 == ":" }).count >= 2 else { return false }
        var addr = in6_addr()
        let ok = s.withCString { inet_pton(AF_INET6, $0, &addr) } == 1
        // "::" 或 8 段完整写法才算，避免把 "12:30:45" 这种时间认成 IPv6
        return ok && (s.contains("::") || s.filter({ $0 == ":" }).count == 7)
    }

    static func email(_ s: String) -> Bool {
        let parts = s.split(separator: "@")
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else { return false }
        return domain.split(separator: ".").last.map { $0.count >= 2 && $0.allSatisfy(\.isLetter) } ?? false
    }

    /// 香农熵(比特/字符)，用来判断一串字符像不像随机生成的密钥
    static func entropy(_ s: String) -> Double {
        guard !s.isEmpty else { return 0 }
        var counts: [Character: Int] = [:]
        for c in s { counts[c, default: 0] += 1 }
        let n = Double(s.count)
        return -counts.values.reduce(0) { acc, c in
            let p = Double(c) / n
            return acc + p * log2(p)
        }
    }

    /// 没有标签的长串，像不像密钥：够长、大小写和数字都有、没有长单词、熵够高
    static func looksRandomSecret(_ s: String) -> Bool {
        let v = s.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        guard v.count >= 24 else { return false }
        let hasLower = v.contains(where: \.isLowercase)
        let hasUpper = v.contains(where: \.isUppercase)
        let hasDigit = v.contains(where: \.isASCIIDigit)
        guard hasLower, hasUpper, hasDigit else { return false }
        // 驼峰拼起来的标识符(SomeLongClassName)有很长的连续字母，密钥没有
        if v.range(of: "[A-Za-z]{12,}", options: .regularExpression) != nil { return false }
        return entropy(v) >= 3.8
    }

    /// 已经打过码的值(******、•••• 1234)不算
    static func isMasked(_ s: String) -> Bool {
        let stripped = s.filter { !$0.isWhitespace }
        guard !stripped.isEmpty else { return true }
        let maskChars = Set("*＊•●·xX.-_")
        return Double(stripped.filter { maskChars.contains($0) }.count) / Double(stripped.count) > 0.5
    }

    /// YYYYMMDD 形式的日期
    static func looksLikeCompactDate(_ d: String) -> Bool {
        guard d.count == 8, let y = Int(d.prefix(4)), let m = Int(d.dropFirst(4).prefix(2)), let day = Int(d.suffix(2)) else { return false }
        return (1950...2099).contains(y) && (1...12).contains(m) && (1...31).contains(day)
    }
}

nonisolated extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
    var isASCIILetter: Bool { isASCII && isLetter }
}
