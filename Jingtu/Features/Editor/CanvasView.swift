import SwiftUI

/// 画布和外面的通信：画布只管手势和显示，数据改动都回调给 ImageDocument
struct CanvasCallbacks {
    var tap: (UUID?) -> Void
    var longPress: (UUID) -> Void
    var beginChange: () -> Void
    var update: (UUID, RegionShape) -> Void
    var endChange: () -> Void
    var addShape: (RegionShape) -> Void
}

struct CanvasView: UIViewRepresentable {
    @ObservedObject var document: ImageDocument
    @ObservedObject var state: EditorState
    let callbacks: CanvasCallbacks
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> CanvasUIView {
        let view = CanvasUIView()
        view.pixelSize = document.pixelSize
        return view
    }

    func updateUIView(_ view: CanvasUIView, context: Context) {
        view.callbacks = callbacks
        view.reduceMotion = reduceMotion
        let image = state.showOriginal ? document.preview : (document.rendered ?? document.preview)
        view.setImage(image, generation: state.showOriginal ? -1 : document.renderGeneration)
        view.update(regions: document.regions, selectedID: state.selectedID, showBoxes: !state.showOriginal)
        view.tool = state.tool
        view.brushWidth = state.brushWidth
        view.scanning = document.isScanning
        if let request = state.focusRequest, request.tick != view.lastFocusTick {
            view.lastFocusTick = request.tick
            view.focus(on: request.id)
        }
    }
}
