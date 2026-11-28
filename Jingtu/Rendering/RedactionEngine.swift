import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// 把打码区域真正画进像素里，生成一张新图。预览(缩小图)和导出(原分辨率)走同一套代码，
/// 区域是归一化坐标、效果强度按区域自身大小换算，所以两者看起来一致。
///
/// 安全处理：
/// - 先画马赛克 / 模糊，最后画纯色。马赛克取的是原图像素，如果先画纯色再在上面叠马赛克，
///   被纯色盖住的内容会以马赛克的形式重新露出来。
/// - 马赛克每格取的是平均色，模糊用的是大半径并把边缘夹紧，输出里不留原始像素。
nonisolated enum RedactionEngine {
    nonisolated(unsafe) private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    static func render(base: CGImage, regions: [RedactionRegion]) -> CGImage? {
        let w = base.width, h = base.height
        let space = base.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(base, in: full)
        let enabled = regions.filter(\.isEnabled)
        guard !enabled.isEmpty else { return ctx.makeImage() }

        let source = CIImage(cgImage: base)
        let size = CGSize(width: w, height: h)
        for region in enabled where region.style.effect != .solid {
            guard let path = pixelPath(region.shape, size: size) else { continue }
            let bounds = path.boundingBoxOfPath.integral.intersection(full)
            guard bounds.width >= 1, bounds.height >= 1 else { continue }
            let measure = effectMeasure(region.shape, size: size)
            guard let effect = effectImage(source, effect: region.style.effect, strength: region.style.strength,
                                           measure: measure, bounds: bounds),
                  let cg = ciContext.createCGImage(effect, from: bounds) else { continue }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(cg, in: bounds)
            ctx.restoreGState()
        }
        for region in enabled where region.style.effect == .solid {
            guard let path = pixelPath(region.shape, size: size) else { continue }
            ctx.setFillColor(cgColor(region.style.color))
            ctx.addPath(path)
            ctx.fillPath()
        }
        return ctx.makeImage()
    }

    /// 区域在像素坐标里的路径(CGContext 坐标：左下原点)
    static func pixelPath(_ shape: RegionShape, size: CGSize) -> CGPath? {
        switch shape {
        case .rect(let r):
            let px = CGRect(x: r.minX * size.width, y: (1 - r.maxY) * size.height,
                            width: r.width * size.width, height: r.height * size.height)
            guard px.width > 0.5, px.height > 0.5 else { return nil }
            // 很小的圆角：贴着文字的硬直角看起来像截图里的 bug，圆角太大又会漏出字的四角，所以取高度的 12%
            let radius = min(px.width, px.height) * 0.12
            return CGPath(roundedRect: px, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .stroke(let points, let width):
            guard let first = points.first else { return nil }
            let lineWidth = width * min(size.width, size.height)
            let path = CGMutablePath()
            func p(_ n: CGPoint) -> CGPoint { CGPoint(x: n.x * size.width, y: (1 - n.y) * size.height) }
            path.move(to: p(first))
            if points.count == 1 {
                path.addLine(to: p(first).applying(CGAffineTransform(translationX: 0.1, y: 0)))
            }
            for pt in points.dropFirst() { path.addLine(to: p(pt)) }
            return path.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
        }
    }

    /// 效果强度的参照长度(像素)：矩形取短边，画笔取线宽
    static func effectMeasure(_ shape: RegionShape, size: CGSize) -> CGFloat {
        switch shape {
        case .rect(let r): return max(4, min(r.width * size.width, r.height * size.height))
        case .stroke(_, let width): return max(4, width * min(size.width, size.height))
        }
    }

    private static func effectImage(_ source: CIImage, effect: RedactionEffect, strength: Double,
                                    measure: CGFloat, bounds: CGRect) -> CIImage? {
        let s = CGFloat(min(max(strength, 0), 1))
        // 只处理区域附近，留出足够的边让模糊不会从图片外取到透明像素
        let margin = measure * 1.5
        let local = source.cropped(to: bounds.insetBy(dx: -margin, dy: -margin)).clampedToExtent()
        switch effect {
        case .mosaic:
            let f = CIFilter.pixellate()
            f.inputImage = local
            // 强度 0 → 一格约为区域短边的 1/6；强度 1 → 一格约为短边的 1/2
            f.scale = Float(max(4, measure * (0.16 + 0.34 * s)))
            f.center = CGPoint(x: bounds.minX, y: bounds.minY)
            return f.outputImage?.cropped(to: bounds)
        case .blur:
            let f = CIFilter.gaussianBlur()
            f.inputImage = local
            f.radius = Float(max(3, measure * (0.18 + 0.5 * s)))
            return f.outputImage?.cropped(to: bounds)
        case .solid:
            return nil
        }
    }

    static func cgColor(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
