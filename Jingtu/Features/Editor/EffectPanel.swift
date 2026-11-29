import SwiftUI

/// 打码效果面板：纯色 / 马赛克 / 模糊、强度、遮挡颜色。改动实时显示在画布上，关掉面板时合成一步撤销。
struct EffectPanel: View {
    @ObservedObject var document: ImageDocument
    let targetIDs: Set<UUID>
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var style = RedactionStyle.solidBlack
    @State private var customColor = Color.black
    @State private var tick = 0
    /// 打开时的样式：没改过就不动区域(多个区域效果不同时，打开面板不能把它们统一掉)
    @State private var initial: RedactionStyle?

    private static let swatches: [(String, UInt32)] = [
        ("黑", 0x111111), ("白", 0xFFFFFF), ("灰", 0x8E8E93), ("琥珀", 0xF5B82E), ("蓝", 0x3E63DD),
    ]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HStack(spacing: DS.Space.s) {
                    ForEach(RedactionEffect.allCases) { effect in
                        EffectTile(effect: effect, isSelected: style.effect == effect) {
                            style.effect = effect
                            if effect != .solid, style.strength < 0.3 { style.strength = 0.6 }
                        }
                    }
                }

                if style.effect == .solid {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        Text("遮挡颜色").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        HStack(spacing: DS.Space.s) {
                            ForEach(Self.swatches, id: \.1) { name, hex in
                                SwatchButton(name: name, hex: hex, isSelected: style.color == hex) { style.color = hex }
                            }
                            ColorPicker("自定义颜色", selection: $customColor, supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: DS.Size.minTap, height: DS.Size.minTap)
                        }
                    }
                    .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        HStack {
                            Text("强度").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            Spacer()
                            Text(style.strength, format: .percent.precision(.fractionLength(0)))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                        Slider(value: $style.strength, in: 0...1)
                            .tint(DS.Palette.accent)
                        WarningNote(highRisk: hasHighRisk)
                    }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.page)
            .padding(.top, DS.Space.xs)
            .animation(DS.Motion.quick, value: style.effect)
            .navigationTitle(targetIDs.count == 1 ? "这个区域的效果" : "全部 \(targetIDs.count) 处的效果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("设为默认") {
                        settings.textStyle = style
                        tick += 1
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .haptic(.success, trigger: tick)
            .haptic(.selection, trigger: style.effect)
        }
        .presentationDetents([style.effect == .solid ? .height(330) : .height(420)])
        .onAppear(perform: load)
        .onChangeCompat(of: style) { new in
            guard let initial, new != initial else { return }
            document.updateInteractiveStyle(new, for: targetIDs)
        }
        .onChangeCompat(of: customColor) { new in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(new).getRed(&r, green: &g, blue: &b, alpha: &a)
            let hex = (UInt32(max(0, min(1, r)) * 255) << 16) | (UInt32(max(0, min(1, g)) * 255) << 8)
                | UInt32(max(0, min(1, b)) * 255)
            style.color = hex
        }
        .onDisappear { document.endInteractiveChange() }
    }

    private var hasHighRisk: Bool {
        document.regions.contains { targetIDs.contains($0.id) && $0.detection?.kind.isHighRisk == true }
    }

    private func load() {
        document.beginInteractiveChange()
        if let first = document.regions.first(where: { targetIDs.contains($0.id) }) {
            style = first.style
        } else {
            style = settings.textStyle
        }
        initial = style
    }
}

struct EffectTile: View {
    let effect: RedactionEffect
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: DS.Space.xs) {
                EffectPreview(effect: effect)
                    .frame(height: 54)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(effect.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .padding(DS.Space.xs)
            .background(isSelected ? DS.Palette.accentSoft : DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.inner)
                    .strokeBorder(isSelected ? DS.Palette.accent : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(effect.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 三种效果的小样：同一行「文字」分别被纯色盖住、打成格子、糊掉
struct EffectPreview: View {
    let effect: RedactionEffect

    var body: some View {
        Canvas { ctx, size in
            let colors: [Color] = [.primary.opacity(0.55), .primary.opacity(0.3), .primary.opacity(0.75), .primary.opacity(0.4)]
            switch effect {
            case .solid:
                ctx.fill(Path(roundedRect: CGRect(x: 10, y: size.height / 2 - 9, width: size.width - 20, height: 18), cornerRadius: 3),
                         with: .color(.primary.opacity(0.85)))
            case .mosaic:
                let cell: CGFloat = 9
                var i = 0
                var x: CGFloat = 10
                while x < size.width - 10 {
                    for row in 0..<2 {
                        let r = CGRect(x: x, y: size.height / 2 - cell + CGFloat(row) * cell, width: cell, height: cell)
                        ctx.fill(Path(r), with: .color(colors[(i + row) % colors.count]))
                    }
                    x += cell
                    i += 1
                }
            case .blur:
                var layer = ctx
                layer.addFilter(.blur(radius: 4))
                for k in 0..<3 {
                    layer.fill(Path(roundedRect: CGRect(x: 12 + CGFloat(k) * 26, y: size.height / 2 - 5, width: 20, height: 10),
                                    cornerRadius: 5), with: .color(.primary.opacity(0.6)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SwatchButton: View {
    let name: String
    let hex: UInt32
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(hex: hex))
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1) }
                .padding(isSelected ? 4 : 0)
                .overlay { Circle().strokeBorder(isSelected ? DS.Palette.accent : .clear, lineWidth: 2) }
                .frame(width: 34, height: 34)
                .frame(width: DS.Size.minTap, height: DS.Size.minTap)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct WarningNote: View {
    let highRisk: Bool

    var body: some View {
        Label {
            Text(highRisk
                 ? "这里有密码、验证码、证件号这类高风险信息。马赛克和模糊并不等于不可恢复，强度低时可能被还原，建议用纯色。"
                 : "马赛克和模糊并不等于不可恢复。重要信息建议用纯色遮挡。")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(highRisk ? DS.Palette.danger : DS.Palette.accentInk)
        }
        .foregroundStyle(.secondary)
        .padding(DS.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highRisk ? DS.Palette.danger.opacity(0.08) : DS.Palette.accentSoft, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
    }
}
