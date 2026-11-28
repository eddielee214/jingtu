import CoreGraphics
import Foundation
import ImageIO

/// 从原始文件数据(PNG / JPG / HEIC)解码出「方向已摆正」的位图。
/// 原始数据只放在内存里，不写盘；导出时重新编码，元数据(EXIF / GPS)一律不带。
nonisolated enum ImageDecoder {
    enum DecodeError: LocalizedError {
        case unreadable
        var errorDescription: String? { "这张图片读不出来，可能格式不支持或文件已损坏。" }
    }

    /// 摆正方向后的像素尺寸
    static func pixelSize(of data: Data) -> CGSize? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? UInt32 ?? 1
        return (5...8).contains(orientation) ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// maxPixel 为 nil 时按原尺寸解码
    static func decode(_ data: Data, maxPixel: Int? = nil) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let size = pixelSize(of: data) else { return nil }
        let full = Int(max(size.width, size.height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixel ?? full, full),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        return normalized(image)
    }

    /// 统一成 8 位 sRGB(或 Display P3)带 alpha 的 RGBA，后面 Core Image 和 CGContext 处理都不用再分情况
    static func normalized(_ image: CGImage) -> CGImage {
        let space: CGColorSpace
        if let cs = image.colorSpace, cs.model == .rgb, cs.isWideGamutRGB {
            space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        } else {
            space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }
        if image.bitsPerComponent == 8, image.colorSpace == space,
           image.alphaInfo == .premultipliedLast || image.alphaInfo == .noneSkipLast {
            return image
        }
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage() ?? image
    }
}
