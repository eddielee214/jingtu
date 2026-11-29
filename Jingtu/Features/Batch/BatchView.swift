import SwiftUI

/// 多张图片：缩略图网格 + 每张的识别状态。可以逐张进编辑器，也可以全部一键打码后一起导出。
struct BatchView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @State private var showExport = false
    @State private var autoTick = 0

    private let columns = [GridItem(.flexible(), spacing: DS.Space.s), GridItem(.flexible(), spacing: DS.Space.s)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: DS.Space.s) {
                ForEach(model.documents) { doc in
                    NavigationLink(value: Route.editor(doc.id)) {
                        BatchCell(document: doc)
                    }
                    .buttonStyle(.pressable)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                    .contextMenu {
                        Button("移除这张", systemImage: "minus.circle", role: .destructive) {
                            withAnimation(DS.Motion.standard) { model.remove(doc) }
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Space.page)
            .padding(.vertical, DS.Space.s)
            .animation(DS.Motion.standard, value: model.documents.map(\.id))
        }
        .background(DS.Palette.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            BatchActionBar(allScanned: allScanned, scannedCount: scannedCount, total: model.documents.count,
                           anyAuto: model.documents.contains(where: \.hasAutoRedacted),
                           onAuto: autoAll, onExport: { showExport = true })
        }
        .navigationTitle("\(model.documents.count) 张图片")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showExport) {
            ExportSheet(documents: model.documents)
                .presentationDetents([.medium, .large])
                .presentationBackgroundCompat(DS.Palette.surface)
                .presentationCornerRadiusCompat(DS.Radius.card + 6)
        }
        .haptic(.success, trigger: autoTick)
        .overlay {
            if model.documents.isEmpty {
                EmptyState("没有图片", systemImage: "photo.on.rectangle", description: Text("返回首页重新选择。"))
            }
        }
    }

    private var scannedCount: Int { model.documents.count(where: \.scanFinished) }
    private var allScanned: Bool { scannedCount == model.documents.count }

    private func autoAll() {
        withAnimation(DS.Motion.gentle) {
            for doc in model.documents where doc.scanFinished && !doc.hasAutoRedacted {
                doc.autoRedact(includeReview: settings.includeReviewInAuto)
            }
        }
        autoTick += 1
    }
}

struct BatchCell: View {
    @ObservedObject var document: ImageDocument

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .aspectRatio(3 / 4, contentMode: .fit)
                .overlay(alignment: .top) {
                    if let img = document.rendered ?? document.thumbnail {
                        // 截图多是竖长的，顶部对齐才能看到标题和开头
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    } else {
                        DS.Palette.surfaceRaised
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: DS.Radius.inner).strokeBorder(DS.Palette.hairline) }
                .animation(DS.Motion.standard, value: document.thumbnail != nil)
            BatchStatusBadge(document: document)
                .padding(DS.Space.xs)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct BatchStatusBadge: View {
    @ObservedObject var document: ImageDocument

    var body: some View {
        HStack(spacing: 4) {
            switch document.scanState {
            case .idle:
                Image(systemName: "clock")
                Text("排队中")
            case .scanning:
                ProgressView().controlSize(.mini)
                Text("识别中")
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.Palette.danger)
                Text("失败")
            case .done:
                if document.enabledCount > 0 {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(DS.Palette.success)
                    Text("已遮挡 \(document.enabledCount)")
                } else if document.detectedRegions.isEmpty {
                    Image(systemName: "checkmark.shield")
                    Text("未发现")
                } else {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(DS.Palette.accentInk)
                    Text("发现 \(document.detectedRegions.count)")
                }
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
    }
}

struct BatchActionBar: View {
    let allScanned: Bool
    let scannedCount: Int
    let total: Int
    let anyAuto: Bool
    let onAuto: () -> Void
    let onExport: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            if !allScanned {
                Text("已识别 \(scannedCount) / \(total) 张")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            HStack(spacing: DS.Space.s) {
                Button(action: onAuto) {
                    Label("全部一键打码", systemImage: "wand.and.stars")
                }
                .buttonStyle(.primary)
                .disabled(scannedCount == 0)
                Button(action: onExport) {
                    Label("导出全部", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.secondary)
                .disabled(scannedCount == 0)
            }
        }
        .padding(.horizontal, DS.Space.page)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.xs)
        .background {
            DS.Palette.surface
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { DS.Palette.hairline.frame(height: 0.5) }
        }
    }
}
