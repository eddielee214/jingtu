import CoreGraphics
import Foundation
import Vision

/// 本地 OCR(Vision)。简体中文、繁体中文、英文一起识别。
///
/// - 关掉语言纠错：纠错会把「A8F29K」「0O」这类验证码 / 密钥「改对」，框的位置和内容都会错。
/// - 长截图(高宽比 > 2.2)按屏切成有重叠的几块分别识别，否则 Vision 会把整张缩得太小，小字认不出来。
/// - 敏感片段的位置用 Vision 给的字符范围框(boundingBox(for:))，它退化成整行时再按字宽估算。
nonisolated final class OCRPage {
    private(set) var lines: [TextLine] = []
    /// 和 lines 一一对应
    private var candidates: [VNRecognizedText] = []
    private var rois: [CGRect] = []

    static let languages = ["zh-Hans", "zh-Hant", "en-US"]

    static func recognize(_ image: CGImage) throws -> OCRPage {
        let page = OCRPage()
        let aspect = Double(image.height) / Double(max(image.width, 1))
        for tile in tiles(aspect: aspect) {
            try Task.checkCancellation()
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.revision = VNRecognizeTextRequestRevision3
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = false
            request.regionOfInterest = tile.roi
            request.useCPUOnSimulator()
            let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
            try handler.perform([request])
            for obs in request.results ?? [] {
                guard let candidate = obs.topCandidates(1).first,
                      !candidate.string.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                let rect = toTopLeft(obs.boundingBox, roi: tile.roi)
                // 重叠区里的行只归一块所有，避免同一行出现两次
                guard tile.owns.contains(rect.midY) else { continue }
                page.lines.append(TextLine(index: page.lines.count, text: candidate.string, rect: rect))
                page.candidates.append(candidate)
                page.rois.append(tile.roi)
            }
        }
        return page
    }

    struct Tile {
        /// Vision 的感兴趣区域(归一化，左下原点)
        let roi: CGRect
        /// 这一块负责的纵向范围(归一化，左上原点)
        let owns: ClosedRange<CGFloat>
    }

    static func tiles(aspect: Double) -> [Tile] {
        guard aspect > 2.2 else {
            return [Tile(roi: CGRect(x: 0, y: 0, width: 1, height: 1), owns: 0...1)]
        }
        let tileH = 1.6 / aspect               // 每块大约是宽的 1.6 倍高
        let overlap = tileH * 0.15
        let step = tileH - overlap
        var tiles: [Tile] = []
        var top = 0.0
        while true {
            let bottom = min(1, top + tileH)
            let isFirst = tiles.isEmpty
            let isLast = bottom >= 1
            let ownTop = isFirst ? 0 : top + overlap / 2
            let ownBottom = isLast ? 1 : bottom - overlap / 2
            tiles.append(Tile(roi: CGRect(x: 0, y: 1 - bottom, width: 1, height: bottom - top),
                              owns: CGFloat(ownTop)...CGFloat(ownBottom)))
            if isLast { break }
            top += step
        }
        return tiles
    }

    /// Vision 的框(相对 roi，左下原点) → 整图归一化，左上原点
    static func toTopLeft(_ b: CGRect, roi: CGRect) -> CGRect {
        let x = roi.minX + b.minX * roi.width
        let y = roi.minY + b.minY * roi.height
        let w = b.width * roi.width
        let h = b.height * roi.height
        return CGRect(x: x, y: 1 - (y + h), width: w, height: h)
    }

    /// 一行里某一段文字在整张图上的位置(归一化，左上原点)。
    /// 纵向始终用整行的上下沿(字的上下伸部都能盖住)，横向优先用 Vision 的字符框。
    func rect(line: Int, range: NSRange) -> CGRect {
        let lineRect = lines[line].rect
        let text = lines[line].text
        let ns = text as NSString
        if range.location == 0, range.length >= ns.length { return lineRect }
        let estimate = Self.estimate(text: ns, range: range, in: lineRect)
        guard let r = Range(range, in: text),
              let box = try? candidates[line].boundingBox(for: r)?.boundingBox else { return estimate }
        let vision = Self.toTopLeft(box, roi: rois[line])
        // Vision 有时只能给出整个词 / 整行的框，这时候它比估算宽很多，就改用估算
        if vision.width > estimate.width * 1.8 + lineRect.height * 0.5 || vision.width <= 0 {
            return estimate
        }
        let minX = max(lineRect.minX - lineRect.height * 0.2, vision.minX)
        let maxX = min(lineRect.maxX + lineRect.height * 0.2, vision.maxX)
        return CGRect(x: minX, y: lineRect.minY, width: max(maxX - minX, 0), height: lineRect.height)
    }

    /// 按字宽比例估算：汉字 / 全角字 1，大写和数字 0.62，小写 0.55，空格和窄标点 0.3
    static func estimate(text: NSString, range: NSRange, in lineRect: CGRect) -> CGRect {
        func weight(_ s: String) -> Double {
            s.unicodeScalars.reduce(0) { acc, u in
                let v = u.value
                let w: Double
                if v >= 0x2E80 || (0xFF00...0xFFEF).contains(v) { w = 1.0 }
                else if v == 0x20 { w = 0.3 }
                else if ".,:;'|!iIl1()[]".unicodeScalars.contains(u) { w = 0.32 }
                else if CharacterSet.uppercaseLetters.contains(u) || CharacterSet.decimalDigits.contains(u) { w = 0.62 }
                else if CharacterSet.lowercaseLetters.contains(u) { w = 0.55 }
                else { w = 0.6 }
                return acc + w
            }
        }
        let total = weight(text as String)
        guard total > 0 else { return lineRect }
        let before = weight(text.substring(to: range.location))
        let inside = weight(text.substring(with: range))
        let x = lineRect.minX + lineRect.width * before / total
        let w = lineRect.width * inside / total
        return CGRect(x: x, y: lineRect.minY, width: w, height: lineRect.height)
    }
}
