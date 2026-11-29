import SwiftUI

/// 编辑器底部面板
struct EditorPanel: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var state: EditorState
    let onAuto: () -> Void
    let onList: () -> Void
    let onExport: () -> Void
    let onCopy: () -> Void
    let onEffects: () -> Void
    let onClear: () -> Void
    let onRescan: () -> Void
    var isCopying = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: DS.Space.s) {
            Group {
                switch document.scanState {
                case .idle, .scanning:
                    ScanProgressView(state: document.scanState)
                case .failed(let message):
                    ScanFailedView(message: message, onRetry: onRescan)
                case .done:
                    if let region = document.region(state.selectedID) {
                        SelectionBar(document: document, region: region, state: state, onEffects: onEffects)
                    } else {
                        ResultSummary(document: document, isCopying: isCopying, onAuto: onAuto, onList: onList, onExport: onExport, onCopy: onCopy)
                    }
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))

            if state.tool == .brush, document.scanFinished {
                BrushWidthRow(state: state)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
            if document.scanFinished || document.scanState != .idle && !document.isScanning {
                EditorToolbar(document: document, state: state, onEffects: onEffects, onClear: onClear, onRescan: onRescan)
            }
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.xs)
        .frame(maxWidth: .infinity)
        .background {
            DS.Palette.surface
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { DS.Palette.hairline.frame(height: 0.5) }
        }
        .animation(DS.Motion.standard, value: panelKey)
    }

    private var panelKey: String {
        "\(document.scanState)-\(state.selectedID?.uuidString ?? "")-\(document.hasAutoRedacted)-\(state.tool)"
    }
}

// MARK: - 识别进度

struct ScanProgressView: View {
    let state: ImageDocument.ScanState

    private var current: ScanStage {
        if case .scanning(let s) = state { return s }
        return .text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack {
                Text("正在本机识别")
                    .font(.headline)
                Spacer()
                Label("不联网", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: DS.Space.xs) {
                ForEach([ScanStage.text, .analyzing, .visual], id: \.self) { stage in
                    StageStep(title: stage.title, status: status(stage))
                }
            }
        }
        .padding(.vertical, DS.Space.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在识别：\(current.title)")
    }

    private func status(_ stage: ScanStage) -> StageStep.Status {
        if stage.rawValue < current.rawValue { return .done }
        if stage == current { return .active }
        return .pending
    }
}

struct StageStep: View {
    enum Status { case pending, active, done }
    let title: String
    let status: Status

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule()
                .fill(status == .pending ? Color.primary.opacity(0.1) : DS.Palette.accent)
                .frame(height: 4)
                .overlay {
                    if status == .active { ShimmerBar() }
                }
            HStack(spacing: 4) {
                if status == .done {
                    Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(DS.Palette.accentInk)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(status == .pending ? .tertiary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 进度条上的流光(减少动态效果时不显示)
struct ShimmerBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        if !reduceMotion {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: phase ? geo.size.width : -geo.size.width * 0.4)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) { phase = true }
                    }
            }
            .clipShape(Capsule())
        }
    }
}

struct ScanFailedView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DS.Palette.danger)
            VStack(alignment: .leading, spacing: 2) {
                Text("识别没有完成").font(.headline)
                Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button("重试", action: onRetry)
                .buttonStyle(.bordered)
        }
    }
}

// MARK: - 结果摘要 + 一键打码

struct ResultSummary: View {
    @ObservedObject var document: ImageDocument
    var isCopying = false
    let onAuto: () -> Void
    let onList: () -> Void
    let onExport: () -> Void
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center, spacing: DS.Space.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .contentTransition(.numericText())
                    subtitle
                        .font(.subheadline)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: DS.Space.xs)
                if !document.detectedRegions.isEmpty {
                    Button(action: onList) {
                        HStack(spacing: 2) {
                            Text("逐项检查")
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: DS.Size.minTap)
                    }
                    .buttonStyle(.pressable)
                    .foregroundStyle(DS.Palette.accentInk)
                }
            }
            if !document.categoryCounts.isEmpty {
                CategoryChips(counts: document.categoryCounts)
            }
            if !document.hasAutoRedacted, document.highConfidenceCount + document.reviewCount > 0 {
                Button(action: onAuto) {
                    Label(autoTitle, systemImage: "wand.and.stars")
                }
                .buttonStyle(.primary)
                .transition(.opacity)
            } else {
                HStack(spacing: DS.Space.s) {
                    Button(action: onExport) {
                        Label("导出图片", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.primary)
                    // 拷贝：直接粘贴到微信、备忘录等
                    Button(action: onCopy) {
                        Group {
                            if isCopying {
                                ProgressView()
                            } else {
                                Label("拷贝", systemImage: "doc.on.doc")
                            }
                        }
                    }
                    .buttonStyle(.secondary)
                    .frame(width: 112)
                    .disabled(isCopying)
                }
                .transition(.opacity)
            }
        }
    }

    private var autoTitle: String {
        let n = document.highConfidenceCount
        return n > 0 ? "一键打码 \(n) 处" : "一键打码"
    }

    private var title: String {
        let total = document.detectedRegions.count
        if total == 0 { return "没有发现敏感信息" }
        if document.hasAutoRedacted || document.enabledCount > 0 { return "已遮挡 \(document.enabledCount) 处" }
        return "发现 \(total) 处敏感信息"
    }

    @ViewBuilder
    private var subtitle: some View {
        let pending = document.pendingReviewCount
        if document.detectedRegions.isEmpty {
            Text("可以用框选或画笔手动遮挡").foregroundStyle(.secondary)
        } else if pending > 0 {
            Text("\(pending) 处待确认，请检查后再导出").foregroundStyle(DS.Palette.accentInk)
        } else if let d = document.scanDuration {
            Text("本机识别用时 \(d.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow, maximumUnitCount: 1)))")
                .foregroundStyle(.secondary)
        }
    }
}

/// 每个大类一个小标签：图标 + 数量
struct CategoryChips: View {
    let counts: [(SensitiveCategory, Int)]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DS.Space.xs) {
                ForEach(counts, id: \.0) { category, count in
                    HStack(spacing: 4) {
                        Image(systemName: category.symbol)
                            .foregroundStyle(category.color)
                        Text("\(category.title) \(count)")
                            .foregroundStyle(.primary)
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(DS.Palette.surfaceRaised, in: Capsule())
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabledCompat()
    }
}

// MARK: - 选中区域

struct SelectionBar: View {
    @ObservedObject var document: ImageDocument
    let region: RedactionRegion
    @ObservedObject var state: EditorState
    let onEffects: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                if let c = region.category {
                    CategoryBadge(category: c, size: 36)
                } else {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DS.Palette.accentInk)
                        .frame(width: 36, height: 36)
                        .background(DS.Palette.accentSoft, in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(region.detection?.kind.title ?? "手动区域").font(.headline)
                        if region.needsReview { ReviewTag() }
                    }
                    Text(region.detection.map { "\($0.maskedPreview) · \($0.reason)" } ?? "\(region.style.effect.title)遮挡")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("取消选择", systemImage: "xmark") {
                    withAnimation(DS.Motion.quick) { state.selectedID = nil }
                }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: DS.Size.minTap, height: DS.Size.minTap)
            }
            HStack(spacing: DS.Space.xs) {
                Button(action: toggle) {
                    Label(region.isEnabled ? "不打码" : "打码", systemImage: region.isEnabled ? "eye" : "eye.slash")
                }
                .buttonStyle(.secondary)
                Button(action: onEffects) {
                    Label(region.style.effect.title, systemImage: region.style.effect.symbol)
                }
                .buttonStyle(.secondary)
                Button(role: .destructive, action: delete) {
                    Label("删除", systemImage: "trash")
                        .foregroundStyle(DS.Palette.danger)
                }
                .buttonStyle(.secondary)
            }
            .labelStyle(CompactLabelStyle())
        }
    }

    private func toggle() {
        withAnimation(DS.Motion.quick) { document.setEnabled(region.id, !region.isEnabled) }
    }

    private func delete() {
        withAnimation(DS.Motion.quick) {
            document.delete(region.id)
            state.selectedID = nil
        }
    }
}

struct ReviewTag: View {
    var body: some View {
        Text("待确认")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(DS.Palette.accentInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(DS.Palette.accentSoft, in: Capsule())
    }
}

/// 按钮里图标和文字挨得紧一些
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
        .font(.subheadline.weight(.semibold))
    }
}

struct BrushWidthRow: View {
    @ObservedObject var state: EditorState

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Text("粗细")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(value: $state.brushWidth, in: 8...64)
            Circle()
                .fill(DS.Palette.accent)
                .frame(width: max(8, state.brushWidth * 0.5), height: max(8, state.brushWidth * 0.5))
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
    }
}
