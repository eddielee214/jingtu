import SwiftUI

/// 净图的设计常量。所有页面的间距、圆角、颜色、动效都从这里取，改一处全局生效。
///
/// 配色思路：界面本身是中性的纸白 / 墨黑，唯一的强调色是「记号笔琥珀」——
/// 像拿荧光笔圈出要处理的地方。琥珀只用在主操作和选中态上，不铺大面积。
/// 深色模式不是简单反色：底色压到接近纯黑但保留一点暖度，卡片靠明度分层而不是阴影，
/// 琥珀提亮一档以保证在黑底上的对比度。
enum DS {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
        /// 页面左右边距(和系统列表的内容边距一致)
        static let page: CGFloat = 20
    }

    enum Radius {
        /// 大卡片(首页入口、底部面板)
        static let card: CGFloat = 22
        /// 卡片里的块、缩略图
        static let inner: CGFloat = 14
        /// 按钮、胶囊以外的小控件
        static let control: CGFloat = 12
    }

    enum Size {
        /// 苹果规定的最小点击区域
        static let minTap: CGFloat = 44
        /// 主按钮高度
        static let primaryButton: CGFloat = 52
        /// 编辑器工具栏按钮
        static let toolButton: CGFloat = 48
    }

    enum Motion {
        // 用 response / dampingFraction 写弹簧(iOS 16 也有)，手感对应 iOS 17 的 snappy / smooth / 轻弹
        static let quick = Animation.spring(response: 0.25, dampingFraction: 0.86)
        static let standard = Animation.spring(response: 0.35, dampingFraction: 1)
        static let gentle = Animation.spring(response: 0.5, dampingFraction: 0.82)
    }

    enum Palette {
        /// 页面底色
        static let background = Color(light: 0xF6F5F2, dark: 0x0E0E10)
        /// 卡片 / 面板
        static let surface = Color(light: 0xFFFFFF, dark: 0x1A1A1D)
        /// 卡片里再分一层(输入框、分段控件底)
        static let surfaceRaised = Color(light: 0xEFEEEA, dark: 0x26262A)
        /// 编辑器画布底：比页面底色深一档，让图片边缘清楚
        static let canvas = Color(light: 0xE7E6E2, dark: 0x050506)
        /// 细分隔线
        static let hairline = Color(light: 0xE2E0DB, dark: 0x2C2C30)

        /// 强调色(填充用)：按钮、选中块
        static let accent = Color(light: 0xF2AE1C, dark: 0xF5B82E)
        /// 强调色(文字 / 图标用)：浅色模式要压深才看得清
        static let accentInk = Color(light: 0x9A6200, dark: 0xF5B82E)
        /// 强调色上面的文字
        static let onAccent = Color(light: 0x1C1503, dark: 0x1C1503)
        /// 强调色的浅底(选中行、提示条)
        static let accentSoft = Color(light: 0xFCEFD2, dark: 0x3A2C0C)

        static let danger = Color(light: 0xC62F3B, dark: 0xF27783)
        static let success = Color(light: 0x23845A, dark: 0x4CC38A)
    }
}

nonisolated extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: dynamicUIColor(light: light, dark: dark))
    }

    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// UIColor 的取色闭包会被 SwiftUI 在后台渲染线程调用。闭包必须在 nonisolated 函数里创建，
/// 写在 Color.init 里会继承默认的 MainActor 隔离，后台调用时触发隔离检查直接闪退。
nonisolated func dynamicUIColor(light: UInt32, dark: UInt32) -> UIColor {
    UIColor { $0.userInterfaceStyle == .dark ? rgbUIColor(dark) : rgbUIColor(light) }
}

nonisolated func rgbUIColor(_ rgb: UInt32, alpha: CGFloat = 1) -> UIColor {
    UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
}
