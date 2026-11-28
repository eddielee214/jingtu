import Foundation

/// 验证码 / 动态口令识别。
///
/// 不能把 4–8 位数字都当验证码，所以每个候选按上下文打分：
///   + 同一行里紧挨着「验证码 / code is / OTP:」这类关键词(前后都算：「826491 是您的验证码」)
///   + 上下相邻的行里有关键词(邮件里常见：一行说明，下一行单独一个大号验证码)
///   + 这一行只有这串码、字号明显比正文大
///   + 整张图是身份验证器界面 / 备用码列表
///   − 前面是「订单号 / 邮编 / 金额 / 房间号」，后面跟着「元 / % / 楼」
///   − 像日期(20241128、2024)、时间、版本号
/// 分数够高 → 高置信度(一键打码默认勾选)；中等 → 待确认；太低 → 不报。
/// 只框验证码字符本身，不框整句话。
nonisolated enum OTPDetector {
    struct Candidate {
        let range: NSRange
        let text: String
        /// 字母数字混合、纯字母、逐位空格分开的，必须有强关键词才算
        let needsStrongKeyword: Bool
        let isDigitsOnly: Bool
    }

    // MARK: - 关键词

    /// 强关键词：明确表示「这是一次性验证码」
    static let strong = Rx(
        "验证码|驗證碼|校验码|校驗碼|确认码|確認碼|动态码|動態碼|动态口令|動態口令|动态密码|動態密碼|登录码|登錄碼|登入碼|登录代码|安全码|安全碼|身份验证码|身份驗證碼|认证码|認證碼|授权码|授權碼|一次性密码|一次性密碼|短信码|激活码|恢复码|恢復碼|备用码|備用碼|备份码|備份碼|取件码|取件碼|提取码|提取碼|取餐码|取貨碼|取货码"
            + "|\\bOTP\\b|one[- ]time (?:pass(?:word|code)|code|pin)|verification code|verify code|authentication code|\\bauth code|security code|log-?in code|sign[- ]in code|passcode|pass code|confirmation code|access code|2fa code|two[- ]factor|2-step|two-step|recovery codes?|backup codes?|your code is|your code:|use (?:this|the following) code|enter (?:this|the) code|code is|\\bTOTP\\b|\\bMFA\\b|pin code|one time code|is your .{0,20}code",
        caseInsensitive: true)

    /// 弱关键词：单独出现不能说明是验证码
    static let weak = Rx("\\bcode\\b|\\bPIN\\b|代码|代碼|口令|\\bcodes\\b", caseInsensitive: true)

    /// 候选前面出现这些词，多半是普通编号
    static let negativeBefore = Rx(
        "订单|訂單|单号|單號|编号|編號|流水|交易号|交易號|金额|金額|余额|餘額|邮编|郵編|邮政编码|郵政編碼|电话|電話|手机|手機|尾号|尾號|工号|學號|学号|房间|房間|会员|會員|版本|积分|積分|价格|價格|合计|合計|实付|實付|order|invoice|tracking|\\bref\\b|reference|\\bno\\.|\\bID\\b|zip|postal|\\btel\\b|phone|amount|balance|version|\\broom\\b|flight|航班|座位|车次|車次|\\btotal\\b|price|¥|￥|\\$|€|£",
        caseInsensitive: true)

    /// 候选后面紧跟这些，说明是数量 / 金额 / 门牌
    static let negativeAfter = Rx(
        "^\\s?(?:元|块|塊|%|％|kg|km|个|個|件|次|分钟|分鐘|秒|天|年|月|日|号楼|號樓|楼|樓|室|人|岁|歲|万|萬|千|px|mb|gb|ms|mins?\\b|hrs?\\b|steps|步|kcal|卡|积分|積分|分\\b|pts)",
        caseInsensitive: true)

    static let authenticatorContext = Rx("authenticator|身份验证器|身份驗證器|验证器|驗證器|2FAS|Aegis|Authy|动态令牌|動態令牌|令牌", caseInsensitive: true)
    static let recoveryContext = Rx("recovery codes?|backup codes?|恢复码|恢復碼|备用码|備用碼|备份码|備份碼|救援码", caseInsensitive: true)
    static let smsContext = Rx("短信|簡訊|【[^】]{1,16}】|\\bSMS\\b|Messages|信息|訊息|发送至|發送至", caseInsensitive: true)
    /// 只认「这是一封邮件」的字样；图里出现邮箱地址(聊天里报个邮箱)不算
    static let emailContext = Rx("邮件|郵件|e-?mail|inbox|收件箱|发件人|發件人|寄件者|\\bDear\\b|\\bFrom:|no-?reply", caseInsensitive: true)
    static let pickupWords = Rx("取件码|取件碼|提取码|提取碼|取餐码|取貨碼|取货码", caseInsensitive: true)

    // MARK: - 候选格式

    /// 4–8 位数字，或 3+3 / 4+4 用空格或横线分开
    /// 前后不能再连着「空格 + 数字」，否则「138 0013 8000」这种手机号会被拆出一段来
    static let digitsRx = Rx("(?<![0-9A-Za-z/\\-_#@])(?<!\\d[.,:：])(?<!\\d )(\\d{3,4}[ \\-]\\d{3,4}|\\d{4,8})(?![0-9A-Za-z/%_@]|[.,:：]\\d|-\\d| \\d)")
    /// 「G-123456」这类带前缀的
    static let prefixedRx = Rx("\\b[A-Z]{1,2}-(\\d{4,8})(?![0-9A-Za-z])")
    /// 字母数字混合：A8F29K
    static let alnumRx = Rx("(?<![0-9A-Za-z\\-_.@/])((?=[A-Za-z0-9]*\\d)(?=[A-Za-z0-9]*[A-Za-z])[A-Za-z0-9]{4,10})(?![0-9A-Za-z\\-_@/])")
    /// 逐位空格：8 2 6 4 9 1
    static let spacedRx = Rx("(?<![0-9])(\\d(?: \\d){3,7})(?![0-9])")
    /// 备用码格式：abcd-efgh、1234 5678、a1b2c-3d4e5
    static let recoveryRx = Rx("(?<![0-9A-Za-z])([a-z0-9]{4,5}[- ][a-z0-9]{4,5}(?:[- ][a-z0-9]{4,5})?)(?![0-9A-Za-z])", caseInsensitive: true)
    /// 关键词 + 冒号 + 纯大写字母：「OTP: ABCDEF」
    static let lettersAfterKeyword = Rx("(?:OTP|code|码|碼)\\s*[:：]\\s*([A-Z]{4,8})\\b", caseInsensitive: false)
    /// 「iPhone17」「Win10」「4K」这类型号不算
    static let modelNumber = Rx("^(?:[A-Za-z]{2,}\\d{1,2}|\\d{1,2}[A-Za-z]{1,}|[A-Za-z]\\d|\\d[A-Za-z])$")

    // MARK: - 入口

    static func detect(lines: [TextLine]) -> [TextHit] {
        guard !lines.isEmpty else { return [] }
        let allText = lines.map(\.text).joined(separator: "\n")
        let docHasStrong = strong.hasMatch(allText)
        let isAuthenticator = authenticatorContext.hasMatch(allText)
        let isRecovery = recoveryContext.hasMatch(allText)
        let docIsSMS = smsContext.hasMatch(allText)
        let docIsEmail = emailContext.hasMatch(allText)
        let heights = lines.map(\.rect.height).sorted()
        let medianHeight = heights[heights.count / 2]

        var hits: [TextHit] = []
        for line in lines {
            let ns = line.ns
            let strongHits = strong.matches(line.text).map(\.range)
            let weakHits = weak.matches(line.text).map(\.range)
            let neighborStrong = neighborHasStrongKeyword(line, lines)

            for c in candidates(in: line, recoveryContext: isRecovery) {
                var score = 0.0
                var why: [String] = []

                // 同一行的关键词：越近越可信；中间隔着别的数字，说明关键词说的不是这个
                var sameLineStrong = false
                for k in strongHits {
                    let gapRange: NSRange
                    let kwBefore = k.location + k.length <= c.range.location
                    if kwBefore {
                        gapRange = NSRange(location: k.location + k.length, length: c.range.location - k.location - k.length)
                    } else if k.location >= c.range.location + c.range.length {
                        gapRange = NSRange(location: c.range.location + c.range.length, length: k.location - c.range.location - c.range.length)
                    } else { continue }
                    let gap = ns.sub(gapRange)
                    let interrupted = gap.range(of: "\\d{3,}|[。；;!！?？]", options: .regularExpression) != nil
                    let limit = kwBefore ? 14 : 20
                    if gapRange.length <= limit {
                        score += interrupted ? 1.0 : 3.5
                        sameLineStrong = !interrupted
                    } else if gapRange.length <= 32 {
                        score += interrupted ? 0.5 : 2.0
                        sameLineStrong = sameLineStrong || !interrupted
                    }
                    if sameLineStrong { why.append("紧挨着「\(ns.sub(k))」") ; break }
                }
                if !sameLineStrong {
                    for k in weakHits where abs(k.location - c.range.location) <= 12 {
                        score += 1.5
                        why.append("附近有「\(ns.sub(k))」")
                        break
                    }
                }

                let isWholeLine = line.text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) == c.text
                if neighborStrong, !sameLineStrong {
                    score += isWholeLine ? 3.0 : 1.5
                    why.append("上下文提到验证码")
                }
                if isWholeLine {
                    score += 1.0
                    if line.rect.height >= medianHeight * 1.35 {
                        score += 1.0
                        why.append("单独一行的大号数字")
                    }
                    // 身份验证器的典型写法「123 456」
                    if c.text.range(of: "^\\d{3} \\d{3}$", options: .regularExpression) != nil { score += 1.0 }
                }
                if docHasStrong { score += 0.5 }
                if isAuthenticator, isWholeLine, c.isDigitsOnly, [6, 8].contains(Validators.digits(c.text).count) {
                    score += 3.0
                    why.append("身份验证器界面")
                }
                if isRecovery, recoveryRx.hasMatch(c.text) || (c.isDigitsOnly && Validators.digits(c.text).count >= 8) {
                    score += 3.0
                    why.append("备用码列表")
                }

                // 反向特征
                if negativeBefore.hasMatch(ns.before(c.range, 10)) { score -= 3.5 }
                if negativeAfter.hasMatch(ns.after(c.range, 6)) { score -= 3.5 }
                let d = Validators.digits(c.text)
                if c.isDigitsOnly {
                    if d.count == 8, Validators.looksLikeCompactDate(d) { score -= 3.0 }
                    if d.count == 4, let y = Int(d), (1950...2099).contains(y) { score -= 2.0 }
                    if d.count <= 5, !sameLineStrong { score -= 2.0 }
                    if Set(d).count == 1, d.count >= 4 { score -= 1.0 }   // 0000、8888
                }
                if c.needsStrongKeyword, !sameLineStrong, !neighborStrong, !(isRecovery && recoveryRx.hasMatch(c.text)) { continue }

                let confidence: Confidence
                if score >= 3.0 { confidence = .high }
                else if score >= 1.5 { confidence = .review }
                else { continue }

                let kind = kindFor(line: line, lines: lines, authenticator: isAuthenticator && isWholeLine,
                                   recovery: isRecovery && why.contains("备用码列表"), sms: docIsSMS, email: docIsEmail)
                let reason = confidence == .review ? "可能是验证码，请确认" : (why.first ?? "验证码")
                hits.append(TextHit(line: line.index, range: c.range, kind: kind, confidence: confidence, reason: reason))
            }
        }
        return hits
    }

    // MARK: - 细节

    static func candidates(in line: TextLine, recoveryContext: Bool) -> [Candidate] {
        let ns = line.ns
        var out: [Candidate] = []
        func add(_ r: NSRange, needsStrong: Bool, digitsOnly: Bool) {
            if out.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) { return }
            out.append(Candidate(range: r, text: ns.sub(r), needsStrongKeyword: needsStrong, isDigitsOnly: digitsOnly))
        }
        for m in prefixedRx.matches(line.text) { if let r = m.rangeIfFound(1) { add(r, needsStrong: false, digitsOnly: true) } }
        for m in digitsRx.matches(line.text) { if let r = m.rangeIfFound(1) { add(r, needsStrong: false, digitsOnly: true) } }
        for m in spacedRx.matches(line.text) { if let r = m.rangeIfFound(1) { add(r, needsStrong: true, digitsOnly: true) } }
        if recoveryContext {
            for m in recoveryRx.matches(line.text) { if let r = m.rangeIfFound(1) { add(r, needsStrong: true, digitsOnly: false) } }
        }
        for m in alnumRx.matches(line.text) {
            guard let r = m.rangeIfFound(1) else { continue }
            let t = ns.sub(r)
            // 至少两位数字，并且不是型号
            if t.filter(\.isASCIIDigit).count >= 2, !modelNumber.hasMatch(t) { add(r, needsStrong: true, digitsOnly: false) }
        }
        for m in lettersAfterKeyword.matches(line.text) { if let r = m.rangeIfFound(1) { add(r, needsStrong: true, digitsOnly: false) } }
        return out
    }

    /// 上下两行以内、垂直距离不超过 4 个行高的范围里有强关键词
    static func neighborHasStrongKeyword(_ line: TextLine, _ lines: [TextLine]) -> Bool {
        let h = max(line.rect.height, 0.005)
        return lines.contains { other in
            other.index != line.index
                && abs(other.index - line.index) <= 3
                && abs(other.rect.midY - line.rect.midY) <= h * 4.5
                && strong.hasMatch(other.text)
        }
    }

    static func kindFor(line: TextLine, lines: [TextLine], authenticator: Bool, recovery: Bool, sms: Bool, email: Bool) -> SensitiveKind {
        if recovery { return .recoveryCode }
        if authenticator { return .authenticatorCode }
        let nearby = lines.filter { abs($0.index - line.index) <= 2 }.map(\.text).joined(separator: " ")
        if pickupWords.hasMatch(nearby) { return .pickupCode }
        if Rx("邮箱|郵箱|邮件|郵件|e-?mail", caseInsensitive: true).hasMatch(nearby) { return .emailCode }
        if Rx("短信|簡訊|SMS", caseInsensitive: true).hasMatch(nearby) { return .smsCode }
        if email, !sms { return .emailCode }
        if sms { return .smsCode }
        return .otpCode
    }
}
