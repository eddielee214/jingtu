import PhotosUI
import SwiftUI

/// 首页：品牌 + 一个醒目的「选择照片」入口 + 相机 / 文件 / 粘贴 + 隐私说明。不做功能仪表盘。
struct HomeView: View {
    let transition: Namespace.ID
    @EnvironmentObject private var model: AppModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var showCamera = false
    @State private var showFiles = false
    @State private var showSettings = false
    @State private var isLoading = false
    @State private var importTick = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                HomeHeader()
                ImportCard(isLoading: isLoading, action: openPicker)
                    .zoomSource(id: model.importSourceID, in: transition)
                QuickActionsRow(camera: openCamera, files: { showFiles = true }, paste: pasteImages)
                PrivacyCard()
            }
            .padding(.horizontal, DS.Space.page)
            .padding(.top, DS.Space.xs)
            .padding(.bottom, DS.Space.xl)
        }
        .scrollIndicators(.hidden)
        .background(DS.Palette.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("设置", systemImage: "gearshape", action: { showSettings = true })
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: 20,
                      matching: .images, preferredItemEncoding: .current)
        .onChangeCompat(of: pickerItems) { items in loadPicked(items) }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let data = ImagePickerService.data(from: image) { model.importImages([data]) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: ImagePickerService.supportedTypes,
                      allowsMultipleSelection: true) { result in
            importFiles(result)
        }
        .sheet(isPresented: $showSettings) {
            PrivacySettingsView().presentationBackgroundCompat(DS.Palette.background)
        }
        .haptic(.impact(weight: .light), trigger: importTick)
        #if DEBUG
        .task { if DebugLaunch.settings { showSettings = true } }
        #endif
    }

    private func openPicker() {
        importTick += 1
        showPicker = true
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            model.show(.init(message: "这台设备没有可用的相机", style: .warning))
            return
        }
        showCamera = true
    }

    private func loadPicked(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        isLoading = true
        Task {
            let result = await ImagePickerService.load(items)
            isLoading = false
            pickerItems = []
            model.importImages(result.datas, failed: result.failed)
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            let loaded = ImagePickerService.load(urls: urls)
            model.importImages(loaded.datas, failed: loaded.failed)
        case .failure(let error):
            model.show(.init(message: error.localizedDescription, style: .warning))
        }
    }

    private func pasteImages() {
        let datas = ImagePickerService.pasteboardImages()
        if datas.isEmpty {
            model.show(.init(message: "剪贴板里没有图片", style: .info))
        } else {
            model.importImages(datas)
        }
    }
}

struct HomeHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            LogoMark(size: 44)
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text("净图")
                    .font(.largeTitle.bold())
                Text("截图和照片里的隐私，一键遮住。")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, DS.Space.xs)
        .accessibilityElement(children: .combine)
    }
}

/// 主入口卡片：上面是一张「正在被打码的截图」示意，下面是主按钮
struct ImportCard: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.m) {
            RedactionIllustration()
                .frame(height: 128)
                .frame(maxWidth: .infinity)
                .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
                .accessibilityHidden(true)
            Button(action: action) {
                HStack(spacing: DS.Space.xs) {
                    if isLoading {
                        ProgressView().tint(DS.Palette.onAccent)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                    }
                    Text(isLoading ? "正在读取…" : "选择照片")
                }
            }
            .buttonStyle(.primary)
            .disabled(isLoading)
            Text("可以一次选多张 · 支持 PNG、JPG、HEIC")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(DS.Space.m)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
    }
}

/// 示意图：几行「文字」，进入页面时一条琥珀色遮挡条从左往右盖住其中两段
struct RedactionIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var covered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            row(widths: [54, 92], mask: nil)
            row(widths: [70, 64], mask: 1)
            row(widths: [40, 120], mask: nil)
            row(widths: [96, 52], mask: 0)
        }
        .padding(.horizontal, DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            guard !covered else { return }
            if reduceMotion {
                covered = true
            } else {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.spring(response: 0.7, dampingFraction: 1)) { covered = true }
            }
        }
    }

    private func row(widths: [CGFloat], mask: Int?) -> some View {
        HStack(spacing: 8) {
            ForEach(widths.indices, id: \.self) { i in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.16)).frame(width: widths[i], height: 9)
                    if mask == i {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(DS.Palette.accent)
                            .frame(width: covered ? widths[i] + 8 : 0, height: 15)
                            .offset(x: -4)
                    }
                }
            }
        }
    }
}

struct QuickActionsRow: View {
    let camera: () -> Void
    let files: () -> Void
    let paste: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            QuickActionTile(title: "拍照", symbol: "camera", action: camera)
            QuickActionTile(title: "文件", symbol: "folder", action: files)
            QuickActionTile(title: "粘贴", symbol: "doc.on.clipboard", action: paste)
        }
    }
}

struct QuickActionTile: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: DS.Space.xs) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(DS.Palette.accentInk)
                    .frame(height: 26)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.inner + 4, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct PrivacyCard: View {
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Label {
                    Text("全部在这台 iPhone 上完成").font(.headline)
                } icon: {
                    Image(systemName: "lock.shield").foregroundStyle(DS.Palette.success)
                }
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    PrivacyPoint(text: "文字识别、人脸和二维码检测都用系统自带的本地能力，不联网、不上传")
                    PrivacyPoint(text: "不注册、不统计，不保存原图和识别出的文字")
                    PrivacyPoint(text: "导出时重新生成图片，去掉位置和拍摄信息，原图保持不变")
                }
            }
        }
    }
}

struct PrivacyPoint: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
            Image(systemName: "checkmark")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
