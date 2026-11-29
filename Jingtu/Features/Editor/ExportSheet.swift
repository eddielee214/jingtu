import SwiftUI

/// 导出：保存到相册 / 系统分享。按原分辨率重新渲染，打码合进像素，元数据全部去掉。
struct ExportSheet: View {
    let documents: [ImageDocument]
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .idle
    @State private var shareItems: ShareItems?
    @State private var successTick = 0
    @State private var errorTick = 0

    enum Phase: Equatable {
        case idle, working(String), saved, copied, failed(String)
    }

    struct ShareItems: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    ExportPreview(documents: documents, saved: phase == .saved)

                    if pendingCount > 0 {
                        Label("还有 \(pendingCount) 处「待确认」没有打码。确认不需要的话可以直接导出。", systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.accentInk)
                            .padding(DS.Space.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.accentSoft, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        Picker("格式", selection: $settings.exportFormat) {
                            ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if settings.exportFormat == .jpeg {
                            HStack {
                                Text("画质").foregroundStyle(.secondary)
                                Slider(value: $settings.jpegQuality, in: 0.6...1)
                                    .tint(DS.Palette.accent)
                                Text(settings.jpegQuality, format: .percent.precision(.fractionLength(0)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 48, alignment: .trailing)
                            }
                            .font(.subheadline)
                        }
                        Text(settings.exportFormat == .png ? "PNG 无损，截图类图片推荐。" : "JPG 体积小，照片类推荐。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: DS.Space.s) {
                        Button(action: save) {
                            HStack(spacing: DS.Space.xs) {
                                if case .working(let text) = phase {
                                    ProgressView().tint(DS.Palette.onAccent)
                                    Text(text)
                                } else if phase == .saved {
                                    Image(systemName: "checkmark")
                                    Text("已存到相册")
                                } else {
                                    Image(systemName: "square.and.arrow.down")
                                    Text(documents.count > 1 ? "全部保存到相册" : "保存到相册")
                                }
                            }
                            .contentTransition(.opacity)
                        }
                        .buttonStyle(.primary)
                        .disabled(isWorking)

                        HStack(spacing: DS.Space.s) {
                            Button(action: copy) {
                                Label(phase == .copied ? "已拷贝" : (documents.count > 1 ? "拷贝全部" : "拷贝"),
                                      systemImage: phase == .copied ? "checkmark" : "doc.on.doc")
                                    .contentTransition(.opacity)
                            }
                            .buttonStyle(.secondary)
                            .disabled(isWorking)
                            Button(action: share) {
                                Label("分享…", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.secondary)
                            .disabled(isWorking)
                        }
                    }

                    if case .failed(let message) = phase {
                        Label(message, systemImage: "xmark.octagon.fill")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.danger)
                    }

                    Label("导出的是重新生成的图片：打码已经合进像素，去掉了位置和拍摄信息，原图不会被修改。",
                          systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, DS.Space.page)
                .padding(.bottom, DS.Space.l)
                .animation(DS.Motion.standard, value: phase)
                .animation(DS.Motion.quick, value: settings.exportFormat)
            }
            .navigationTitle(documents.count > 1 ? "导出 \(documents.count) 张" : "导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .haptic(.success, trigger: successTick)
            .haptic(.error, trigger: errorTick)
            .sheet(item: $shareItems, onDismiss: ImageExportService.clearShareDirectory) { items in
                ActivityView(items: items.urls)
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
        }
    }

    private var isWorking: Bool {
        if case .working = phase { return true }
        return false
    }

    private var pendingCount: Int { documents.reduce(0) { $0 + $1.pendingReviewCount } }

    private func render() async throws -> [Data] {
        var out: [Data] = []
        for (i, doc) in documents.enumerated() {
            phase = .working(documents.count > 1 ? "正在生成 \(i + 1)/\(documents.count)" : "正在生成…")
            out.append(try await doc.exportData(format: settings.exportFormat, quality: settings.jpegQuality))
        }
        return out
    }

    private func save() {
        Task {
            do {
                let datas = try await render()
                phase = .working("正在存入相册…")
                try await ImageExportService.saveToPhotos(datas)
                phase = .saved
                successTick += 1
            } catch {
                phase = .failed(error.localizedDescription)
                errorTick += 1
            }
        }
    }

    private func copy() {
        Task {
            do {
                let datas = try await render()
                ImageExportService.copyToPasteboard(datas, format: settings.exportFormat)
                phase = .copied
                successTick += 1
            } catch {
                phase = .failed(error.localizedDescription)
                errorTick += 1
            }
        }
    }

    private func share() {
        Task {
            do {
                let datas = try await render()
                let urls = try ImageExportService.writeShareFiles(datas, format: settings.exportFormat)
                phase = .idle
                shareItems = ShareItems(urls: urls)
            } catch {
                phase = .failed(error.localizedDescription)
                errorTick += 1
            }
        }
    }
}

struct ExportPreview: View {
    let documents: [ImageDocument]
    let saved: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if documents.count == 1, let doc = documents.first {
                Image(uiImage: doc.rendered ?? doc.preview ?? UIImage())
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 150)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .padding(DS.Space.s)
                    .background(DS.Palette.canvas, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                    .accessibilityLabel("打码后的预览，共遮挡 \(doc.enabledCount) 处")
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: DS.Space.xs) {
                        ForEach(documents) { doc in
                            Image(uiImage: doc.rendered ?? doc.thumbnail ?? UIImage())
                                .resizable()
                                .scaledToFill()
                                .frame(width: 96, height: 128)
                                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if saved {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, DS.Palette.success)
                    .padding(DS.Space.s)
                    .transition(.scale.combined(with: .opacity))
                    .bounceEffectCompat(value: saved)
            }
        }
    }
}

/// 系统分享菜单
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
