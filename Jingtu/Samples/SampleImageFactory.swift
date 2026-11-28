import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// 示例图片(数据全部虚构)。既给「用示例图片试一试」用，也给自测用：
/// 画的时候记下每个敏感片段的精确像素位置，自测拿识别结果去和它比，验证框的位置，而不只是「认出来了」。
struct SampleImage {
    let name: String
    let image: CGImage
    let expectations: [Expectation]
}

struct Expectation {
    let text: String
    /// nil = 这段不应该被框(用来测误判)
    let category: SensitiveCategory?
    /// 归一化、左上原点
    let rect: CGRect
    /// 所在整行的宽度(归一化)，用来检查有没有把整句话都框进去
    let lineWidth: CGFloat
}

enum SampleImageFactory {
    static func all() -> [CGImage] { samples().map(\.image) }

    static func samples() -> [SampleImage] {
        [sms(), email(), chat(), developer(), authenticator(), orderNoise(), idCard(), codes()]
    }

    // MARK: - 虚构号码(都能通过校验)

    static let fakeID: String = {
        let first17 = "11010519900307123"
        return first17 + String(Validators.chinaIDCheckDigit(first17))
    }()

    static let fakeCard: String = {
        let body = "622202123456789012"
        for d in 0...9 where Validators.luhn(body + String(d)) { return body + String(d) }
        return body + "0"
    }()

    static var fakeCardSpaced: String {
        stride(from: 0, to: fakeCard.count, by: 4).map { i -> String in
            let s = fakeCard.index(fakeCard.startIndex, offsetBy: i)
            let e = fakeCard.index(s, offsetBy: min(4, fakeCard.count - i))
            return String(fakeCard[s..<e])
        }.joined(separator: " ")
    }

    // MARK: - 排版小工具

    private struct Line {
        var text: String
        var size: CGFloat = 46
        var weight: UIFont.Weight = .regular
        var color: UIColor = UIColor(white: 0.1, alpha: 1)
        var x: CGFloat = 72
        var gapAfter: CGFloat = 28
        var bubble: UIColor? = nil
        /// (片段, 期望类别)；类别为 nil 表示不应被框
        var marks: [(String, SensitiveCategory?)] = []
    }

    private static func render(name: String, width: CGFloat = 1179, height: CGFloat = 2556, background: UIColor = .white,
                               top: CGFloat = 220, lines: [Line], extra: ((CGContext, CGSize) -> [Expectation])? = nil) -> SampleImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var expectations: [Expectation] = []
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            background.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            // 状态栏
            let status: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: UIColor.black]
            ("9:41" as NSString).draw(at: CGPoint(x: 96, y: 52), withAttributes: status)
            var y = top
            for line in lines {
                let font = UIFont.systemFont(ofSize: line.size, weight: line.weight)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: line.color]
                let ns = line.text as NSString
                let textSize = ns.size(withAttributes: attrs)
                if let bubble = line.bubble {
                    bubble.setFill()
                    UIBezierPath(roundedRect: CGRect(x: line.x - 36, y: y - 22, width: textSize.width + 72, height: textSize.height + 44),
                                 cornerRadius: 44).fill()
                }
                ns.draw(at: CGPoint(x: line.x, y: y), withAttributes: attrs)
                for (fragment, category) in line.marks {
                    let r = ns.range(of: fragment)
                    guard r.location != NSNotFound else { continue }
                    let prefixW = (ns.substring(to: r.location) as NSString).size(withAttributes: attrs).width
                    let fragW = (fragment as NSString).size(withAttributes: attrs).width
                    // 字形实际的上下范围：基线往上约 0.86 个字号，往下半个下伸部(数字和汉字基本都在这里面)
                    let glyphTop = y + font.ascender - line.size * 0.86
                    let glyphH = line.size * 0.86 + abs(font.descender) * 0.5
                    let rect = CGRect(x: (line.x + prefixW) / width, y: glyphTop / height, width: fragW / width, height: glyphH / height)
                    expectations.append(Expectation(text: fragment, category: category, rect: rect, lineWidth: textSize.width / width))
                }
                y += textSize.height + line.gapAfter + (line.bubble != nil ? 52 : 0)
            }
            if let extra { expectations += extra(ctx.cgContext, size) }
        }
        return SampleImage(name: name, image: img.cgImage!, expectations: expectations)
    }

    private static let bubbleGray = UIColor(white: 0.92, alpha: 1)
    private static let bubbleBlue = UIColor(red: 0.2, green: 0.47, blue: 0.96, alpha: 1)

    // MARK: - 示例

    /// 短信验证码：多条、不同格式、繁体、中英混合，夹着日期和金额
    static func sms() -> SampleImage {
        render(name: "短信验证码", lines: [
            Line(text: "信息", size: 60, weight: .bold, x: 72, gapAfter: 60),
            Line(text: "【云途出行】您的验证码为 826491，", bubble: bubbleGray, marks: [("826491", .otp), ("【云途出行】您的验证码为", nil)]),
            Line(text: "5 分钟内有效，请勿泄露。", gapAfter: 40, bubble: bubbleGray, marks: [("5", nil)]),
            Line(text: "【星河银行】交易验证码 552190，", bubble: bubbleGray, marks: [("552190", .otp)]),
            Line(text: "您正在转账 1,280.00 元。", gapAfter: 40, bubble: bubbleGray, marks: [("1,280.00", nil)]),
            Line(text: "【雲途】您的驗證碼是 307518，", bubble: bubbleGray, marks: [("307518", .otp)]),
            Line(text: "請勿告訴他人。", gapAfter: 40, bubble: bubbleGray),
            Line(text: "Nimbus verification code: 619204", bubble: bubbleGray, marks: [("619204", .otp)]),
            Line(text: "G-447120 is your Google code.", gapAfter: 40, bubble: bubbleGray, marks: [("447120", .otp)]),
            Line(text: "订单 20241128 已发货，", bubble: bubbleGray, marks: [("20241128", nil)]),
            Line(text: "预计 12月2日 送达。", bubble: bubbleGray, marks: [("12月2日", nil)]),
        ])
    }

    /// 邮箱验证码：说明在上一行、验证码单独一行大字(带空格)
    static func email() -> SampleImage {
        render(name: "邮箱验证码", lines: [
            Line(text: "收件箱", size: 60, weight: .bold, gapAfter: 50),
            Line(text: "发件人：Nimbus 账户中心", size: 40, color: .darkGray, gapAfter: 12),
            Line(text: "no-reply@nimbus-example.com", size: 40, color: .darkGray, gapAfter: 60, marks: [("no-reply@nimbus-example.com", .contact)]),
            Line(text: "Hi Alex,", gapAfter: 30),
            Line(text: "Your verification code is 583921", marks: [("583921", .otp), ("Your verification code is", nil)]),
            Line(text: "Or use this sign-in code:", gapAfter: 30),
            Line(text: "740 316", size: 110, weight: .bold, x: 72, gapAfter: 40, marks: [("740 316", .otp)]),
            Line(text: "This code expires in 10 minutes.", size: 40, color: .gray, marks: [("10", nil)]),
            Line(text: "Ref No. 88231 · Nov 28, 2024", size: 40, color: .gray, marks: [("88231", nil), ("2024", nil)]),
        ])
    }

    /// 聊天截图：一屏里有手机号、邮箱、身份证、银行卡、登录码，还有容易误判的房间号和时间
    static func chat() -> SampleImage {
        let blue = UIColor.white
        return render(name: "聊天截图", background: UIColor(white: 0.96, alpha: 1), lines: [
            Line(text: "张伟", size: 54, weight: .semibold, x: 520, gapAfter: 70),
            Line(text: "我手机号 138 0013 8000", bubble: .white, marks: [("138 0013 8000", .contact)]),
            Line(text: "邮箱 zhangwei@example.com", bubble: .white, marks: [("zhangwei@example.com", .contact)]),
            Line(text: "身份证 \(fakeID)", bubble: .white, marks: [(fakeID, .identity)]),
            Line(text: "卡号 \(fakeCardSpaced)", size: 42, bubble: .white, marks: [(fakeCardSpaced, .finance)]),
            Line(text: "刚收到的登录码是 4829 帮我填下", color: blue, x: 300, bubble: bubbleBlue, marks: [("4829", .otp)]),
            Line(text: "OTP: A8F29K", color: blue, x: 640, bubble: bubbleBlue, marks: [("A8F29K", .otp)]),
            Line(text: "明天 10:30 在 3 号楼 1208 室见", bubble: .white, marks: [("1208", nil), ("10:30", nil)]),
        ])
    }

    /// 开发者截图：API Key、Token、密码、IP、MAC
    static func developer() -> SampleImage {
        let mono = UIColor(white: 0.85, alpha: 1)
        var lines: [Line] = [
            Line(text: "~/project/.env", size: 44, weight: .semibold, color: .white, gapAfter: 40),
            Line(text: "OPENAI_API_KEY=sk-proj-Xa81kfL2mQp9TzR4vW7bN3cD", size: 36, color: mono,
                 marks: [("sk-proj-Xa81kfL2mQp9TzR4vW7bN3cD", .credential)]),
            Line(text: "AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE", size: 36, color: mono, marks: [("AKIAIOSFODNN7EXAMPLE", .credential)]),
            Line(text: "DB_PASSWORD=Hunter2-fake", size: 36, color: mono, marks: [("Hunter2-fake", .credential)]),
            Line(text: "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.ZmFrZXNpZw", size: 30, color: mono,
                 marks: [("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.ZmFrZXNpZw", .credential)]),
            Line(text: "$ ssh deploy@192.168.31.24", size: 36, color: mono, gapAfter: 40, marks: [("192.168.31.24", .network)]),
            Line(text: "inet6 fe80::1c2b:3aff:fe4d:5e6f", size: 36, color: mono, marks: [("fe80::1c2b:3aff:fe4d:5e6f", .network)]),
            Line(text: "ether 3c:22:fb:8a:91:0e", size: 36, color: mono, marks: [("3c:22:fb:8a:91:0e", .network)]),
            Line(text: "version 1.2.3.4 build 20241128", size: 36, color: mono, marks: [("1.2.3.4", nil), ("20241128", nil)]),
        ]
        lines = lines.map { var l = $0; l.x = 60; return l }
        return render(name: "开发者截图", background: UIColor(white: 0.1, alpha: 1), lines: lines)
    }

    /// 身份验证器(仿 TOTP App 的通用布局，非任何真实 App)
    static func authenticator() -> SampleImage {
        render(name: "身份验证器", lines: [
            Line(text: "Authenticator", size: 60, weight: .bold, gapAfter: 70),
            Line(text: "GitHub: alex@example.com", size: 40, color: .darkGray, gapAfter: 8, marks: [("alex@example.com", .contact)]),
            Line(text: "492 017", size: 120, weight: .regular, color: UIColor(red: 0.1, green: 0.4, blue: 0.85, alpha: 1), gapAfter: 70,
                 marks: [("492 017", .otp)]),
            Line(text: "Cloud: alex.chen@example.org", size: 40, color: .darkGray, gapAfter: 8, marks: [("alex.chen@example.org", .contact)]),
            Line(text: "305 861", size: 120, weight: .regular, color: UIColor(red: 0.1, green: 0.4, blue: 0.85, alpha: 1),
                 marks: [("305 861", .otp)]),
        ])
    }

    /// 订单页：日期、时间、金额、邮编、积分，一个验证码都不应该报
    static func orderNoise() -> SampleImage {
        render(name: "订单详情", lines: [
            Line(text: "订单详情", size: 60, weight: .bold, gapAfter: 60),
            Line(text: "订单号：20241128001", marks: [("20241128001", nil)]),
            Line(text: "下单时间：2024-11-28 14:30:15", marks: [("2024", nil), ("14:30:15", nil)]),
            Line(text: "实付金额：¥ 2399.00", marks: [("2399.00", nil)]),
            Line(text: "邮编 100086", marks: [("100086", nil)]),
            Line(text: "会员积分 5680", marks: [("5680", nil)]),
            Line(text: "第 4 季度 · 2024 年 · 共 3 件", marks: [("2024", nil)]),
            Line(text: "预计 11 月 30 日 18:00 前送达", marks: [("18:00", nil)]),
        ])
    }

    /// 证件(虚构)：标签在左、值在右
    static func idCard() -> SampleImage {
        render(name: "证件信息", width: 1600, height: 1000, background: UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1), top: 120, lines: [
            Line(text: "姓名 李明", size: 52, x: 90, marks: [("李明", .identity)]),
            Line(text: "出生 1990年3月7日", size: 52, x: 90, marks: [("1990年3月7日", .identity)]),
            Line(text: "住址 北京市朝阳区建国路88号6栋1203室", size: 52, x: 90, marks: [("北京市朝阳区建国路88号6栋1203室", .contact)]),
            Line(text: "公民身份号码 \(fakeID)", size: 52, x: 90, marks: [(fakeID, .identity)]),
        ])
    }

    /// 二维码 + 条形码
    static func codes() -> SampleImage {
        render(name: "二维码", width: 1179, height: 1600, top: 120, lines: [
            Line(text: "扫码加好友", size: 56, weight: .semibold, x: 72),
        ]) { ctx, size in
            var out: [Expectation] = []
            let ci = CIContext()
            let qr = CIFilter.qrCodeGenerator()
            qr.message = Data("https://example.com/u/fake-user-0001".utf8)
            qr.correctionLevel = "M"
            if let img = qr.outputImage?.transformed(by: CGAffineTransform(scaleX: 18, y: 18)),
               let cg = ci.createCGImage(img, from: img.extent) {
                let r = CGRect(x: (size.width - CGFloat(cg.width)) / 2, y: 280, width: CGFloat(cg.width), height: CGFloat(cg.height))
                UIImage(cgImage: cg).draw(in: r)
                out.append(Expectation(text: "QR", category: .code, rect: normalize(r, size), lineWidth: 1))
            }
            let bar = CIFilter.code128BarcodeGenerator()
            bar.message = Data("FAKE-20241128".utf8)
            bar.quietSpace = 10
            if let img = bar.outputImage?.transformed(by: CGAffineTransform(scaleX: 5, y: 4)),
               let cg = ci.createCGImage(img, from: img.extent) {
                let r = CGRect(x: (size.width - CGFloat(cg.width)) / 2, y: 1180, width: CGFloat(cg.width), height: CGFloat(cg.height) * 2)
                UIImage(cgImage: cg).draw(in: r)
                out.append(Expectation(text: "Barcode", category: .code, rect: normalize(r, size), lineWidth: 1))
            }
            _ = ctx
            return out
        }
    }

    private static func normalize(_ r: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: r.minX / size.width, y: r.minY / size.height, width: r.width / size.width, height: r.height / size.height)
    }
}
