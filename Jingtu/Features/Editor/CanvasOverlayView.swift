import UIKit

/// 画布上层：画识别框、选中手柄、正在画的草稿、扫描光带。不接收触摸。
///
/// 视觉规则(清楚但不刺眼)：
/// - 还没打码的识别结果：类别色细边 + 很淡的类别色底；待确认的用虚线，右上角一个小问号
/// - 已经打码的：效果本身就看得见，只描一圈很淡的白边标出范围
/// - 选中的：琥珀色 2pt 边 + 四角手柄 + 上方一个类别标签
final class CanvasOverlayView: UIView {
    var imageRect: CGRect = .zero
    var pixelSize: CGSize = .zero
    var reduceMotion = false
    private(set) var regions: [RedactionRegion] = []
    private(set) var selectedID: UUID?
    private var showBoxes = true
    var draft: RegionShape? { didSet { setNeedsDisplay() } }

    private var appearStart: [UUID: CFTimeInterval] = [:]
    private var pulseID: UUID?
    private var pulseStart: CFTimeInterval = 0
    private var displayLink: CADisplayLink?
    private let beamContainer = CALayer()
    private let beam = CAGradientLayer()

    private static let accent = dynamicUIColor(light: 0xF2AE1C, dark: 0xF5B82E)
    private static let appearDuration: CFTimeInterval = 0.38
    private static let handleRadius: CGFloat = 6
    private static let handleHit: CGFloat = 26

    override init(frame: CGRect) {
        super.init(frame: frame)
        beamContainer.masksToBounds = true
        beamContainer.isHidden = true
        beam.colors = [UIColor.clear.cgColor, rgbUIColor(0xF5B82E, alpha: 0.32).cgColor, UIColor.clear.cgColor]
        beam.locations = [0, 0.5, 1]
        beamContainer.addSublayer(beam)
        layer.addSublayer(beamContainer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("不从 storyboard 创建") }

    func update(regions new: [RedactionRegion], selectedID: UUID?, showBoxes: Bool) {
        let oldIDs = Set(regions.map(\.id))
        let now = CACurrentMediaTime()
        // 新出现的识别结果依次淡入(手动画的不需要)
        var delayIndex = 0
        for r in new where !oldIDs.contains(r.id) && !r.isManual {
            appearStart[r.id] = now + min(Double(delayIndex) * 0.03, 0.6)
            delayIndex += 1
        }
        if delayIndex > 0 { startLink() }
        regions = new
        self.selectedID = selectedID
        self.showBoxes = showBoxes
        setNeedsDisplay()
    }

    func pulse(_ id: UUID) {
        pulseID = id
        pulseStart = CACurrentMediaTime() + 0.25
        startLink()
    }

    // MARK: - 扫描光带

    func setScanning(_ on: Bool) {
        beamContainer.isHidden = !on
        beam.removeAllAnimations()
        beamContainer.removeAllAnimations()
        guard on else { return }
        layoutBeam()
        if reduceMotion {
            // 减少动态效果：不扫来扫去，只整体轻轻明暗变化
            beam.frame = beamContainer.bounds
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0.25
            a.toValue = 0.7
            a.duration = 1.2
            a.autoreverses = true
            a.repeatCount = .infinity
            beam.add(a, forKey: "pulse")
        } else {
            let a = CABasicAnimation(keyPath: "position.y")
            a.fromValue = -beam.bounds.height / 2
            a.toValue = beamContainer.bounds.height + beam.bounds.height / 2
            a.duration = 1.8
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.autoreverses = true
            a.repeatCount = .infinity
            beam.add(a, forKey: "scan")
        }
    }

    private func layoutBeam() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        beamContainer.frame = imageRect
        let h = min(max(imageRect.height * 0.18, 60), 160)
        beam.bounds = CGRect(x: 0, y: 0, width: imageRect.width, height: h)
        beam.position = CGPoint(x: imageRect.width / 2, y: h / 2)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !beamContainer.isHidden, beamContainer.frame.size != imageRect.size {
            setScanning(true)
        } else if !beamContainer.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            beamContainer.frame = imageRect
            CATransaction.commit()
        }
    }

    override func setNeedsDisplay() {
        super.setNeedsDisplay()
        if !beamContainer.isHidden, beamContainer.frame != imageRect { setNeedsLayout() }
    }

    // MARK: - 动画时钟

    private func startLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        appearStart = appearStart.filter { now - $0.value < Self.appearDuration }
        if pulseID != nil, now - pulseStart > 0.9 { pulseID = nil }
        setNeedsDisplay()
        if appearStart.isEmpty, pulseID == nil {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    private func appearProgress(_ id: UUID, now: CFTimeInterval) -> CGFloat {
        guard let start = appearStart[id] else { return 1 }
        let t = CGFloat(max(0, min(1, (now - start) / Self.appearDuration)))
        return 1 - pow(1 - t, 3)   // ease-out
    }

    // MARK: - 坐标

    func viewRect(_ r: CGRect) -> CGRect {
        CGRect(x: imageRect.minX + r.minX * imageRect.width, y: imageRect.minY + r.minY * imageRect.height,
               width: r.width * imageRect.width, height: r.height * imageRect.height)
    }

    private func viewPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: imageRect.minX + p.x * imageRect.width, y: imageRect.minY + p.y * imageRect.height)
    }

    private func strokeWidthInView(_ width: Double) -> CGFloat {
        let pxPerPt = pixelSize.width / max(imageRect.width, 1)
        return CGFloat(width) * min(pixelSize.width, pixelSize.height) / max(pxPerPt, 0.0001)
    }

    private func path(_ shape: RegionShape) -> UIBezierPath {
        switch shape {
        case .rect(let r):
            let v = viewRect(r)
            return UIBezierPath(roundedRect: v, cornerRadius: min(v.width, v.height) * 0.12)
        case .stroke(let points, let width):
            let p = UIBezierPath()
            guard let first = points.first else { return p }
            p.move(to: viewPoint(first))
            for pt in points.dropFirst() { p.addLine(to: viewPoint(pt)) }
            if points.count == 1 { p.addLine(to: viewPoint(first)) }
            p.lineWidth = strokeWidthInView(width)
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            return p
        }
    }

    // MARK: - 命中测试

    func hitRegion(at p: CGPoint) -> UUID? {
        // 先看选中的(它可能和别的重叠)，再从上往下找；同一位置有多个时选面积小的
        if let sel = selectedID, let r = regions.first(where: { $0.id == sel }), contains(r, p) { return sel }
        return regions.filter { contains($0, p) }
            .min { area($0) < area($1) }?.id
    }

    private func area(_ r: RedactionRegion) -> CGFloat {
        let b = r.shape.boundingRect
        return b.width * b.height
    }

    private func contains(_ region: RedactionRegion, _ p: CGPoint) -> Bool {
        switch region.shape {
        case .rect(let r):
            let v = viewRect(r)
            // 小框放宽点击范围，至少 44pt 见方
            let dx = max(0, (44 - v.width) / 2), dy = max(0, (44 - v.height) / 2)
            return v.insetBy(dx: -max(dx, 4), dy: -max(dy, 4)).contains(p)
        case .stroke(let points, let width):
            let half = max(strokeWidthInView(width) / 2, 14)
            let pts = points.map(viewPoint)
            guard pts.count > 1 else { return pts.first.map { hypot($0.x - p.x, $0.y - p.y) <= half } ?? false }
            for i in 1..<pts.count where distance(p, pts[i - 1], pts[i]) <= half { return true }
            return false
        }
    }

    private func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// 选中矩形的四个角；返回角的序号(0 左上 1 右上 2 右下 3 左下)
    func hitHandle(at p: CGPoint) -> Int? {
        guard let sel = selectedID, let region = regions.first(where: { $0.id == sel }),
              case .rect(let r) = region.shape else { return nil }
        let corners = cornerPoints(viewRect(r))
        return corners.firstIndex { hypot($0.x - p.x, $0.y - p.y) <= Self.handleHit }
    }

    private func cornerPoints(_ v: CGRect) -> [CGPoint] {
        [CGPoint(x: v.minX, y: v.minY), CGPoint(x: v.maxX, y: v.minY), CGPoint(x: v.maxX, y: v.maxY), CGPoint(x: v.minX, y: v.maxY)]
    }

    // MARK: - 绘制

    override func draw(_ rect: CGRect) {
        guard imageRect.width > 0 else { return }
        let now = CACurrentMediaTime()
        if showBoxes {
            for region in regions where region.id != selectedID {
                drawRegion(region, progress: appearProgress(region.id, now: now))
            }
            if let sel = selectedID, let region = regions.first(where: { $0.id == sel }) {
                drawSelected(region)
            }
            if let id = pulseID, let region = regions.first(where: { $0.id == id }) {
                drawPulse(region, now: now)
            }
        }
        if let draft { drawDraft(draft) }
    }

    private func drawRegion(_ region: RedactionRegion, progress: CGFloat) {
        guard progress > 0 else { return }
        let ctx = UIGraphicsGetCurrentContext()
        ctx?.saveGState()
        if progress < 1, !reduceMotion {
            // 从稍大一圈收拢到位
            let c = CGPoint(x: viewRect(region.shape.boundingRect).midX, y: viewRect(region.shape.boundingRect).midY)
            let s = 1 + 0.18 * (1 - progress)
            ctx?.translateBy(x: c.x, y: c.y)
            ctx?.scaleBy(x: s, y: s)
            ctx?.translateBy(x: -c.x, y: -c.y)
        }
        ctx?.setAlpha(progress)
        let tint = region.category.map { rgbUIColor($0.tint) } ?? Self.accent
        let p = path(region.shape)

        if region.isEnabled {
            // 已打码：只描一圈淡边
            if case .rect = region.shape {
                UIColor.white.withAlphaComponent(0.55).setStroke()
                p.lineWidth = 1
                p.stroke()
            }
        } else if case .stroke = region.shape {
            tint.withAlphaComponent(0.35).setStroke()
            p.stroke()
        } else {
            tint.withAlphaComponent(region.needsReview ? 0.10 : 0.16).setFill()
            p.fill()
            tint.setStroke()
            p.lineWidth = 1.5
            if region.needsReview { p.setLineDash([5, 3], count: 2, phase: 0) }
            p.stroke()
            if region.needsReview { drawReviewBadge(viewRect(region.shape.boundingRect), tint: tint) }
        }
        ctx?.restoreGState()
    }

    private func drawReviewBadge(_ v: CGRect, tint: UIColor) {
        let d: CGFloat = 14
        let c = CGRect(x: v.maxX - d / 2, y: v.minY - d / 2, width: d, height: d)
        tint.setFill()
        UIBezierPath(ovalIn: c).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: UIColor.white]
        let s = "?" as NSString
        let size = s.size(withAttributes: attrs)
        s.draw(at: CGPoint(x: c.midX - size.width / 2, y: c.midY - size.height / 2), withAttributes: attrs)
    }

    private func drawSelected(_ region: RedactionRegion) {
        let p = path(region.shape)
        let v = viewRect(region.shape.boundingRect)
        if !region.isEnabled, case .rect = region.shape {
            Self.accent.withAlphaComponent(0.16).setFill()
            p.fill()
        }
        if case .stroke = region.shape {
            // 画笔区域：沿笔迹外沿描边
            let outline = p.cgPath.copy(strokingWithWidth: p.lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
            let o = UIBezierPath(cgPath: outline)
            o.lineWidth = 2
            Self.accent.setStroke()
            o.stroke()
        } else {
            p.lineWidth = 2
            Self.accent.setStroke()
            p.stroke()
            for c in cornerPoints(v) {
                let h = UIBezierPath(ovalIn: CGRect(x: c.x - Self.handleRadius, y: c.y - Self.handleRadius,
                                                    width: Self.handleRadius * 2, height: Self.handleRadius * 2))
                UIColor.white.setFill()
                h.fill()
                h.lineWidth = 2
                Self.accent.setStroke()
                h.stroke()
            }
        }
        drawLabel(for: region, above: v)
    }

    private func drawLabel(for region: RedactionRegion, above v: CGRect) {
        let title = region.detection?.kind.title ?? "手动区域"
        let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.08, alpha: 1)]
        let text = title as NSString
        let size = text.size(withAttributes: attrs)
        let pill = CGSize(width: size.width + 16, height: 22)
        var origin = CGPoint(x: v.minX, y: v.minY - pill.height - 6)
        if origin.y < bounds.minY + 4 { origin.y = v.maxY + 6 }      // 上面放不下就放到下面
        origin.x = min(max(origin.x, 4), bounds.maxX - pill.width - 4)
        let r = CGRect(origin: origin, size: pill)
        Self.accent.setFill()
        UIBezierPath(roundedRect: r, cornerRadius: pill.height / 2).fill()
        text.draw(at: CGPoint(x: r.minX + 8, y: r.midY - size.height / 2), withAttributes: attrs)
    }

    private func drawPulse(_ region: RedactionRegion, now: CFTimeInterval) {
        let t = CGFloat((now - pulseStart) / 0.9)
        guard t > 0, t < 1 else { return }
        let v = viewRect(region.shape.boundingRect)
        let grow = reduceMotion ? 4 : 4 + 14 * t
        let ring = UIBezierPath(roundedRect: v.insetBy(dx: -grow, dy: -grow), cornerRadius: 8)
        ring.lineWidth = 3
        Self.accent.withAlphaComponent(1 - t).setStroke()
        ring.stroke()
    }

    private func drawDraft(_ shape: RegionShape) {
        let p = path(shape)
        switch shape {
        case .rect:
            Self.accent.withAlphaComponent(0.2).setFill()
            p.fill()
            p.lineWidth = 2
            p.setLineDash([6, 4], count: 2, phase: 0)
            Self.accent.setStroke()
            p.stroke()
        case .stroke:
            Self.accent.withAlphaComponent(0.55).setStroke()
            p.stroke()
        }
    }
}
