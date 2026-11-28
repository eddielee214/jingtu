import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 各种来源的图片统一读成原始文件数据。读进来的数据只在内存里。
enum ImagePickerService {
    static let supportedTypes: [UTType] = [.png, .jpeg, .heic, .heif, .image]

    /// 相册选择：取原始文件(保留 HEIC 原画质)
    static func load(_ items: [PhotosPickerItem]) async -> (datas: [Data], failed: Int) {
        var datas: [Data] = []
        var failed = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), ImageDecoder.pixelSize(of: data) != nil {
                datas.append(data)
            } else {
                failed += 1
            }
        }
        return (datas, failed)
    }

    /// 「文件」App 选的或者别的 App「用其他应用打开」传进来的文件
    static func load(urls: [URL]) -> (datas: [Data], failed: Int) {
        var datas: [Data] = []
        var failed = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), ImageDecoder.pixelSize(of: data) != nil {
                datas.append(data)
            } else {
                failed += 1
            }
            removeIfInbox(url)
        }
        return (datas, failed)
    }

    /// 系统把「用其他应用打开」的文件复制到 Documents/Inbox，读完就删，不留原图副本
    static func removeIfInbox(_ url: URL) {
        let inbox = URL.documentsDirectory.appending(path: "Inbox").standardizedFileURL.path
        if url.standardizedFileURL.path.hasPrefix(inbox) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func cleanInbox() {
        try? FileManager.default.removeItem(at: URL.documentsDirectory.appending(path: "Inbox"))
    }

    /// 相机拍的照片：UIImage 重新编码成 JPEG(不带位置信息)
    static func data(from image: UIImage) -> Data? {
        image.jpegData(compressionQuality: 0.95)
    }

    /// 剪贴板里的图片
    static func pasteboardImages() -> [Data] {
        let pb = UIPasteboard.general
        var out: [Data] = []
        if let data = pb.data(forPasteboardType: UTType.png.identifier) { out.append(data) }
        else if let data = pb.data(forPasteboardType: UTType.jpeg.identifier) { out.append(data) }
        else if let data = pb.data(forPasteboardType: UTType.heic.identifier) { out.append(data) }
        else if let images = pb.images {
            out += images.compactMap { $0.pngData() }
        }
        return out
    }
}
