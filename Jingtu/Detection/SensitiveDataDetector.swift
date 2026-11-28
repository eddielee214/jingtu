import Foundation
import NaturalLanguage

/// 文字类敏感信息识别(验证码在 OTPDetector 里单独处理)。
///
/// 原则：
/// - 只返回敏感片段本身的范围(比如「手机：138 0013 8000」只框号码)，不框整行。
/// - 有校验算法的(身份证、银行卡、IP、邮箱)必须过校验才算高置信度。
/// - 姓名、地址这类没法校验的，靠标签(「姓名：」「收货地址」)和上下文；只是「看起来像」的标成待确认。
/// - 密钥类宁可多框：漏一个 API Key 比多框一块代价大得多。
nonisolated enum SensitiveDataDetector {
    typealias Judge = @Sendable (_ value: String, _ line: NSString, _ range: NSRange) -> Confidence?

    struct Rule: Sendable {
        let kind: SensitiveKind
        let rx: Rx
        let group: Int
        let judge: Judge?

        init(_ kind: SensitiveKind, _ pattern: String, group: Int = 0, ci: Bool = false, judge: Judge? = nil) {
            self.kind = kind
            self.rx = Rx(pattern, caseInsensitive: ci)
            self.group = group
            self.judge = judge
        }
    }

    static func detect(lines: [TextLine], options: ScanOptions) -> [TextHit] {
        var hits: [TextHit] = []
        let wanted = options.categories
        for line in lines {
            for rule in rules where wanted.contains(rule.kind.category) {
                for m in rule.rx.matches(line.text) {
                    guard let raw = m.rangeIfFound(rule.group), let r = trimmedRange(raw, in: line.ns) else { continue }
                    let value = line.ns.sub(r)
                    let confidence: Confidence
                    if let judge = rule.judge {
                        guard let c = judge(value, line.ns, r) else { continue }
                        confidence = c
                    } else {
                        confidence = .high
                    }
                    hits.append(TextHit(line: line.index, range: r, kind: refinedKind(rule.kind, line: line.ns, range: r),
                                        confidence: confidence, reason: reason(for: rule.kind, confidence)))
                }
            }
            if wanted.contains(.custom) {
                hits += customKeywordHits(line, keywords: options.customKeywords)
            }
        }
        if wanted.contains(.credential) { hits += privateKeyBlocks(lines) }
        hits += labelPairHits(lines, wanted: wanted)
        if wanted.contains(.identity) { hits += nameTaggerHits(lines, existing: hits) }
        if wanted.contains(.contact) { hits += addressDetectorHits(lines, existing: hits) }
        return hits
    }

    // MARK: - 规则表

    private static let notPlaceholder: Judge = { value, _, _ in
        let v = value.lowercased()
        if Validators.isMasked(value) { return nil }
        if ["none", "null", "true", "false", "undefined", "required", "optional", "your_key", "xxx"].contains(v) { return nil }
        if v.hasPrefix("http") || v.hasPrefix("${") || v.hasPrefix("<") || v.hasPrefix("{{") { return nil }
        return .high
    }

    private static let orderContext = Rx("订单|訂單|单号|單號|交易号|交易號|流水|编号|編號|order|invoice|ref", caseInsensitive: true)
    private static let cardContext = Rx("卡号|卡號|银行卡|銀行卡|信用卡|储蓄卡|借记卡|借記卡|card|visa|master|银联|銀聯", caseInsensitive: true)
    private static let idContext = Rx("身份证|身份證|证件|證件|公民身份|ID", caseInsensitive: true)
    private static let versionBefore = Rx("(?:v|ver|version|版本|版本号)\\s*$", caseInsensitive: true)

    static let rules: [Rule] = [
        // ---- 凭据：有固定前缀的 Key / Token -------------------------------------
        Rule(.apiKey, "\\b(?:AKIA|ASIA)[0-9A-Z]{16}\\b"),
        Rule(.accessToken, "\\bgh[pousr]_[A-Za-z0-9]{20,}"),
        Rule(.accessToken, "\\bgithub_pat_[A-Za-z0-9_]{30,}"),
        Rule(.accessToken, "\\bglpat-[A-Za-z0-9_\\-]{16,}"),
        Rule(.apiKey, "\\bsk-(?:ant-|proj-|or-|live-)?[A-Za-z0-9_\\-]{20,}"),
        Rule(.apiKey, "\\b(?:sk|pk|rk)_(?:live|test)_[0-9A-Za-z]{16,}"),
        Rule(.apiKey, "\\bAIza[0-9A-Za-z_\\-]{30,}"),
        Rule(.accessToken, "\\bxox[abposr]-[A-Za-z0-9\\-]{10,}"),
        Rule(.accessToken, "\\bhf_[A-Za-z0-9]{30,}"),
        Rule(.accessToken, "\\bnpm_[A-Za-z0-9]{30,}"),
        Rule(.apiKey, "\\bSG\\.[A-Za-z0-9_\\-]{16,}\\.[A-Za-z0-9_\\-]{16,}"),
        Rule(.accessToken, "\\bya29\\.[0-9A-Za-z_\\-]{20,}"),
        Rule(.apiKey, "\\bLTAI[0-9A-Za-z]{12,24}\\b"),          // 阿里云
        Rule(.apiKey, "\\bAKID[0-9A-Za-z]{13,40}\\b"),          // 腾讯云
        Rule(.jwt, "\\beyJ[A-Za-z0-9_\\-]{8,}\\.[A-Za-z0-9_\\-]{8,}\\.[A-Za-z0-9_\\-]{6,}"),
        Rule(.jwt, "\\beyJ[A-Za-z0-9_\\-]{20,}"),               // 换行后只剩一段的 JWT
        Rule(.bearerToken, "\\bBearer\\s+([A-Za-z0-9._~+/\\-]{12,}=*)", group: 1, ci: true),
        Rule(.accessToken, "\\bBasic\\s+([A-Za-z0-9+/]{12,}={0,2})", group: 1),
        Rule(.password, "\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://[^\\s:/@]+:([^\\s@/]{3,})@", group: 1),
        Rule(.accessToken, "[?&](?:token|key|api_?key|sig|signature|access_token|auth|secret|password|code)=([^&\\s]{8,})",
             group: 1, ci: true),
        Rule(.cookie, "\\b(?:Set-)?Cookie\\s*[:：]\\s*(.+)$", group: 1, ci: true),
        // 密码：「密码：xxx」「password=xxx」「密码是 xxx」
        Rule(.password, "(?<![A-Za-z])(?:password|passwd|pwd|pass|passphrase|密码|密碼|口令|登录密码|登錄密碼|支付密码|PIN码?|pin)\\s*[\"']?\\s*[:：=]\\s*[\"']?([^\\s\"',;，；]{3,})",
             group: 1, ci: true, judge: notPlaceholder),
        Rule(.password, "(?:密码|密碼|口令)\\s*(?:是|为|為)\\s*([^\\s，。,;；]{3,})", group: 1, judge: notPlaceholder),
        // 带标签的密钥：api_key / secret / token / 密钥
        Rule(.secretValue, "(?<![A-Za-z])(?:api[_\\-\\s]?key|apikey|access[_\\-\\s]?key(?:[_\\-\\s]?id)?|secret(?:[_\\-\\s]?key)?|client[_\\-\\s]?secret|app[_\\-\\s]?secret|(?:access|refresh|auth|id)?[_\\-\\s]?token|session(?:[_\\-\\s]?id)?|private[_\\-\\s]?key|密钥|秘钥|令牌)(?:[_\\-][A-Za-z0-9]+)*\\s*[\"']?\\s*[:：=]\\s*[\"']?([^\\s\"',;，；]{6,})",
             group: 1, ci: true, judge: notPlaceholder),
        // 没有标签、但像随机生成的长串
        Rule(.secretValue, "(?<![A-Za-z0-9+/_\\-])[A-Za-z0-9+/_\\-]{24,}={0,2}", judge: { v, _, _ in
            Validators.looksRandomSecret(v) ? .review : nil
        }),

        // ---- 身份 ----------------------------------------------------------------
        Rule(.chinaID, "(?<![0-9A-Za-z])([1-9]\\d{5}\\s?(?:18|19|20)\\d{2}\\s?(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\\d|3[01])\\s?\\d{3}[0-9Xx])(?![0-9A-Za-z])",
             group: 1, judge: { v, line, _ in
                 if Validators.chinaID(v) { return .high }
                 return idContext.hasMatch(line as String) ? .review : nil
             }),
        Rule(.chinaID, "(?<![A-Z0-9])([A-Z]{1,2}\\d{6}\\s?\\([0-9A]\\))", group: 1),     // 香港身份证
        Rule(.passport, "(?:护照|護照|passport)(?:号码|號碼|号|號|\\s*no\\.?|\\s*number|\\s*#)?\\s*[:：]?\\s*([A-Z0-9]{7,9})\\b",
             group: 1, ci: true),
        Rule(.passport, "(?<![A-Z0-9])([EG][A-Z0-9]\\d{7})(?![A-Z0-9])", group: 1, judge: { _, line, _ in
            Rx("护照|護照|passport", caseInsensitive: true).hasMatch(line as String) ? .high : .review
        }),
        Rule(.personName, "(?<![A-Za-z])(?:姓名|名字|收件人|收货人|收貨人|联系人|聯絡人|联络人|持卡人|户名|戶名|开户名|開戶名|申请人|申請人|乘机人|乘機人|入住人|寄件人|就诊人|就診人|患者|Name|Full\\s?name|Cardholder|Recipient|Account\\s?name)\\s*[:：]?\\s*([\\p{Han}·]{2,4}|[A-Z][a-z]+(?:\\s+[A-Z][a-z]+){1,2})",
             group: 1, judge: { v, _, _ in
                 // 「联系人电话」这种标签连着标签的不算
                 let stopWords = ["电话", "電話", "手机", "手機", "地址", "信息", "资料", "姓名", "号码", "方式"]
                 return stopWords.contains(where: v.hasPrefix) ? nil : .high
             }),
        Rule(.birthDate, "(?:出生日期|出生年月|出生|生日|DOB|D\\.O\\.B\\.?|Date\\s+of\\s+birth|Birth\\s?date|Born)\\s*[:：]?\\s*(\\d{4}\\s?[年\\-/.]\\s?\\d{1,2}\\s?[月\\-/.]\\s?\\d{1,2}\\s?日?|\\d{1,2}[/.\\-]\\d{1,2}[/.\\-]\\d{2,4}|[A-Za-z]{3,9}\\.?\\s\\d{1,2},?\\s\\d{4}|\\d{1,2}\\s[A-Za-z]{3,9}\\s\\d{4})",
             group: 1, ci: true),

        // ---- 联系方式 ------------------------------------------------------------
        Rule(.mobilePhone, "(?<![0-9])((?:\\+?86[\\s\\-]?)?1[3-9]\\d[\\s\\-]?\\d{4}[\\s\\-]?\\d{4})(?![0-9])", group: 1, judge: { v, _, _ in
            Validators.chinaMobile(v) ? .high : nil
        }),
        Rule(.landline, "(?<![0-9])(0\\d{2,3}[\\s\\-]\\d{7,8}|\\(0\\d{2,3}\\)\\s?\\d{7,8})(?![0-9])", group: 1),
        Rule(.landline, "(?<![0-9A-Za-z])(\\+\\d{1,3}[\\s.\\-]?\\(?\\d{1,4}\\)?(?:[\\s.\\-]?\\d{2,4}){2,4})(?![0-9])", group: 1, judge: { v, _, _ in
            (8...15).contains(Validators.digits(v).count) ? .high : nil
        }),
        Rule(.landline, "(?<![0-9])(\\(\\d{3}\\)\\s?\\d{3}[\\s.\\-]\\d{4}|\\d{3}[.\\-]\\d{3}[.\\-]\\d{4})(?![0-9])", group: 1),
        Rule(.email, "[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}", judge: { v, _, _ in
            Validators.email(v) ? .high : nil
        }),
        Rule(.socialAccount, "(?:微信号|微信號|微信|WeChat\\s*ID|QQ\\s*号?|QQ\\s*號?|支付宝账号|支付寶帳號|支付宝|支付寶|Telegram|Line\\s*ID)\\s*[:：]\\s*([A-Za-z0-9_\\-@.]{4,})",
             group: 1, ci: true),
        Rule(.address, "(?<!IP|MAC|邮箱|郵箱|邮件|郵件|网|網|Email |E-mail |IP |MAC )(?:收货地址|收貨地址|收件地址|寄件地址|家庭住址|家庭地址|现住址|現住址|通讯地址|通訊地址|居住地址|住址|地址|Address|Addr\\.?)(?:\\s*[:：]\\s*|\\s+)(.{4,})$",
             group: 1, ci: true),
        Rule(.address, "(?<![\\p{Han}])((?:[\\p{Han}]{2,8}(?:省|自治区|特别行政区))?[\\p{Han}]{2,8}(?:市|州|盟)[\\p{Han}\\d]{0,12}?(?:区|區|县|縣|旗|镇|鎮|乡|鄉|街道)[\\p{Han}\\d\\-－]{0,16}?(?:路|街|道|巷|弄|里|村|大道|胡同)[\\p{Han}\\d\\-－#A-Za-z]{0,24})",
             group: 1, judge: { v, _, _ in
                 // 有门牌号的才可能是具体住址；只到区县的是泛指地区
                 v.range(of: "\\d+\\s*(?:号|號|弄|栋|棟|幢|座|单元|單元|室|楼|樓)", options: .regularExpression) != nil ? .review : nil
             }),

        // ---- 金融 ----------------------------------------------------------------
        Rule(.bankCard, "(?<![0-9])((?:\\d[\\s\\-]?){12,18}\\d)(?![0-9])", group: 1, judge: { v, line, _ in
            let s = line as String
            let d = Validators.digits(v)
            let hasCardWord = cardContext.hasMatch(s)
            if orderContext.hasMatch(s), !hasCardWord { return nil }
            if Validators.luhn(v) { return .high }
            // 有些银联借记卡不满足 Luhn，但旁边写了「卡号」就当真
            if hasCardWord, (16...19).contains(d.count) { return .high }
            return nil
        }),
        Rule(.cardTail, "(?:尾号|尾號|末四位|ending\\s+in|\\*{2,}|•{2,}|＊{2,})\\s?(\\d{4})(?![0-9])", group: 1, ci: true, judge: { _, _, _ in .review }),
        Rule(.cvv, "(?<![A-Za-z])(?:CVV2?|CVC2?|CID|卡背面后三位|卡背面後三位)\\s*[:：]?\\s*(\\d{3,4})(?![0-9])", group: 1, ci: true),
        Rule(.cardExpiry, "(?:有效期至?|Valid\\s*(?:thru|through|until)|Exp(?:iry|iration)?(?:\\s*date)?|到期)\\s*[:：]?\\s*((?:0[1-9]|1[0-2])\\s?/\\s?(?:\\d{4}|\\d{2}))",
             group: 1, ci: true),
        Rule(.bankAccount, "(?:银行账号|銀行賬號|银行账户|銀行賬戶|收款账号|收款賬號|对公账户|對公賬戶|账号|賬號|帐号|帳號|账户|賬戶|Account\\s*(?:No\\.?|Number|#)|Acct\\.?\\s*(?:No\\.?)?|A/C)\\s*[:：]?\\s*([0-9][0-9\\s\\-]{6,28}[0-9])",
             group: 1, ci: true),
        Rule(.iban, "\\b([A-Z]{2}\\d{2}(?:\\s?[A-Z0-9]{4}){2,7}(?:\\s?[A-Z0-9]{1,4})?)\\b", group: 1, judge: { v, _, _ in
            Validators.iban(v) ? .high : nil
        }),

        // ---- 网络 ----------------------------------------------------------------
        Rule(.ipv4, "(?<![0-9.])((?:\\d{1,3}\\.){3}\\d{1,3})(?![0-9]|\\.\\d)", group: 1, judge: { v, line, r in
            guard Validators.ipv4(v) else { return nil }
            return versionBefore.hasMatch(line.before(r, 10)) ? nil : .high
        }),
        Rule(.ipv6, "(?<![0-9A-Fa-f:])([0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,7})(?![0-9A-Fa-f:])", group: 1, judge: { v, _, _ in
            Validators.ipv6(v) ? .high : nil
        }),
        // OCR 常把 IPv6 里的 0 认成 O、把 :: 认成 : 或全角「：：」(中文识别时)，按容错写法再找一遍
        Rule(.ipv6, "(?<![0-9A-Za-z:：])((?:[0-9A-Fa-fOo]{1,4}[:：]{1,2}){3,7}[0-9A-Fa-fOo]{1,4})(?![0-9A-Za-z:：])", group: 1, judge: { v, _, _ in
            let fixed = v.replacing("O", with: "0").replacing("o", with: "0").replacing("：", with: ":")
            if Validators.ipv6(fixed) { return .high }
            let groups = fixed.split(separator: ":", omittingEmptySubsequences: true)
            let isMACLike = groups.count == 6 && groups.allSatisfy { $0.count == 2 }
            guard groups.count >= 4, !isMACLike, groups.contains(where: { $0.count >= 3 }) else { return nil }
            return .review
        }),
        Rule(.macAddress, "(?<![0-9A-Fa-f:\\-])((?:[0-9A-Fa-f]{2}[:\\-]){5}[0-9A-Fa-f]{2})(?![0-9A-Fa-f:\\-])", group: 1),

        // ---- 单号 / 车牌 -----------------------------------------------------------
        Rule(.trackingNumber, "(?:运单号|運單號|快递单号|快遞單號|物流单号|物流單號|快递号|快遞號|(?<!订|訂|交易|流水)单号|Tracking\\s*(?:No\\.?|Number|#|ID)?|Waybill)\\s*[:：]?\\s*([A-Za-z]{0,4}\\d{8,20}[A-Za-z]{0,2})",
             group: 1, ci: true),
        Rule(.trackingNumber, "\\b((?:SF|YT|JT|JD[VX]?|ZTO|YD|DPK|EMS|YTO|STO)\\d{10,16})\\b", group: 1, judge: { _, _, _ in .review }),
        Rule(.licensePlate, "(?<![\\p{Han}A-Z0-9])([京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼][A-HJ-NP-Z]\\s?[·•]?\\s?[A-HJ-NP-Z0-9]{4,5}[A-HJ-NP-Z0-9挂学警港澳])(?![A-Z0-9])",
             group: 1, judge: { v, _, _ in
                 v.contains(where: \.isASCIIDigit) ? .high : nil
             }),
    ]

    /// 同一条规则在不同上下文里细分种类(比如带 token 字样的密钥归到 Access Token)
    private static func refinedKind(_ kind: SensitiveKind, line: NSString, range: NSRange) -> SensitiveKind {
        guard kind == .secretValue else { return kind }
        let label = line.before(range, 24).lowercased()
        if label.contains("token") || label.contains("令牌") { return .accessToken }
        if label.contains("key") || label.contains("密钥") || label.contains("秘钥") { return .apiKey }
        return kind
    }

    private static func reason(for kind: SensitiveKind, _ c: Confidence) -> String {
        if c == .review { return "格式像\(kind.title)，请确认" }
        return switch kind {
        case .chinaID: "通过身份证校验位验证"
        case .bankCard: "通过银行卡号校验"
        case .mobilePhone: "符合大陆手机号格式"
        case .email: "邮箱地址"
        case .ipv4, .ipv6: "合法的 IP 地址"
        case .apiKey, .accessToken, .jwt: "匹配常见密钥格式"
        default: "根据标签和格式识别"
        }
    }

    // MARK: - 自定义关键词

    private static func customKeywordHits(_ line: TextLine, keywords: [String]) -> [TextHit] {
        var hits: [TextHit] = []
        for kw in keywords where !kw.isEmpty {
            var search = NSRange(location: 0, length: line.ns.length)
            while true {
                let r = line.ns.range(of: kw, options: [.caseInsensitive, .widthInsensitive], range: search)
                if r.location == NSNotFound { break }
                hits.append(TextHit(line: line.index, range: r, kind: .customKeyword, confidence: .high, reason: "自定义关键词「\(kw)」"))
                let next = r.location + r.length
                search = NSRange(location: next, length: line.ns.length - next)
            }
        }
        return hits
    }

    // MARK: - 私钥块(跨多行)

    private static let keyBegin = Rx("-{3,}\\s*BEGIN [A-Z ]*PRIVATE KEY\\s*-{3,}")
    private static let keyEnd = Rx("-{3,}\\s*END [A-Z ]*PRIVATE KEY\\s*-{3,}")

    private static func privateKeyBlocks(_ lines: [TextLine]) -> [TextHit] {
        var hits: [TextHit] = []
        var i = 0
        while i < lines.count {
            guard keyBegin.hasMatch(lines[i].text) else { i += 1; continue }
            var j = i
            while j < lines.count, j - i < 60 {
                hits.append(TextHit(line: lines[j].index, range: NSRange(location: 0, length: lines[j].ns.length),
                                    kind: .privateKey, confidence: .high, reason: "私钥内容"))
                if j > i, keyEnd.hasMatch(lines[j].text) { break }
                j += 1
            }
            i = j + 1
        }
        return hits
    }

    // MARK: - 表单：标签和值分在两个文字块里

    private struct LabelRule: Sendable {
        let kind: SensitiveKind
        let rx: Rx
    }

    private static let labelRules: [LabelRule] = [
        LabelRule(kind: .personName, rx: Rx("^(?:姓名|名字|收件人|收货人|收貨人|联系人|聯絡人|持卡人|户名|戶名|开户名|開戶名|Name|Full name)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .chinaID, rx: Rx("^(?:身份证号?码?|身份證號?碼?|公民身份号码|公民身份號碼|证件号码?|證件號碼?|ID\\s*(?:No\\.?|Number))\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .mobilePhone, rx: Rx("^(?:手机号?码?|手機號?碼?|电话|電話|联系电话|聯絡電話|Phone|Mobile|Tel)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .email, rx: Rx("^(?:邮箱|郵箱|电子邮件|電子郵件|Email|E-mail)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .address, rx: Rx("^(?:地址|住址|收货地址|收貨地址|家庭住址|Address)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .bankCard, rx: Rx("^(?:卡号|卡號|银行卡号|銀行卡號|Card\\s*(?:No\\.?|Number))\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .bankAccount, rx: Rx("^(?:银行账号|銀行賬號|账号|賬號|帐号|帳號|Account\\s*(?:No\\.?|Number)?)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .password, rx: Rx("^(?:密码|密碼|口令|登录密码|Password|Passcode|PIN)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .cvv, rx: Rx("^(?:CVV2?|CVC2?)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .birthDate, rx: Rx("^(?:出生日期|出生|生日|Date of birth|DOB|Birthday)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .passport, rx: Rx("^(?:护照号?码?|護照號?碼?|Passport\\s*(?:No\\.?|Number)?)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .apiKey, rx: Rx("^(?:API\\s*Key|Secret(?:\\s*Key)?|Access\\s*Key(?:\\s*ID)?|Client\\s*Secret|App\\s*Secret|密钥|秘钥)\\s*[:：]?$", caseInsensitive: true)),
        LabelRule(kind: .accessToken, rx: Rx("^(?:Token|Access\\s*Token|Refresh\\s*Token|令牌)\\s*[:：]?$", caseInsensitive: true)),
    ]

    private static func labelPairHits(_ lines: [TextLine], wanted: Set<SensitiveCategory>) -> [TextHit] {
        var hits: [TextHit] = []
        for label in lines {
            let text = label.text.trimmingCharacters(in: .whitespaces)
            guard text.count <= 16, let rule = labelRules.first(where: { $0.rx.hasMatch(text) }),
                  wanted.contains(rule.kind.category),
                  let value = valueLine(for: label, in: lines),
                  let r = trimmedRange(NSRange(location: 0, length: value.ns.length), in: value.ns) else { continue }
            let v = value.ns.sub(r)
            guard let c = judgeLabeledValue(rule.kind, v) else { continue }
            hits.append(TextHit(line: value.index, range: r, kind: rule.kind, confidence: c, reason: "「\(text)」后面的内容"))
        }
        return hits
    }

    /// 标签右边同一行、或者正下方的那个文字块
    private static func valueLine(for label: TextLine, in lines: [TextLine]) -> TextLine? {
        let h = label.rect.height
        let right = lines.filter { other in
            other.index != label.index
                && abs(other.rect.midY - label.rect.midY) < h * 0.6
                && other.rect.minX >= label.rect.maxX - 0.01
                && other.rect.minX - label.rect.maxX < 0.6
        }.min { $0.rect.minX < $1.rect.minX }
        if let right { return right }
        return lines.filter { other in
            other.index != label.index
                && other.rect.minY >= label.rect.maxY - h * 0.2
                && other.rect.minY - label.rect.maxY < h * 1.5
                && abs(other.rect.minX - label.rect.minX) < 0.06
        }.min { $0.rect.minY < $1.rect.minY }
    }

    private static func judgeLabeledValue(_ kind: SensitiveKind, _ v: String) -> Confidence? {
        guard !v.isEmpty, !Validators.isMasked(v) else { return nil }
        switch kind {
        case .mobilePhone:
            if Validators.chinaMobile(v) { return .high }
            return Validators.digits(v).count >= 7 ? .high : nil
        case .email: return Validators.email(v) ? .high : nil
        case .chinaID: return Validators.chinaID(v) ? .high : .review
        case .bankCard, .bankAccount: return Validators.digits(v).count >= 8 ? .high : nil
        case .cvv: return (3...4).contains(Validators.digits(v).count) ? .high : nil
        case .personName: return (2...24).contains(v.count) ? .high : nil
        case .password, .apiKey, .accessToken: return v.count >= 3 ? .high : nil
        default: return v.count >= 2 ? .high : nil
        }
    }

    // MARK: - 姓名(NaturalLanguage 本地实体识别，只作为待确认)

    private static func nameTaggerHits(_ lines: [TextLine], existing: [TextHit]) -> [TextHit] {
        var hits: [TextHit] = []
        let tagger = NLTagger(tagSchemes: [.nameType])
        for line in lines where line.ns.length >= 2 {
            if existing.contains(where: { $0.line == line.index && $0.kind == .personName }) { continue }
            tagger.string = line.text
            var lineHits: [TextHit] = []
            tagger.enumerateTags(in: line.text.startIndex..<line.text.endIndex, unit: .word, scheme: .nameType,
                                 options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
                if tag == .personalName {
                    let ns = NSRange(range, in: line.text)
                    let name = line.ns.sub(ns)
                    // 单个汉字、全是数字的不算
                    if name.count >= 2, !name.allSatisfy(\.isNumber) {
                        lineHits.append(TextHit(line: line.index, range: ns, kind: .personName, confidence: .review,
                                                reason: "可能是人名，请确认"))
                    }
                }
                return true
            }
            // 一行里冒出一堆「人名」多半是误判(比如一串菜名)
            if lineHits.count <= 3 { hits += lineHits }
            if hits.count > 40 { break }
        }
        return hits
    }

    // MARK: - 英文地址(系统数据检测器)

    private static func addressDetectorHits(_ lines: [TextLine], existing: [TextHit]) -> [TextHit] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue) else { return [] }
        var hits: [TextHit] = []
        for line in lines where line.text.contains(where: \.isASCIILetter) {
            if existing.contains(where: { $0.line == line.index && $0.kind == .address }) { continue }
            for m in detector.matches(in: line.text, range: NSRange(location: 0, length: line.ns.length)) {
                hits.append(TextHit(line: line.index, range: m.range, kind: .address, confidence: .review, reason: "可能是地址，请确认"))
            }
        }
        return hits
    }

    // MARK: - 去重

    /// 同一行里重叠的结果只留一个：优先级高的、范围长的赢
    static func resolve(_ hits: [TextHit]) -> [TextHit] {
        let sorted = hits.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.range.length > $1.range.length
        }
        var kept: [TextHit] = []
        for h in sorted {
            let overlaps = kept.contains { k in
                k.line == h.line && NSIntersectionRange(k.range, h.range).length > 0
            }
            if !overlaps { kept.append(h) }
        }
        return kept.sorted { ($0.line, $0.range.location) < ($1.line, $1.range.location) }
    }
}
