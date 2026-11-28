import SwiftUI

/// 敏感信息大类。设置里按大类开关识别，识别框按大类配色(同时配图标，不只靠颜色区分)。
nonisolated enum SensitiveCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case otp          // 验证码与身份验证(单独一类，最高优先级)
    case credential   // 密码、密钥、Token
    case identity     // 姓名、证件、生日
    case contact      // 手机、邮箱、地址
    case finance      // 银行卡、账户、CVV
    case network      // IP、MAC
    case logistics    // 快递单号、车牌
    case face
    case code         // 二维码、条形码
    case custom       // 自定义关键词

    var id: String { rawValue }

    var title: String {
        switch self {
        case .otp: "验证码"
        case .credential: "密码与密钥"
        case .identity: "身份信息"
        case .contact: "联系方式"
        case .finance: "金融信息"
        case .network: "网络地址"
        case .logistics: "单号与车牌"
        case .face: "人脸"
        case .code: "二维码与条形码"
        case .custom: "自定义关键词"
        }
    }

    var detail: String {
        switch self {
        case .otp: "短信 / 邮箱验证码、动态口令、2FA、备用码"
        case .credential: "密码、API Key、Token、JWT、Cookie、私钥"
        case .identity: "姓名、身份证号、护照号、出生日期"
        case .contact: "手机号、座机、邮箱、地址"
        case .finance: "银行卡号、信用卡号、CVV、账户"
        case .network: "IPv4、IPv6、MAC 地址"
        case .logistics: "快递单号、车牌号码"
        case .face: "照片里的每一张脸"
        case .code: "二维码、条形码"
        case .custom: "你在设置里添加的词"
        }
    }

    var symbol: String {
        switch self {
        case .otp: "number.square"
        case .credential: "key"
        case .identity: "person.text.rectangle"
        case .contact: "phone"
        case .finance: "creditcard"
        case .network: "network"
        case .logistics: "shippingbox"
        case .face: "face.smiling"
        case .code: "qrcode"
        case .custom: "text.magnifyingglass"
        }
    }

    /// 识别框颜色。几种颜色在 OKLCH 色相上尽量拉开，并且都配了图标。
    var tint: UInt32 {
        switch self {
        case .otp: 0x8E4EC6
        case .credential: 0xE5484D
        case .identity: 0x3E63DD
        case .contact: 0x12A594
        case .finance: 0xD6409F
        case .network: 0x0091C2
        case .logistics: 0x8D7A5B
        case .face: 0x30A46C
        case .code: 0x5B5BD6
        case .custom: 0x6F6E77
        }
    }

    var color: Color { Color(hex: tint) }

    /// 文字类信息(走 OCR)。人脸和码是视觉识别，单独开关。
    var isTextual: Bool { self != .face && self != .code }
}

/// 具体的敏感信息种类
nonisolated enum SensitiveKind: String, Codable, Sendable, CaseIterable {
    // 验证码
    case smsCode, emailCode, otpCode, authenticatorCode, recoveryCode, pickupCode
    // 凭据
    case password, apiKey, accessToken, bearerToken, jwt, cookie, privateKey, secretValue
    // 身份
    case personName, chinaID, passport, birthDate
    // 联系
    case mobilePhone, landline, email, address, socialAccount
    // 金融
    case bankCard, cardTail, cvv, cardExpiry, bankAccount, iban
    // 网络
    case ipv4, ipv6, macAddress
    // 其他
    case trackingNumber, licensePlate, customKeyword
    // 视觉
    case face, qrCode, barcode

    var category: SensitiveCategory {
        switch self {
        case .smsCode, .emailCode, .otpCode, .authenticatorCode, .recoveryCode, .pickupCode: .otp
        case .password, .apiKey, .accessToken, .bearerToken, .jwt, .cookie, .privateKey, .secretValue: .credential
        case .personName, .chinaID, .passport, .birthDate: .identity
        case .mobilePhone, .landline, .email, .address, .socialAccount: .contact
        case .bankCard, .cardTail, .cvv, .cardExpiry, .bankAccount, .iban: .finance
        case .ipv4, .ipv6, .macAddress: .network
        case .trackingNumber, .licensePlate: .logistics
        case .customKeyword: .custom
        case .face: .face
        case .qrCode, .barcode: .code
        }
    }

    var title: String {
        switch self {
        case .smsCode: "短信验证码"
        case .emailCode: "邮箱验证码"
        case .otpCode: "验证码"
        case .authenticatorCode: "动态验证码"
        case .recoveryCode: "备用码"
        case .pickupCode: "取件码 / 提取码"
        case .password: "密码"
        case .apiKey: "API Key"
        case .accessToken: "Access Token"
        case .bearerToken: "Bearer Token"
        case .jwt: "JWT"
        case .cookie: "Cookie"
        case .privateKey: "私钥"
        case .secretValue: "密钥"
        case .personName: "姓名"
        case .chinaID: "身份证号"
        case .passport: "护照号"
        case .birthDate: "出生日期"
        case .mobilePhone: "手机号"
        case .landline: "电话号码"
        case .email: "邮箱"
        case .address: "地址"
        case .socialAccount: "社交 / 支付账号"
        case .bankCard: "银行卡号"
        case .cardTail: "卡号尾号"
        case .cvv: "CVV / CVC"
        case .cardExpiry: "卡片有效期"
        case .bankAccount: "账户号"
        case .iban: "IBAN"
        case .ipv4: "IPv4 地址"
        case .ipv6: "IPv6 地址"
        case .macAddress: "MAC 地址"
        case .trackingNumber: "快递单号"
        case .licensePlate: "车牌号"
        case .customKeyword: "自定义关键词"
        case .face: "人脸"
        case .qrCode: "二维码"
        case .barcode: "条形码"
        }
    }

    /// 高风险：一旦泄露可以直接被拿去用。一键打码时默认勾选，且不建议用马赛克 / 模糊。
    var isHighRisk: Bool {
        switch category {
        case .otp, .credential: true
        case .finance: self != .cardTail
        case .identity: self == .chinaID || self == .passport
        default: false
        }
    }
}
