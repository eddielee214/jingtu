import Combine
import SwiftUI

/// CGImage 在后台渲染和主线程之间传递用(CGImage 本身不可变，可以安全共享)
nonisolated struct ImageBox: @unchecked Sendable {
    let cg: CGImage
}

/// 一张正在处理的图片：原始数据、预览图、识别结果、打码区域、撤销记录。
/// 原始数据只在内存里，关掉这张图就没了，不留历史副本。
final class ImageDocument: ObservableObject, Identifiable {
    enum ScanState: Equatable {
        case idle
        case scanning(ScanStage)
        case done
        case failed(String)
    }

    let id = UUID()
    /// 原始文件数据(导出时按原分辨率重新解码)
    let data: Data
    let pixelSize: CGSize
    @Published private(set) var preview: UIImage?
    @Published private(set) var thumbnail: UIImage?
    /// 叠加了打码效果的预览
    @Published private(set) var rendered: UIImage?
    /// 一键打码后等第一次渲染完成，再用淡入切换过去
    @Published private(set) var renderGeneration = 0

    @Published private(set) var scanState: ScanState = .idle
    @Published private(set) var regions: [RedactionRegion] = []
    @Published private(set) var hasAutoRedacted = false
    @Published private(set) var scanDuration: Duration?

    @Published private var undoStack: [[RedactionRegion]] = []
    @Published private var redoStack: [[RedactionRegion]] = []
    private var pendingSnapshot: [RedactionRegion]?
    private var previewCG: ImageBox?
    private var renderTask: Task<Void, Never>?
    private var renderDirty = false
    private var scanTask: Task<Void, Never>?

    init?(data: Data) {
        guard let size = ImageDecoder.pixelSize(of: data), size.width >= 1, size.height >= 1 else { return nil }
        self.data = data
        self.pixelSize = size
    }

    // MARK: - 加载与识别

    func loadPreview() async {
        guard preview == nil else { return }
        let data = data
        let boxes = await Self.decodePreviews(data)
        guard let boxes else { return }
        previewCG = boxes.preview
        preview = UIImage(cgImage: boxes.preview.cg)
        thumbnail = UIImage(cgImage: boxes.thumb.cg)
    }

    @concurrent
    private static func decodePreviews(_ data: Data) async -> (preview: ImageBox, thumb: ImageBox)? {
        // 预览用 2560：在 3 倍屏上放大两倍还清楚；导出时再按原尺寸解码
        guard let p = ImageDecoder.decode(data, maxPixel: 2560), let t = ImageDecoder.decode(data, maxPixel: 640) else { return nil }
        return (ImageBox(cg: p), ImageBox(cg: t))
    }

    var isScanning: Bool {
        if case .scanning = scanState { return true }
        return false
    }

    var scanFinished: Bool { scanState == .done }

    func scan(settings: AppSettings) async {
        scanTask?.cancel()
        // 先同步改状态再等待：编辑器和批量队列可能同时想开始识别，后来的那个看到「识别中」就不会再跑一遍
        scanState = .scanning(.text)
        await loadPreview()
        let options = settings.scanOptions
        let data = data
        let report: @Sendable (ScanStage) -> Void = { [weak self] stage in
            Task { @MainActor in
                guard let self, self.isScanning else { return }
                self.scanState = .scanning(stage)
            }
        }
        let task = Task { [weak self] in
            do {
                let result = try await ScanEngine.scan(data: data, options: options, progress: report)
                guard let self, !Task.isCancelled else { return }
                self.applyScan(result, settings: settings)
            } catch is CancellationError {
                return
            } catch {
                self?.scanState = .failed(error.localizedDescription)
            }
        }
        scanTask = task
        await task.value
    }

    func cancelScan() { scanTask?.cancel() }

    private func applyScan(_ result: ScanResult, settings: AppSettings) {
        // 重新识别时保留手动画的区域
        let manual = regions.filter(\.isManual)
        let detected = result.detections.map { det in
            RedactionRegion(shape: .rect(det.rect), style: style(for: det.kind, settings: settings), isEnabled: false, detection: det)
        }
        regions = detected + manual
        undoStack.removeAll()
        redoStack.removeAll()
        hasAutoRedacted = false
        scanDuration = result.duration
        scanState = .done
        scheduleRender()
    }

    /// 高风险信息不用马赛克 / 模糊兜底：就算用户把默认效果设成了模糊，也先用纯色，用户可以再单独改
    private func style(for kind: SensitiveKind, settings: AppSettings) -> RedactionStyle {
        var style = settings.defaultStyle(for: kind)
        if kind.isHighRisk, style.effect != .solid {
            style = RedactionStyle(effect: .solid, strength: 1, color: settings.textStyle.color)
        }
        if kind == .qrCode || kind == .barcode, style.effect == .blur {
            style.effect = .solid  // 码被模糊后仍可能被扫出来
        }
        return style
    }

    // MARK: - 统计

    var detectedRegions: [RedactionRegion] { regions.filter { !$0.isManual } }
    var enabledCount: Int { regions.count(where: \.isEnabled) }
    var reviewCount: Int { regions.count(where: { $0.needsReview }) }
    var pendingReviewCount: Int { regions.count(where: { $0.needsReview && !$0.isEnabled }) }
    var highConfidenceCount: Int { regions.count(where: { $0.detection?.confidence == .high }) }

    /// 识别结果按大类统计(用于结果摘要里的小标签)
    var categoryCounts: [(SensitiveCategory, Int)] {
        var counts: [SensitiveCategory: Int] = [:]
        for r in regions { if let c = r.category { counts[c, default: 0] += 1 } }
        return SensitiveCategory.allCases.compactMap { c in counts[c].map { (c, $0) } }
    }

    func region(_ id: UUID?) -> RedactionRegion? {
        guard let id else { return nil }
        return regions.first { $0.id == id }
    }

    // MARK: - 编辑(都可以撤销)

    /// 一键打码：勾上所有高置信度结果(设置里可以选择连待确认一起)
    func autoRedact(includeReview: Bool) {
        mutate { regions in
            for i in regions.indices where !regions[i].isManual {
                if regions[i].detection?.confidence == .high || includeReview { regions[i].isEnabled = true }
            }
        }
        hasAutoRedacted = true
    }

    func setEnabled(_ id: UUID, _ on: Bool) {
        mutate { regions in
            if let i = regions.firstIndex(where: { $0.id == id }) { regions[i].isEnabled = on }
        }
    }

    func setAllEnabled(_ on: Bool) {
        mutate { regions in for i in regions.indices { regions[i].isEnabled = on } }
    }

    func add(_ shape: RegionShape, style: RedactionStyle) -> UUID {
        let region = RedactionRegion(shape: shape, style: style, isEnabled: true)
        mutate { $0.append(region) }
        return region.id
    }

    func delete(_ id: UUID) {
        mutate { $0.removeAll { $0.id == id } }
    }

    func setStyle(_ style: RedactionStyle, for ids: Set<UUID>) {
        mutate { regions in
            for i in regions.indices where ids.contains(regions[i].id) { regions[i].style = style }
        }
    }

    /// 一键清空：删掉手动区域，识别结果全部取消勾选(识别结果本身保留，方便重新勾)
    func clearAll() {
        mutate { regions in
            regions.removeAll(where: \.isManual)
            for i in regions.indices { regions[i].isEnabled = false }
        }
        hasAutoRedacted = false
    }

    // 拖动、缩放这类连续操作：开始时记一次快照，过程中实时更新，结束时提交成一步撤销
    func beginInteractiveChange() {
        if pendingSnapshot == nil { pendingSnapshot = regions }
    }

    func updateInteractive(_ id: UUID, shape: RegionShape) {
        guard let i = regions.firstIndex(where: { $0.id == id }) else { return }
        regions[i].shape = shape
        scheduleRender()
    }

    func updateInteractiveStyle(_ style: RedactionStyle, for ids: Set<UUID>) {
        for i in regions.indices where ids.contains(regions[i].id) { regions[i].style = style }
        scheduleRender()
    }

    func endInteractiveChange() {
        guard let snapshot = pendingSnapshot else { return }
        pendingSnapshot = nil
        if snapshot != regions {
            undoStack.append(snapshot)
            redoStack.removeAll()
            trimUndo()
        }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(regions)
        regions = last
        hasAutoRedacted = regions.contains { $0.isEnabled && !$0.isManual }
        scheduleRender()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(regions)
        regions = next
        hasAutoRedacted = regions.contains { $0.isEnabled && !$0.isManual }
        scheduleRender()
    }

    private func mutate(_ change: (inout [RedactionRegion]) -> Void) {
        let before = regions
        change(&regions)
        guard before != regions else { return }
        undoStack.append(before)
        redoStack.removeAll()
        trimUndo()
        scheduleRender()
    }

    private func trimUndo() {
        if undoStack.count > 100 { undoStack.removeFirst(undoStack.count - 100) }
    }

    // MARK: - 预览渲染

    /// 合并连续的渲染请求：正在渲染时只记一个「脏」标记，渲染完再按最新状态补一次
    func scheduleRender() {
        renderDirty = true
        guard renderTask == nil else { return }
        renderTask = Task { [weak self] in
            while let self, self.renderDirty {
                self.renderDirty = false
                guard let base = self.previewCG else { break }
                let regions = self.regions
                if let out = await Self.renderPreview(base, regions) {
                    self.rendered = UIImage(cgImage: out.cg)
                    self.renderGeneration += 1
                }
            }
            self?.renderTask = nil
        }
    }

    @concurrent
    private static func renderPreview(_ base: ImageBox, _ regions: [RedactionRegion]) async -> ImageBox? {
        RedactionEngine.render(base: base.cg, regions: regions).map(ImageBox.init)
    }

    // MARK: - 导出

    func exportData(format: ExportFormat, quality: Double) async throws -> Data {
        try await ImageExportService.export(data: data, regions: regions, format: format, quality: quality)
    }
}
