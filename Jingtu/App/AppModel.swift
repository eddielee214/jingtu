import Combine
import SwiftUI

enum Route: Hashable {
    case batch
    case editor(UUID)
}

/// 本次打开 App 期间的图片和导航。不做持久化：关掉 App 就什么都不留。
final class AppModel: ObservableObject {
    @Published var documents: [ImageDocument] = []
    @Published var path: [Route] = []
    @Published var toast: Toast?
    /// 首页导入按钮的转场来源
    var importSourceID = "import"

    private var scanQueue: [ImageDocument] = []
    private var childObservers: [AnyCancellable] = []
    private var isDraining = false
    let settings = AppSettings.shared

    func document(_ id: UUID) -> ImageDocument? { documents.first { $0.id == id } }

    /// 导入一批图片：一张直接进编辑器，多张进批量页。识别排队一张一张来，避免 8 张 4800 万像素同时解码把内存撑爆。
    func importImages(_ datas: [Data], failed: Int = 0) {
        let docs = datas.compactMap(ImageDocument.init(data:))
        let bad = failed + (datas.count - docs.count)
        if bad > 0 { show(.init(message: "有 \(bad) 张图片读取失败", style: .warning)) }
        guard !docs.isEmpty else { return }
        documents = docs
        childObservers = docs.map { doc in
            doc.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        }
        scanQueue = docs
        path = docs.count == 1 ? [.editor(docs[0].id)] : [.batch]
        Task { await drainScanQueue() }
    }

    func rescan(_ doc: ImageDocument) {
        Task { await doc.scan(settings: settings) }
    }

    private func drainScanQueue() async {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }
        // 预览先全部解出来，批量页的缩略图能马上显示
        for doc in scanQueue { await doc.loadPreview() }
        while !scanQueue.isEmpty {
            let doc = scanQueue.removeFirst()
            // 用户先点开了某张图，编辑器已经自己开始识别了，就跳过
            guard documents.contains(where: { $0.id == doc.id }), doc.scanState == .idle else { continue }
            await doc.scan(settings: settings)
        }
    }

    func closeAll() {
        for doc in documents { doc.cancelScan() }
        scanQueue.removeAll()
        documents.removeAll()
        path.removeAll()
        ImageExportService.clearShareDirectory()
    }

    func remove(_ doc: ImageDocument) {
        doc.cancelScan()
        documents.removeAll { $0.id == doc.id }
        scanQueue.removeAll { $0.id == doc.id }
    }

    func show(_ toast: Toast) {
        withAnimation(DS.Motion.standard) { self.toast = toast }
    }

    /// 「用其他应用打开」进来的文件
    func open(url: URL) {
        let result = ImagePickerService.load(urls: [url])
        importImages(result.datas, failed: result.failed)
    }
}

struct Toast: Equatable, Identifiable {
    enum Style { case success, warning, info }
    let id = UUID()
    var message: String
    var style: Style = .info
}
