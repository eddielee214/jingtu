import CoreGraphics
import Foundation

nonisolated enum ScanStage: Int, Sendable, CaseIterable {
    case text, analyzing, visual, done

    var title: String {
        switch self {
        case .text: "识别文字"
        case .analyzing: "分析敏感信息"
        case .visual: "检测人脸和二维码"
        case .done: "完成"
        }
    }
}

nonisolated struct ScanResult: Sendable {
    var detections: [Detection]
    var textLineCount: Int
    var duration: Duration
    /// 只给自测打印用
    var debugLines: [String] = []
}

/// 把 OCR、规则、验证码、人脸 / 二维码串起来。全部在本机后台线程完成，不联网。
nonisolated enum ScanEngine {
    @concurrent
    static func scan(data: Data, options: ScanOptions,
                     progress: @escaping @Sendable (ScanStage) -> Void) async throws -> ScanResult {
        guard let size = ImageDecoder.pixelSize(of: data) else { throw ImageDecoder.DecodeError.unreadable }
        let long = max(size.width, size.height)
        let aspect = max(size.width, size.height) / max(min(size.width, size.height), 1)
        // 普通照片 4096 足够认清文字；长截图保持原宽，后面按块识别
        let limit = aspect > 2.2 ? min(long, 16000) : min(long, 4096)
        guard let image = ImageDecoder.decode(data, maxPixel: Int(limit)) else { throw ImageDecoder.DecodeError.unreadable }
        return try scan(image: image, options: options, progress: progress)
    }

    static func scan(image: CGImage, options: ScanOptions,
                     progress: @Sendable (ScanStage) -> Void = { _ in }) throws -> ScanResult {
        let clock = ContinuousClock()
        let start = clock.now
        var detections: [Detection] = []
        var lineCount = 0
        var debugLines: [String] = []

        let wantsText = options.categories.contains(where: \.isTextual)
        if wantsText {
            progress(.text)
            let page = try OCRPage.recognize(image)
            lineCount = page.lines.count
            #if DEBUG
            debugLines = page.lines.map(\.text)
            #endif
            try Task.checkCancellation()
            progress(.analyzing)
            var hits = SensitiveDataDetector.detect(lines: page.lines, options: options)
            if options.categories.contains(.otp) { hits += OTPDetector.detect(lines: page.lines) }
            hits = SensitiveDataDetector.resolve(hits)
            let w = CGFloat(image.width), h = CGFloat(image.height)
            for hit in hits {
                let raw = page.rect(line: hit.line, range: hit.range)
                detections.append(Detection(kind: hit.kind, confidence: hit.confidence,
                                            rect: padded(raw, imageWidth: w, imageHeight: h),
                                            text: page.lines[hit.line].ns.sub(hit.range), reason: hit.reason))
            }
        }
        try Task.checkCancellation()
        let faces = options.categories.contains(.face)
        let codes = options.categories.contains(.code)
        if faces || codes {
            progress(.visual)
            detections += try FaceDetectionService.detect(image, faces: faces, codes: codes)
        }
        progress(.done)
        return ScanResult(detections: detections, textLineCount: lineCount, duration: clock.now - start, debugLines: debugLines)
    }

    /// 文字框四周留一点余量，保证字形边缘(抗锯齿的灰边)也被盖住
    static func padded(_ r: CGRect, imageWidth w: CGFloat, imageHeight h: CGFloat) -> CGRect {
        let linePx = r.height * h
        let padX = linePx * 0.16 / w
        let padY = linePx * 0.14 / h
        return clampUnit(r.insetBy(dx: -padX, dy: -padY))
    }
}
