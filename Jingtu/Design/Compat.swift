import SwiftUI
import UIKit

// iOS 16 兼容层：iOS 17 起用系统的新 API，iOS 16 上换成效果相同的老写法。
// (巨魔商店的用户很多停在 iOS 16，2026-11-29 起最低支持 iOS 16.0)

/// 触感反馈的种类(和 SwiftUI 的 SensoryFeedback 同名，替换时只改修饰符名)
enum HapticKind {
    enum Weight { case light, medium }
    case success, error, selection
    case impactLight, impactMedium

    static func impact(weight: Weight) -> HapticKind { weight == .light ? .impactLight : .impactMedium }

    @available(iOS 17.0, *)
    var sensory: SensoryFeedback {
        switch self {
        case .success: .success
        case .error: .error
        case .selection: .selection
        case .impactLight: .impact(weight: .light)
        case .impactMedium: .impact(weight: .medium)
        }
    }

    func playWithUIKit() {
        switch self {
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .impactLight: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .impactMedium: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }
}

private struct HapticModifier<T: Equatable>: ViewModifier {
    let kind: HapticKind
    let trigger: T

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.sensoryFeedback(kind.sensory, trigger: trigger)
        } else {
            content.onChange(of: trigger) { _ in kind.playWithUIKit() }
        }
    }
}

/// 空状态：iOS 17 用系统的 ContentUnavailableView，iOS 16 画一个样子相近的
struct EmptyState: View {
    let title: String
    let systemImage: String
    var description: Text?

    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                description
            }
        } else {
            VStack(spacing: DS.Space.s) {
                Image(systemName: systemImage)
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text(title).font(.title3.bold())
                if let description {
                    description
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    /// 触感反馈(iOS 17 用 sensoryFeedback，iOS 16 用 UIKit 的反馈发生器)
    func haptic<T: Equatable>(_ kind: HapticKind, trigger: T) -> some View {
        modifier(HapticModifier(kind: kind, trigger: trigger))
    }

    /// 值变化时回调新值(iOS 17 的双参数 onChange 在 iOS 16 上没有)
    @ViewBuilder
    func onChangeCompat<V: Equatable>(of value: V, perform: @escaping (V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            onChange(of: value) { _, new in perform(new) }
        } else {
            onChange(of: value, perform: perform)
        }
    }

    /// 面板实底(iOS 16.4+)
    @ViewBuilder
    func presentationBackgroundCompat(_ color: Color) -> some View {
        if #available(iOS 16.4, *) { presentationBackground(color) } else { self }
    }

    @ViewBuilder
    func presentationCornerRadiusCompat(_ radius: CGFloat) -> some View {
        if #available(iOS 16.4, *) { presentationCornerRadius(radius) } else { self }
    }

    /// 半屏面板时后面的画布还能操作(iOS 16.4+)
    @ViewBuilder
    func presentationInteractionCompat() -> some View {
        if #available(iOS 16.4, *) { presentationBackgroundInteraction(.enabled(upThrough: .medium)) } else { self }
    }

    @ViewBuilder
    func scrollClipDisabledCompat() -> some View {
        if #available(iOS 17.0, *) { scrollClipDisabled() } else { self }
    }

    /// 图标弹一下(iOS 17+；iOS 16 上没有这个动画，图标照常显示)
    @ViewBuilder
    func bounceEffectCompat<V: Equatable>(value: V) -> some View {
        if #available(iOS 17.0, *) { symbolEffect(.bounce, value: value) } else { self }
    }
}
