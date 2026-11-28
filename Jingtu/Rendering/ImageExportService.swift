import CoreGraphics
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// 导出：原分辨率重新渲染 → 重新编码(不带任何元数据) → 存相册 / 写临时文件给分享菜单。
/// 原图数据从来不会被写回去，相册里的原照片保持不变。
nonisolated enum ImageExportService {
    enum ExportError: LocalizedError {
        case render, encode, photosDenied, save(String)

        var errorDescription: String? {
            switch self {
            case .render: "生成图片失败，可能是图片太大、内存不够。"
            case .encode: "图片编码失败。"
            case .photosDenied: "没有存入相册的权限。可以在「设置 › 隐私与安全性 › 照片」里允许净图添加照片。"
            case .save(let msg): "存入相册失败：\(msg)"
            }
        }
    }

    /// 按原分辨率渲染并编码
    @concurrent
    static func export(data: Data, regions: [RedactionRegion], format: ExportFormat, quality: Double) async throws -> Data {
        guard let base = ImageDecoder.decode(data) else { throw ImageDecoder.DecodeError.unreadable }
        guard let rendered = RedactionEngine.render(base: base, regions: regions) else { throw ExportError.render }
        return try encode(rendered, format: format, quality: quality)
    }

    /// 只写像素，不写 EXIF / GPS / TIFF / 拍摄设备等任何属性
    static func encode(_ image: CGImage, format: ExportFormat, quality: Double) throws -> Data {
        let out = NSMutableData()
        let type = format == .png ? UTType.png : UTType.jpeg
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { throw ExportError.encode }
        var props: [CFString: Any] = [:]
        if format == .jpeg { props[kCGImageDestinationLossyCompressionQuality] = quality }
        // JPEG 没有透明通道：去掉 alpha 再写，避免某些查看器把半透明边缘显示成黑色
        let toWrite = format == .jpeg ? (opaque(image) ?? image) : image
        CGImageDestinationAddImage(dest, toWrite, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ExportError.encode }
        return out as Data
    }

    private static func opaque(_ image: CGImage) -> CGImage? {
        guard let space = image.colorSpace,
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// 只申请「添加照片」权限，不读用户相册
    static func saveToPhotos(_ items: [Data]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photosDenied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for data in items {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
            }
        } catch {
            throw ExportError.save(error.localizedDescription)
        }
    }

    /// 拷贝到剪贴板(和导出是同一张图：原分辨率、打码已合进像素、不带元数据)
    @MainActor
    static func copyToPasteboard(_ items: [Data], format: ExportFormat) {
        let type = format == .png ? UTType.png : UTType.jpeg
        UIPasteboard.general.setItems(items.map { [type.identifier: $0] })
    }

    /// 分享用的临时文件目录。每次启动和每次分享前清空，不留副本。
    static var shareDirectory: URL {
        URL.temporaryDirectory.appending(path: "share", directoryHint: .isDirectory)
    }

    static func writeShareFiles(_ items: [Data], format: ExportFormat) throws -> [URL] {
        clearShareDirectory()
        try FileManager.default.createDirectory(at: shareDirectory, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacing(":", with: "").replacing("-", with: "")
        return try items.enumerated().map { i, data in
            let suffix = items.count > 1 ? "-\(i + 1)" : ""
            let url = shareDirectory.appending(path: "净图-\(stamp)\(suffix).\(format.fileExtension)")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        }
    }

    static func clearShareDirectory() {
        try? FileManager.default.removeItem(at: shareDirectory)
    }

    /// 检查编码结果里有没有残留的敏感元数据(自测用)。
    /// ImageIO 编码时一定会自动写 Exif 的 ColorSpace / PixelXDimension / PixelYDimension 三项(只是尺寸和色彩空间)，
    /// 除此之外的 Exif(拍摄时间、相机参数……)以及 GPS / TIFF / IPTC / Apple 私有数据都不允许出现。
    static func metadataKeys(of data: Data) -> [String] {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] else { return [] }
        var found: [String] = []
        let forbidden = [kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary,
                         kCGImagePropertyMakerAppleDictionary, kCGImagePropertyExifAuxDictionary] as [CFString]
        found += forbidden.map { $0 as String }.filter { props[$0] != nil }
        if let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            let harmless: Set<String> = [kCGImagePropertyExifColorSpace as String, kCGImagePropertyExifPixelXDimension as String,
                                         kCGImagePropertyExifPixelYDimension as String]
            found += exif.keys.filter { !harmless.contains($0) }.map { "Exif.\($0)" }
        }
        return found
    }
}
