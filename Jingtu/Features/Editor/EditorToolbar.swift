import SwiftUI

/// 编辑器工具栏：左边三个工具(滑块式选中)，右边效果 / 撤销 / 重做 / 更多
struct EditorToolbar: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var state: EditorState
    let onEffects: () -> Void
    let onClear: () -> Void
    let onRescan: () -> Void
    @Namespace private var toolSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: DS.Space.xxs) {
            HStack(spacing: 2) {
                ForEach(EditorTool.allCases) { tool in
                    Button {
                        withAnimation(reduceMotion ? .none : DS.Motion.quick) { state.tool = tool }
                    } label: {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: DS.Size.toolButton, height: 40)
                            .foregroundStyle(state.tool == tool ? DS.Palette.onAccent : .primary)
                            .background {
                                if state.tool == tool {
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(DS.Palette.accent)
                                        .matchedGeometryEffect(id: "tool", in: toolSelection)
                                }
                            }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(tool.title)
                    .accessibilityAddTraits(state.tool == tool ? .isSelected : [])
                }
            }
            .padding(3)
            .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            Spacer(minLength: DS.Space.xs)

            ToolIconButton(title: "效果", symbol: "slider.horizontal.3", action: onEffects)
                .disabled(document.regions.isEmpty)
            ToolIconButton(title: "撤销", symbol: "arrow.uturn.backward", action: undo)
                .disabled(!document.canUndo)
            ToolIconButton(title: "重做", symbol: "arrow.uturn.forward", action: redo)
                .disabled(!document.canRedo)
            Menu {
                Button("全部打码", systemImage: "eye.slash") { document.setAllEnabled(true) }
                    .disabled(document.regions.isEmpty)
                Button("全部取消", systemImage: "eye") { document.setAllEnabled(false) }
                    .disabled(document.enabledCount == 0)
                Button("重新识别", systemImage: "arrow.clockwise", action: onRescan)
                Divider()
                Button("一键清空", systemImage: "trash", role: .destructive, action: onClear)
                    .disabled(document.regions.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: DS.Size.minTap, height: DS.Size.minTap)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
            .foregroundStyle(.primary)
        }
        .haptic(.impact(weight: .light), trigger: document.canUndo)
    }

    private func undo() {
        withAnimation(DS.Motion.quick) {
            document.undo()
            if document.region(state.selectedID) == nil { state.selectedID = nil }
        }
    }

    private func redo() {
        withAnimation(DS.Motion.quick) {
            document.redo()
            if document.region(state.selectedID) == nil { state.selectedID = nil }
        }
    }
}

struct ToolIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .frame(width: DS.Size.minTap, height: DS.Size.minTap)
            .contentShape(Rectangle())
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.5))
            .buttonStyle(.pressable)
    }
}
