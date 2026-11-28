import UIKit

/// 编辑器画布(UIKit)：UIScrollView 负责双指缩放 / 拖动(带惯性)，上面盖一层只负责绘制的 overlay。
///
/// 所有区域都用相对原图的归一化坐标存储，overlay 每次绘制时按当前缩放换算到屏幕，
/// 所以缩放、拖动以后框的位置始终和原图对齐；线宽、手柄大小按屏幕点固定，不随缩放变粗。
///
/// 手势分工：
/// - 选择工具：单指拖空白处 = 平移图片；拖区域 = 移动；拖选中区域的角 = 调大小；点 = 选中；长按 = 菜单
/// - 框选 / 画笔：单指 = 画；双指 = 平移和缩放
/// - 双击 = 放大 / 还原
final class CanvasUIView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var callbacks: CanvasCallbacks?
    var pixelSize: CGSize = .zero { didSet { overlay.pixelSize = pixelSize } }
    var reduceMotion = false { didSet { overlay.reduceMotion = reduceMotion } }
    var brushWidth: CGFloat = 24
    var lastFocusTick = 0

    var tool: EditorTool = .select {
        didSet {
            guard tool != oldValue else { return }
            scrollView.panGestureRecognizer.minimumNumberOfTouches = tool == .select ? 1 : 2
            overlay.setNeedsDisplay()
        }
    }

    var scanning = false {
        didSet { if scanning != oldValue { overlay.setScanning(scanning) } }
    }

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let overlay = CanvasOverlayView()
    private var layoutKey: CGSize?
    private var lastImageChange: CFTimeInterval = 0
    private var currentImage: UIImage?
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)

    private enum Drag {
        case none
        case move(id: UUID, original: RegionShape)
        case resize(id: UUID, original: CGRect, corner: Int)
        case drawRect(start: CGPoint)
        case brush(points: [CGPoint], width: Double)
    }
    private var drag: Drag = .none

    /// 内容到画布边缘留的空隙，让图片边缘看得清
    private let margin: CGFloat = 12

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 10
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.delaysContentTouches = false
        addSubview(scrollView)

        imageView.contentMode = .scaleToFill
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = 4
        imageView.clipsToBounds = true
        scrollView.addSubview(imageView)

        overlay.isUserInteractionEnabled = false
        overlay.backgroundColor = .clear
        overlay.isOpaque = false
        overlay.contentMode = .redraw
        addSubview(overlay)

        let editPan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        editPan.maximumNumberOfTouches = 1
        editPan.delegate = self
        scrollView.addGestureRecognizer(editPan)
        // 拖区域 / 画的时候不平移图片；没碰到区域时 editPan 立刻失败，平移不会有延迟
        scrollView.panGestureRecognizer.require(toFail: editPan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        longPress.delegate = self
        scrollView.addGestureRecognizer(longPress)

        isAccessibilityElement = true
        accessibilityLabel = "图片预览"
        accessibilityHint = "用下方的识别列表逐项检查和开关打码区域"
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("不从 storyboard 创建") }

    // MARK: - 外部更新

    func setImage(_ image: UIImage?, generation: Int) {
        guard image !== currentImage else { return }
        let now = CACurrentMediaTime()
        // 连续拖动时图片每帧都在更新，不做淡入；单次操作(一键打码、看原图)才淡入淡出
        let discrete = now - lastImageChange > 0.2
        if case .none = drag, discrete, currentImage != nil, !reduceMotion {
            UIView.transition(with: imageView, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.imageView.image = image
            }
        } else {
            imageView.image = image
        }
        lastImageChange = now
        let sizeChanged = currentImage?.size != image?.size
        currentImage = image
        if sizeChanged { setNeedsLayout() }
    }

    func update(regions: [RedactionRegion], selectedID: UUID?, showBoxes: Bool) {
        if selectedID != overlay.selectedID, selectedID != nil { selectionFeedback.selectionChanged() }
        overlay.update(regions: regions, selectedID: selectedID, showBoxes: showBoxes)
    }

    /// 把某个区域放大到屏幕中间并闪一下
    func focus(on id: UUID) {
        guard let region = overlay.regions.first(where: { $0.id == id }) else { return }
        let r = region.shape.boundingRect
        let b = imageView.bounds
        var target = CGRect(x: r.minX * b.width, y: r.minY * b.height, width: r.width * b.width, height: r.height * b.height)
        // 留足上下文：至少放大到区域占屏幕三分之一宽
        let minW = max(target.width * 3, b.width / 4)
        let minH = max(target.height * 3, b.height / 4)
        target = target.insetBy(dx: -(minW - target.width) / 2, dy: -(minH - target.height) / 2)
        scrollView.zoom(to: target, animated: !reduceMotion)
        overlay.pulse(id)
    }

    // MARK: - 布局

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        overlay.frame = bounds
        let imageSize = currentImage?.size ?? pixelSize
        let key = CGSize(width: bounds.width * 10_000 + bounds.height, height: imageSize.width / max(imageSize.height, 1))
        if key != layoutKey, imageSize.width > 0, bounds.width > 0 {
            layoutKey = key
            scrollView.zoomScale = 1
            let avail = bounds.insetBy(dx: margin, dy: margin).size
            let scale = min(avail.width / imageSize.width, avail.height / imageSize.height)
            let fit = CGSize(width: (imageSize.width * scale).rounded(), height: (imageSize.height * scale).rounded())
            imageView.frame = CGRect(origin: .zero, size: fit)
            scrollView.contentSize = fit
        }
        centerContent()
        syncOverlay()
    }

    private func centerContent() {
        let size = imageView.frame.size
        let dx = max((scrollView.bounds.width - size.width) / 2, margin)
        let dy = max((scrollView.bounds.height - size.height) / 2, margin)
        scrollView.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
    }

    private func syncOverlay() {
        overlay.imageRect = scrollView.convert(imageView.frame, to: overlay)
        overlay.setNeedsDisplay()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        syncOverlay()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { syncOverlay() }

    // MARK: - 坐标换算

    private var imageRect: CGRect { overlay.imageRect }

    private func normalized(_ p: CGPoint) -> CGPoint {
        let r = imageRect
        return CGPoint(x: (p.x - r.minX) / max(r.width, 1), y: (p.y - r.minY) / max(r.height, 1))
    }

    private func clamped(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
    }

    // MARK: - 手势

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer, pan.maximumNumberOfTouches == 1 else {
            if g is UILongPressGestureRecognizer {
                return overlay.hitRegion(at: g.location(in: overlay)) != nil
            }
            return true
        }
        let p = pan.location(in: overlay)
        switch tool {
        case .rect, .brush:
            return imageRect.insetBy(dx: -20, dy: -20).contains(p)
        case .select:
            if let sel = overlay.selectedID, let corner = overlay.hitHandle(at: p) {
                if case .rect(let r) = overlay.regions.first(where: { $0.id == sel })?.shape {
                    drag = .resize(id: sel, original: r, corner: corner)
                    return true
                }
            }
            if let id = overlay.hitRegion(at: p), let region = overlay.regions.first(where: { $0.id == id }) {
                drag = .move(id: id, original: region.shape)
                return true
            }
            return false
        }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: overlay)
        let t = g.translation(in: overlay)
        let r = imageRect
        switch g.state {
        case .began:
            switch tool {
            case .select:
                switch drag {
                case .move(let id, _): callbacks?.tap(id); callbacks?.beginChange()
                case .resize: callbacks?.beginChange()
                default: break
                }
            case .rect:
                let start = CGPoint(x: p.x - t.x, y: p.y - t.y)
                drag = .drawRect(start: clamped(normalized(start)))
            case .brush:
                let start = CGPoint(x: p.x - t.x, y: p.y - t.y)
                // 画笔粗细按屏幕点给，换算成原图短边的比例存起来
                let pixelsPerPoint = pixelSize.width / max(r.width, 1)
                let width = Double(brushWidth * pixelsPerPoint / max(min(pixelSize.width, pixelSize.height), 1))
                drag = .brush(points: [normalized(start), normalized(p)], width: width)
            }
            updateDraft()
        case .changed:
            let dx = t.x / max(r.width, 1), dy = t.y / max(r.height, 1)
            switch drag {
            case .move(let id, let original):
                let b = original.boundingRect
                // 不让区域整个拖出图片
                let cdx = min(max(dx, -b.maxX + 0.02), 1 - b.minX - 0.02)
                let cdy = min(max(dy, -b.maxY + 0.02), 1 - b.minY - 0.02)
                callbacks?.update(id, original.offsetBy(dx: cdx, dy: cdy))
            case .resize(let id, let original, let corner):
                callbacks?.update(id, .rect(resized(original, corner: corner, dx: dx, dy: dy)))
            case .drawRect:
                updateDraft(current: clamped(normalized(p)))
            case .brush(var points, let width):
                let last = points.last.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) } ?? p
                if hypot(p.x - last.x, p.y - last.y) > 2 {
                    points.append(normalized(p))
                    drag = .brush(points: points, width: width)
                    updateDraft()
                }
            case .none: break
            }
        case .ended:
            finishDrag(commit: true, at: clamped(normalized(p)))
        case .cancelled, .failed:
            finishDrag(commit: false, at: nil)
        default: break
        }
    }

    private func updateDraft(current: CGPoint? = nil) {
        switch drag {
        case .drawRect(let start):
            let c = current ?? start
            overlay.draft = .rect(CGRect(x: min(start.x, c.x), y: min(start.y, c.y), width: abs(c.x - start.x), height: abs(c.y - start.y)))
        case .brush(let points, let width):
            overlay.draft = .stroke(points: points, width: width)
        default:
            overlay.draft = nil
        }
    }

    private func finishDrag(commit: Bool, at point: CGPoint?) {
        switch drag {
        case .move, .resize:
            callbacks?.endChange()
        case .drawRect(let start):
            if commit, let c = point {
                let rect = CGRect(x: min(start.x, c.x), y: min(start.y, c.y), width: abs(c.x - start.x), height: abs(c.y - start.y))
                // 太小的框多半是手滑
                if rect.width * imageRect.width > 8, rect.height * imageRect.height > 8 {
                    impactFeedback.impactOccurred()
                    callbacks?.addShape(.rect(rect))
                }
            }
        case .brush(let points, let width):
            if commit, !points.isEmpty {
                impactFeedback.impactOccurred()
                callbacks?.addShape(.stroke(points: points, width: width))
            }
        case .none: break
        }
        drag = .none
        overlay.draft = nil
    }

    /// corner: 0 左上 1 右上 2 右下 3 左下
    private func resized(_ r: CGRect, corner: Int, dx: CGFloat, dy: CGFloat) -> CGRect {
        var minX = r.minX, minY = r.minY, maxX = r.maxX, maxY = r.maxY
        switch corner {
        case 0: minX += dx; minY += dy
        case 1: maxX += dx; minY += dy
        case 2: maxX += dx; maxY += dy
        default: minX += dx; maxY += dy
        }
        let minW = 10 / max(imageRect.width, 1), minH = 10 / max(imageRect.height, 1)
        if maxX - minX < minW { if corner == 0 || corner == 3 { minX = maxX - minW } else { maxX = minX + minW } }
        if maxY - minY < minH { if corner == 0 || corner == 1 { minY = maxY - minH } else { maxY = minY + minH } }
        return clampUnit(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        callbacks?.tap(overlay.hitRegion(at: g.location(in: overlay)))
    }

    @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.05 {
            scrollView.setZoomScale(1, animated: !reduceMotion)
        } else {
            let p = g.location(in: imageView)
            let scale: CGFloat = 2.8
            let size = CGSize(width: imageView.bounds.width / scale, height: imageView.bounds.height / scale)
            scrollView.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height),
                            animated: !reduceMotion)
        }
    }

    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let id = overlay.hitRegion(at: g.location(in: overlay)) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        callbacks?.longPress(id)
    }
}
