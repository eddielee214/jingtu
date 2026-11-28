import CoreGraphics
import Foundation

/// 识别置信度。低置信度的结果不会被一键打码自动勾选，只在列表里提示用户检查。
nonisolated enum Confidence: String, Codable, Sendable {
    case high
    case review
}

/// 一条识别结果(OCR 文字片段、人脸或二维码)
nonisolated struct Detection: Identifiable, Hashable, Sendable {
    let id: UUID
    var kind: SensitiveKind
    var confidence: Confidence
    /// 归一化坐标，原点在左上角，相对于「已按方向摆正」的图片
    var rect: CGRect
    /// 识别出的原文(只在内存里，用来在列表里打码后展示和自测，不写盘不上传)
    var text: String
    /// 为什么判定为这一类，列表里给用户看
    var reason: String

    init(kind: SensitiveKind, confidence: Confidence, rect: CGRect, text: String = "", reason: String = "") {
        self.id = UUID()
        self.kind = kind
        self.confidence = confidence
        self.rect = rect
        self.text = text
        self.reason = reason
    }

    /// 列表里显示的预览：只露首尾，避免在屏幕上再暴露一遍完整内容
    var maskedPreview: String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return kind.title }
        let chars = Array(t)
        if chars.count <= 4 { return String(repeating: "•", count: chars.count) }
        let keep = chars.count >= 10 ? 3 : 1
        return String(chars.prefix(keep)) + String(repeating: "•", count: min(8, chars.count - keep * 2)) + String(chars.suffix(keep))
    }
}

/// 打码效果
nonisolated enum RedactionEffect: String, Codable, Sendable, CaseIterable, Identifiable {
    case solid
    case mosaic
    case blur

    var id: String { rawValue }

    var title: String {
        switch self {
        case .solid: "纯色"
        case .mosaic: "马赛克"
        case .blur: "模糊"
        }
    }

    var symbol: String {
        switch self {
        case .solid: "rectangle.fill"
        case .mosaic: "square.grid.3x3.fill"
        case .blur: "drop.halffull"
        }
    }

    /// 马赛克和模糊在强度低时可能被还原
    var isReversibleRisk: Bool { self != .solid }
}

nonisolated struct RedactionStyle: Codable, Hashable, Sendable {
    var effect: RedactionEffect
    /// 0...1。马赛克的格子大小 / 模糊半径都按区域自身大小换算，预览和导出结果一致
    var strength: Double
    /// 纯色遮挡的颜色(sRGB 0xRRGGBB)
    var color: UInt32

    static let solidBlack = RedactionStyle(effect: .solid, strength: 1, color: 0x111111)
    static let faceMosaic = RedactionStyle(effect: .mosaic, strength: 0.6, color: 0x111111)
}

/// 区域的形状
nonisolated enum RegionShape: Hashable, Sendable {
    /// 归一化矩形(左上原点)
    case rect(CGRect)
    /// 画笔：归一化的点 + 线宽(按图片短边的比例)
    case stroke(points: [CGPoint], width: Double)

    var boundingRect: CGRect {
        switch self {
        case .rect(let r): return r
        case .stroke(let points, _):
            guard let first = points.first else { return .zero }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> RegionShape {
        switch self {
        case .rect(let r): .rect(r.offsetBy(dx: dx, dy: dy))
        case .stroke(let points, let width): .stroke(points: points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }, width: width)
        }
    }
}

/// 一个打码区域。自动识别的结果和手动画的区域都是它；没启用的只画虚线框，不参与渲染。
nonisolated struct RedactionRegion: Identifiable, Hashable, Sendable {
    let id: UUID
    var shape: RegionShape
    var style: RedactionStyle
    var isEnabled: Bool
    /// 来自哪条识别结果；手动添加的为 nil
    var detection: Detection?

    init(id: UUID = UUID(), shape: RegionShape, style: RedactionStyle, isEnabled: Bool, detection: Detection? = nil) {
        self.id = id
        self.shape = shape
        self.style = style
        self.isEnabled = isEnabled
        self.detection = detection
    }

    var isManual: Bool { detection == nil }
    var needsReview: Bool { detection?.confidence == .review }
    var category: SensitiveCategory? { detection?.kind.category }
}
