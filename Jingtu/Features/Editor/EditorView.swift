import SwiftUI

/// 图片编辑器：上面是尽量大的画布，下面是一块面板(识别进度 → 结果摘要 + 一键打码 → 工具栏)。
/// 面板在画布下方而不是盖在上面，任何时候都不会挡住图片。
struct EditorView: View {
    @ObservedObject var document: ImageDocument
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var state = EditorState()
    @State private var showList = false
    @State private var showEffects = false
    @State private var showExport = false
    @State private var confirmClear = false
    @State private var menuRegionID: UUID?
    @State private var autoTick = 0
    @State private var toolTick = 0
    @State private var isCopying = false
    @State private var copyTick = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                CanvasView(document: document, state: state, callbacks: callbacks)
                    .ignoresSafeArea(edges: .horizontal)
                CanvasStatusChip(document: document, state: state)
                    .padding(.top, DS.Space.xs)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS.Palette.canvas)
            .clipped()

            EditorPanel(document: document, state: state,
                        onAuto: autoRedact, onList: { showList = true }, onExport: { showExport = true },
                        onCopy: copyImage,
                        onEffects: { showEffects = true }, onClear: { confirmClear = true },
                        onRescan: { model.rescan(document) }, isCopying: isCopying)
        }
        .background(DS.Palette.surface.ignoresSafeArea(edges: .bottom))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DS.Palette.canvas, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(state.showOriginal ? "看打码效果" : "看原图", systemImage: state.showOriginal ? "eye.slash" : "eye",
                       action: toggleOriginal)
                    .disabled(document.preview == nil)
                Button("导出", systemImage: "square.and.arrow.up", action: { showExport = true })
                    .disabled(!document.scanFinished && document.enabledCount == 0)
            }
        }
        .sheet(isPresented: $showList) {
            DetectionListView(document: document, state: state)
                .presentationDetents([.medium, .large])
                .presentationInteractionCompat()
                .presentationBackgroundCompat(DS.Palette.background)
                .presentationCornerRadiusCompat(DS.Radius.card + 6)
        }
        .sheet(isPresented: $showEffects) {
            EffectPanel(document: document, targetIDs: effectTargets)
                .presentationBackgroundCompat(DS.Palette.surface)
                .presentationCornerRadiusCompat(DS.Radius.card + 6)
        }
        .sheet(isPresented: $showExport) {
            ExportSheet(documents: [document])
                .presentationDetents([.medium, .large])
                .presentationBackgroundCompat(DS.Palette.surface)
                .presentationCornerRadiusCompat(DS.Radius.card + 6)
        }
        .confirmationDialog("清空所有打码？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空", role: .destructive, action: clearAll)
        } message: {
            Text("手动画的区域会删除，识别结果全部取消勾选。可以撤销。")
        }
        .confirmationDialog(menuTitle, isPresented: menuBinding, titleVisibility: .visible) {
            if let id = menuRegionID, let region = document.region(id) {
                Button(region.isEnabled ? "不打码" : "打码") { document.setEnabled(id, !region.isEnabled) }
                ForEach(RedactionEffect.allCases) { effect in
                    Button("改为\(effect.title)") { setEffect(effect, for: id) }
                }
                Button("删除区域", role: .destructive) { delete(id) }
            }
        }
        .haptic(.success, trigger: autoTick)
        .haptic(.success, trigger: copyTick)
        .haptic(.selection, trigger: toolTick)
        .onChangeCompat(of: state.tool) { _ in toolTick += 1 }
        .task {
            if document.scanState == .idle { await document.scan(settings: settings) }
            #if DEBUG
            await applyDebugFlags()
            #endif
        }
    }

    #if DEBUG
    /// 截图和自测用：等识别完成后按启动参数自动操作
    private func applyDebugFlags() async {
        for _ in 0..<300 where !document.scanFinished { try? await Task.sleep(for: .milliseconds(100)) }
        if DebugLaunch.auto, !document.hasAutoRedacted { autoRedact() }
        if DebugLaunch.select { state.selectedID = document.regions.first(where: { $0.detection?.kind.category == .otp })?.id ?? document.regions.first?.id }
        try? await Task.sleep(for: .milliseconds(400))
        switch DebugLaunch.sheet {
        case "list": showList = true
        case "effects": showEffects = true
        case "export": showExport = true
        default: break
        }
    }
    #endif

    private var title: String {
        guard model.documents.count > 1, let i = model.documents.firstIndex(where: { $0.id == document.id }) else { return "打码" }
        return "第 \(i + 1) / \(model.documents.count) 张"
    }

    private var effectTargets: Set<UUID> {
        if let id = state.selectedID { return [id] }
        return Set(document.regions.filter(\.isEnabled).map(\.id))
    }

    private var menuTitle: String {
        guard let id = menuRegionID, let region = document.region(id) else { return "" }
        return region.detection?.kind.title ?? "手动区域"
    }

    private var menuBinding: Binding<Bool> {
        Binding(get: { menuRegionID != nil }, set: { if !$0 { menuRegionID = nil } })
    }

    private var callbacks: CanvasCallbacks {
        CanvasCallbacks(
            tap: handleTap,
            longPress: { id in
                state.selectedID = id
                menuRegionID = id
            },
            beginChange: document.beginInteractiveChange,
            update: { id, shape in document.updateInteractive(id, shape: shape) },
            endChange: document.endInteractiveChange,
            addShape: { shape in
                let id = document.add(shape, style: settings.textStyle)
                withAnimation(DS.Motion.quick) { state.selectedID = id }
            })
    }

    private func handleTap(_ id: UUID?) {
        withAnimation(DS.Motion.quick) {
            guard let id, let region = document.region(id) else {
                state.selectedID = nil
                return
            }
            if state.selectedID == id {
                state.selectedID = nil
            } else {
                // 点还没打码的识别框 = 打上码并选中，方便接着调
                if !region.isEnabled { document.setEnabled(id, true) }
                state.selectedID = id
            }
        }
    }

    private func autoRedact() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : DS.Motion.gentle) {
            document.autoRedact(includeReview: settings.includeReviewInAuto)
            state.selectedID = nil
        }
        autoTick += 1
        let pending = document.pendingReviewCount
        if pending > 0 {
            model.show(.init(message: "已遮挡 \(document.enabledCount) 处，还有 \(pending) 处待你确认", style: .info))
        }
    }

    /// 按原分辨率生成打码后的图(和导出一样去掉元数据)放进剪贴板
    private func copyImage() {
        isCopying = true
        Task {
            defer { isCopying = false }
            do {
                let data = try await document.exportData(format: settings.exportFormat, quality: settings.jpegQuality)
                ImageExportService.copyToPasteboard([data], format: settings.exportFormat)
                copyTick += 1
                let note = document.pendingReviewCount > 0 ? "，还有 \(document.pendingReviewCount) 处待确认没打码" : ""
                model.show(.init(message: "已拷贝，可以直接粘贴\(note)", style: .success))
            } catch {
                model.show(.init(message: error.localizedDescription, style: .warning))
            }
        }
    }

    private func toggleOriginal() {
        withAnimation(DS.Motion.quick) { state.showOriginal.toggle() }
    }

    private func setEffect(_ effect: RedactionEffect, for id: UUID) {
        guard var style = document.region(id)?.style else { return }
        style.effect = effect
        if effect != .solid, style.strength < 0.5 { style.strength = 0.6 }
        document.setStyle(style, for: [id])
        if !(document.region(id)?.isEnabled ?? true) { document.setEnabled(id, true) }
    }

    private func delete(_ id: UUID) {
        withAnimation(DS.Motion.quick) {
            document.delete(id)
            if state.selectedID == id { state.selectedID = nil }
        }
    }

    private func clearAll() {
        withAnimation(DS.Motion.standard) {
            document.clearAll()
            state.selectedID = nil
        }
    }
}

/// 画布顶部的状态小标签：识别进度 / 正在看原图 / 当前工具的用法
struct CanvasStatusChip: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var state: EditorState
    @State private var showHint = false

    var body: some View {
        Group {
            if case .scanning(let stage) = document.scanState {
                chip {
                    ProgressView().controlSize(.small)
                    Text("正在\(stage.title)…")
                }
            } else if state.showOriginal {
                chip {
                    Image(systemName: "eye")
                    Text("原图(没打码)")
                }
            } else if showHint {
                chip { Text(state.tool.hint) }
            }
        }
        .animation(DS.Motion.standard, value: chipKey)
        .task(id: state.tool) {
            guard state.tool != .select else { showHint = false; return }
            showHint = true
            try? await Task.sleep(for: .seconds(2.6))
            showHint = false
        }
    }

    private var chipKey: String {
        "\(document.scanState)-\(state.showOriginal)-\(showHint)-\(state.tool)"
    }

    private func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: DS.Space.xs) { content() }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, DS.Space.s)
            .padding(.vertical, DS.Space.xs)
            .background(.regularMaterial, in: Capsule())
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
    }
}
