import SwiftUI

/// 设置：识别哪些内容、自定义关键词、默认效果、导出格式、隐私说明
struct PrivacySettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var newKeyword = ""
    @FocusState private var keywordFocused: Bool

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    ForEach(SensitiveCategory.allCases.filter { $0 != .custom }) { category in
                        Toggle(isOn: Binding(get: { settings.isEnabled(category) },
                                             set: { settings.setEnabled(category, $0) })) {
                            HStack(spacing: DS.Space.s) {
                                CategoryBadge(category: category, size: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(category.title)
                                    Text(category.detail)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .tint(DS.Palette.accent)
                    }
                } header: {
                    Text("识别内容")
                } footer: {
                    Text("关掉的类型不会被识别。人脸和二维码是图像识别，和文字识别分开。")
                }

                Section {
                    ForEach(settings.customKeywords, id: \.self) { kw in
                        Text(kw)
                    }
                    .onDelete { settings.customKeywords.remove(atOffsets: $0) }
                    HStack {
                        TextField("添加关键词，比如公司名、项目代号", text: $newKeyword)
                            .focused($keywordFocused)
                            .submitLabel(.done)
                            .onSubmit(addKeyword)
                        Button("添加", action: addKeyword)
                            .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("自定义关键词")
                } footer: {
                    Text("图片里出现这些词时会被框出来。关键词只保存在这台设备上。")
                }

                Section {
                    Picker("文字默认效果", selection: $settings.textStyle.effect) {
                        ForEach(RedactionEffect.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("人脸默认效果", selection: $settings.faceStyle.effect) {
                        ForEach(RedactionEffect.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("一键打码时包括「待确认」", isOn: $settings.includeReviewInAuto)
                        .tint(DS.Palette.accent)
                } header: {
                    Text("打码")
                } footer: {
                    Text("密码、验证码、证件号、银行卡、API Key 等高风险信息总是先用纯色遮挡。马赛克和模糊并不等于不可恢复。")
                }

                Section("导出") {
                    Picker("格式", selection: $settings.exportFormat) {
                        ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    PrivacyFactRow(symbol: "wifi.slash", title: "不联网", detail: "识别和打码都用 iPhone 自带的 Vision 框架在本机完成。净图没有任何网络请求。")
                    PrivacyFactRow(symbol: "person.crop.circle.badge.xmark", title: "不注册、不统计", detail: "没有账号，没有第三方统计或广告 SDK。")
                    PrivacyFactRow(symbol: "photo.badge.checkmark", title: "原图不变", detail: "导出的是新图片，相册里的原照片不会被修改。只申请「添加照片」权限，不读取你的相册。")
                    PrivacyFactRow(symbol: "location.slash", title: "去掉元数据", detail: "导出时重新编码，不带 GPS 位置、拍摄时间、设备型号等 EXIF 信息。")
                    PrivacyFactRow(symbol: "trash", title: "不留副本", detail: "导入的图片只在内存里处理，关闭后即释放；分享时生成的临时文件分享完就删除。")
                } header: {
                    Text("隐私")
                }

                Section {
                    Button("用示例图片试一试", systemImage: "sparkles.rectangle.stack", action: openSamples)
                } footer: {
                    Text("示例图里的姓名、号码、验证码全部是虚构的。")
                }

                Section {
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                } footer: {
                    Text("净图 · 免费、无广告、无订阅")
                        .frame(maxWidth: .infinity)
                        .padding(.top, DS.Space.s)
                }
            }
            .scrollContentBackground(.hidden)
            .background(DS.Palette.background)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    private func addKeyword() {
        let kw = newKeyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty, !settings.customKeywords.contains(kw) else { return }
        settings.customKeywords.append(kw)
        newKeyword = ""
    }

    private func openSamples() {
        let datas = SampleImageFactory.all().compactMap { try? ImageExportService.encode($0, format: .png, quality: 1) }
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            model.importImages(datas)
        }
    }
}

struct PrivacyFactRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(DS.Palette.success)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
