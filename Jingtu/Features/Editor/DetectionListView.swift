import SwiftUI

/// 识别结果列表：待确认的排最前面，其余按类别分组。点一行 = 在画布上放大定位；开关 = 打不打码。
/// 半屏显示，画布在上面还能看见、还能操作。
struct DetectionListView: View {
    @ObservedObject var document: ImageDocument
    @ObservedObject var state: EditorState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !reviewRegions.isEmpty {
                    Section {
                        ForEach(reviewRegions) { region in
                            DetectionRow(document: document, region: region, onLocate: { locate(region.id) })
                        }
                    } header: {
                        Text("待确认 · 系统不确定，请你判断")
                    }
                }
                ForEach(groups, id: \.0) { category, regions in
                    Section(category.title) {
                        ForEach(regions) { region in
                            DetectionRow(document: document, region: region, onLocate: { locate(region.id) })
                        }
                    }
                }
                if !manualRegions.isEmpty {
                    Section("手动区域") {
                        ForEach(manualRegions) { region in
                            DetectionRow(document: document, region: region, onLocate: { locate(region.id) })
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(DS.Palette.background)
            .overlay {
                if document.regions.isEmpty {
                    EmptyState("没有识别到敏感信息", systemImage: "checkmark.shield",
                                           description: Text("可以关掉这里，用框选或画笔手动遮挡。"))
                }
            }
            .navigationTitle("识别结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("批量", systemImage: "checklist") {
                        Button("全部打码", systemImage: "eye.slash") { document.setAllEnabled(true) }
                        Button("全部取消", systemImage: "eye") { document.setAllEnabled(false) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var reviewRegions: [RedactionRegion] { document.regions.filter(\.needsReview) }
    private var manualRegions: [RedactionRegion] { document.regions.filter(\.isManual) }

    private var groups: [(SensitiveCategory, [RedactionRegion])] {
        let sure = document.regions.filter { !$0.isManual && !$0.needsReview }
        return SensitiveCategory.allCases.compactMap { c in
            let items = sure.filter { $0.category == c }
            return items.isEmpty ? nil : (c, items)
        }
    }

    private func locate(_ id: UUID) {
        withAnimation(DS.Motion.quick) { state.selectedID = id }
        state.focus(id)
    }
}

struct DetectionRow: View {
    @ObservedObject var document: ImageDocument
    let region: RedactionRegion
    let onLocate: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Button(action: onLocate) {
                HStack(spacing: DS.Space.s) {
                    if let c = region.category {
                        CategoryBadge(category: c)
                    } else {
                        Image(systemName: "hand.draw")
                            .foregroundStyle(DS.Palette.accentInk)
                            .frame(width: 32, height: 32)
                            .background(DS.Palette.accentSoft, in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(region.detection?.kind.title ?? "手动区域")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            if region.detection?.kind.isHighRisk == true {
                                Image(systemName: "exclamationmark.shield.fill")
                                    .font(.caption)
                                    .foregroundStyle(DS.Palette.danger)
                                    .accessibilityLabel("高风险")
                            }
                        }
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("在图片上定位")

            Toggle("打码", isOn: Binding(get: { region.isEnabled }, set: { document.setEnabled(region.id, $0) }))
                .labelsHidden()
                .tint(DS.Palette.accent)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private var subtitle: String {
        guard let d = region.detection else { return "\(region.style.effect.title)遮挡" }
        return "\(d.maskedPreview) · \(d.reason)"
    }
}
