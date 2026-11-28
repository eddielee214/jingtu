#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 自测(只在 Debug 版里)：用虚构的示例图跑完整识别流程，检查
/// 1. 该识别的识别出来了，类别对
/// 2. 框的位置准：覆盖了目标文字(≥85%)，而且没有把整句话框进去
/// 3. 不该识别的(日期、订单号、金额、房间号……)没被框
/// 4. 导出时遮挡真正画进了像素，原图分辨率不变，EXIF / GPS 被去掉
/// 结果用 print 输出，Mac 上用 devicectl / simctl 的 --console 看。
enum SelfTest {
    struct Outcome {
        var pass = 0
        var fail = 0
        var lines: [String] = []

        mutating func check(_ ok: Bool, _ msg: String) {
            if ok { pass += 1 } else { fail += 1 }
            lines.append("SELFTEST \(ok ? "PASS" : "FAIL") \(msg)")
        }
    }

    static func run() async {
        var out = Outcome()
        let samples = SampleImageFactory.samples()
        for sample in samples {
            let box = ImageBox(cg: sample.image)
            guard let result = await scan(box) else {
                out.check(false, "[\(sample.name)] 识别抛错")
                continue
            }
            out.lines.append("SELFTEST INFO [\(sample.name)] \(result.textLineCount) 行文字，\(result.detections.count) 处结果，用时 \(result.duration)")
            for t in result.debugLines { out.lines.append("SELFTEST OCR   | \(t)") }
            for d in result.detections {
                out.lines.append("SELFTEST INFO   · \(d.kind.title)(\(d.confidence.rawValue)) 「\(d.text)」 \(fmt(d.rect))")
            }
            for e in sample.expectations {
                if let category = e.category {
                    let match = result.detections
                        .filter { $0.kind.category == category }
                        .max { coverage($0.rect, of: e.rect) < coverage($1.rect, of: e.rect) }
                    guard let match else {
                        out.check(false, "[\(sample.name)] 没识别出「\(e.text)」(\(category.title))")
                        continue
                    }
                    let cov = coverage(match.rect, of: e.rect)
                    let widthRatio = match.rect.width / max(e.rect.width, 0.0001)
                    // 目标只占一行的一部分时，框不能接近整行宽
                    let tooWide = e.rect.width < e.lineWidth * 0.7 && match.rect.width > max(e.rect.width * 1.6, e.rect.width + 0.04)
                    let confNote = category == .otp && match.confidence != .high ? "，但只是待确认" : ""
                    out.check(cov >= 0.85 && !tooWide && (category != .otp || match.confidence == .high),
                              "[\(sample.name)] 「\(e.text)」→ \(match.kind.title) 覆盖 \(pct(cov)) 宽度比 \(String(format: "%.2f", widthRatio))\(confNote)")
                } else {
                    let overlapping = result.detections.filter { coverage($0.rect, of: e.rect) > 0.3 }
                    out.check(overlapping.isEmpty,
                              "[\(sample.name)] 「\(e.text)」不应被框" + (overlapping.isEmpty ? "" : "，却被识别成 \(overlapping.map(\.kind.title))"))
                }
            }
        }
        await exportChecks(&out)
        for line in out.lines { print(line) }
        print("SELFTEST SUMMARY pass=\(out.pass) fail=\(out.fail)")
    }

    @concurrent
    private static func scan(_ box: ImageBox) async -> ScanResult? {
        do {
            return try ScanEngine.scan(image: box.cg, options: .all)
        } catch {
            print("SELFTEST ERROR \(error)")
            return nil
        }
    }

    /// 导出：打码进像素、分辨率不变、元数据清除
    private static func exportChecks(_ out: inout Outcome) async {
        let sample = SampleImageFactory.sms()
        guard let result = await scan(ImageBox(cg: sample.image)),
              let target = sample.expectations.first(where: { $0.text == "826491" }) else {
            out.check(false, "[导出] 准备数据失败")
            return
        }
        let regions = result.detections.map {
            RedactionRegion(shape: .rect($0.rect), style: .solidBlack, isEnabled: $0.confidence == .high, detection: $0)
        }
        // 造一张带 GPS / EXIF 的 JPEG 当原图
        let source = NSMutableData()
        if let dest = CGImageDestinationCreateWithData(source, UTType.jpeg.identifier as CFString, 1, nil) {
            let props: [CFString: Any] = [
                kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 39.9, kCGImagePropertyGPSLongitude: 116.4,
                                                kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitudeRef: "E"],
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "fake camera"],
                kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Fake Phone"],
            ]
            CGImageDestinationAddImage(dest, sample.image, props as CFDictionary)
            CGImageDestinationFinalize(dest)
        }
        let srcData = source as Data
        out.check(ImageExportService.metadataKeys(of: srcData).contains(kCGImagePropertyGPSDictionary as String),
                  "[导出] 测试原图确实带 GPS")
        for format in ExportFormat.allCases {
            guard let data = try? await ImageExportService.export(data: srcData, regions: regions, format: format, quality: 0.92),
                  let decoded = ImageDecoder.decode(data) else {
                out.check(false, "[导出 \(format.title)] 导出失败")
                continue
            }
            out.check(decoded.width == sample.image.width && decoded.height == sample.image.height,
                      "[导出 \(format.title)] 分辨率保持 \(decoded.width)×\(decoded.height)")
            let keys = ImageExportService.metadataKeys(of: data)
            out.check(keys.isEmpty, "[导出 \(format.title)] 元数据已清除" + (keys.isEmpty ? "" : "，残留 \(keys)"))
            let center = CGPoint(x: target.rect.midX, y: target.rect.midY)
            let px = pixel(decoded, at: center)
            let dark = px.r < 40 && px.g < 40 && px.b < 40
            out.check(dark, "[导出 \(format.title)] 验证码位置的像素已被遮挡 rgb(\(px.r),\(px.g),\(px.b))")
            // 句子其余部分(「【云途出行】您的验证码为」)和原图逐像素比较，应该没变
            if let label = sample.expectations.first(where: { $0.text.hasPrefix("【云途出行】") }) {
                // 和「解码后的原图」比(测试原图是 JPEG，本身就有压缩误差)
                let original = ImageDecoder.decode(srcData) ?? sample.image
                let covered = regions.filter(\.isEnabled).map(\.shape.boundingRect)
                let diff = meanDiff(original, decoded, in: label.rect, excluding: covered)
                out.check(diff < (format == .png ? 0.5 : 6), "[导出 \(format.title)] 句子其余部分没有被改动(平均差 \(String(format: "%.2f", diff)))")
            }
        }
    }

    /// 两张同尺寸图片在某个区域里的平均像素差(0–255)
    private static func meanDiff(_ a: CGImage, _ b: CGImage, in r: CGRect, excluding: [CGRect] = []) -> Double {
        func bytes(_ img: CGImage) -> [UInt8] {
            let w = img.width, h = img.height
            var data = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return data
        }
        let da = bytes(a), db = bytes(b)
        let w = a.width, h = a.height
        let x0 = Int(r.minX * CGFloat(w)), x1 = Int(r.maxX * CGFloat(w))
        let y0 = Int(r.minY * CGFloat(h)), y1 = Int(r.maxY * CGFloat(h))
        var sum = 0.0, n = 0.0
        for y in max(0, y0)..<min(h, y1) {
            for x in max(0, x0)..<min(w, x1) {
                let p = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(w), y: (CGFloat(y) + 0.5) / CGFloat(h))
                if excluding.contains(where: { $0.insetBy(dx: -0.002, dy: -0.002).contains(p) }) { continue }
                let i = (y * w + x) * 4
                for c in 0..<3 { sum += abs(Double(da[i + c]) - Double(db[i + c])); n += 1 }
            }
        }
        return n > 0 ? sum / n : 0
    }

    private static func pixel(_ image: CGImage, at p: CGPoint) -> (r: Int, g: Int, b: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let x = Int(p.x * CGFloat(image.width)), y = Int(p.y * CGFloat(image.height))
        guard let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (0, 0, 0) }
        // CGContext 是左下原点
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    private static func coverage(_ a: CGRect, of target: CGRect) -> CGFloat {
        let i = a.intersection(target)
        guard !i.isNull, target.width > 0, target.height > 0 else { return 0 }
        return (i.width * i.height) / (target.width * target.height)
    }

    private static func pct(_ v: CGFloat) -> String { "\(Int((v * 100).rounded()))%" }

    private static func fmt(_ r: CGRect) -> String {
        String(format: "x%.3f y%.3f w%.3f h%.3f", r.minX, r.minY, r.width, r.height)
    }
}
#endif
