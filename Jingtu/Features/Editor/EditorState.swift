import Combine
import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case select, rect, brush

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: "选择"
        case .rect: "框选"
        case .brush: "画笔"
        }
    }

    var symbol: String {
        switch self {
        case .select: "hand.point.up.left"
        case .rect: "rectangle.dashed"
        case .brush: "paintbrush.pointed"
        }
    }

    var hint: String {
        switch self {
        case .select: "点选区域，拖动移动，拖角调大小"
        case .rect: "单指拖出矩形，双指移动和缩放图片"
        case .brush: "单指涂抹，双指移动和缩放图片"
        }
    }
}

/// 编辑器界面状态(和图片数据分开：切换工具、选中、对比不进撤销记录)
final class EditorState: ObservableObject {
    @Published var tool: EditorTool = .select
    @Published var selectedID: UUID?
    @Published var showOriginal = false
    /// 画笔粗细(屏幕点)
    @Published var brushWidth: CGFloat = 24
    /// 让画布把某个区域放大到屏幕中间
    @Published var focusRequest: (id: UUID, tick: Int)?
    private var focusTick = 0

    func focus(_ id: UUID) {
        focusTick += 1
        focusRequest = (id, focusTick)
    }
}
