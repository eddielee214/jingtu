import SwiftUI

/// 主按钮：琥珀底、深色字、52pt 高。按下时轻微缩小(减少动态效果时只变暗)。
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(DS.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: DS.Size.primaryButton)
            .background(DS.Palette.accent.opacity(isEnabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(DS.Motion.quick, value: configuration.isPressed)
    }
}

/// 次按钮：浅灰底
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: DS.Size.primaryButton)
            .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(DS.Motion.quick, value: configuration.isPressed)
    }
}

/// 卡片、磁贴类按钮的按压反馈
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(DS.Motion.quick, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

/// 统一的卡片容器
struct Card<Content: View>: View {
    var padding: CGFloat = DS.Space.m
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
    }
}

/// 识别类型的小图标：浅色圆底 + 类别色符号
struct CategoryBadge: View {
    let category: SensitiveCategory
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(category.color)
            .frame(width: size, height: size)
            .background(category.color.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

/// 品牌标记：和 App 图标同一套图形与比例(按 1024 设计坐标缩放)——取景框里三行字，中间一行被琥珀色遮挡条盖住
struct LogoMark: View {
    var size: CGFloat = 44

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 1024
            func bar(_ x: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color, radius: CGFloat? = nil) {
                let r = CGRect(x: x * k, y: (cy - h / 2) * k, width: w * k, height: h * k)
                ctx.fill(Path(roundedRect: r, cornerRadius: (radius ?? h / 2) * k), with: .color(c))
            }
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: sz.width * 0.225), with: .color(Color(hex: 0x1B1B1F)))
            var frame = Path()
            let (l, t, r, b, arm): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (168, 196, 856, 828, 104)
            for (x, y, dx, dy) in [(l, t, 1.0, 1.0), (r, t, -1.0, 1.0), (r, b, -1.0, -1.0), (l, b, 1.0, -1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                frame.move(to: CGPoint(x: x * k, y: (y + dy * arm) * k))
                frame.addArc(tangent1End: CGPoint(x: x * k, y: y * k), tangent2End: CGPoint(x: (x + dx * arm) * k, y: y * k), radius: 40 * k)
                frame.addLine(to: CGPoint(x: (x + dx * arm) * k, y: y * k))
            }
            ctx.stroke(frame, with: .color(Color(hex: 0x6B6A66)), style: StrokeStyle(lineWidth: 26 * k, lineCap: .round, lineJoin: .round))
            bar(272, 360, 440, 62, Color(hex: 0xE9E7E1))
            bar(236, 512, 556, 136, Color(hex: 0xF5B82E), radius: 30)
            bar(272, 664, 320, 62, Color(hex: 0x8D8B86))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 顶部提示条
struct ToastView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let toast = model.toast {
            Label(toast.message, systemImage: symbol(toast.style))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, DS.Space.m)
                .padding(.vertical, DS.Space.s)
                .background(DS.Palette.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(DS.Palette.hairline) }
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
                .padding(.top, DS.Space.xs)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .id(toast.id)
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(2.4))
                    withAnimation(DS.Motion.standard) {
                        if model.toast?.id == toast.id { model.toast = nil }
                    }
                }
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func symbol(_ style: Toast.Style) -> String {
        switch style {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }
}
