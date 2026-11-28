#if DEBUG
import CoreGraphics
import Foundation

/// Debug 版的启动参数，用于自测和截图：
///   -JingtuSelfTest           跑自测，结果打印到控制台
///   -JingtuSample <序号|all>  直接导入示例图(序号从 0 开始)
///   -JingtuAuto               识别完自动一键打码
///   -JingtuSheet list|effects|export   打开编辑器里的面板
///   -JingtuSelect             选中第一个区域
///   -JingtuSettings           打开设置
enum DebugLaunch {
    static var sheet: String? { value(after: "-JingtuSheet") }
    static var auto: Bool { args.contains("-JingtuAuto") }
    static var select: Bool { args.contains("-JingtuSelect") }
    static var settings: Bool { args.contains("-JingtuSettings") }

    private static var args: [String] { ProcessInfo.processInfo.arguments }

    private static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func run(_ model: AppModel) async {
        if args.contains("-JingtuSelfTest") {
            await SelfTest.run()
        }
        if let which = value(after: "-JingtuSample") {
            let all = SampleImageFactory.all()
            let chosen: [CGImage] = which == "all" ? all : Int(which).flatMap { all.indices.contains($0) ? [all[$0]] : nil } ?? []
            let datas = chosen.compactMap { try? ImageExportService.encode($0, format: .png, quality: 1) }
            model.importImages(datas)
        }
    }
}
#endif
